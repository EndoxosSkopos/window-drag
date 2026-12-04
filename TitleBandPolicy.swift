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
    static func contains(_ point: CGPoint, in window: CGRect) -> Bool {
        let x = point.x - window.minX, y = point.y - window.minY
        return window.width >= 72 && x >= 12 && x <= window.width - 12 && y >= 7 && y <= 34
    }
    static func hasIntent(from start: CGPoint, to end: CGPoint) -> Bool {
        DragGeometry.crossedThreshold(dx: end.x - start.x, dy: end.y - start.y)
    }
}
