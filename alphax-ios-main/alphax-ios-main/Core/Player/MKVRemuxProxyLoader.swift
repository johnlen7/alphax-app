// AlphaX MKVRemuxProxyLoader — AVAssetResourceLoaderDelegate that intercepts MKV URLs,
// downloads the MKV stream via URLSession, feeds data through MKVRemuxSession,
// and serves fMP4 output to AVPlayer for native playback on iOS.
//
// Usage:
//   let loader = MKVRemuxProxyLoader()
//   let proxied = MKVRemuxProxyLoader.proxiedURL(from: originalMKVURL)
//   let asset = AVURLAsset(url: proxied)
//   asset.resourceLoader.setDelegate(loader, queue: loader.delegateQueue)

import AVFoundation
import Foundation

final class MKVRemuxProxyLoader: NSObject {
    /// Custom URL scheme used to intercept requests.
    static let proxyScheme = "alphaxmkvremux"

    /// Serial queue for all resource loader delegate callbacks.
    let delegateQueue = DispatchQueue(label: "br.com.alphax.mkv-remux-proxy", qos: .userInitiated)

    private let remuxSession = MKVRemuxSession()
    private let downloadSession: URLSession
    private let downloadDelegate: DownloadDelegate

    /// Accumulated fMP4 data (init segment + moof/mdat fragments).
    private var fmp4Buffer = Data()
    private var pendingRequests: [AVAssetResourceLoadingRequest] = []
    private var downloadFinished = false
    private var downloadError: Error?
    private var totalBytesReceived: Int64 = 0

    /// Content type for the fMP4 output stream.
    private static let fmp4ContentType = "video/mp4"

