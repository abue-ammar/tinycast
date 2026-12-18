import CoreML
import DictationCore
import Foundation
import Testing

@testable import Tinycast

#if SWIFT_PACKAGE
    @testable import DictationHelper
#endif

extension DictationSuite {
    @Suite("Inference")
    struct DictationInferenceTests {
        // MARK: Score selection

        enum Scores: Sendable, CustomTestStringConvertible {
            case falling, leadingTie, rising, single, tiedPeaks, vocabularyWide

            var values: [Float16] {
                switch self {
                case .falling: [-5, -1, -1, -3]
                case .leadingTie: [4, 4, -2]
                case .rising: [-2, 0, 3]
                case .single: [7]
                case .tiedPeaks: Self.peaks(count: 64, at: [7, 32])
                case .vocabularyWide: Self.peaks(count: 151_936, at: [151_934])
                }
            }

            var testDescription: String { "\(self) (\(values.count) scores)" }

            private static func peaks(count: Int, at indices: [Int]) -> [Float16] {
                var values = [Float16](repeating: -1, count: count)
                for index in indices { values[index] = 4 }
                return values
            }
        }

        @Test(arguments: [
            (Scores.falling, 1), (.leadingTie, 0), (.rising, 2), (.single, 0), (.tiedPeaks, 7),
            (.vocabularyWide, 151_934)
        ])
        func scoreSelectionPicksTheFirstMaximum(_ scores: Scores, _ index: Int) throws {
            let values = scores.values
            let tensor = try DictationTensor.zeros([1, 1, values.count], type: .float16)
            tensor.withUnsafeMutableBufferPointer(ofType: Float16.self) { buffer, _ in
                _ = buffer.update(from: values)
            }
            #expect(try DictationTensor.indexOfMaximum(in: tensor) == index)
        }

        @Test(arguments: [([1, 2], MLMultiArrayDataType.float32), ([2, 2], .float16)])
        func scoreSelectionRejectsAnIncompatibleTensor(_ shape: [Int], _ type: MLMultiArrayDataType) throws {
            let tensor = try DictationTensor.zeros(shape, type: type)
            #expect(throws: DictationInferenceError.incompatibleModel) {
                try DictationTensor.indexOfMaximum(in: tensor)
            }
        }

        // MARK: Tokenizer

        private static let prompts = ["ab", "Tinycast", "é 新 🍋", "two\nlines", "1, 2, 300"]

        @Test func aMergedPairIsOneToken() throws {
            #expect(try Self.tokenizer().tokens(for: "ab") == [256])
        }

        @Test(arguments: prompts)
        func preparedPromptsRoundTrip(_ prompt: String) throws {
            let tokenizer = try Self.tokenizer()
            #expect(try tokenizer.decode(tokenizer.tokens(for: prompt)) == prompt)
        }

