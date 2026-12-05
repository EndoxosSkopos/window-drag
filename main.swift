import AppKit
import CoreGraphics
import ApplicationServices
import QuartzCore
import ServiceManagement

// Local-only. A visible handle receives ordinary mouse events; no global input hook.
final class HandlePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
final class DragHandle: NSView {
    var begin: (() -> Void)?
    var update: ((Bool) -> Void)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .openHand)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { begin?() }
    override func mouseDragged(with event: NSEvent) { update?(false) }
    override func mouseUp(with event: NSEvent) { update?(true) }
}

final class SettingsPageDocument: NSView {
    override var isFlipped: Bool { true }
}

final class Inspector: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let allowed: Set<String> = ["com.google.Chrome", "com.tinyspeck.slackmacgap", "com.microsoft.teams", "com.microsoft.teams2"]
    let inspectExtra: Set<String> = ["com.microsoft.VSCode", "com.microsoft.Outlook"]
    var inspectOtherApps = false
    var frozen = false
    var pendingFreeze: Timer?
    var showEstimate = false
    var lastElement: AXUIElement?
    var inspectedApp = ""
    var inspectedBounds: CGRect?
    var details: NSMenuItem! {
        didSet { inspectorSummary?.stringValue = details?.title ?? "" }
    }
    func setInspectorDetail(_ text: String) {
        details.title = text
        inspectorSummary?.stringValue = text
    }
    var estimateItem: NSMenuItem!
    var inspectorScopeItem: NSMenuItem!
    var freezeItem: NSMenuItem!
    struct WindowRow {
        let id: CGWindowID
        let pid: pid_t
        let layer: Int
        let bounds: CGRect
    }
    struct StripKey: Hashable {
        let window: CGWindowID
        let segment: Int
    }
    struct Binding {
        let element: AXUIElement
        let pid: pid_t
        let frame: CGRect
        let checkedAt: TimeInterval
    }
    struct Strip {
        let panel: HandlePanel
        let binding: Binding
    }
    var strips: [StripKey: Strip] = [:]
    var handleTimer: Timer?
    struct DragState {
        let key: StripKey
        let strip: Strip
        let pointer: CGPoint
        let origin: CGRect
        var current: CGRect
        var window: AXUIElement { strip.binding.element }
        var panel: HandlePanel { strip.panel }
        var pid: pid_t { strip.binding.pid }
    }
    var drag: DragState?
    var dragFragments: [HandlePanel] = []
    var lastBackgroundRefresh: TimeInterval = 0
    var lastDragUpdate: TimeInterval = 0
    var dragDidMove = false
    let controls: Set<String> = ["AXButton", "AXRadioButton", "AXTab", "AXTabButton", "AXPageTab", "AXTextField", "AXTextArea", "AXLink", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXSlider", "AXComboBox", "AXSearchField"]
    var dashboard: NSWindow?
    var pageTabs: NSTabView?
    var inspectorSummary: NSTextField?
    let titleDrag = TitleDragEngine()
    var titleDragDetail = "No qualifying drag sampled yet."
    var titleDragItem: NSMenuItem!
    var titleDragSwitch: NSButton!
    var titleDragStatus: NSTextField!
    var titleDragRequested = false
    var dragSwitch: NSButton!
    var loginSwitch: NSButton!
    var loginDetail: NSTextField!
    var stripPreview: NSView!
    var displayColor: NSColor = NSColor(srgbRed: 0.14, green: 0.44, blue: 0.96, alpha: 1)
    var handleWasRequested = false
    var stripStatus: NSTextField?
    let titlePreference = "parallelTitleBarEnabled"
    let stripPreference = "parallelVisibleStripEnabled"
    let prefs = UserDefaults.standard
    var isInstalled: Bool {
        Bundle.main.bundleIdentifier == "local.windowdrag.preview" &&
            Bundle.main.bundleURL.standardizedFileURL.path == "/Applications/Window Drag.app"
    }
    var lastHandleReason: String?
    var discoverySummary = "Strip discovery: not run."
    var lastExternalDiscovery = "Last external window check: not recorded."
    var trustLabel: NSTextField?
    var dashboardStatus: NSTextField?
    var logView: NSTextView?
    var diagnostics: [String] = []
    var previousTrust: Bool?
    var trustTimer: Timer?
    var status: NSStatusItem!
    var message: NSMenuItem!
    var toggle: NSMenuItem!
    var timer: Timer?
    var overlay: NSWindow?
    var pending: Timer?
    var lastFrame: CGRect?
    var lastColor: NSColor?
    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: "Window Drag")
        status.button?.toolTip = "Window Drag"
        let menu = NSMenu()
        menu.autoenablesItems = false
        message = NSMenuItem(title: "Idle — no input interception", action: nil, keyEquivalent: "")
        menu.addItem(message)
        func add(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self; menu.addItem(item); return item
        }
        menu.addItem(.separator())
        _ = add("Open Window Drag…", #selector(showDashboard))
        titleDragItem = add("Enable title-bar dragging", #selector(toggleTitleDrag))
        menu.addItem(.separator())
        _ = add("Quit Window Drag", #selector(quit))
        // Retain the inspector's state labels without putting them in the menu.
        toggle = NSMenuItem(title: "Start hover inspector", action: nil, keyEquivalent: "")
        freezeItem = NSMenuItem(title: "Freeze highlight in 3 seconds", action: nil, keyEquivalent: "")
        details = NSMenuItem(title: "Inspector: no sampled element", action: nil, keyEquivalent: "")
        estimateItem = NSMenuItem()
        inspectorScopeItem = NSMenuItem()
        status.menu = menu
        if let hex = prefs.string(forKey: "dragColor"), let value = UInt32(hex, radix: 16) {
            displayColor = NSColor(srgbRed: CGFloat((value >> 16) & 255)/255,
                                   green: CGFloat((value >> 8) & 255)/255, blue: CGFloat(value & 255)/255, alpha: 1)
        }
        // The older preferences described mutually exclusive modes. New independent
        // preferences start on and remember each choice after it is changed.
        prefs.register(defaults: [titlePreference: true, stripPreference: true])
        titleDragRequested = prefs.bool(forKey: titlePreference)
        handleWasRequested = prefs.bool(forKey: stripPreference)
        titleDrag.shouldDeferToStrip = { [weak self] point in
            self?.stripOwnsGesture(at: point) ?? false
        }
        titleDrag.identify = { [weak self] point in self?.titleDragTarget(at: point) }
        titleDrag.place = { [weak self] item, origin, pointer in
            self?.setTitleDragPosition(item, to: origin, pointer: pointer) ?? false
        }
        titleDrag.failureDetail = { [weak self] in self?.titleDragDetail ?? "Drag result unavailable." }
        titleDrag.onStopped = { [weak self] reason in
            guard let self = self else { return }
            if AXIsProcessTrusted() { self.disableTitleDrag() }
            else { self.refreshTrust() }
            self.report("Title-bar listener stopped: \(reason). The strip is independent.")
        }
        buildDashboard()
        refreshTrust()
        refreshLogin()
        trustTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refreshTrust() }
        if !titleDrag.running && handleTimer == nil { showDashboard() }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboard()
        return true
    }
    @objc func showDashboard() {
        dashboard?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        pending?.invalidate(); trustTimer?.invalidate(); titleDrag.stop()
        if timer != nil { stopInspector() }
        if handleTimer != nil { stopHandle() }
        if let item = status { NSStatusBar.system.removeStatusItem(item) }
    }
    func makeWindow(_ title: String, width: CGFloat, height: CGFloat, minHeight: CGFloat) -> (NSWindow, NSStackView) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                           styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.title = title; win.isReleasedWhenClosed = false
        win.contentMinSize = NSSize(width: min(width, 590), height: minHeight)
        let stack = NSStackView()
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let canvas = NSView(); win.contentView = canvas
        canvas.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 26),
            stack.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -26),
            stack.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 23),
            stack.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -18)
        ])
        win.center()
        return (win, stack)
    }
    @discardableResult
    func label(_ text: String, in stack: NSStackView, size: CGFloat = 13,
               style: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let item = NSTextField(wrappingLabelWithString: text)
        item.font = .systemFont(ofSize: size, weight: style)
        item.textColor = secondary ? .secondaryLabelColor : .labelColor
        item.setContentCompressionResistancePriority(.defaultHigh, for: .vertical)
        stack.addArrangedSubview(item)
        item.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor).isActive = true
        return item
    }
    func row(_ actions: [(String, Selector)], in stack: NSStackView) {
        let buttons = NSStackView()
        buttons.orientation = .horizontal; buttons.spacing = 8
        for (title, action) in actions {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            buttons.addArrangedSubview(button)
        }
        stack.addArrangedSubview(buttons)
    }
    func buildDashboard() {
        let (win, stack) = makeWindow("Window Drag", width: 650, height: 655, minHeight: 455)
        dashboard = win
        win.delegate = self

        let hero = NSStackView()
        hero.orientation = .horizontal; hero.alignment = .centerY; hero.spacing = 14
        let mark = NSImageView()
        mark.image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 30, weight: .medium))
        mark.contentTintColor = .controlAccentColor
        mark.widthAnchor.constraint(equalToConstant: 42).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 42).isActive = true
        hero.addArrangedSubview(mark)
        let heading = NSStackView()
        heading.orientation = .vertical; heading.alignment = .leading; heading.spacing = 2
        _ = label("Window Drag", in: heading, size: 25, style: .semibold)
        _ = label("Move windows without an extra handle.", in: heading, secondary: true)
        hero.addArrangedSubview(heading)
        stack.addArrangedSubview(hero)

        let selector = NSSegmentedControl(labels: ["General", "Advanced", "Diagnostics"],
                                          trackingMode: .selectOne, target: self, action: #selector(changePage(_:)))
        selector.selectedSegment = 0
        stack.addArrangedSubview(selector)
        selector.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        let tabs = NSTabView()
        tabs.tabViewType = .noTabsNoBorder
        tabs.setContentHuggingPriority(.defaultLow, for: .vertical)
        tabs.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        tabs.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(tabs)
        tabs.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        tabs.heightAnchor.constraint(greaterThanOrEqualToConstant: 230).isActive = true
        pageTabs = tabs

        let general = makePage(in: tabs, name: "General")
        let permissionCard = card("Accessibility", in: general)
        trustLabel = label("Checking access…", in: permissionCard, style: .semibold)
        _ = label("If access is off, request it and enable Window Drag in Privacy & Security.", in: permissionCard, secondary: true)
        row([("Request Accessibility", #selector(permission)), ("Check Permission", #selector(checkPermission))], in: permissionCard)

        let dragCard = card("Dragging", in: general)
        titleDragSwitch = NSButton(checkboxWithTitle: "Enable Title-Bar Dragging", target: self, action: #selector(toggleTitleDrag))
        dragCard.addArrangedSubview(titleDragSwitch)
        titleDragStatus = label("Off", in: dragCard, secondary: true)
        _ = label("Start on empty title-bar space, beside the tabs or buttons. Closing this window leaves Window Drag running in the menu bar.", in: dragCard, secondary: true)

        let stripCard = card("Visible Drag Strip", in: general)
        _ = label("Drag the colored strip on a window’s top edge. Useful in apps like Teams, even while title-bar dragging is on.", in: stripCard, secondary: true)
        dragSwitch = NSButton(checkboxWithTitle: "Use Visible Drag Strip", target: self, action: #selector(toggleFromDashboard(_:)))
        dragSwitch.state = handleWasRequested ? .on : .off
        stripCard.addArrangedSubview(dragSwitch)
        stripStatus = label("", in: stripCard, secondary: true)
        let colorRow = NSStackView()
        colorRow.orientation = .horizontal; colorRow.alignment = .centerY; colorRow.spacing = 9
        colorRow.addArrangedSubview(NSTextField(labelWithString: "Strip color"))
        let colors = NSPopUpButton(frame: .zero, pullsDown: false)
        colors.addItems(withTitles: ["Current", "Blue", "Green", "Orange", "Purple", "Graphite"])
        colors.target = self; colors.action = #selector(changePreset(_:))
        colorRow.addArrangedSubview(colors)
        stripPreview = NSView(); stripPreview.wantsLayer = true
        stripPreview.layer?.cornerRadius = 2
        stripPreview.layer?.backgroundColor = displayColor.cgColor
        stripPreview.widthAnchor.constraint(equalToConstant: 78).isActive = true
        stripPreview.heightAnchor.constraint(equalToConstant: 5).isActive = true
        colorRow.addArrangedSubview(stripPreview)
        stripCard.addArrangedSubview(colorRow)


        let loginCard = card("Startup", in: general)
        loginSwitch = NSButton(checkboxWithTitle: "Start at Login", target: self, action: #selector(toggleLogin(_:)))
        loginCard.addArrangedSubview(loginSwitch)
        loginDetail = label("", in: loginCard, secondary: true)

        let advanced = makePage(in: tabs, name: "Advanced")

        let movement = card("Manual Movement", in: advanced)
        _ = label("Choose a move, then focus the window you want within three seconds.", in: movement, secondary: true)
        row([("Nudge Right", #selector(nudgeLater)), ("Move to Pointer", #selector(moveLater)), ("Cancel", #selector(cancel))], in: movement)

        let diagnosticsPage = makePage(in: tabs, name: "Diagnostics")
        let logCard = card("Activity Log", in: diagnosticsPage)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        _ = label("Version \(version)   •   Copied diagnostics omit window titles and content.", in: logCard, secondary: true)
        row([("Copy Diagnostics", #selector(copyLog)), ("Clear Log", #selector(clearLog))], in: logCard)
        let scroller = NSScrollView()
        scroller.borderType = .bezelBorder; scroller.hasVerticalScroller = true
        let log = NSTextView(frame: NSRect(x: 0, y: 0, width: 535, height: 126))
        log.isEditable = false; log.isRichText = false
        log.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        log.autoresizingMask = [.width]
        log.isVerticallyResizable = true; log.isHorizontallyResizable = false
        log.textContainer?.widthTracksTextView = true
        log.string = diagnostics.joined(separator: "\n")
        scroller.documentView = log; logCard.addArrangedSubview(scroller)
        scroller.widthAnchor.constraint(equalTo: logCard.widthAnchor).isActive = true
        scroller.heightAnchor.constraint(equalToConstant: 130).isActive = true
        logView = log

        let inspector = card("Hover Inspector", in: diagnosticsPage)
        _ = label("Inspect the window under your pointer. Freeze lets you step through the result.", in: inspector, secondary: true)
        inspectorSummary = label("No sampled element.", in: inspector, secondary: true)
        row([("Start / Stop Hover", #selector(inspect)), ("Freeze / Resume", #selector(freeze))], in: inspector)
        row([("Parent", #selector(parentElement)), ("First Child", #selector(childElement)), ("Copy Role & Geometry", #selector(copyDetails))], in: inspector)
        row([("Toggle Title-Band Estimate", #selector(toggleEstimate)), ("Toggle Other Apps", #selector(toggleScope))], in: inspector)

        tabs.selectTabViewItem(at: 0)
        dashboardStatus = label("Ready.", in: stack, secondary: true)
        dashboardStatus?.maximumNumberOfLines = 2
        refreshTitleDragUI()
    }
    func makePage(in tabs: NSTabView, name: String) -> NSStackView {
        let item = NSTabViewItem(identifier: name)
        item.label = name
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        let document = SettingsPageDocument()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        let content = NSStackView()
        content.orientation = .vertical; content.alignment = .leading; content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(content)
        NSLayoutConstraint.activate([
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            content.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -4),
            content.topAnchor.constraint(equalTo: document.topAnchor, constant: 3),
            content.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -6)
        ])
        item.view = scroll
        tabs.addTabViewItem(item)
        return content
    }
    func card(_ title: String, in page: NSStackView) -> NSStackView {
        let box = NSBox()
        box.boxType = .custom; box.titlePosition = .noTitle
        box.cornerRadius = 11; box.borderWidth = 1
        box.fillColor = .controlBackgroundColor; box.borderColor = .separatorColor
        box.contentViewMargins = .zero
        let canvas = NSView()
        box.contentView = canvas
        let content = NSStackView()
        content.orientation = .vertical; content.alignment = .leading; content.spacing = 6
        content.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(content)
        page.addArrangedSubview(box)
        NSLayoutConstraint.activate([
            box.widthAnchor.constraint(equalTo: page.widthAnchor),
            content.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 17),
            content.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -17),
            content.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 13),
            content.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -13)
        ])
        _ = label(title, in: content, size: 15, style: .semibold)
        return content
    }
    @objc func changePage(_ sender: NSSegmentedControl) {
        guard sender.selectedSegment >= 0 else { return }
        pageTabs?.selectTabViewItem(at: sender.selectedSegment)
    }
    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win === dashboard else { return }
        report("Window closed. Title-bar listener: \(titleDrag.running ? "running" : "off"); visible strip: \(handleTimer != nil ? "on" : "off").")
        // Accessory mode is permanent; closing preferences does not change app activation policy or drag state.
    }
    func refreshLogin() {
        guard let control = loginSwitch, let note = loginDetail else { return }
        control.isEnabled = isInstalled
        switch SMAppService.mainApp.status {
        case .enabled: control.state = .on; note.stringValue = "Window Drag is registered to start at login."
        case .requiresApproval: control.state = .mixed; note.stringValue = "Approve Window Drag under General → Login Items & Extensions."
        default: control.state = .off; note.stringValue = isInstalled ? "Off. Window Drag never enables this automatically." : "Install Window Drag in /Applications before enabling this."
        }
    }
    @objc func toggleLogin(_ sender: NSButton) {
        guard isInstalled else { refreshLogin(); return }
        do {
            if SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval {
                try SMAppService.mainApp.unregister()
                report("Start at Login turned off.")
            } else {
                try SMAppService.mainApp.register()
                report(SMAppService.mainApp.status == .enabled ? "Start at Login enabled." : "Login item request registered; check System Settings.")
            }
        } catch { report("Could not change Start at Login (code \((error as NSError).code)).") }
        refreshLogin()
    }
    @objc func changePreset(_ sender: NSPopUpButton) {
        let palette: [NSColor] = [.systemBlue, .systemGreen, .systemOrange, .systemPurple, .systemGray]
        let index = sender.indexOfSelectedItem - 1
        guard palette.indices.contains(index), let color = palette[index].usingColorSpace(.sRGB) else { return }
        displayColor = color.withAlphaComponent(1)
        let red = UInt32((min(1, max(0, color.redComponent)) * 255).rounded())
        let green = UInt32((min(1, max(0, color.greenComponent)) * 255).rounded())
        let blue = UInt32((min(1, max(0, color.blueComponent)) * 255).rounded())
        prefs.set(String(format: "%06X", (red << 16) | (green << 8) | blue), forKey: "dragColor")
        stripPreview?.layer?.backgroundColor = displayColor.cgColor
        for strip in strips.values { strip.panel.contentView?.layer?.backgroundColor = displayColor.cgColor }
    }
    @objc func toggleFromDashboard(_ sender: NSButton) { toggleHandle() }
    func refreshTrust() {
        let trusted = AXIsProcessTrusted()
        trustLabel?.stringValue = trusted ? "Accessibility granted to this copy" : "Accessibility not granted to this copy"
        if previousTrust != trusted {
            previousTrust = trusted
            if trusted {
                if titleDragRequested && !titleDrag.running { _ = startTitleDrag() }
                if handleWasRequested && handleTimer == nil { startHandle() }
            } else {
                titleDrag.stop()
                if handleTimer != nil { stopHandle() }
                if timer != nil { stopInspector() }
            }
            refreshTitleDragUI()
            refreshStripUI()
            report(trusted ? "macOS reports Accessibility granted." : "macOS reports Accessibility not granted.")
        }
        refreshLogin()
    }
    @objc func checkPermission() {
        refreshTrust()
        report(AXIsProcessTrusted() ? "Permission check: granted." : "Permission check: not granted to this copy.")
    }
    @objc func copyLog() {
        let ver = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let recentFailures = titleDrag.recentFailures.isEmpty
            ? "Recent unhandled title-bar drags: none."
            : "Recent unhandled title-bar drags (oldest first):\n- " + titleDrag.recentFailures.joined(separator: "\n- ")
        let summary = "Window Drag \(ver) (direct install)\nmacOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n" +
            (AXIsProcessTrusted() ? "Accessibility: granted\n" : "Accessibility: not granted\n") +
            "Title-bar listener: \(titleDrag.running ? "running" : "off"); moved \(titleDrag.moved); unhandled drag attempts \(titleDrag.rejected).\n" +
            "Visible drag strip: \(handleTimer != nil ? "on" : "off").\n" +
            "Last title-bar result: \(titleDragDetail)\n" +
            recentFailures + "\n" +
            "Hover inspector: \(timer != nil ? "on" : "off").\n" +
            discoverySummary + "\n" + lastExternalDiscovery + "\n" + diagnostics.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(summary, forType: .string)
        report("Copied diagnostics. No window titles, contents or account paths included.")
    }
    @objc func clearLog() {
        diagnostics.removeAll()
        titleDrag.clearDiagnostics()
        titleDragDetail = "No qualifying drag sampled yet."
        logView?.string = ""
    }
    @objc func permission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        report(AXIsProcessTrustedWithOptions(options) ? "Accessibility granted" : "Enable Window Drag in System Settings")
    }
    func refreshMenuStatus() {
        if !AXIsProcessTrusted() { message?.title = "Accessibility needed" }
        else if titleDrag.running && handleTimer != nil { message?.title = "Title-bar dragging and strip are on" }
        else if titleDrag.running { message?.title = "Title-bar dragging is on" }
        else if handleTimer != nil { message?.title = "Visible strip is on" }
        else { message?.title = "Dragging is off" }
    }
    func report(_ value: String) {
        refreshMenuStatus()
        dashboardStatus?.stringValue = value
        let timestamp = ISO8601DateFormatter().string(from: Date())
        diagnostics.append("\(timestamp)  \(value)")
        if diagnostics.count > 160 { diagnostics.removeFirst(diagnostics.count - 160) }
        if let log = logView {
            log.string = diagnostics.joined(separator: "\n")
            log.scrollRangeToVisible(NSRange(location: (log.string as NSString).length, length: 0))
        }
    }
    func target(forInspection: Bool = false) -> (NSRunningApplication, AXUIElement)? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              let id = app.bundleIdentifier,
              id != Bundle.main.bundleIdentifier,
              id != "local.windowfix.prototype",
              app.activationPolicy == .regular,
              !["com.apple.systempreferences", "com.apple.SecurityAgent", "com.apple.loginwindow"].contains(id),
              !forInspection || allowed.contains(id) || inspectExtra.contains(id) || inspectOtherApps else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.15)
        return (app, element)
    }
    func attribute(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success ? value : nil
    }
    func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        guard let v = attribute(e, key), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    func frame(_ e: AXUIElement) -> CGRect? {
        guard let p = attribute(e, kAXPositionAttribute), let s = attribute(e, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero; var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size),
              point.x.isFinite, point.y.isFinite, size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }
    func role(_ e: AXUIElement) -> String { attribute(e, kAXRoleAttribute) as? String ?? "Unknown" }
    func primaryTop() -> CGFloat? { NSScreen.screens.first?.frame.maxY }
    func axPoint(_ p: CGPoint) -> CGPoint? { guard let top = primaryTop() else { return nil }; return CGPoint(x: p.x, y: top - p.y) }
    func appKitRect(_ r: CGRect) -> CGRect? { guard let top = primaryTop() else { return nil }; return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height) }
    @objc func inspect() {
        if timer != nil { stopInspector(); report("Inspector stopped"); return }
        guard AXIsProcessTrusted() else { report("Accessibility permission required"); return }
        toggle.title = "Stop hover inspector"
        timer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in self?.sample() }
        report("Inspector active — hover over target app")
    }
    func stopInspector() {
        timer?.invalidate(); timer = nil; pendingFreeze?.invalidate(); pendingFreeze = nil; frozen = false; hide()
        toggle.title = "Start hover inspector"; freezeItem.title = "Freeze highlight in 3 seconds"
        setInspectorDetail("Inspector: no sampled element")
    }
    func hide() {
        overlay?.orderOut(nil); lastFrame = nil; lastColor = nil
        lastElement = nil; inspectedBounds = nil; inspectedApp = ""
    }
    func sample() {
        guard !frozen else { return }
        guard let (app, root) = target(forInspection: true) else {
            hide(); setInspectorDetail("Inspector: app outside scope or permission unavailable"); return
        }
        guard let p = axPoint(NSEvent.mouseLocation),
              let window = element(root, kAXFocusedWindowAttribute), let bounds = frame(window),
              bounds.contains(p) else {
            hide(); setInspectorDetail("Inspector: pointer outside focused window or no window frame"); return
        }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &hit) == .success,
              let hit else { hide(); setInspectorDetail("Inspector: no Accessibility hit"); return }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid == app.processIdentifier else {
            hide(); setInspectorDetail("Inspector: hit belongs to another process"); return
        }
        inspectedApp = app.bundleIdentifier ?? "Unknown app"; inspectedBounds = bounds
        lastElement = hit; render(hit)
    }
    func render(_ hit: AXUIElement) {
        guard let bounds = inspectedBounds, let rect = frame(hit) else {
            overlay?.orderOut(nil); lastFrame = nil
            setInspectorDetail("Inspector: element has no frame"); return
        }
        let hitRole = role(hit)
        let estimated = showEstimate && hitRole == "AXWindow"
        let region = estimated ? CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width,
                                        height: min(28, bounds.height)) : rect.intersection(bounds)
        guard !region.isNull, !region.isEmpty, let displayRect = appKitRect(region) else {
            overlay?.orderOut(nil); lastFrame = nil
            setInspectorDetail("Inspector: element is outside the sampled window"); return
        }
        let color = estimated ? NSColor.systemPurple : (controls.contains(hitRole) ? .systemOrange : .systemBlue)
        if lastFrame != displayRect || lastColor != color {
            if overlay == nil {
                let panel = NSPanel(contentRect: displayRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
                panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.level = .floating
                panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                let view = NSView(); view.wantsLayer = true; panel.contentView = view; overlay = panel
            }
            overlay?.setFrame(displayRect, display: true)
            overlay?.contentView?.layer?.borderWidth = 3
            overlay?.contentView?.layer?.borderColor = color.cgColor
            overlay?.contentView?.layer?.backgroundColor = color.withAlphaComponent(0.08).cgColor
            overlay?.orderFrontRegardless(); lastFrame = displayRect; lastColor = color
        }
        setInspectorDetail("\(inspectedApp): \(hitRole) \(Int(rect.width))×\(Int(rect.height))" +
            (estimated ? " (estimated title band)" : ""))
    }
    @objc func toggleScope() {
        inspectOtherApps.toggle()
        inspectorScopeItem.state = inspectOtherApps ? .on : .off
        stopInspector()
        report(inspectOtherApps ? "Other apps allowed for inspection only; restart inspector" : "Default inspector scope restored")
    }
    @objc func toggleEstimate() {
        showEstimate.toggle()
        estimateItem.state = showEstimate ? .on : .off
        if let hit = lastElement { render(hit) }
    }
    @objc func freeze() {
        if frozen {
            frozen = false; freezeItem.title = "Freeze highlight in 3 seconds"
            report("Inspector live"); return
        }
        if pendingFreeze != nil {
            pendingFreeze?.invalidate(); pendingFreeze = nil
            freezeItem.title = "Freeze highlight in 3 seconds"
            report("Pending freeze canceled"); return
        }
        guard timer != nil else { report("Start the hover inspector first"); return }
        freezeItem.title = "Cancel pending freeze"
        pendingFreeze = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.pendingFreeze = nil
            self.sample()
            guard self.lastElement != nil, self.lastFrame != nil else {
                self.freezeItem.title = "Freeze highlight in 3 seconds"
                self.report("Nothing frozen; hover a supported element"); return
            }
            self.frozen = true; self.freezeItem.title = "Resume live highlight"
            self.report("Inspector frozen")
        }
        report("Hover the element now; freeze in 3 seconds")
    }
    @objc func parentElement() {
        guard frozen, let hit = lastElement, let parent = element(hit, kAXParentAttribute) else { return }
        lastElement = parent; render(parent)
    }
    @objc func childElement() {
        guard frozen, let hit = lastElement, let child = attribute(hit, kAXChildrenAttribute) as? [AXUIElement],
              let first = child.first else { return }
        lastElement = first; render(first)
    }
    @objc func copyDetails() {
        guard let hit = lastElement, let rect = frame(hit) else { return }
        let safe = "\(inspectedApp) | \(role(hit)) | x=\(rect.minX) y=\(rect.minY) w=\(rect.width) h=\(rect.height)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(safe, forType: .string)
        report("Copied app, role and geometry only")
    }
    func refreshTitleDragUI() {
        titleDragSwitch?.state = titleDragRequested ? .on : .off
        titleDragItem?.title = titleDragRequested ? "Disable title-bar dragging" : "Enable title-bar dragging"
        titleDragStatus?.stringValue = titleDrag.running ? "On. Use empty title-bar space."
            : (titleDragRequested ? "Waiting for Accessibility." : "Off.")
        refreshMenuStatus()
    }
    func refreshStripUI() {
        dragSwitch?.state = handleWasRequested ? .on : .off
        stripStatus?.stringValue = handleTimer != nil ? "On. Grab the colored strip to move a window."
            : (handleWasRequested ? "Waiting for Accessibility." : "Off.")
        refreshMenuStatus()
    }
    func disableTitleDrag() {
        titleDrag.stop()
        titleDragRequested = false
        prefs.set(false, forKey: titlePreference)
        refreshTitleDragUI()
    }
    @discardableResult
    func startTitleDrag() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        guard titleDrag.start() else {
            disableTitleDrag()
            report("Could not start the title-bar listener. The strip setting was not changed.")
            return false
        }
        refreshTitleDragUI()
        report("Title-bar listener is running.")
        return true
    }
    @objc func toggleTitleDrag() {
        if titleDragRequested {
            disableTitleDrag()
            report("Title-bar dragging turned off.")
        } else {
            titleDragRequested = true
            prefs.set(true, forKey: titlePreference)
            if AXIsProcessTrusted() { _ = startTitleDrag() }
            else { refreshTitleDragUI(); report("Title-bar dragging will start after Accessibility is granted.") }
        }
    }
    func stripOwnsGesture(at point: CGPoint) -> Bool {
        guard handleTimer != nil else { return false }
        if drag != nil { return true }
        guard let top = primaryTop() else { return false }
        let screenPoint = CGPoint(x: point.x, y: top - point.y)
        // No AX queries in this path. Rows are already clipped by strip discovery.
        // Mirror fragments are not interactive and are not in this collection.
        return strips.values.contains { strip in
            let panel = strip.panel
            return panel.isVisible && !panel.ignoresMouseEvents && panel.frame.contains(screenPoint)
        }
    }
    func rejectTitleDrag(_ reason: String) -> TitleDragEngine.Start? {
        titleDragDetail = reason
        return nil
    }
    func titleDragTarget(at point: CGPoint) -> TitleDragEngine.Start? {
        guard let (app, root) = target() else {
            return rejectTitleDrag("No eligible foreground app.")
        }
        AXUIElementSetMessagingTimeout(root, 0.08)
        guard let win = element(root, kAXFocusedWindowAttribute) else {
            return rejectTitleDrag("No focused Accessibility window. Click the window first.")
        }
        guard let box = frame(win) else { return rejectTitleDrag("Focused window frame unavailable.") }
        if let reason = TitleBandPolicy.exclusion(point, in: box) {
            return rejectTitleDrag(reason)
        }
        var hit: AXUIElement?
        let desktop = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(desktop, 0.08)
        let hitStatus = AXUIElementCopyElementAtPosition(desktop, Float(point.x), Float(point.y), &hit)
        guard hitStatus == .success, let elementHit = hit else {
            return rejectTitleDrag("Accessibility hit test failed (\(hitStatus.rawValue)).")
        }
        AXUIElementSetMessagingTimeout(elementHit, 0.08)
        var pid: pid_t = 0
        guard AXUIElementGetPid(elementHit, &pid) == .success, pid == app.processIdentifier else {
            return rejectTitleDrag("The pointer hit a different app or overlay.")
        }
        let hitRole = role(elementHit)
        guard TitleBandPolicy.allowsHit(role: hitRole) else {
            return rejectTitleDrag("Hit was not verified as empty title space (\(TitleBandPolicy.roleLabel(hitRole))).")
        }
        if hitRole == "AXGroup" {
            guard let hitBox = frame(elementHit) else {
                return rejectTitleDrag("Title area group frame unavailable (AXGroup).")
            }
            guard hitBox.contains(point) else {
                return rejectTitleDrag("Press outside the reported title area group (AXGroup).")
            }
            if hitBox.width < 80 {
                guard TitleBandPolicy.isNarrowChromeTitleSpace(bundleID: app.bundleIdentifier ?? "",
                                                                point: point, group: hitBox, window: box) else {
                    return rejectTitleDrag("Narrow AXGroup outside the verified Chrome edge area.")
                }
                if let reason = chromeNarrowGroupRejection(elementHit) {
                    return rejectTitleDrag(reason)
                }
            }
        }
        // Web-based chrome can expose a direct AXWindow link without a complete parent chain.
        // Only use it after checking every available ancestor for protected roles.
        var current = elementHit
        var reachedEnd = false
        for _ in 0..<12 {
            let kind = role(current)
            if CFEqual(current, win) {
                guard isFocusedMovable(win) else { return rejectTitleDrag("Focused window is not movable.") }
                return TitleDragEngine.Start(window: win, pid: pid, origin: box)
            }
            if kind == "AXApplication" { reachedEnd = true; break }
            guard TitleBandPolicy.allowsAncestor(role: kind) else {
                return rejectTitleDrag("Title area is inside a protected or unknown container (\(TitleBandPolicy.roleLabel(kind))).")
            }
            var parentValue: CFTypeRef?
            let parentStatus = AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parentValue)
            if parentStatus == .noValue || parentStatus == .attributeUnsupported { reachedEnd = true; break }
            guard parentStatus == .success, let parentValue = parentValue,
                  CFGetTypeID(parentValue) == AXUIElementGetTypeID() else {
                return rejectTitleDrag("Accessibility parent lookup failed (\(parentStatus.rawValue)).")
            }
            let parent = parentValue as! AXUIElement
            guard !CFEqual(current, parent) else { return rejectTitleDrag("Title area had a cyclic parent link.") }
            current = parent
        }
        // A link is valid only after a known end of the chain, not after exhausting the cap.
        guard reachedEnd,
              let linked = element(elementHit, kAXWindowAttribute), CFEqual(linked, win) else {
            return rejectTitleDrag("Title area could not be matched to the focused window.")
        }
        guard isFocusedMovable(win) else { return rejectTitleDrag("Focused window is not movable.") }
        return TitleDragEngine.Start(window: win, pid: pid, origin: box)
    }
    // A hit on the narrow Chrome spacer is not enough by itself. Require a passive
    // leaf so a container with tabs, buttons or other children keeps native handling.
    func chromeNarrowGroupRejection(_ group: AXUIElement) -> String? {
        var childrenValue: CFTypeRef?
        let childStatus = AXUIElementCopyAttributeValue(group, kAXChildrenAttribute as CFString, &childrenValue)
        if childStatus == .success {
            guard let children = childrenValue as? [AXUIElement], children.isEmpty else {
                return "Chrome narrow group has child elements; left to Chrome."
            }
        } else if childStatus != .noValue {
            return "Could not verify Chrome narrow group children (\(childStatus.rawValue))."
        }
        var actionValue: CFArray?
        let actionStatus = AXUIElementCopyActionNames(group, &actionValue)
        if actionStatus == .success {
            guard let actions = actionValue as? [String], actions.isEmpty else {
                return "Chrome narrow group has Accessibility actions; left to Chrome."
            }
        } else if actionStatus != .noValue && actionStatus != .actionUnsupported {
            return "Could not verify Chrome narrow group actions (\(actionStatus.rawValue))."
        }
        return nil
    }
    func setTitleDragPosition(_ candidate: TitleDragEngine.Start, to proposed: CGPoint, pointer: CGPoint) -> Bool {
        guard AXIsProcessTrusted(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == candidate.pid else {
            titleDragDetail = "Accessibility or foreground window changed during the drag."
            return false
        }
        guard let display = visibleAXScreens().first(where: { $0.contains(pointer) }),
              var next = DragGeometry.destination(proposed: proposed, size: candidate.origin.size, visible: display),
              let value = AXValueCreate(.cgPoint, &next) else {
            titleDragDetail = "No usable destination on the display."
            return false
        }
        let status = AXUIElementSetAttributeValue(candidate.window, kAXPositionAttribute as CFString, value)
        titleDragDetail = status == .success ? "Window move accepted." : "macOS rejected the window move (\(status.rawValue))."
        return status == .success
    }
    @objc func toggleHandle() {
        handleWasRequested.toggle()
        prefs.set(handleWasRequested, forKey: stripPreference)
        if handleWasRequested && AXIsProcessTrusted() { startHandle() }
        if !handleWasRequested { stopHandle() }
        refreshStripUI()
        if !handleWasRequested { report("Visible drag strip turned off.") }
        else if !AXIsProcessTrusted() { report("Visible drag strip will start after Accessibility is granted.") }
        else { report("Visible drag strip turned on.") }
    }
    func startHandle() {
        guard handleTimer == nil else { return }
        handleTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.refreshHandle() }
        lastHandleReason = nil
        refreshStripUI()
        refreshHandle()
    }
    func stopHandle() {
        discoverySummary = "Strip discovery: disabled."
        handleTimer?.invalidate(); handleTimer = nil
        clearDrag()
        for strip in strips.values { strip.panel.orderOut(nil) }
        strips.removeAll()
        refreshStripUI()
    }
    func windowRows() -> [WindowRow] {
        guard let items = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                   kCGNullWindowID) as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let id = (item[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let pid = (item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = (item[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  let dictionary = item[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  bounds.width > 0, bounds.height > 0,
                  ((item[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.05
            else { return nil }
            return WindowRow(id: id, pid: pid, layer: layer, bounds: bounds)
        }
    }
    func visibleAXScreens() -> [CGRect] {
        guard let top = primaryTop() else { return [] }
        return NSScreen.screens.map {
            let r = $0.visibleFrame
            return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height)
        }
    }
    func eligibleApp(_ pid: pid_t) -> Bool {
        guard pid != ProcessInfo.processInfo.processIdentifier, let app = NSRunningApplication(processIdentifier: pid),
              let id = app.bundleIdentifier, app.activationPolicy == .regular else { return false }
        return !["local.windowfix.prototype", "local.windowdrag.preview", "com.apple.systempreferences",
                 "com.apple.SecurityAgent", "com.apple.loginwindow"].contains(id)
    }
    func blocksStrip(_ row: WindowRow) -> Bool {
        // Strips share normal window level. Only normal foreground windows need
        // clipping here; higher UI layers stay above us without masking all strips.
        guard row.layer == 0 else { return false }
        if row.pid == ProcessInfo.processInfo.processIdentifier { return true }
        return NSRunningApplication(processIdentifier: row.pid)?.activationPolicy == .regular
    }
    func refreshHandle(using snapshot: [WindowRow]? = nil) {
        guard handleTimer != nil else { return }
        guard AXIsProcessTrusted() else { stopHandle(); return }
        if snapshot == nil, drag != nil, NSEvent.pressedMouseButtons & 1 == 0 { clearDrag() }
        let rows = snapshot ?? windowRows(), displays = visibleAXScreens()
        let active = drag
        let activeRank = active.flatMap { activeWindowRank($0, in: rows) }
        var blockers: [CGRect] = []
        var occupiedStrips: [CGRect] = []
        var next: [StripKey: Strip] = [:]
        // Preserve the panel that received mouse-down, even when fully covered.
        if let active = active { next[active.key] = active.strip }
        var windowsByPID: [pid_t: [(AXUIElement, CGRect)]] = [:]
        var checkedWindows = 0
        var visibleCandidates = 0
        var onUsableEdge = 0
        var noMatch = 0
        var notMovable = 0
        let tick = ProcessInfo.processInfo.systemUptime
        for (rank, row) in rows.enumerated() {
            if activeRank == rank, let active = active {
                blockers.append(active.current)
                occupiedStrips += activePieces(active, rows: rows, displays: displays)
                continue
            }
            defer {
                if blocksStrip(row) && !isOwnStrip(row) { blockers.append(row.bounds) }
            }
            guard row.layer == 0, checkedWindows < 16, row.bounds.width >= 36,
                  row.bounds.height >= 28, eligibleApp(row.pid) else { continue }
            visibleCandidates += 1
            if displays.contains(where: { !DragGeometry.segments(window: row.bounds, on: $0, behind: []).isEmpty }) {
                onUsableEdge += 1
            }
            let pieces = displays.flatMap {
                DragGeometry.segments(window: row.bounds, on: $0, behind: blockers + occupiedStrips)
            }
            guard !pieces.isEmpty else { continue }
            checkedWindows += 1
            let binding: Binding
            let previous = strips[StripKey(window: row.id, segment: 0)]?.binding
            if let remembered = previous, remembered.pid == row.pid, tick - remembered.checkedAt < 1.25,
               DragGeometry.matches(remembered.frame, row.bounds) {
                binding = remembered
            } else {
                let candidates: [(AXUIElement, CGRect)]
                if let existing = windowsByPID[row.pid] { candidates = existing }
                else {
                    let root = AXUIElementCreateApplication(row.pid)
                    AXUIElementSetMessagingTimeout(root, 0.05)
                    let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
                    candidates = windows.prefix(24).compactMap { item in
                        AXUIElementSetMessagingTimeout(item, 0.05)
                        guard let rect = frame(item) else { return nil }
                        return (item, rect)
                    }
                    windowsByPID[row.pid] = candidates
                }
                let matches = candidates.filter { DragGeometry.matches($0.1, row.bounds) }
                guard matches.count == 1, let (item, measured) = matches.first else {
                    noMatch += 1; continue
                }
                guard isMovableWindow(item) else { notMovable += 1; continue }
                binding = Binding(element: item, pid: row.pid, frame: measured, checkedAt: tick)
            }
            for (index, piece) in pieces.prefix(8).enumerated() {
                let key = StripKey(window: row.id, segment: index)
                guard let rect = appKitRect(piece) else { continue }
                let panel = strips[key]?.panel ?? makeHandle(key: key, frame: rect)
                if panel.frame != rect { panel.setFrame(rect, display: true) }
                panel.orderFrontRegardless()
                next[key] = Strip(panel: panel, binding: binding)
                occupiedStrips.append(piece)
            }
        }
        let verifiedCount = Set(next.keys.map(\.window)).count
        var fallbackCount = 0
        var fallbackReason = "not needed"
        if active == nil, let (app, root) = target() {
            if let focused = element(root, kAXFocusedWindowAttribute), let bounds = frame(focused),
               isFocusedMovable(focused) {
                if !next.values.contains(where: { CFEqual($0.binding.element, focused) }) {
                    let pieces = fallbackPieces(bounds: bounds, pid: app.processIdentifier, rows: rows)
                    fallbackReason = pieces.isEmpty ? "top edge is hidden or outside usable display" : "using focused Accessibility window"
                    let binding = Binding(element: focused, pid: app.processIdentifier, frame: bounds, checkedAt: tick)
                    for (index, piece) in pieces.prefix(8).enumerated() {
                        let key = StripKey(window: kCGNullWindowID, segment: index)
                        guard let box = appKitRect(piece) else { continue }
                        let panel = strips[key]?.panel ?? makeHandle(key: key, frame: box)
                        if panel.frame != box { panel.setFrame(box, display: true) }
                        panel.orderFrontRegardless()
                        next[key] = Strip(panel: panel, binding: binding)
                        fallbackCount += 1
                    }
                }
            } else { fallbackReason = "focused window not standard or not writable" }
        } else { fallbackReason = "no supported foreground app" }
        discoverySummary = "Strip discovery: \(rows.count) on-screen records; \(visibleCandidates) eligible candidates, \(onUsableEdge) on usable screen edges, \(checkedWindows) exposed after overlap filtering, \(noMatch) unmatched/ambiguous, \(notMovable) not movable, \(verifiedCount) verified windows; \(fallbackCount) focused fallback segments (\(fallbackReason))."
        if let active = NSWorkspace.shared.frontmostApplication,
           eligibleApp(active.processIdentifier) {
            let id = active.bundleIdentifier ?? "supported app"
            lastExternalDiscovery = "Last external window check (\(id)): " + discoverySummary
        }
        for (key, strip) in strips where next[key] == nil { strip.panel.orderOut(nil) }
        strips = next
        if active != nil { return }
        let status = strips.isEmpty ? "No exposed movable window top edge." :
            (verifiedCount == 0 ? "Drag strip ready on the focused window (compatibility mode)." :
             "Drag strips are ready on visible supported windows.")
        if status != lastHandleReason { lastHandleReason = status; report(status) }
    }
    func fallbackPieces(bounds: CGRect, pid: pid_t, rows: [WindowRow]) -> [CGRect] {
        let matchingRank = rows.firstIndex {
            $0.pid == pid && $0.layer == 0 && DragGeometry.matches($0.bounds, bounds)
        }
        let blockers = rows.enumerated().compactMap { index, row -> CGRect? in
            guard blocksStrip(row), !isOwnStrip(row) else { return nil }
            if let rank = matchingRank { return index < rank ? row.bounds : nil }
            // No reliable background identity: use the explicitly focused AX window only.
            return nil
        }
        return visibleAXScreens().flatMap { DragGeometry.segments(window: bounds, on: $0, behind: blockers) }
    }
    func isFocusedMovable(_ window: AXUIElement) -> Bool {
        let kind = attribute(window, kAXSubroleAttribute) as? String
        guard role(window) == kAXWindowRole,
              kind == nil || kind == kAXStandardWindowSubrole || kind == "AXUnknown",
              (attribute(window, kAXMinimizedAttribute) as? Bool) != true,
              (attribute(window, "AXFullScreen") as? Bool) != true else { return false }
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &writable) == .success && writable.boolValue
    }
    func isOwnStrip(_ row: WindowRow) -> Bool {
        guard row.pid == ProcessInfo.processInfo.processIdentifier else { return false }
        return strips.values.contains { $0.panel.windowNumber == Int(row.id) } ||
            dragFragments.contains { $0.windowNumber == Int(row.id) }
    }
    func makeHandle(key: StripKey, frame rect: CGRect) -> HandlePanel {
        let p = HandlePanel(contentRect: rect, styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView],
                            backing: .buffered, defer: false)
        p.titleVisibility = .hidden; p.titlebarAppearsTransparent = true
        p.isMovable = false; p.isMovableByWindowBackground = false
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
        p.hidesOnDeactivate = false; p.level = .normal
        p.collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        let view = DragHandle(frame: CGRect(origin: .zero, size: rect.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = displayColor.cgColor
        view.layer?.cornerRadius = 2.5
        view.setAccessibilityLabel("Window Drag strip")
        view.toolTip = "Drag to move this window"
        view.autoresizingMask = [.width, .height]
        view.begin = { [weak self] in self?.beginHandleDrag(key: key) }
        view.update = { [weak self] end in self?.continueHandleDrag(end: end) }
        p.contentView = view
        p.setFrame(rect, display: true)
        return p
    }
    func isMovableWindow(_ window: AXUIElement) -> Bool {
        guard (attribute(window, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole,
              (attribute(window, kAXMinimizedAttribute) as? Bool) != true,
              (attribute(window, "AXFullScreen") as? Bool) != true else { return false }
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &writable) == .success && writable.boolValue
    }
    func beginHandleDrag(key: StripKey) {
        let mouse = NSEvent.mouseLocation
        guard AXIsProcessTrusted(), let strip = strips[key],
              let before = frame(strip.binding.element), let pointer = axPoint(mouse) else { return }
        let rows = windowRows()
        if key.window == kCGNullWindowID {
            guard let (app, root) = target(), app.processIdentifier == strip.binding.pid,
                  let focused = element(root, kAXFocusedWindowAttribute),
                  CFEqual(focused, strip.binding.element), isFocusedMovable(focused),
                  fallbackPieces(bounds: before, pid: app.processIdentifier, rows: rows).contains(where: { $0.contains(pointer) })
            else { report("Drag stopped: the focused window changed."); refreshHandle(); return }
            drag = DragState(key: key, strip: strip, pointer: pointer, origin: before, current: before)
            lastDragUpdate = 0; lastBackgroundRefresh = 0; dragDidMove = false
            return
        }
        // Verify the visible window identity again at click time, not just at the prior refresh.
        guard let rank = rows.firstIndex(where: { $0.id == key.window && $0.pid == strip.binding.pid }),
              DragGeometry.matches(before, rows[rank].bounds),
              isMovableWindow(strip.binding.element),
              visibleAXScreens().flatMap({
                DragGeometry.segments(window: before, on: $0, behind: rows.prefix(rank).filter {
                    blocksStrip($0) && !isOwnStrip($0)
                }.map(\.bounds))
              }).contains(where: { $0.contains(pointer) }) else {
            report("Drag stopped: window moved, closed, or is now covered."); refreshHandle(); return
        }
        drag = DragState(key: key, strip: strip, pointer: pointer, origin: before, current: before)
        lastDragUpdate = 0; lastBackgroundRefresh = 0; dragDidMove = false
    }
    func clearDrag() {
        if let active = drag { active.panel.alphaValue = 1 }
        drag = nil
        for panel in dragFragments { panel.orderOut(nil) }
        dragFragments.removeAll()
    }
    func activeWindowRank(_ active: DragState, in rows: [WindowRow]) -> Int? {
        if active.key.window != kCGNullWindowID {
            return rows.firstIndex { $0.id == active.key.window && $0.pid == active.pid }
        }
        return rows.firstIndex { $0.layer == 0 && $0.pid == active.pid && DragGeometry.matches($0.bounds, active.current) }
    }
    func activePieces(_ active: DragState, rows: [WindowRow], displays: [CGRect]) -> [CGRect] {
        let blockers: [CGRect]
        if let rank = activeWindowRank(active, in: rows) {
            blockers = rows.prefix(rank).filter { blocksStrip($0) && !isOwnStrip($0) }.map(\.bounds)
        } else if active.key.window == kCGNullWindowID,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == active.pid {
            return fallbackPieces(bounds: active.current, pid: active.pid, rows: rows)
        } else {
            // Unknown order: don't paint the moving strip over unrelated windows.
            return []
        }
        return displays.flatMap { DragGeometry.segments(window: active.current, on: $0, behind: blockers) }
    }
    func positionDragStrips(_ active: DragState, at pointer: CGPoint, rows: [WindowRow]) {
        let pieces = activePieces(active, rows: rows, displays: visibleAXScreens())
        let selected = pieces.firstIndex(where: { $0.contains(pointer) }) ??
            pieces.indices.max(by: { pieces[$0].width < pieces[$1].width })
        if let selected = selected, let box = appKitRect(pieces[selected]) {
            if active.panel.frame != box { active.panel.setFrame(box, display: true) }
            active.panel.alphaValue = 1
        } else {
            // Keep mouse capture when the strip passes entirely behind a window.
            active.panel.alphaValue = 0
        }
        let extra = pieces.enumerated().filter { entry in selected.map { $0 != entry.offset } ?? true }.prefix(7)
        for (i, piece) in extra.enumerated() {
            guard let box = appKitRect(piece.element) else { continue }
            if i >= dragFragments.count {
                let mirror = makeHandle(key: active.key, frame: box)
                mirror.ignoresMouseEvents = true
                dragFragments.append(mirror)
            }
            let mirror = dragFragments[i]
            if mirror.frame != box { mirror.setFrame(box, display: true) }
            if !mirror.isVisible { mirror.orderFrontRegardless() }
        }
        for panel in dragFragments.dropFirst(extra.count) { panel.orderOut(nil) }
    }
    func continueHandleDrag(end: Bool) {
        guard var active = drag else { return }
        defer { if end { clearDrag(); refreshHandle() } }
        guard AXIsProcessTrusted(), let pointer = axPoint(NSEvent.mouseLocation), let top = primaryTop(),
              let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        else { clearDrag(); refreshHandle(); return }
        let dx = pointer.x - active.pointer.x, dy = pointer.y - active.pointer.y
        guard dragDidMove || DragGeometry.crossedThreshold(dx: dx, dy: dy) else { return }
        dragDidMove = true
        let now = ProcessInfo.processInfo.systemUptime
        guard end || now - lastDragUpdate > 1.0/45.0 else { return }
        lastDragUpdate = now
        let vf = screen.visibleFrame
        let visibleAX = CGRect(x: vf.minX, y: top - vf.maxY, width: vf.width, height: vf.height)
        let proposed = CGPoint(x: active.origin.minX + dx, y: active.origin.minY + dy)
        guard var loc = DragGeometry.destination(proposed: proposed, size: active.origin.size, visible: visibleAX),
              let value = AXValueCreate(.cgPoint, &loc) else { return }
        let result = AXUIElementSetAttributeValue(active.window, kAXPositionAttribute as CFString, value)
        guard result == .success else {
            clearDrag(); report("Drag stopped: Accessibility rejected movement (code \(result.rawValue)).")
            refreshHandle(); return
        }
        active.current = frame(active.window) ?? CGRect(origin: loc, size: active.origin.size)
        drag = active
        let rows = windowRows()
        positionDragStrips(active, at: pointer, rows: rows)
        // Leave other strips visible; recalculate their occlusion at a lower rate.
        if !end && now - lastBackgroundRefresh >= 0.08 {
            lastBackgroundRefresh = now
            refreshHandle(using: rows)
        }
        if end { report("Drag ended; observed delta \(Int(active.current.minX - active.origin.minX)), \(Int(active.current.minY - active.origin.minY)) points.") }
    }
    @objc func moveLater() { schedule(nudge: false) }
    @objc func nudgeLater() { schedule(nudge: true) }
    func schedule(nudge: Bool) {
        pending?.invalidate(); stopInspector(); clearDrag()
        guard AXIsProcessTrusted() else { report("Accessibility permission required"); return }
        report("Select target window now — movement in 3 seconds")
        pending = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in self?.move(nudge: nudge) }
    }
    func move(nudge: Bool) {
        pending = nil
        guard AXIsProcessTrusted() else { report("Movement stopped: Accessibility not granted."); return }
        let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        guard let (_, root) = target() else { report("Movement stopped: foreground app not supported (\(frontID))."); return }
        guard let window = element(root, kAXFocusedWindowAttribute) else { report("Movement stopped: no focused window (\(frontID))."); return }
        guard let old = frame(window) else { report("Movement stopped: focused window has no readable frame (\(frontID))."); return }
        var writable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &writable) == .success, writable.boolValue else { report("Window position not writable"); return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }), let top = primaryTop() else { report("No display at pointer"); return }
        let visible = screen.visibleFrame
        let safe = CGRect(x: visible.minX, y: top - visible.maxY, width: visible.width, height: visible.height)
        guard let pointer = axPoint(mouse) else { return }
        var destination = nudge ? CGPoint(x: old.minX + 40, y: old.minY) : CGPoint(x: pointer.x - old.width / 2, y: pointer.y - 20)
        // Keep title bar reachable and avoid placing the window entirely off screen.
        destination.x = min(max(destination.x, safe.minX), max(safe.minX, safe.maxX - min(old.width, safe.width)))
        destination.y = min(max(destination.y, safe.minY), max(safe.minY, safe.maxY - min(old.height, safe.height)))
        guard let value = AXValueCreate(.cgPoint, &destination) else { report("Could not encode position"); return }
        let result = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        guard result == .success else { report("Move failed: AX error \(result.rawValue)"); return }
        if let after = frame(window) { report("Move accepted for \(frontID); observed delta \(Int(after.minX-old.minX)), \(Int(after.minY-old.minY)) points") }
        else { report("Move accepted; position readback unavailable") }
    }
    @objc func cancel() { pending?.invalidate(); pending = nil; report("Pending movement canceled") }
    @objc func quit() { titleDrag.stop(); cancel(); stopInspector(); stopHandle(); NSApp.terminate(nil) }
}
let app = NSApplication.shared
let delegate = Inspector()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
