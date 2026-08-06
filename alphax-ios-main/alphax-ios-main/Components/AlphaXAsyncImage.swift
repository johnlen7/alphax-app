import SwiftUI
import ImageIO
#if canImport(UIKit)
import UIKit
#endif

enum AlphaXImageType {
    case poster
    case backdrop
    case channelIcon
    case thumbnail

    var aspectRatio: CGFloat {
        switch self {
        case .poster: return 2.0 / 3.0
        case .backdrop, .thumbnail: return 16.0 / 9.0
        case .channelIcon: return 1
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .poster: return 12
        case .backdrop: return 14
        case .thumbnail: return 10
        case .channelIcon: return 8
        }
    }

    var symbolName: String {
        switch self {
        case .poster, .thumbnail: return "film"
        case .backdrop: return "photo"
        case .channelIcon: return "tv"
        }
    }
}

struct AlphaXAsyncImage: View {
    let url: URL?
    let imageType: AlphaXImageType
    var contentMode: ContentMode = .fit
    var keepsFixedAspectRatio: Bool = true
    var appliesCornerMask: Bool = true

    @State private var fallbackIndex = 0
    @State private var image: UIImage?
    @State private var didFailAll = false

    private var imageURLs: [URL] {
        AlphaXImageURLSanitizer.candidateURLs(from: url)
    }

    private var currentURL: URL? {
        let urls = imageURLs
        guard !urls.isEmpty else { return nil }
        return urls[min(fallbackIndex, urls.count - 1)]
    }

    private var imageContainer: some View {
        ZStack {
            RoundedRectangle(cornerRadius: imageType.cornerRadius)
                .fill(Color.alphaXBgMid)

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if didFailAll {
                Image(systemName: imageType.symbolName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white.opacity(0.45))
            } else {
                AlphaXImagePlaceholder()
            }
        }
        .padding(imageType == .channelIcon ? 6 : 0)
    }

    var body: some View {
        Group {
            if keepsFixedAspectRatio {
                if appliesCornerMask {
                    imageContainer
                        .aspectRatio(imageType.aspectRatio, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: imageType.cornerRadius))
                } else {
                    imageContainer
                        .aspectRatio(imageType.aspectRatio, contentMode: .fit)
                }
            } else {
                if appliesCornerMask {
                    imageContainer
                        .clipShape(RoundedRectangle(cornerRadius: imageType.cornerRadius))
                } else {
                    imageContainer
                }
            }
        }
        .task(id: currentURL?.absoluteString ?? "nil") {
            await loadCurrentImage()
        }
        .onChange(of: url?.absoluteString) { _ in
            fallbackIndex = 0
            image = nil
            didFailAll = false
        }
    }

    @MainActor
    private func loadCurrentImage() async {
        let attemptedURL = currentURL
        guard let attemptedURL else {
            image = nil
            didFailAll = true
            return
        }

        didFailAll = false
        let targetSize = targetPixelSize(for: imageType)
        let result = await ImageDownsampler.shared.downsampledImage(from: attemptedURL, targetSize: targetSize)
        guard !Task.isCancelled else { return }
        guard attemptedURL == currentURL else { return }

        if let result {
            image = result
            didFailAll = false
            return
        }

        image = nil
        if fallbackIndex < imageURLs.count - 1 {
            fallbackIndex += 1
        } else {
            didFailAll = true
        }
    }

    private func targetPixelSize(for type: AlphaXImageType) -> CGSize {
        #if canImport(UIKit)
        let scale = UIScreen.main.scale
        #else
        let scale: CGFloat = 1
        #endif

        let base: CGSize
        switch type {
        case .poster:
            base = CGSize(width: 240, height: 360)
        case .backdrop:
            base = CGSize(width: 1440, height: 810)
        case .channelIcon:
            base = CGSize(width: 96, height: 96)
        case .thumbnail:
            base = CGSize(width: 360, height: 202)
        }

        return CGSize(width: max(base.width * scale, 1), height: max(base.height * scale, 1))
    }
}

private struct AlphaXImagePlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color.white.opacity(0.12))
            .padding(8)
    }
}

private final class ImageDownsampler {
    static let shared = ImageDownsampler()

    private let imageCache = NSCache<NSURL, UIImage>()
    private let session: URLSession

