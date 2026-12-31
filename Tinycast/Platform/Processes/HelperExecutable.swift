import Foundation

nonisolated enum HelperExecutable {
    static let clipboard = directory.appending(path: "ClipboardTextHelper")
    static let fileIndex = directory.appending(path: "FileIndexHelper")

    #if SWIFT_PACKAGE
        private final class BundleToken {}

        // SwiftPM puts the executables next to the test bundle, even when a separate tool runs it.
        private static let directory: URL = {
            let location = Bundle(for: BundleToken.self).bundleURL
            return location.pathExtension == "xctest" ? location.deletingLastPathComponent() : location
        }()
        static let dictation = directory.appending(path: "DictationHelper")
    #else
        private static let directory = Bundle.main.bundleURL.appending(path: "Contents/Helpers")
        static let dictation: URL = {
            guard
                let name = Bundle.main.object(forInfoDictionaryKey: "TinycastDictationExecutableName")
                    as? String
            else { preconditionFailure("Info.plist must name TinycastDictationExecutableName") }
            return directory.appending(path: "\(name).app/Contents/MacOS/\(name)")
        }()
    #endif
}
