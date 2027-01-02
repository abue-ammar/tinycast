import CryptoKit
import Foundation
import os

nonisolated struct ExtensionStoreRefresh: Codable, Equatable {
    var isChecking = false
    var failed = false
    var checkedAt: Date?
}

/// Main fetches the catalog. Settings reads the same signed file when Main announces a revision.
@MainActor
@Observable
final class ExtensionIndexStore {
    typealias Fetch = @Sendable (URLRequest, Int) async throws -> (Data, HTTPURLResponse)

    var index: ExtensionIndex? { verified?.index }
    var cachedRevision: UInt64? { verified?.isSaved == true ? index?.file.revision : nil }
    var refreshStatus: ExtensionStoreRefresh {
        ExtensionStoreRefresh(isChecking: checking != nil, failed: failed, checkedAt: verified?.checkedAt)
    }

    private(set) var counts: [String: Int] = [:]
    private var failed = false
    private var verified: Verified?
    private let source: Source
    private let checked: @MainActor (_ revisionChanged: Bool) -> Void
    private let wait: @MainActor (Duration) async throws -> Void
    @ObservationIgnored private var enabled = false
    @ObservationIgnored private var reading: Task<Void, Never>?
    private var checking: Task<Bool, Never>?
    @ObservationIgnored private var fetchingCounts: Task<Void, Never>?
    @ObservationIgnored private var countsAsOf: Date?
    @ObservationIgnored private var daily: Task<Void, Never>?

    init(
        fileURL: URL = AppPaths.applicationSupport().appending(path: "extension-catalog.plist"),
        publicKey: String? = Bundle.main.object(forInfoDictionaryKey: "TinycastExtensionsPublicKey")
            as? String,
        fetch: @escaping Fetch = ExtensionCatalogHTTP.fetch,
        wait: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        checked: @escaping @MainActor (_ revisionChanged: Bool) -> Void = { _ in }
    ) {
        source = Source(url: fileURL, publicKey: publicKey, fetch: fetch)
        self.checked = checked
        self.wait = wait
    }

    isolated deinit {
        reading?.cancel()
        checking?.cancel()
        fetchingCounts?.cancel()
        daily?.cancel()
    }

    func setEnabled(_ enabled: Bool) {
        guard self.enabled != enabled else { return }
        self.enabled = enabled
        if enabled {
            readCache()
        } else {
            reading?.cancel()
            checking?.cancel()
            daily?.cancel()
            fetchingCounts?.cancel()
            fetchingCounts = nil
            failed = false
            reading = nil
            checking = nil
            daily = nil
        }
    }

    func waitForCache() async {
        await reading?.value
    }

    func readCache() {
        reading?.cancel()
        reading = Task { [weak self, source] in
            let cached = await source.read()
            guard !Task.isCancelled, let self else { return }
            reading = nil
            if let cached { adopt(cached) }
            guard enabled, checking == nil else { return }
            let age = verified.map { Date().timeIntervalSince($0.checkedAt) } ?? .infinity
            if (0..<Self.day).contains(age) {
                schedule(after: Self.day - age)
            } else {
                refresh()
            }
        }
    }

    @discardableResult
    func refresh() -> Task<Bool, Never>? {
        guard enabled else { return nil }
        if let checking { return checking }
        daily?.cancel()
        failed = false
        let task = Task { [weak self, source] in
            await self?.waitForCache()
            guard !Task.isCancelled else { return false }
            let result = try? await source.refresh(after: self?.verified)
            guard !Task.isCancelled, let self else { return false }
            checking = nil
            failed = result == nil
            if let result { adopt(result) }
            schedule(after: Self.day)
            return result != nil
        }
        checking = task
        return task
    }

    /// Browsing can request counts. Background update checks never need them.
    @discardableResult
    func refreshStore() -> Task<Void, Never>? {
        guard let check = refresh() else { return nil }
        if let fetchingCounts { return fetchingCounts }
        if let countsAsOf, (0..<3600).contains(Date().timeIntervalSince(countsAsOf)) { return nil }
        fetchingCounts = Task { [weak self, source] in
            let snapshot = try? await source.statistics()
            _ = await check.value
            guard !Task.isCancelled, let self else { return }
            fetchingCounts = nil
            guard let snapshot, let index, snapshot.asOf >= (countsAsOf ?? .distantPast) else { return }
            countsAsOf = snapshot.asOf
            counts = snapshot.counts.filter { $0.value >= 0 && index.listing(for: $0.key) != nil }
        }
        return fetchingCounts
    }

    private func adopt(_ next: Verified) {
        if let verified, next.index.file.revision <= verified.index.file.revision {
            if next.digest == verified.digest {
                self.verified = next
                // A daily 304 can still have an outstanding update after an offline download.
                checked(false)
            }
            return
        }
        verified = next
        counts = counts.filter { next.index.listing(for: $0.key) != nil }
        checked(true)
    }

    private static let day: TimeInterval = 24 * 60 * 60

