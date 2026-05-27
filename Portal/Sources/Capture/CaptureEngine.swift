import Foundation
import AVFoundation
import CoreMedia
import ScreenCaptureKit

protocol CaptureEngineDelegate: AnyObject {
    func captureEngine(_ engine: CaptureEngine, didFailWith error: Error)
    func captureEngineDidDetectStall(_ engine: CaptureEngine)
}

/// Wraps an `SCStream` configured to capture a single window with a crop rect and frame rate.
///
/// Frames are enqueued directly to a caller-supplied `AVSampleBufferVideoRenderer` on the
/// capture queue — no main-thread hop. This prevents `CMSampleBuffer` pool exhaustion that
/// caused the stream to freeze when the main thread was briefly busy.
final class CaptureEngine: NSObject {
    weak var delegate: CaptureEngineDelegate?

    private var stream: SCStream?
    private let sampleQueue = DispatchQueue(label: "com.verkh.Portal.capture", qos: .userInteractive)
    private let backingScale: CGFloat = 2.0

    private var renderer: AVSampleBufferVideoRenderer?
    private var currentSession: PinSession?
    private var currentFPS: Int = 30

    private var lastFrameTime: CFAbsoluteTime = 0
    private var stallTimer: DispatchSourceTimer?
    private let stallThreshold: TimeInterval = 3.0
    private var restartCount = 0
    private let maxRestarts = 3

    func start(session: PinSession, fps: Int, renderer: AVSampleBufferVideoRenderer) async throws {
        self.currentSession = session
        self.currentFPS = fps
        self.renderer = renderer
        self.restartCount = 0

        try await startStream(session: session, fps: fps)
    }

    func restart() async {
        guard let session = currentSession, let renderer else { return }
        restartCount += 1
        guard restartCount <= maxRestarts else {
            Log.debug("CaptureEngine: max restarts (\(maxRestarts)) reached")
            return
        }
        await stop()
        do {
            try await startStream(session: session, fps: currentFPS)
            Log.debug("CaptureEngine: restart #\(restartCount) succeeded")
        } catch {
            Log.debug("CaptureEngine: restart failed: \(error)")
            delegate?.captureEngine(self, didFailWith: error)
        }
    }

    func stop() async {
        stopStallDetection()
        guard let stream else { return }
        try? await stream.stopCapture()
        self.stream = nil
    }

    // MARK: - Private

    private func startStream(session: PinSession, fps: Int) async throws {
        let window = session.sourceWindow
        let windowBounds = CGRect(origin: .zero, size: window.frame.size)
        let crop = session.cropRectInWindow.intersection(windowBounds)
        guard !crop.isNull, !crop.isEmpty else {
            throw NSError(
                domain: "Portal.CaptureEngine",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Selected region is outside the source window."]
            )
        }

        let filter = SCContentFilter(desktopIndependentWindow: window)

        let config = SCStreamConfiguration()
        config.sourceRect = crop
        config.width = max(2, Int(crop.width * backingScale))
        config.height = max(2, Int(crop.height * backingScale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(fps))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 5
        config.scalesToFit = true
        config.showsCursor = false

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)
        try await stream.startCapture()
        self.stream = stream

        startStallDetection()
    }

    private func startStallDetection() {
        lastFrameTime = CFAbsoluteTimeGetCurrent()
        let timer = DispatchSource.makeTimerSource(queue: sampleQueue)
        timer.schedule(deadline: .now() + stallThreshold, repeating: stallThreshold)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let elapsed = CFAbsoluteTimeGetCurrent() - self.lastFrameTime
            if elapsed > self.stallThreshold && self.stream != nil {
                self.stopStallDetection()
                Log.debug("CaptureEngine: stall detected (\(String(format: "%.1f", elapsed))s without frames)")
                self.delegate?.captureEngineDidDetectStall(self)
            }
        }
        timer.resume()
        stallTimer = timer
    }

    private func stopStallDetection() {
        stallTimer?.cancel()
        stallTimer = nil
    }
}

extension CaptureEngine: SCStreamOutput {
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }

        // Any valid callback (including idle frames) proves SCStream is alive.
        lastFrameTime = CFAbsoluteTimeGetCurrent()

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let first = attachments.first,
           let statusValue = first[.status] as? Int,
           let status = SCFrameStatus(rawValue: statusValue),
           status != .complete {
            return
        }

        guard let renderer else { return }
        if renderer.status == .failed {
            renderer.flush()
            return   // let flush settle; next frame will enqueue normally
        }
        renderer.enqueue(sampleBuffer)
        restartCount = 0
    }
}

extension CaptureEngine: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        delegate?.captureEngine(self, didFailWith: error)
    }
}