    override init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        ]

        let delegate = DownloadDelegate()
        self.downloadDelegate = delegate
        self.downloadSession = URLSession(
            configuration: config,
            delegate: delegate,
            delegateQueue: nil
        )
        super.init()

        delegate.onDataReceived = { [weak self] data in
            self?.delegateQueue.async { self?.handleDownloadedData(data) }
        }
        delegate.onComplete = { [weak self] error in
            self?.delegateQueue.async { self?.handleDownloadComplete(error: error) }
        }
    }

    /// Converts a regular HTTP(S) MKV URL to the proxy scheme for interception.
    static func proxiedURL(from original: URL) -> URL? {
        guard var components = URLComponents(url: original, resolvingAgainstBaseURL: false) else { return nil }
        // Stash original scheme in the fragment so we can restore it.
        let originalScheme = components.scheme ?? "http"
        components.scheme = proxyScheme
        components.fragment = originalScheme
        return components.url
    }

    /// Restores the original HTTP(S) URL from a proxied URL.
    static func originalURL(from proxied: URL) -> URL? {
        guard var components = URLComponents(url: proxied, resolvingAgainstBaseURL: false) else { return nil }
        let originalScheme = components.fragment ?? "http"
        components.scheme = originalScheme
        components.fragment = nil
        return components.url
    }

    /// Tear down download and cancel pending requests.
    func invalidate() {
        downloadSession.invalidateAndCancel()
        delegateQueue.async { [weak self] in
            self?.pendingRequests.forEach { $0.finishLoading(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)) }
            self?.pendingRequests.removeAll()
        }
    }

    // MARK: - Internal: Data Flow

    private var downloadStarted = false

    private func startDownloadIfNeeded(for url: URL) {
        guard !downloadStarted else { return }
        downloadStarted = true
        guard let originalURL = Self.originalURL(from: url) else {
            let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL)
            handleDownloadComplete(error: err)
            return
        }
        AppLogger.player.info("MKVRemuxProxy starting download: \(originalURL.absoluteString, privacy: .public)")
        let task = downloadSession.dataTask(with: URLRequest(url: originalURL))
        task.resume()
    }

    private func handleDownloadedData(_ data: Data) {
        totalBytesReceived += Int64(data.count)

        remuxSession.feed(data)

        if remuxSession.state == .failed {
            AppLogger.player.error("MKVRemuxProxy remux session failed after \(self.totalBytesReceived) bytes")
            let err = NSError(
                domain: AVFoundationErrorDomain,
                code: AVError.fileFormatNotRecognized.rawValue,
                userInfo: [NSLocalizedDescriptionKey: "MKV remux failed: unsupported codec or corrupt header"]
            )
            failAllPending(with: err)
            downloadSession.invalidateAndCancel()
            return
        }

        if let output = remuxSession.dequeueOutput() {
            fmp4Buffer.append(output)
            fulfillPendingRequests()
        }
    }

    private func handleDownloadComplete(error: Error?) {
        downloadFinished = true
        downloadError = error

        if let error {
            AppLogger.player.error("MKVRemuxProxy download failed: \(String(describing: error), privacy: .public)")
        } else {
            AppLogger.player.info("MKVRemuxProxy download complete, totalBytes=\(self.totalBytesReceived) fmp4Size=\(self.fmp4Buffer.count)")
        }

        // Flush any remaining remux output.
        if let output = remuxSession.dequeueOutput() {
            fmp4Buffer.append(output)
        }

        fulfillPendingRequests()
    }

    private func fulfillPendingRequests() {
        pendingRequests = pendingRequests.filter { request in
            guard !request.isCancelled else { return false }
            if let dataRequest = request.dataRequest {
                return !fulfillDataRequest(request: request, dataRequest: dataRequest)
            }
            if request.contentInformationRequest != nil {
                fillContentInformation(for: request)
                request.finishLoading()
                return false
            }
            return true
        }
    }

    private func fillContentInformation(for request: AVAssetResourceLoadingRequest) {
        guard let info = request.contentInformationRequest else { return }
        info.contentType = Self.fmp4ContentType
        info.isByteRangeAccessSupported = true
        // For streaming remux we don't know total length upfront.
        // If download is complete, report actual size.
        if downloadFinished && downloadError == nil {
            info.contentLength = Int64(fmp4Buffer.count)
        }
    }

    /// Returns true if the request is fully satisfied.
    private func fulfillDataRequest(request: AVAssetResourceLoadingRequest, dataRequest: AVAssetResourceLoadingDataRequest) -> Bool {
        let requestedOffset = Int(dataRequest.requestedOffset)
        let requestedLength = dataRequest.requestedLength
        let currentOffset = Int(dataRequest.currentOffset)

        let availableLength = fmp4Buffer.count

        // Can't serve anything yet.
        if currentOffset >= availableLength {
            if downloadFinished {
                if let error = downloadError {
                    request.finishLoading(with: error)
                } else {
                    // Download finished but no more data for this range → finish.
                    request.finishLoading()
                }
                return true
            }
            return false
        }

        let endOffset = min(currentOffset + requestedLength, availableLength)
        let range = currentOffset..<endOffset
        dataRequest.respond(with: fmp4Buffer[range])

        if endOffset >= requestedOffset + requestedLength || (downloadFinished && endOffset >= availableLength) {
            request.finishLoading()
            return true
        }

        return false
    }

    private func failAllPending(with error: Error) {
        for request in pendingRequests where !request.isCancelled {
            request.finishLoading(with: error)
        }
        pendingRequests.removeAll()
    }
}

// MARK: - AVAssetResourceLoaderDelegate

extension MKVRemuxProxyLoader: AVAssetResourceLoaderDelegate {
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url,
              url.scheme == Self.proxyScheme else {
            return false
        }

        if let contentInfo = loadingRequest.contentInformationRequest {
            _ = contentInfo // trigger lazy init
            fillContentInformation(for: loadingRequest)
        }

        pendingRequests.append(loadingRequest)
        startDownloadIfNeeded(for: url)
        fulfillPendingRequests()

        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        pendingRequests.removeAll { $0 === loadingRequest }
    }
}

// MARK: - URLSession Download Delegate

private final class DownloadDelegate: NSObject, URLSessionDataDelegate {
    var onDataReceived: ((Data) -> Void)?
    var onComplete: ((Error?) -> Void)?

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        onDataReceived?(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        onComplete?(error)
    }

    // Allow HTTP redirects (some servers redirect to CDN/vauth).
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(request)
    }

    // Accept any SSL certificate for media server compatibility.
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let serverTrust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: serverTrust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
