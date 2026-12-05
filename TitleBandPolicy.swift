import CoreGraphics

enum TitleBandPolicy {
    private static let emptySurfaces: Set<String> = ["AXWindow", "AXTitleBar", "AXToolbar", "AXGroup"]
    private static let passiveContainers: Set<String> = ["AXTabGroup", "AXLayoutArea", "AXSplitGroup"]
    private static let namedProtectedRoles: Set<String> = [
        "AXButton", "AXRadioButton", "AXTab", "AXTabButton", "AXPageTab", "AXTextField", "AXTextArea",
        "AXStaticText", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXLink", "AXWebArea", "AXMenuItem"
    ]
    static func allowsHit(role: String) -> Bool { emptySurfaces.contains(role) }
    static func allowsAncestor(role: String) -> Bool {
        (emptySurfaces.contains(role) && role != "AXWindow") || passiveContainers.contains(role)
    }
    static func roleLabel(_ role: String) -> String {
        let known = emptySurfaces.contains(role) || passiveContainers.contains(role) || namedProtectedRoles.contains(role)
        return known ? role : "unrecognized Accessibility role"
    }
    static func exclusion(_ point: CGPoint, in window: CGRect) -> String? {
        let x = point.x - window.minX, y = point.y - window.minY
        guard x.isFinite, y.isFinite else { return "Pointer position unavailable." }
        if window.width < 72 { return "Window too narrow for title-bar mode." }
        if x < 0 || x > window.width || y < 0 {
            return "Press outside the focused window."
        }
        if x < 12 { return "Press in protected left resize margin." }
        if x > window.width - 12 { return "Press in protected right resize margin." }
        if y < 7 { return "Press in protected top resize margin." }
        if y > 34 { return "Press below the 34-point title area." }
        return nil
    }
    static func contains(_ point: CGPoint, in window: CGRect) -> Bool {
        exclusion(point, in: window) == nil
    }
    static func isNarrowChromeTitleSpace(bundleID: String, point: CGPoint, group: CGRect, window: CGRect) -> Bool {
        let chrome: Set<String> = ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary"]
        return chrome.contains(bundleID) && contains(point, in: window) && group.contains(point) &&
            group.width >= 8 && group.width < 80 && group.height >= 8 &&
            group.minY >= window.minY - 2 && group.maxY <= window.minY + 44 &&
            group.maxX >= window.maxX - 32 && group.maxX <= window.maxX + 2
    }
    static func hasIntent(from start: CGPoint, to end: CGPoint) -> Bool {
        DragGeometry.crossedThreshold(dx: end.x - start.x, dy: end.y - start.y)
    }
}