        @Test func anUnpreparedPromptIsRejected() throws {
            let tokenizer = try Self.tokenizer()
            #expect(throws: CocoaError(.coderInvalidValue)) {
                try tokenizer.tokens(for: "not prepared")
            }
        }

        private static func tokenizer() throws -> DictationTokenizer {
            var vocabulary = [String: Int]()
            var extra = 256
            for byte in 0...255 {
                let literal =
                    (33...126).contains(byte) || (161...172).contains(byte) || (174...255).contains(byte)
                let scalar = try #require(Unicode.Scalar(literal ? byte : extra))
                if !literal { extra += 1 }
                vocabulary[String(scalar)] = byte
            }
            vocabulary["ab"] = 256
            return try DictationTokenizer(
                vocabulary: JSONEncoder().encode(vocabulary), merges: "#version: 0.2\na b\n", prompts: prompts
            )
        }

        // MARK: Mel features

        @Test func silenceIsFlatAndSizedToItsFrames() throws {
            let silence = try DictationMel().features([Float](repeating: 0, count: 16_000)[...])
            #expect(silence.frames == 100)
            #expect(silence.values.allSatisfy { $0 == -1.5 })
        }

        @Test(arguments: [(3000, 390), (1500, 195)])
        func embeddingCount(_ frames: Int, _ embeddings: Int) {
            #expect(DictationMel.embeddingCount(frames: frames) == embeddings)
        }

        @Test(arguments: [(440.0, 18), (2500.0, 80)])
        func toneLandsInItsMelBand(_ frequency: Double, _ band: Int) throws {
            let samples = (0..<16_000).map { Float(sin(2 * .pi * frequency * Double($0) / 16_000)) }
            let spectrum = try DictationMel().features(samples[...])
            let peak = try #require(
                (0..<128).max { spectrum.values[$0 * 100 + 10] < spectrum.values[$1 * 100 + 10] })
            #expect(abs(peak - band) <= 1)
        }

        @Test func skippingSilentPaddingKeepsTheMelSpectrum() throws {
            let mel = try DictationMel()
            let audio = (0..<11_111).map { Float(sin(Double($0) * 0.017)) }
            let features = try mel.features(audio[...])
            let padded = audio + [Float](repeating: 0, count: features.length * 160 - audio.count)
            let reference = try mel.features(padded[...]).values
            #expect(features.values.count == reference.count)
            #expect(zip(features.values, reference).allSatisfy { abs($0 - $1) < 0.0001 })
        }

        // MARK: Listening bands

        @Test func silenceLeavesTheWaveformFlat() throws {
            let waveform = try DictationSpectrum()
            #expect(
                waveform.levels(for: [Float](repeating: 0, count: 512)[...])
                    == [Float](repeating: 0, count: 21))
            #expect(waveform.levels(for: [Float]()[...]).allSatisfy { $0 == 0 })
        }

        @Test(arguments: [(440.0, 11), (2500.0, 18)])
        func toneLandsInItsListeningBand(_ frequency: Double, _ band: Int) throws {
            let waveform = try DictationSpectrum()
            let tone = (0..<800).map { Float(0.2 * sin(2 * .pi * frequency * Double($0) / 16_000)) }
            let levels = waveform.levels(for: tone[...])
            let peak = try #require(levels.indices.max { levels[$0] < levels[$1] })
            #expect(levels.count == 21)
            #expect(abs(peak - band) <= 1)
            #expect(levels.allSatisfy { $0.isFinite && (0...1).contains($0) })
            #expect(levels == waveform.levels(for: tone.suffix(512)))
        }

        // MARK: Audio chunks and live cuts

        struct Samples: Sendable, CustomTestStringConvertible {
            let count: Int
            var level: Float = 0.5
            var pause: Range<Int>?

            var values: [Float] {
                var values = [Float](repeating: level, count: count)
                if let pause { values.replaceSubrange(pause, with: repeatElement(0, count: pause.count)) }
                return values
            }

            var testDescription: String {
                "\(count) at \(level)" + (pause.map { ", silent \($0.lowerBound)..<\($0.upperBound)" } ?? "")
            }
        }

        @Test func chunksCoverTheAudioAndCutOnlyInAPause() throws {
            let samples = Samples(count: 480_001, pause: 210_000..<218_000).values
            let ranges = DictationAudioChunks.ranges(in: samples, maximum: 240_000)
            let first = try #require(ranges.first)
            #expect(first.lowerBound == 0)
            #expect(ranges.last?.upperBound == samples.count)
            #expect((210_000..<218_000).contains(first.upperBound))
            #expect(ranges.allSatisfy { !$0.isEmpty && $0.count <= 240_000 })
            #expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound })
        }

        @Test func noAudioHasNoChunks() {
            #expect(DictationAudioChunks.ranges(in: [], maximum: 240_000).isEmpty)
        }

        private static let live = Samples(count: 48_000, pause: 40_000..<43_200)

        @Test(arguments: [
            (live, 0, 48_000, 41_600), (Samples(count: 48_000), 0, 48_000, 46_400),
            (live, 46_400, 48_000, 46_400), (Samples(count: 0), 0, 0, 0)
        ])
        func liveCut(_ samples: Samples, _ start: Int, _ end: Int, _ cut: Int) {
            #expect(DictationAudioChunks.liveCut(in: samples.values, from: start, to: end) == cut)
        }

        private static let steady = Samples(count: 100_000, pause: 80_000..<83_200)

        @Test(arguments: [
            (steady, 90_000, 81_520), (Samples(count: 100_000), 90_000, 58_000), (steady, 10_000, 0)
        ])
        func liveOverlapStart(_ samples: Samples, _ start: Int, _ overlap: Int) {
            #expect(DictationAudioChunks.liveOverlapStart(in: samples.values, before: start) == overlap)
        }

        @Test(arguments: [
            (Samples(count: 48_000, pause: 32_000..<48_000), true), (Samples(count: 48_000), false),
            (Samples(count: 48_000, level: 0), false), (Samples(count: 16_000), false)
        ])
        func endsInPause(_ samples: Samples, _ pauses: Bool) {
            #expect(
                DictationAudioChunks.endsInPause(in: samples.values, from: 0, to: samples.count) == pauses)
        }
    }
}
