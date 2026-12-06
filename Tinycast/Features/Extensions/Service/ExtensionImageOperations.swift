import AppKit
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ExtensionImageOperations {
    private static let invalid = ExtensionWire.HostCallError.failure(
        message: "The image could not be processed.")
    private static let limit = 8 << 20

    @concurrent static func convert(
        _ name: String, in root: URL, to format: ExtensionWire.ImageFormat
    ) async throws -> String {
        let bytes = try ExtensionStagedFile.read(name, in: root, maximumBytes: limit)
        let source = try ExtensionDataImage.source(for: bytes)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096, kCGImageSourceShouldCacheImmediately: true
        ]
        try Task.checkCancellation()
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw invalid }
        return try save(image, format: format, in: root)
    }

    @concurrent static func qrCode(_ text: String, in root: URL) async throws -> String {
        guard (1...2048).contains(text.utf8.count) else {
            throw ExtensionWire.HostCallError.failure(message: "Use 1 to 2048 UTF-8 bytes for a QR code.")
        }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let qr = filter.outputImage else { throw invalid }
        let bounds = qr.extent.insetBy(dx: -4, dy: -4)
        let padded = qr.composited(over: CIImage(color: .white).cropped(to: bounds))
        let scaled = padded.samplingNearest().transformed(by: .init(scaleX: 4, y: 4))
        try Task.checkCancellation()
        guard
            let image = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(
                scaled, from: scaled.extent)
        else { throw invalid }
        return try save(image, format: .png, in: root)
    }

    private static func save(
        _ image: CGImage, format: ExtensionWire.ImageFormat, in root: URL
    ) throws -> String {
        let bytes = NSMutableData()
        let type = format == .png ? UTType.png : .jpeg
        guard let destination = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil)
        else { throw invalid }
        let options: CFDictionary? =
            format == .jpeg
            ? [kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1)] as CFDictionary : nil
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination), bytes.length <= limit else { throw invalid }
        try Task.checkCancellation()
        let name = UUID().uuidString + "." + format.rawValue
        let folder = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard folder >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        defer { close(folder) }
        let fd = openat(folder, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw ExtensionFileBookmark.accessError(errno) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: bytes as Data)
            try file.close()
            try Task.checkCancellation()
            return name
        } catch {
            unlinkat(folder, name, 0)
            throw error
        }
    }

    @concurrent static func recognize(_ name: String, in root: URL) async throws -> String {
        try await recognize(ExtensionStagedFile.read(name, in: root, maximumBytes: limit))
    }

    @concurrent static func recognize(_ bytes: Data) async throws -> String {
        guard bytes.count <= limit else { throw invalid }
        _ = try ExtensionDataImage.source(for: bytes, allowsTIFF: true)
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "image")
        try bytes.write(to: file)
        return try await ClipboardTextWorker.extract(
            at: file, isPDF: false, executable: ClipboardTextWorker.executable)
    }

    @concurrent static func recognizeRegion(
        hasAccess: @Sendable () -> Bool = {
            CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        },
        capture: @Sendable (URL) async throws -> Bool = captureSelection
    ) async throws -> String? {
        try Task.checkCancellation()
        guard hasAccess() else {
            throw ExtensionWire.HostCallError.permissionOff
        }
        let folder = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = "selection.png"
        guard try await capture(folder.appending(path: name)) else { return nil }
        try Task.checkCancellation()
        return try await recognize(name, in: folder)
    }

    @concurrent private static func captureSelection(to file: URL) async throws -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-s", "-x", "-t", "png", file.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                process.terminationHandler = { child in waiter.resume(returning: child.terminationStatus) }
                do {
                    try Task.checkCancellation()
                    try process.run()
                    if Task.isCancelled, process.isRunning { process.terminate() }
                } catch { waiter.resume(throwing: error) }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
        try Task.checkCancellation()
        guard CGPreflightScreenCaptureAccess() else { throw ExtensionWire.HostCallError.permissionOff }
        guard status == 0 || status == 1 else { throw invalid }
        return status == 0 && FileManager.default.fileExists(atPath: file.path)
    }

    private static func temporaryDirectory() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return folder
    }
}
