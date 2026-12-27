import Combine
import MapKit
import UIKit

// MARK: - Walk Map Store

/// Keeps still pictures of the streets, because PiP frames can't contain a live map.
@MainActor
final class WalkMapStore: ObservableObject {
    static let shared = WalkMapStore()

    private struct Key: Hashable {
        let x, y, width, height, imageWidth, imageHeight: Int
        let isDark: Bool

        init(_ rect: MKMapRect, size: CGSize, isDark: Bool) {
            x = Int(rect.minX.rounded())
            y = Int(rect.minY.rounded())
            width = Int(rect.width.rounded())
            height = Int(rect.height.rounded())
            imageWidth = Int(size.width.rounded())
            imageHeight = Int(size.height.rounded())
            self.isDark = isDark
        }
    }

    @Published private var images: [Key: UIImage] = [:]
    private var order: [Key] = []
    private var pending: Set<Key> = []
    private var failures: [Key: Date] = [:]

    private static let capacity = 12
    private static let retryInterval: TimeInterval = 15
    /// Loading a larger picture and trimming its left and bottom edges makes Apple's logo smaller and tucks it into the corner.
    private static let oversize: CGFloat = 1.3
    private static let trim: CGFloat = 8

    /// Nil until the picture has loaded; asking for it starts loading.
    func image(of rect: MKMapRect, size: CGSize, isDark: Bool) -> UIImage? {
        guard size.width >= 20, size.height >= 20, rect.width > 0, rect.height > 0 else { return nil }
        let key = Key(rect, size: size, isDark: isDark)
        if let image = images[key] { return image }
        if let failure = failures[key], -failure.timeIntervalSinceNow < Self.retryInterval { return nil }
        guard pending.insert(key).inserted else { return nil }
        Task { await load(key, rect: rect, size: size) }
        return nil
    }

    private func load(_ key: Key, rect: MKMapRect, size: CGSize) async {
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = configuration
        let inner = CGSize(width: (size.width * Self.oversize).rounded(), height: (size.height * Self.oversize).rounded())
        let trimX = Self.trim * rect.width / inner.width, trimY = Self.trim * rect.height / inner.height
        options.mapRect = MKMapRect(x: rect.minX - trimX, y: rect.minY, width: rect.width + trimX, height: rect.height + trimY)
        options.size = CGSize(width: inner.width + Self.trim, height: inner.height + Self.trim)
        // MapKit refuses any scale but the screen's own, so keep the default one.
        options.traitCollection = options.traitCollection.modifyingTraits {
            $0.userInterfaceStyle = key.isDark ? .dark : .light
        }
        defer { pending.remove(key) }
        do {
            let image = try await MKMapSnapshotter(options: options).start().image
            failures[key] = nil
            let crop = CGRect(x: Self.trim, y: 0, width: inner.width, height: inner.height)
                .applying(CGAffineTransform(scaleX: image.scale, y: image.scale))
            images[key] = image.cgImage?.cropping(to: crop).map { UIImage(cgImage: $0, scale: image.scale, orientation: .up) } ?? image
            order.append(key)
            if order.count > Self.capacity { images[order.removeFirst()] = nil }
        } catch {
            failures[key] = Date()
            #if DEBUG
            NSLog("[OverheadWalk] map picture failed: %@", error.localizedDescription)
            #endif
        }
    }
}
