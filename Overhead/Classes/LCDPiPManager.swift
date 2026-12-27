import AVKit
import Backbone
import Combine
import SwiftUI

// MARK: - LCD Picture in Picture

/// Floats the journey LCD in a system PiP window by feeding rendered
/// SwiftUI frames into a sample-buffer display layer. Armed while a journey
/// is active; the system lifts the LCD into PiP when the app backgrounds.
final class LCDPiPManager: NSObject, ObservableObject {
    static let shared = LCDPiPManager()

    @Published private(set) var isActive = false

    /// Renders the current LCD frame; nil while no journey is active.
    private var frameProvider: (@MainActor () -> UIImage?)?
    private var isWalking: @MainActor () -> Bool = { false }

    /// Must sit in the app's view hierarchy for PiP to start.
    let hostView = UIView()
    private let displayLayer = AVSampleBufferDisplayLayer()
    private var controller: AVPictureInPictureController?
    private var frameTimer: Timer?
    private var pixelBufferPool: CVPixelBufferPool?
    private var poolDimensions: (width: Int, height: Int) = (0, 0)
    private var cachedFormatDescription: CMVideoFormatDescription?

    var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    private override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        // The host now sits over the in-app LCD; clip so the layer's live
        // frames never paint on top of it.
        hostView.clipsToBounds = true
        hostView.layer.addSublayer(displayLayer)

        let center = NotificationCenter.default
        // Refresh the armed layer once right before backgrounding so the
        // auto-start PiP transition opens with an up-to-date frame without
        // burning CPU/GPU at 1fps in the foreground.
        center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isActive, self.frameProvider != nil else { return }
                self.enqueueFrame()
            }
        }
        // Backgrounded with no PiP window, nobody sees the frames.
        center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isActive else { return }
                self.stopTimer()
            }
        }
        center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                self.resumeFrames()
            }
        }
    }

    /// Arms PiP: enqueues an initial frame so the system can auto-start PiP on
    /// backgrounding, without running a foreground render loop while hidden.
    func prepare(isWalking: @escaping @MainActor () -> Bool, frameProvider: @escaping @MainActor () -> UIImage?) {
        guard isSupported else { return }
        self.isWalking = isWalking
        self.frameProvider = frameProvider
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .moviePlayback, options: [.mixWithOthers]
        )
        try? AVAudioSession.sharedInstance().setActive(true)

        if controller == nil {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer,
                playbackDelegate: self
            )
            let pip = AVPictureInPictureController(contentSource: source)
            pip.delegate = self
            pip.requiresLinearPlayback = true
            pip.setValue(1, forKey: "controlsStyle")
            controller = pip
        }
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        enqueueFrame()
        if isActive {
            scheduleNextFrame()
        } else {
            stopTimer()
        }
    }

    /// Pushes a single updated frame while armed in the foreground when journey
    /// state actually changes (no periodic polling).
    @MainActor
    func refreshArmedFrameIfNeeded() {
        guard !isActive, frameProvider != nil,
              UIApplication.shared.applicationState == .active
        else { return }
        enqueueFrame()
    }

    /// Disarms PiP (journey ended). The controller must be disarmed AND
    /// released — a live controller with a retained frame auto-starts PiP
    /// on the next backgrounding even with no journey.
    func teardown() {
        if isActive { controller?.stopPictureInPicture() }
        controller?.canStartPictureInPictureAutomaticallyFromInline = false
        controller = nil
        isActive = false
        stopTimer()
        frameProvider = nil
        isWalking = { false }
        pixelBufferPool = nil
        poolDimensions = (0, 0)
        cachedFormatDescription = nil
        displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Frames

    /// Video-rate only while the PiP window is showing; 1fps keeps the
    /// armed-but-hidden session cheap.
    private var frameInterval: TimeInterval {
        guard isActive else { return 1.0 }
        let style = TrainLCDStyle(stored: UserDefaults.standard.string(forKey: TrainLCDStyle.storageKey) ?? "")
        return isWalking() ? style.walkPipFrameInterval : style.pipFrameInterval
    }

    private func scheduleNextFrame() {
        frameTimer?.invalidate()
        frameTimer = Timer.scheduledTimer(withTimeInterval: frameInterval, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.enqueueFrame()
                self.scheduleNextFrame()
            }
        }
    }

    private func resumeFrames() {
        guard frameProvider != nil else { return }
        enqueueFrame()
        scheduleNextFrame()
    }

    private func stopTimer() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    private func enqueueFrame() {
        guard let image = frameProvider?() else {
            if isActive { controller?.stopPictureInPicture() }
            return
        }
        guard let buffer = sampleBuffer(from: image) else { return }
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(buffer)
        // Centered on the (1pt, LCD-centered) host so the PiP restore
        // animation converges onto the in-app LCD.
        displayLayer.frame = CGRect(
            x: -image.size.width / 2, y: -image.size.height / 2,
            width: image.size.width, height: image.size.height
        )
    }

    private func ensurePixelBufferPool(width: Int, height: Int) -> CVPixelBufferPool? {
        if let pool = pixelBufferPool, poolDimensions == (width, height) {
            return pool
        }
        // BGRA + IOSurface: the device's video compositor renders anything
        // else as black.
        let bufferAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: width,
            kCVPixelBufferHeightKey: height,
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        var pool: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(
            kCFAllocatorDefault, nil, bufferAttrs as CFDictionary, &pool
        ) == kCVReturnSuccess, let pool else { return nil }
        pixelBufferPool = pool
        poolDimensions = (width, height)
        cachedFormatDescription = nil
        return pool
    }

    private func sampleBuffer(from image: UIImage) -> CMSampleBuffer? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width
        let height = cgImage.height

        guard let pool = ensurePixelBufferPool(width: width, height: height) else { return nil }
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(
            kCFAllocatorDefault, pool, &pixelBuffer
        ) == kCVReturnSuccess, let pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: width, height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        // Video buffers carry no alpha; the frame covers this fill entirely.
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let format: CMVideoFormatDescription
        if let cached = cachedFormatDescription {
            format = cached
        } else {
            var created: CMVideoFormatDescription?
            guard CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &created
            ) == noErr, let created else { return nil }
            cachedFormatDescription = created
            format = created
        }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sample
        ) == noErr, let sample else { return nil }

        // Without a control timebase the layer would otherwise hold frames.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let attachment = unsafeBitCast(
                CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self
            )
            CFDictionarySetValue(
                attachment,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sample
    }
}

