import Foundation

/// A Markdown file name another Mac sent, checked before it can name a file here.
enum SyncFileName {
    /// Leaves space for the localized suffix, a collision number and the extension.
    static func conflictStem(_ name: String) -> String {
        var stem = URL(filePath: name).deletingPathExtension().lastPathComponent
        while stem.utf8.count > 200 { stem.removeLast() }
        return stem
    }

    static func isValid(_ name: String) -> Bool {
        name.lowercased().hasSuffix(".md") && name.count > 3 && name.utf8.count < 255
            && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\0")
    }
}
