import Foundation
import Testing

@testable import Tinycast

extension PlatformSuite {
    @Suite("Quick Look")
    struct QuickLookPolicyTests {
        @Test(arguments: [
            "a.png", "a.svg", "a.pdf", "a.txt", "a.SWIFT", "a.json", "a.xml", "a.plist", "a.csv", "a.html",
            "a.rtf", "a.docx", "a.xlsx", "a.pptx", "a.ttf", "a.ics", "a.eml", "a.usdz", "a.stl", "a.mp4",
            "a.mov",
            "a.mp3", "a.flac"
        ])
        func supportsWhatTheSystemPreviews(_ name: String) {
            #expect(QuickLookPolicy.supports(file(name)))
        }

        @Test(arguments: [
            "a.ts", "a.mts", "a.yml", "a.css", "a.zip", "a.rss", "a.xib", "a.mobileconfig", "a.vcf", "a.mid",
            "a.unknownextension", "Makefile", ".gitignore"
        ])
        func refusesWhatTheSystemDrawsAsAnIcon(_ name: String) {
            #expect(!QuickLookPolicy.supports(file(name)))
        }

        @Test func refusesAFolderNamedLikeAFile() {
            #expect(!QuickLookPolicy.supports(file("a.pdf"), isDirectory: true))
        }

        private func file(_ name: String) -> URL {
            URL(filePath: "/Users/test/\(name)", directoryHint: .notDirectory)
        }
    }
}
