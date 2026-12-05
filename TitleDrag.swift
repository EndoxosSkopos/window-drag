import AppKit
import ApplicationServices
import CoreGraphics
import CoreFoundation

// Window Drag's own title-band controller. The callback opts in to three mouse event
// types, never observes keyboard events or stores input, and never posts synthetic input.
final class TitleDragEngine {
    struct Start {
        let window: AXUIElement
        let pid: pid_t
        let origin: CGRect
    }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var anchor: CGPoint?
    private var active: Start?
    private var consumed = false
    private var lastUpdate: TimeInterval = 0
    private(set) var moved = 0
    private(set) var rejected = 0
    private(set) var recentFailures: [String] = []
    private var skippedStart: (point: CGPoint, reason: String)?
    var failureDetail: (() -> String)?
    var shouldDeferToStrip: ((CGPoint) -> Bool)?
    var identify: ((CGPoint) -> Start?)?
    var place: ((Start, CGPoint, CGPoint) -> Bool)?
    var onStopped: ((String) -> Void)?
    private var generation = 0

    var running: Bool { tap != nil }
    func start() -> Bool {
        if running { return true }
        guard AXIsProcessTrusted() else { return false }
        let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: { _, kind, event, refcon in
            guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<TitleDragEngine>.fromOpaque(refcon).takeUnretainedValue().handle(kind, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let runSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        tap = port; source = runSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }
    func clearDiagnostics() {
        moved = 0; rejected = 0
        recentFailures.removeAll(keepingCapacity: true)
    }
    private func recordRejection(_ reason: String) {
        rejected += 1
        recentFailures.append(reason)
        if recentFailures.count > 8 { recentFailures.removeFirst() }
    }
    func stop() {
        generation += 1
        anchor = nil; active = nil; skippedStart = nil; consumed = false
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let p = tap { CGEvent.tapEnable(tap: p, enable: false); CFMachPortInvalidate(p) }
        tap = nil; source = nil
    }
    private func handle(_ kind: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let unchanged = Unmanaged.passUnretained(event)
        switch kind {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Never silently re-enable an input tap disabled by macOS or the user.
            anchor = nil; active = nil; skippedStart = nil; consumed = false
            let revision = generation
            let reason = kind == .tapDisabledByTimeout ? "macOS timed out the mouse listener" : "macOS disabled the mouse listener"
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.generation == revision, self.running else { return }
                self.stop()
                self.onStopped?(reason)
            }
            return unchanged
        case .leftMouseDown:
            anchor = nil; active = nil; skippedStart = nil; consumed = false; lastUpdate = 0
            // Do not arm the title-bar tap when the visible strip owns mouse-down.
            if shouldDeferToStrip?(event.location) == true { return unchanged }
            let modifiers: CGEventFlags = [.maskControl, .maskCommand, .maskShift, .maskAlternate]
            if !event.flags.intersection(modifiers).isEmpty {
                skippedStart = (event.location, "Gesture passed through: modifier key held.")
            } else if event.getIntegerValueField(.mouseEventClickState) != 1 {
                skippedStart = (event.location, "Gesture passed through: macOS did not classify the press as a single click.")
            } else {
                anchor = event.location
            }
            // A down event by itself is always native.
            return unchanged
        case .leftMouseUp:
            if consumed { moved += 1 }
            anchor = nil; active = nil; skippedStart = nil; consumed = false
            return unchanged
        case .leftMouseDragged:
            let current = event.location
            if let start = skippedStart, TitleBandPolicy.hasIntent(from: start.point, to: current) {
                recordRejection(start.reason)
                skippedStart = nil
            }
            guard let anchor = anchor else { return unchanged }
            guard TitleBandPolicy.hasIntent(from: anchor, to: current) || active != nil else { return unchanged }
            if active == nil {
                guard let candidate = identify?(anchor) else {
                    recordRejection(failureDetail?() ?? "No matching title area."); self.anchor = nil
                    return unchanged
                }
                active = candidate
            }
            guard let active = active else { return unchanged }
            let now = ProcessInfo.processInfo.systemUptime
            if consumed && now - lastUpdate < 1.0/60.0 { return nil }
            let proposed = CGPoint(x: active.origin.minX + current.x - anchor.x,
                                   y: active.origin.minY + current.y - anchor.y)
            guard place?(active, proposed, current) == true else {
                recordRejection(failureDetail?() ?? "Move request failed."); self.anchor = nil; self.active = nil; consumed = false
                return unchanged
            }
            lastUpdate = now; consumed = true
            // Only consume motion after we successfully moved the selected window.
            return nil
        default:
            return unchanged
        }
    }
}
