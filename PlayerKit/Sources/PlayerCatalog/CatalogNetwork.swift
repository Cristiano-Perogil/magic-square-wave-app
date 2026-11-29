import Foundation
import Synchronization

enum CatalogDestination: Sendable {
    case pages, archives

    func contains(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil || url.port == 443,
              url.user == nil, url.password == nil else { return false }
        switch self {
        case .pages:
            return url.host == "www.zophar.net" && url.path.hasPrefix("/music/")
        case .archives:
            return url.host == "fi.zophar.net" && url.path.hasPrefix("/soundfiles/")
                && url.pathExtension.lowercased() == "zip"
        }
    }
}

enum CatalogNetwork {
    static func ephemeral() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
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
    private let destination: CatalogDestination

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

struct CatalogTransfer: Sendable {
    func download(
        _ url: URL, limit: Int, resumeData: Data?,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> URL {
        guard CatalogDestination.archives.contains(url) else { throw CatalogError.invalidAddress }

        return try await withCheckedThrowingContinuation { continuation in
            let observer = CatalogDownloadObserver(limit: limit, onProgress: onProgress, completion: continuation)
            let session = URLSession(
                configuration: CatalogNetwork.ephemeral(), delegate: observer, delegateQueue: nil
            )
            let task = resumeData.map { session.downloadTask(withResumeData: $0) }
                ?? session.downloadTask(with: url)
            task.resume()
        }
    }
}

private final class CatalogDownloadObserver: CatalogRedirects, URLSessionDownloadDelegate, @unchecked Sendable {
    private struct FileState {
        var exceededLimit = false
        var copied: Result<URL, any Error>?
    }

    private let fileState = Mutex(FileState())
    private let limit: Int
    private let onProgress: @Sendable (Int64, Int64?) -> Void
    private let completion: CheckedContinuation<URL, any Error>

    init(
        limit: Int, onProgress: @escaping @Sendable (Int64, Int64?) -> Void,
        completion: CheckedContinuation<URL, any Error>
    ) {
        self.limit = limit
        self.onProgress = onProgress
        self.completion = completion
        super.init(destination: .archives)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesWritten <= limit, totalBytesExpectedToWrite <= limit else {
            fileState.withLock { $0.exceededLimit = true }
            downloadTask.cancel()
            return
        }
        onProgress(totalBytesWritten, totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL
    ) {
        let copied = Result {
            guard let response = downloadTask.response else { throw CatalogError.invalidArchive }
            try CatalogNetwork.validate(response, destination: .archives)
            guard ["application/zip", "application/x-zip-compressed", "application/octet-stream"]
                .contains(response.mimeType ?? "") else { throw CatalogError.invalidArchive }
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

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        defer { session.finishTasksAndInvalidate() }
        let file = fileState.withLock { $0 }

        if let error {
            if let url = try? file.copied?.get() { try? FileManager.default.removeItem(at: url) }
            if file.exceededLimit {
                completion.resume(throwing: CatalogError.sizeLimit)
            } else {
                let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                completion.resume(throwing: DownloadInterruption(underlying: error, resumeData: data))
            }
        } else {
            completion.resume(with: file.copied ?? .failure(CatalogError.invalidArchive))
        }
    }
}
