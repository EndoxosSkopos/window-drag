import Foundation
import CoreGraphics

@main struct GeometryChecks {
    static func main() {
        let display = CGRect(x: 0, y: 0, width: 1000, height: 760)
        let window = CGRect(x: 100, y: 110, width: 720, height: 500)
        let full = CGRect(x: 100, y: 110, width: 720, height: 5)
        precondition(DragGeometry.segments(window: window, on: display, behind: []) == [full])
        precondition(DragGeometry.segments(window: window.offsetBy(dx: -200, dy: 0), on: display, behind: []) ==
                     [CGRect(x: 0, y: 110, width: 620, height: 5)])
        precondition(DragGeometry.segments(window: window.offsetBy(dx: 0, dy: -150), on: display, behind: []).isEmpty)
        // A title bar flush with the usable display top needs no gap above it.
        let flush = window.offsetBy(dx: 0, dy: display.minY - window.minY)
        precondition(DragGeometry.segments(window: flush, on: display, behind: []) ==
                     [CGRect(x: 100, y: 0, width: 720, height: 5)])
        let underMenu = window.offsetBy(dx: 0, dy: -112)
        precondition(DragGeometry.segments(window: underMenu, on: display, behind: []) ==
                     [CGRect(x: 100, y: 0, width: 720, height: 5)])
        let cover = CGRect(x: 300, y: 100, width: 200, height: 90)
        precondition(DragGeometry.segments(window: window, on: display, behind: [cover]) ==
                     [CGRect(x: 100, y: 110, width: 200, height: 5),
                      CGRect(x: 500, y: 110, width: 320, height: 5)])
        precondition(DragGeometry.segments(window: window, on: display,
                     behind: [CGRect(x: 100, y: 101, width: 720, height: 100)]).isEmpty)
        precondition(DragGeometry.segments(window: window, on: display, behind: [cover.offsetBy(dx: 0, dy: 22)]) == [full])
        precondition(!DragGeometry.crossedThreshold(dx: 1, dy: -1))
        precondition(DragGeometry.crossedThreshold(dx: 2, dy: -2))
        precondition(!DragGeometry.crossedThreshold(dx: .infinity, dy: 0))
        let left = CGRect(x: -1440, y: -240, width: 1440, height: 875)
        let big = CGSize(width: 1750, height: 800)
        let first = DragGeometry.destination(proposed: CGPoint(x: -3400, y: -3000), size: big, visible: left)
        precondition(first == CGPoint(x: -3110, y: -240))
        let last = DragGeometry.destination(proposed: CGPoint(x: 900, y: 1300), size: big, visible: left)
        precondition(last == CGPoint(x: -80, y: 605))
        precondition(DragGeometry.destination(proposed: CGPoint(x: CGFloat.nan, y: 0), size: big, visible: left) == nil)
        precondition(DragGeometry.matches(window, window.offsetBy(dx: 2, dy: -1)))
        precondition(!DragGeometry.matches(window, window.offsetBy(dx: 5, dy: -1)))
        precondition(TitleBandPolicy.contains(CGPoint(x: 200, y: 125), in: window))
        precondition(!TitleBandPolicy.contains(CGPoint(x: 200, y: 113), in: window))
        precondition(!TitleBandPolicy.contains(CGPoint(x: 105, y: 125), in: window))
        precondition(!TitleBandPolicy.contains(CGPoint(x: 200, y: 160), in: window))
        precondition(!TitleBandPolicy.hasIntent(from: .zero, to: CGPoint(x: 1, y: 1)))
        precondition(TitleBandPolicy.allowsHit(role: "AXGroup"))
        precondition(!TitleBandPolicy.allowsHit(role: "AXTabGroup"))
        precondition(TitleBandPolicy.allowsAncestor(role: "AXTabGroup"))
        precondition(!TitleBandPolicy.allowsAncestor(role: "AXRadioButton"))
        precondition(!TitleBandPolicy.allowsAncestor(role: "AXWindow"))
        precondition(!TitleBandPolicy.allowsHit(role: "AXTextField"))
        precondition(!TitleBandPolicy.allowsHit(role: "custom-unverified"))
        precondition(TitleBandPolicy.roleLabel("custom-unverified") == "unrecognized Accessibility role")
        precondition(TitleBandPolicy.exclusion(CGPoint(x: 815, y: 125), in: window) == "Press in protected right resize margin.")
        precondition(TitleBandPolicy.exclusion(CGPoint(x: 200, y: 113), in: window) == "Press in protected top resize margin.")
        precondition(TitleBandPolicy.exclusion(CGPoint(x: 200, y: 160), in: window) == "Press below the 34-point title area.")
        let spacer = CGRect(x: 775, y: 110, width: 45, height: 33)
        let press = CGPoint(x: 797, y: 125)
        precondition(TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome", point: press, group: spacer, window: window))
        precondition(TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome.canary", point: press, group: spacer, window: window))
        precondition(!TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.microsoft.teams2", point: press, group: spacer, window: window))
        precondition(!TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome", point: CGPoint(x: 815, y: 125), group: spacer, window: window))
        precondition(!TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome", point: CGPoint(x: 797, y: 113), group: spacer, window: window))
        precondition(!TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome", point: press, group: spacer.insetBy(dx: 0, dy: -30), window: window))
        precondition(!TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: "com.google.Chrome", point: press, group: spacer.offsetBy(dx: -85, dy: 0), window: window))
        print("PASS: 39 geometry, occlusion and title-band policy checks.")
    }
}
