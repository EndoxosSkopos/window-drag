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
    func stop() {
        generation += 1
        anchor = nil; active = nil; consumed = false
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let p = tap { CGEvent.tapEnable(tap: p, enable: false); CFMachPortInvalidate(p) }
        tap = nil; source = nil
    }
    private func handle(_ kind: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let unchanged = Unmanaged.passUnretained(event)
        switch kind {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Never silently re-enable an input tap disabled by macOS or the user.
            anchor = nil; active = nil; consumed = false
            let revision = generation
            let reason = kind == .tapDisabledByTimeout ? "macOS timed out the mouse listener" : "macOS disabled the mouse listener"
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.generation == revision, self.running else { return }
                self.stop()
                self.onStopped?(reason)
            }
            return unchanged
        case .leftMouseDown:
            anchor = nil; active = nil; consumed = false; lastUpdate = 0
            let modifiers: CGEventFlags = [.maskControl, .maskCommand, .maskShift, .maskAlternate]
            if event.flags.intersection(modifiers).isEmpty,
               event.getIntegerValueField(.mouseEventClickState) == 1 {
                anchor = event.location
            }
            // A down event by itself is always native.
            return unchanged
        case .leftMouseUp:
            if consumed { moved += 1 }
            anchor = nil; active = nil; consumed = false
            return unchanged
        case .leftMouseDragged:
            guard let anchor = anchor else { return unchanged }
            let current = event.location
            guard TitleBandPolicy.hasIntent(from: anchor, to: current) || active != nil else { return unchanged }
            if active == nil {
                guard let candidate = identify?(anchor) else {
                    rejected += 1; self.anchor = nil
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
                rejected += 1; self.anchor = nil; self.active = nil; consumed = false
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
