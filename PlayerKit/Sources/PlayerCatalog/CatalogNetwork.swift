import Foundation
import PlayerStorage
import Synchronization

public struct CatalogDestination: Sendable {
    private let host: String
    private let pathPrefix: String
    private let fileExtension: String?

    public init(host: String, pathPrefix: String, fileExtension: String? = nil) {
        self.host = host
        self.pathPrefix = pathPrefix
        self.fileExtension = fileExtension
    }

    public func contains(_ url: URL) -> Bool {
        url.scheme == "https" && (url.port == nil || url.port == 443)
            && url.user == nil && url.password == nil
            && url.host == host && url.path.hasPrefix(pathPrefix)
            && (fileExtension == nil || url.pathExtension.lowercased() == fileExtension)
    }
}

enum CatalogNetwork {
    static func ephemeral(resourceTimeout: TimeInterval = 120) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = resourceTimeout
        config.httpMaximumConnectionsPerHost = 2
        return config
    }

    static func validate(_ response: URLResponse, destination: CatalogDestination) throws {
        guard let url = response.url, destination.contains(url),
              let http = response as? HTTPURLResponse else { throw CatalogError.invalidAddress }
        guard (200..<300).contains(http.statusCode) else { throw CatalogError.http(http.statusCode) }
    }
}

class CatalogRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let destination: CatalogDestination

    init(destination: CatalogDestination) {
        self.destination = destination
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let url = request.url, destination.contains(url) else { return nil }
        return request
    }
}

struct DownloadInterruption: Error {
    let underlying: any Error
    let resumeData: Data?
}

struct CatalogTransfer: CatalogArchiveTransfer {
    func download(
        _ url: URL, destination: CatalogDestination, limit: Int, resumeData: Data?, resourceTimeout: TimeInterval = 120,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL {
        guard destination.contains(url) else { throw CatalogError.invalidAddress }
        let available = try ArchiveDiskSpace.available(at: FileManager.default.temporaryDirectory)
        try ArchiveDiskSpace.require(1, available: available)
        if resumeData == nil, let size = await declaredSize(at: url, destination: destination) {
            try Self.checkSize(received: 0, expected: size, resumedAt: 0, limit: limit, available: available)
        }

        return try await withCheckedThrowingContinuation { continuation in
            let observer = CatalogDownloadObserver(
                destination: destination, limit: limit, available: available, onProgress: onProgress, completion: continuation
            )
            let session = URLSession(
                configuration: CatalogNetwork.ephemeral(resourceTimeout: resourceTimeout), delegate: observer, delegateQueue: nil
            )
            let task = resumeData.map { session.downloadTask(withResumeData: $0) }
                ?? session.downloadTask(with: url)
            task.resume()
        }
    }

    private func declaredSize(at url: URL, destination: CatalogDestination) async -> Int64? {
        let session = URLSession(
            configuration: CatalogNetwork.ephemeral(resourceTimeout: 10),
            delegate: CatalogRedirects(destination: destination), delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "HEAD"
        guard let (_, response) = try? await session.data(for: request),
              let response = response as? HTTPURLResponse,
              (try? CatalogNetwork.validate(response, destination: destination)) != nil,
              let size = response.value(forHTTPHeaderField: "Content-Length").flatMap(Int64.init),
              size > 0 else { return nil }
        return size
    }

    static func checkSize(received: Int64, expected: Int64, resumedAt: Int64, limit: Int, available: Int64) throws {
        let total = max(received, expected)
        guard total <= limit else { throw CatalogError.sizeLimit }
        try ArchiveDiskSpace.require(max(0, total - resumedAt), available: available)
    }
}

private final class CatalogDownloadObserver: CatalogRedirects, URLSessionDownloadDelegate, @unchecked Sendable {
    private struct FileState {
        var rejection: (any Error)?
        var resumedAt: Int64 = 0
        var copied: Result<URL, any Error>?
    }

    private let fileState = Mutex(FileState())
    private let limit: Int
    private let available: Int64
    private let onProgress: @Sendable (Int64, Int64?) -> Void
    private let completion: CheckedContinuation<URL, any Error>

    init(
        destination: CatalogDestination, limit: Int, available: Int64, onProgress: @escaping @Sendable (Int64, Int64?) -> Void,
        completion: CheckedContinuation<URL, any Error>
    ) {
        self.limit = limit
        self.available = available
        self.onProgress = onProgress
        self.completion = completion
        super.init(destination: destination)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset fileOffset: Int64,
        expectedTotalBytes: Int64
    ) {
        fileState.withLock { $0.resumedAt = max(0, fileOffset) }
        checkProgress(downloadTask, received: fileOffset, expected: expectedTotalBytes)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        checkProgress(downloadTask, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
    }

    private func checkProgress(_ task: URLSessionDownloadTask, received: Int64, expected: Int64) {
        let (resumedAt, rejected) = fileState.withLock { ($0.resumedAt, $0.rejection != nil) }
        guard !rejected else { return }
        do {
            try CatalogTransfer.checkSize(
                received: received, expected: expected, resumedAt: resumedAt, limit: limit, available: available
            )
            onProgress(received, expected > 0 ? expected : nil)
        } catch {
            fileState.withLock { $0.rejection = error }
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        let copied = Result {
            guard let response = downloadTask.response else { throw CatalogError.invalidArchive }
            try validateArchive(response)
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= limit else { throw CatalogError.sizeLimit }

            // The URLSession file is released when this callback returns.
            let file = FileManager.default.temporaryDirectory.appending(
                path: "msw-catalog-" + UUID().uuidString + ".zip"
            )
            try FileManager.default.moveItem(at: location, to: file)
            return file
        }
        fileState.withLock { $0.copied = copied }
    }

    private func validateArchive(_ response: URLResponse) throws {
        try CatalogNetwork.validate(response, destination: destination)
        guard ["application/zip", "application/x-zip-compressed", "application/octet-stream"]
            .contains(response.mimeType ?? "") else { throw CatalogError.invalidArchive }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        defer { session.finishTasksAndInvalidate() }
        let file = fileState.withLock { $0 }

        if let failure = file.rejection {
            if let url = try? file.copied?.get() { try? FileManager.default.removeItem(at: url) }
            completion.resume(throwing: failure)
        } else if let error {
            if let url = try? file.copied?.get() { try? FileManager.default.removeItem(at: url) }
            let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            completion.resume(throwing: DownloadInterruption(underlying: error, resumeData: data))
        } else {
            completion.resume(with: file.copied ?? .failure(CatalogError.invalidArchive))
        }
    }
}
