import Foundation
import CoreGraphics

enum DragGeometry {
    static let stripHeight: CGFloat = 5
    static let minimumWidth: CGFloat = 8

    // These inputs and outputs are in top-down window-server coordinates.
    // Clip only horizontally at displays; don't draw in a menu bar or Dock.
    static func segments(window: CGRect, on display: CGRect, behind blockers: [CGRect]) -> [CGRect] {
        guard window.width >= 36, window.height > 0, display.width > 0, display.height > 0 else { return [] }
        // WindowServer and AX frames may start just under a menu bar.
        // Allow a small shift into the top of the title bar, not into an arbitrary part of a window.
        let y = max(window.minY, display.minY)
        guard y - window.minY <= 32, y + stripHeight <= min(display.maxY, window.maxY) else { return [] }
        let left = max(window.minX, display.minX)
        let right = min(window.maxX, display.maxX)
        guard right - left >= minimumWidth else { return [] }
        var intervals: [(CGFloat, CGFloat)] = [(left, right)]
        for box in blockers where box.minY < y + stripHeight && box.maxY > y {
            intervals = intervals.flatMap { interval in
                let (a, b) = interval
                let c = max(a, box.minX), d = min(b, box.maxX)
                guard c < d else { return [interval] }
                var visible: [(CGFloat, CGFloat)] = []
                if c - a >= minimumWidth { visible.append((a, c)) }
                if b - d >= minimumWidth { visible.append((d, b)) }
                return visible
            }
            if intervals.isEmpty { break }
        }
        return intervals.map { CGRect(x: $0.0, y: y, width: $0.1-$0.0, height: stripHeight) }
    }

    static func crossedThreshold(dx: CGFloat, dy: CGFloat) -> Bool {
        dx.isFinite && dy.isFinite && abs(dx) + abs(dy) >= 4
    }

    static func destination(proposed: CGPoint, size: CGSize, visible: CGRect) -> CGPoint? {
        let values = [proposed.x, proposed.y, size.width, size.height,
                      visible.minX, visible.minY, visible.width, visible.height]
        guard values.allSatisfy({ $0.isFinite }), size.width >= 36, size.height > 0,
              visible.width > 0, visible.height >= stripHeight + 1 else { return nil }
        // Allow a window to straddle displays, but leave enough of the strip to grab.
        let grip = min(80, min(size.width, visible.width))
        let left = visible.minX - size.width + grip
        let right = max(left, visible.maxX - grip)
        let top = visible.minY
        let bottom = max(top, visible.maxY - min(30, visible.height))
        return CGPoint(x: min(max(proposed.x, left), right), y: min(max(proposed.y, top), bottom))
    }

    static func matches(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 3) -> Bool {
        abs(lhs.minX-rhs.minX) <= tolerance && abs(lhs.minY-rhs.minY) <= tolerance &&
        abs(lhs.width-rhs.width) <= tolerance && abs(lhs.height-rhs.height) <= tolerance
    }
}
