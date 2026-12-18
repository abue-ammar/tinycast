import Foundation

public struct FileSearchResult: Identifiable, Equatable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let parentPath: String
    /// The enclosing folder's own name, which is what tells two same-named folders apart.
    public let parentName: String
    public let isDirectory: Bool

    public var favoriteKey: String {
        URL(filePath: id, directoryHint: isDirectory ? .isDirectory : .notDirectory).absoluteString
    }

    public init?(favoriteKey: String, homeDirectory: URL) {
        guard favoriteKey.hasPrefix("file:///"), let url = URL(string: favoriteKey),
            url.query == nil, url.fragment == nil
        else { return nil }
        self.init(url: url, isDirectory: url.hasDirectoryPath, homeDirectory: homeDirectory)
    }

    /// `url` is taken as given: index paths are already real, and standardizing one costs a stat.
    public init(url: URL, isDirectory: Bool, homeDirectory: URL) {
        let parent = url.deletingLastPathComponent()
        self.id = url.path
        self.url = url
        self.name = url.lastPathComponent
        self.parentPath = Self.abbreviate(
            parent.path, homePath: homeDirectory.path)
        self.parentName = parent.path == "/" ? "" : parent.lastPathComponent
        self.isDirectory = isDirectory
    }

    private static func abbreviate(_ path: String, homePath: String) -> String {
        if path == homePath { return "~" }
        guard path.hasPrefix(homePath + "/") else { return path }
        return "~" + path.dropFirst(homePath.count)
    }
}