    private init() {
        imageCache.totalCostLimit = 80 * 1024 * 1024

        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache.shared
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        session = URLSession(configuration: configuration)
    }

    func downsampledImage(from url: URL, targetSize: CGSize) async -> UIImage? {
        let cacheKey = cacheKeyForURL(url, targetSize: targetSize)
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        request.timeoutInterval = 20

        guard let (data, response) = try? await session.data(for: request) else {
            return nil
        }
        if let http = response as? HTTPURLResponse, !(200..<400).contains(http.statusCode) {
            return nil
        }

        let maxPixelSize = max(targetSize.width, targetSize.height)
        guard let image = downsampleImage(data: data, maxPixelSize: maxPixelSize) else {
            return nil
        }

        imageCache.setObject(image, forKey: cacheKey, cost: approximateCost(for: image))
        return image
    }

    private func cacheKeyForURL(_ url: URL, targetSize: CGSize) -> NSURL {
        let width = Int(targetSize.width.rounded())
        let height = Int(targetSize.height.rounded())
        let key = "\(url.absoluteString)#\(width)x\(height)"
        return NSURL(string: key) ?? (url as NSURL)
    }

    private func downsampleImage(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(Int(maxPixelSize), 1)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private func approximateCost(for image: UIImage) -> Int {
        let scaleSquared = image.scale * image.scale
        return Int(image.size.width * image.size.height * scaleSquared * 4)
    }

    func clearMemoryCache() {
        imageCache.removeAllObjects()
    }
}

// MARK: - Image URL Sanitizer (mirrors webOS sanitizeImageUrl + expandLogoFilename)

enum AlphaXImageURLSanitizer {
    private static let bareWords: Set<String> = ["logo", "icon", "image", "img", "poster", "cover"]
    private static let blockedHosts: Set<String> = [
        "epg.svrtv.xyz",
        "gstaticontent.com",
        "fenix7.com"
    ]

    static func candidateURLs(from url: URL?) -> [URL] {
        guard let url else { return [] }
        let raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        if bareWords.contains(raw.lowercased()) { return [] }

        // Reject URLs with non-HTTP schemes (e.g. "s1:", "ftp:", etc.)
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            return []
        }

        var primary = url

        // Fix scheme/port mismatch: https on port 80 → http, http on port 443 → https.
        if let fixed = fixSchemPortMismatch(for: primary) {
            primary = fixed
        }

        // TMDB optimization: /original/ -> /w500/
        let primaryStr = primary.absoluteString
        if primaryStr.contains("image.tmdb.org"), primaryStr.contains("/original/") {
            let optimized = primaryStr.replacingOccurrences(of: "/original/", with: "/w500/")
            if let optimizedURL = URL(string: optimized) {
                primary = optimizedURL
            }
        }
        if isBlockedHost(primary.host) {
            return []
        }

        var candidates: [URL] = [primary]
        if !isProviderContentImage(primary),
           let alternate = alternateScheme(for: primary) {
            candidates.append(alternate)
        }

        var seen = Set<String>()
        return candidates
            .filter { seen.insert($0.absoluteString).inserted }
            .prefix(2)
            .map { $0 }
    }

    private static func fixSchemPortMismatch(for url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let scheme = (components.scheme ?? "").lowercased()
        let port = components.port

        if scheme == "https" && port == 80 {
            components.scheme = "http"
            components.port = nil
            return components.url
        }
        if scheme == "http" && port == 443 {
            components.scheme = "https"
            components.port = nil
            return components.url
        }
        return nil
    }

    private static func isProviderContentImage(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        guard let streamHost = URL(string: APIClient.shared.streamBase)?.host?.lowercased() else { return false }
        guard host == streamHost else { return false }
        return url.path.lowercased().contains("/content/images/")
    }

    private static func alternateScheme(for url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = scheme == "https" ? "http" : "https"
        if components.scheme == "https", components.port == 80 {
            components.port = nil
        }
        if components.scheme == "http", components.port == 443 {
            components.port = nil
        }
        return components.url
    }

    private static func isBlockedHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        if blockedHosts.contains(host) { return true }
        return blockedHosts.contains { host.hasSuffix(".\($0)") }
    }
}

enum AlphaXImageCacheController {
    static func clearAll() {
        URLCache.shared.removeAllCachedResponses()
        ImageDownsampler.shared.clearMemoryCache()
    }
}
