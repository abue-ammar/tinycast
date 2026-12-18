import DictationCore
import Foundation
import Testing

@testable import Tinycast

extension DictationSuite {
    @Suite("Transcription")
    struct DictationTests {
        // MARK: Formatting

        @Test func withoutContextOnlyTheSurroundingWhitespaceGoes() {
            #expect(DictationTextFormatter.format("  Hello. \n", context: nil) == "Hello.")
        }

        @Test(arguments: [
            ("hello", "", "", "Hello"), ("World", "Hello", "", " world"), ("world", "Hello.", "", " World"),
            ("hello", "Wait. ", "", "Hello"), ("hello", "Wait\n  ", "", "Hello"),
            ("World", "Hello ", "again", "world "), ("hello", "(", ")", "hello"),
            ("application", "l’", "", "application")
        ])
        func capitalizationAndSpacingFollowTheText(
            _ transcription: String, _ before: String, _ after: String, _ expected: String
        ) {
            let context = DictationTextFormatter.Context(before: before[...], after: after[...])
            #expect(DictationTextFormatter.format(transcription, context: context) == expected)
        }

        @Test(arguments: [
            ("Tinycast", "Use", "again", " Tinycast "), ("world", "Hello.", "", " world"),
            ("hello", "", "", "hello"), ("World.", "Hello ", ")", "World.")
        ])
        func withoutAdaptingCapitalizationOnlySpacingChanges(
            _ transcription: String, _ before: String, _ after: String, _ expected: String
        ) {
            let context = DictationTextFormatter.Context(before: before[...], after: after[...])
            let formatted = DictationTextFormatter.format(
                transcription, context: context, adaptCapitalization: false)
            #expect(formatted == expected)
        }

        @Test func contextCanBeSlicesOfALargerDocument() {
            let document = "prefix. Text to replace suffix"
            let context = DictationTextFormatter.Context(
                before: document.prefix(7), after: document.suffix(6))
            #expect(DictationTextFormatter.format("world", context: context) == " World ")
        }

        @Test(arguments: [
            (" world peace", "Hello world", " peace"), ("theatre tickets", "said the", "theatre tickets"),
            (" world", "Hello world", ""), ("good morning", "Hello world", "good morning"),
            (" hello", "", " hello"), ("Für, Jonathan", "kein kuchen für", " Jonathan"),
            ("ein Kuchen für Jonathan", "aber kein Kuchen für", " Jonathan"),
            ("äh also weiter gehts", "und dann", "äh also weiter gehts")
        ])
        func echoOfThePreviousWordsIsStripped(_ text: String, _ previous: String, _ expected: String) {
            #expect(DictationTextFormatter.stripEcho(text, after: previous) == expected)
        }

        // MARK: Models

        @Test(arguments: [
            (DictationModel.redux, "parakeet-redux"), (.ultra, "parakeet-ultra"),
            (.qwenSmall, "qwen-0.6b"), (.qwenLarge, "qwen-1.7b")
        ])
        func modelInstallsUnderItsOwnFolder(_ model: DictationModel, _ folder: String) {
            #expect(model.folderName == folder)
        }

        @Test(arguments: [
            (DictationModel.redux, "Parakeet", "Redux"), (.ultra, "Parakeet", "Ultra"),
            (.qwenSmall, "Qwen", "0.6B"), (.qwenLarge, "Qwen", "1.7B")
        ])
        func engineAndModelPickersShowTheirOwnLabels(
            _ model: DictationModel, _ engine: String, _ variant: String
        ) {
            #expect(model.family.rawValue == engine)
            #expect(model.variantTitle == variant)
        }

        @Test(arguments: DictationModel.Family.allCases)
        func everyEngineOffersAModel(_ family: DictationModel.Family) {
            #expect(DictationModel.allCases.contains { $0.family == family })
        }

        @Test(arguments: DictationModel.allCases)
        func installationMetadataIsComplete(_ model: DictationModel) {
            #expect(!model.components.isEmpty)
            #expect(model.revision.count == 40)
            #expect(model.requiredFiles.isSuperset(of: model.components))
        }

        @Test(arguments: DictationModel.allCases)
        func parakeetDownloadAndInferenceAgree(_ model: DictationModel) throws {
            guard !model.isQwen else {
                #expect(model.parakeetConfiguration == nil)
                return
            }
            let configuration = try #require(model.parakeetConfiguration)
            #expect(model.family == .parakeet)
            #expect(configuration.blankToken == 8192)
            #expect(configuration.encoderUsesGPU == (model == .redux))
            #expect(model.components.contains(configuration.joint + ".mlmodelc"))
        }

        // MARK: Settings

        @Test func idleReleaseOffersItsMinutesInOrder() {
            #expect(DictationIdleRelease.allCases.map(\.rawValue) == [0, 1, 2, 5, 10, 15, 20, 30, 60])
        }

        @Test(arguments: [
            (DictationIdleRelease.never, "en_US", "Never"), (.oneHour, "en_US", "1 hour"),
            (.oneHour, "fr_FR", "1\u{00a0}heure")
        ])
        func idleReleaseTitleIsLocalized(_ release: DictationIdleRelease, _ locale: String, _ title: String) {
            #expect(release.title(locale: Locale(identifier: locale)) == title)
        }

        @Test(arguments: [("en_US", "English"), ("de_DE", "Englisch")])
        func languageNameIsLocalized(_ locale: String, _ name: String) {
            #expect(DictationLanguage.english.displayName(locale: Locale(identifier: locale)) == name)
        }

        @Test func languagePersistsUnderItsEnglishName() {
            #expect(DictationLanguage.english.rawValue == "English")
        }
    }
}
