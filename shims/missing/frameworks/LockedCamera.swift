// LockedCameraCapture (iOS 18), the part that an app itself calls: what its camera on the Lock Screen has left for it. There is no such camera,
// so there is nothing, now or later. Camera apps ask in their first second, and the call led nowhere (Blackmagic Camera, issue 37; Leica LUX).
import Foundation

public final class LockedCameraCaptureManager: Sendable {
    // The numbers of the cases are in LockedCameraCases.s.
    public enum SessionContentUpdate: Sendable {
        case initial(urls: [URL])
        case added(url: URL)
        case removed(url: URL)
    }
    public static let shared = LockedCameraCaptureManager()
    init() {}
    public var sessionContentURLs: [URL] { [] }
    public var sessionContentUpdates: some AsyncSequence {
        // An empty beginning is told as well, and then the sequence stays open.
        AsyncStream<SessionContentUpdate> { $0.yield(.initial(urls: [])) }
    }
    public func invalidateSessionContent(at url: URL) async throws {}
    public func beginDelayingAppearance() {}
    public func endDelayingAppearance() {}
}