    private func schedule(after interval: TimeInterval) {
        daily?.cancel()
        daily = Task { [weak self, wait] in
            do {
                try await wait(.seconds(interval))
            } catch { return }
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private nonisolated struct Verified: Sendable {
        let index: ExtensionIndex
        let digest: SHA256.Digest
        let etag: String?
        var checkedAt: Date
        var isSaved = true
    }

    /// Keep the exact signed bytes. Re-encoding would lose entries this build cannot decode.
    private nonisolated struct Saved: Codable {
        let data: Data
        let signature: Data
        let etag: String?
    }

    private nonisolated struct Statistics: Decodable {
        let asOf: Date
        let counts: [String: Int]
    }

    private actor Source {
        let url: URL
        let key: Curve25519.Signing.PublicKey?
        let fetch: Fetch
        static let maximumBytes = 8 * 1024 * 1024

        init(url: URL, publicKey: String?, fetch: @escaping Fetch) {
            self.url = url
            self.fetch = fetch
            key = publicKey.flatMap { Data(base64Encoded: $0) }.flatMap {
                try? Curve25519.Signing.PublicKey(rawRepresentation: $0)
            }
        }

        func statistics() async throws -> Statistics {
            guard let url = URL(string: "https://tinycast.dev/api/v1/extensions/stats") else {
                throw URLError(.badURL)
            }
            let limit = 512 * 1024
            let (data, response) = try await fetch(URLRequest(url: url, timeoutInterval: 15), limit)
            guard response.url == url, response.statusCode == 200, data.count <= limit else {
                throw URLError(.badServerResponse)
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom {
                let string = try $0.singleValueContainer().decode(String.self)
                return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string)
            }
            let snapshot = try decoder.decode(Statistics.self, from: data)
            guard snapshot.asOf <= Date().addingTimeInterval(300) else { throw URLError(.badServerResponse) }
            return snapshot
        }

        func read() -> Verified? {
            guard let key, let raw = try? Data(contentsOf: url, options: .mappedIfSafe),
                raw.count <= Self.maximumBytes + 4096,
                let saved = try? PropertyListDecoder().decode(Saved.self, from: raw),
                let file = try? verify(saved, key: key)
            else { return nil }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            return Verified(
                index: file, digest: SHA256.hash(data: saved.data), etag: saved.etag,
                checkedAt: attributes?[.modificationDate] as? Date ?? .distantPast)
        }

        func refresh(after previous: Verified?) async throws -> Verified {
            guard let key else { throw URLError(.userAuthenticationRequired) }
            let etag = previous?.isSaved == true ? previous?.etag : nil
            let (data, response) = try await get("index.json", limit: Self.maximumBytes, etag: etag)
            if response.statusCode == 304, var previous, etag != nil {
                // The modification date tracks the last successful check, even on a 304.
                previous.checkedAt = Date()
                try? FileManager.default.setAttributes(
                    [.modificationDate: previous.checkedAt], ofItemAtPath: url.path)
                return previous
            }
            guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
            let digest = SHA256.hash(data: data)
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            let (signature, proof) = try await get("signatures/\(hex).sig", limit: 64)
            guard proof.statusCode == 200 else { throw URLError(.badServerResponse) }
            let saved = Saved(
                data: data, signature: signature, etag: response.value(forHTTPHeaderField: "ETag"))
            let index = try verify(saved, key: key)
            if let previous {
                guard index.file.revision > previous.index.file.revision || digest == previous.digest,
                    previous.index.file.revoked.allSatisfy({ item in
                        item.versions.allSatisfy { index.isRevoked(item.id, version: $0) }
                    })
                else { throw URLError(.cannotParseResponse) }
            }
            let encoded = try PropertyListEncoder().encode(saved)
            try Task.checkCancellation()
            var result = Verified(index: index, digest: digest, etag: saved.etag, checkedAt: Date())
            do {
                try encoded.write(to: url, options: .atomic)
            } catch {
                // Enforce revocations now and fetch the bytes again once storage recovers.
                result.isSaved = false
                Logger(
                    subsystem: Bundle.main.bundleIdentifier ?? "com.abueammar.tinycast",
                    category: "Extensions"
                )
                .error("Could not save the verified Store catalog.")
            }
            return result
        }

        private func verify(_ saved: Saved, key: Curve25519.Signing.PublicKey) throws -> ExtensionIndex {
            guard saved.data.count <= Self.maximumBytes, saved.signature.count == 64,
                key.isValidSignature(saved.signature, for: saved.data)
            else { throw URLError(.cannotDecodeContentData) }
            let file = try JSONDecoder().decode(ExtensionIndexFile.self, from: saved.data)
            return ExtensionIndex(file, host: .current)
        }

        private func get(
            _ path: String, limit: Int, etag: String? = nil
        ) async throws -> (Data, HTTPURLResponse) {
            try Task.checkCancellation()
            guard let url = URL(string: "https://extensions.tinycast.dev/v1/" + path) else {
                throw URLError(.badURL)
            }
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
            let (data, response) = try await fetch(request, limit)
            try Task.checkCancellation()
            guard response.url == url, data.count <= limit else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }
}

nonisolated final class ExtensionCatalogHTTP: NSObject, URLSessionTaskDelegate, Sendable {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: ExtensionCatalogHTTP(), delegateQueue: nil)
    }()

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    static func fetch(_ request: URLRequest, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try await transfer(request, limit: limit, progress: nil)
    }

    static func transfer(
        _ request: URLRequest, limit: Int, progress: (@MainActor @Sendable (Double) -> Void)?
    ) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.expectedContentLength <= limit else {
            throw URLError(.badServerResponse)
        }
        var data = Data()
        // Only package downloads report progress. Bound status messages to Settings.
        let step = max(limit / 32, 16 * 1024)
        var next = step
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
            if let progress, data.count == next {
                await progress(Double(next) / Double(limit))
                next += step
            }
        }
        return (data, http)
    }
}