// MARK: - Delegates

extension LCDPiPManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = true
            self.resumeFrames()
        }
    }

    // Once PiP closes, stop the render loop; the retained frame keeps
    // auto-start armed for the next backgrounding.
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isActive = false
            self.stopTimer()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in self.isActive = false }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

extension LCDPiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {}

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

// MARK: - Layer Host

/// Invisible anchor keeping the PiP layer in the view hierarchy.
struct LCDPiPLayerHost: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        LCDPiPManager.shared.hostView
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

// MARK: - LCD Frame Rendering

extension JourneySession {
    /// The current LCD as an image. The share sheet wants breathing room
    /// (padded, 3x); PiP wants the bare LCD (unpadded, 2x for cheap
    /// video-rate rendering).
    func renderLCDImage(scale: CGFloat = 3, padded: Bool = true) -> UIImage? {
        guard let state = positionState else { return nil }
        let defaults = UserDefaults.standard
        let style = TrainLCDStyle(stored: defaults.string(forKey: TrainLCDStyle.storageKey) ?? "")
        let orientation = defaults.string(forKey: TrainLCDOrientation.storageKey).flatMap(TrainLCDOrientation.init) ?? .left
        let lcd = Group {
            if isWalking, let walkGuide {
                WalkLCDView(guide: walkGuide, style: style, journey: journey, lineColor: currentLineColor, orientation: orientation)
            } else {
                StyledTrainLCDView(
                    style: style,
                    journey: journey,
                    state: state,
                    lineColor: currentLineColor,
                    orientation: orientation,
                    selectedCar: lcdCarNumber
                )
            }
        }
        .environment(\.metroReports, metroReports)
        .environment(\.rinkaiReports, rinkaiReports)
        .frame(width: 360)

        // Unpadded (PiP) frames drop the bezel and the screen rounding: the
        // PiP window does its own clipping, so any radius here just lets the
        // buffer's black fill show through at the corners.
        let content = padded
            ? AnyView(lcd.padding(12).background(Color(.systemBackground)))
            : AnyView(
                lcd
                    .environment(\.lcdScreenCornerRadius, 0)
                    .environment(\.lcdBezelHidden, true)
            )
        let renderer = ImageRenderer(content: content)
        renderer.scale = scale
        return renderer.uiImage
    }
}
