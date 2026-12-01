/*
Copyright (C) 2026 Afcoo.
*/

import AppKit
import Combine

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private static let statusBarImage: NSImage? = {
        guard let imageURL = Bundle.main.url(
            forResource: "ThruRNDISMenuBarIcon",
            withExtension: "svg"
        ), let image = NSImage(contentsOf: imageURL) else {
            return nil
        }
        image.isTemplate = true
        return image
    }()

    private let store: TetheringStore
    private let networkRoute: NetworkRouteStore
    private let assetWorkflowCoordinator: VMAssetWorkflowCoordinator
    private let openSettings: () -> Void
    private let statusItem: NSStatusItem
    private let statusDot = MenuBarStatusDotView()
    private let menu = NSMenu()
    private var cancellables: Set<AnyCancellable> = []
    private var combinedStatusItem: NSMenuItem?
    private var debugStatusSeparatorItem: NSMenuItem?
    private var debugStatusItems: [NSMenuItem] = []
    private var vmActionItem: NSMenuItem?
    private var stopVMItem: NSMenuItem?
    private var attachSubmenu: NSMenu?
    private var detachItem: NSMenuItem?
    private var networkActionItem: NSMenuItem?
    private var stopNetworkItem: NSMenuItem?
    private var isMenuOpen = false
    private var isPresentationRefreshScheduled = false
    private var isPresentingPrompt = false
    private var presentedPromptAlert: NSAlert?
    private var notifiedADBAccessoryIDs: Set<UInt64> = []
    private var adbWarningAlerts: [NSAlert] = []

    init(
        store: TetheringStore,
        assetWorkflowCoordinator: VMAssetWorkflowCoordinator,
        openSettings: @escaping () -> Void
    ) {
        self.store = store
        networkRoute = store.networkRoute
        self.assetWorkflowCoordinator = assetWorkflowCoordinator
        self.openSettings = openSettings
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.variableLength
        )
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        configureStatusButton()
        rebuildMenu()

        Publishers.MergeMany([
            store.objectWillChange.eraseToAnyPublisher(),
            store.appPreferences.objectWillChange.eraseToAnyPublisher(),
            store.usbSession.objectWillChange.eraseToAnyPublisher(),
            store.portForwarding.objectWillChange.eraseToAnyPublisher(),
            networkRoute.objectWillChange.eraseToAnyPublisher(),
            networkRoute.helper.objectWillChange.eraseToAnyPublisher(),
            assetWorkflowCoordinator.objectWillChange.eraseToAnyPublisher(),
        ])
        .sink { [weak self] in
            self?.schedulePresentationRefresh()
        }
        .store(in: &cancellables)

        store.usbSession.$snapshot
            .sink { [weak self] snapshot in
                guard let self else { return }
                guard !self.store.appPreferences.suppressesADBWarnings else { return }
                for accessory in snapshot.accessories where accessory.hasADBInterface {
                    if self.notifiedADBAccessoryIDs.insert(accessory.id).inserted {
                        self.presentADBWarning(for: accessory)
                    }
                }
            }
            .store(in: &cancellables)

        networkRoute.refresh()
    }

    private func presentADBWarning(for accessory: USBAccessoryRecord) {
        let alert = NSAlert()
        alert.messageText = String(localized: "ADB Interface Detected")
        alert.informativeText = String(localized: "ADB detected on \(accessory.deviceName).\nDisable USB debugging to avoid connection failures.")
        alert.alertStyle = .informational
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Don't Show Again")
        let button = alert.addButton(withTitle: String(localized: "OK"))
        button.target = self
        button.action = #selector(dismissADBWarning(_:))
        adbWarningAlerts.append(alert)
        alert.layout()
        // Center the native checkbox without changing AppKit's alert size.
        if let checkbox = alert.suppressionButton, let container = checkbox.superview {
            checkbox.setFrameOrigin(NSPoint(
                x: container.bounds.midX - checkbox.frame.width / 2,
                y: checkbox.frame.minY
            ))
        }
        (alert.window as? NSPanel)?.worksWhenModal = true
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.modalPanel.rawValue + 1)
        alert.window.center()
        alert.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func dismissADBWarning(_ sender: NSButton) {
        guard let index = adbWarningAlerts.firstIndex(where: { $0.buttons.first === sender }) else {
            return
        }
        let alert = adbWarningAlerts.remove(at: index)
        if alert.suppressionButton?.state == .on {
            store.appPreferences.suppressesADBWarnings = true
        }
        alert.window.orderOut(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        networkRoute.refresh()
        rebuildMenu()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        refreshPresentation()
    }

    func present(
        prompt: USBAttachmentPrompt,
        completion: @escaping (Bool) -> Void
    ) {
        guard !isPresentingPrompt else { return }
        isPresentingPrompt = true
        menu.cancelTracking()
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = prompt.title
        alert.informativeText = prompt.message
        alert.alertStyle = .informational
        alert.addButton(withTitle: prompt.primaryButtonTitle)
        alert.addButton(withTitle: String(localized: "Not Now"))
        presentedPromptAlert = alert
        let response = alert.runModal()
        presentedPromptAlert = nil
        isPresentingPrompt = false
        completion(response == .alertFirstButtonReturn)
    }

    func dismissPresentedPrompt() {
        guard isPresentingPrompt, let presentedPromptAlert else { return }
        NSApp.abortModal()
        presentedPromptAlert.window.orderOut(nil)
    }

    private func rebuildMenu() {
        let status = combinedStatus
        menu.removeAllItems()
        clearMenuReferences()

        addStatusSection(status: status)
        let displaysOperations = !status.requiresConfiguration
            || store.appPreferences.isDebugModeEnabled
        if displaysOperations {
            if store.appPreferences.isDebugModeEnabled {
                menu.addItem(.separator())
                addVMControlsSection()
            }
            menu.addItem(.separator())
            addUSBControlsSection()
            if store.appPreferences.isDebugModeEnabled {
                menu.addItem(.separator())
                addNetworkControlsSection()
            }
        }
        addSettingsAndQuitItems()
        refreshPresentation(with: status)
    }

    private func addStatusSection(status: MenuBarCombinedStatus) {
        combinedStatusItem = statusItemLine(
            title: status.title,
            dotColor: statusColor(status.activity)
        )
        menu.addItem(combinedStatusItem!)
        if store.appPreferences.isDebugModeEnabled {
            let separator = NSMenuItem.separator()
            debugStatusSeparatorItem = separator
            menu.addItem(separator)
            debugStatusItems = debugStatusPresentations.map { presentation in
                statusItemLine(
                    title: presentation.title,
                    dotColor: statusColor(presentation.activity)
                )
            }
            debugStatusItems.forEach { menu.addItem($0) }
        }
    }

    private func addVMControlsSection() {
        vmActionItem = actionItem(title: "", action: #selector(startOrRestartVM))
        stopVMItem = actionItem(
            title: String(localized: "Stop VM"),
            action: #selector(stopVM)
        )
        menu.addItem(vmActionItem!)
        menu.addItem(stopVMItem!)
    }

    private func addUSBControlsSection() {
        let attachItem = attachMenuItem()
        attachSubmenu = attachItem.submenu
        menu.addItem(attachItem)
        detachItem = actionItem(
            title: String(localized: "Detach USB"),
            action: #selector(detachUSB)
        )
        menu.addItem(detachItem!)
    }

    private func addNetworkControlsSection() {
        networkActionItem = actionItem(
            title: "",
            action: #selector(startOrRestartNetworkRouting)
        )
        stopNetworkItem = actionItem(
            title: String(localized: "Stop Network Routing"),
            action: #selector(stopNetworkRouting)
        )
        menu.addItem(networkActionItem!)
        menu.addItem(stopNetworkItem!)
    }

    private func addSettingsAndQuitItems() {
        menu.addItem(.separator())
        let settings = actionItem(
            title: String(localized: "Settings…"),
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settings.keyEquivalentModifierMask = [.command]
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(
            actionItem(
                title: String(localized: "Quit ThruRNDIS"),
                action: #selector(quit),
                keyEquivalent: "q"
            )
        )
    }

    private func schedulePresentationRefresh() {
        guard !isPresentationRefreshScheduled else { return }
        isPresentationRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isPresentationRefreshScheduled = false
            if self.isMenuOpen {
                self.refreshPresentation()
            } else {
                self.rebuildMenu()
            }
        }
    }

    private func refreshPresentation() {
        refreshPresentation(with: combinedStatus)
    }

    private func refreshPresentation(with status: MenuBarCombinedStatus) {
        updateStatusButton(status: status)
        updateStatusItem(
            combinedStatusItem,
            title: status.title,
            dotColor: statusColor(status.activity)
        )
        let hidesDebugStatus = status.activity == .error
        debugStatusSeparatorItem?.isHidden = hidesDebugStatus
        for (item, presentation) in zip(debugStatusItems, debugStatusPresentations) {
            item.isHidden = hidesDebugStatus
            updateStatusItem(
                item,
                title: presentation.title,
                dotColor: statusColor(presentation.activity)
            )
        }

        if store.runtimeState == .running {
            vmActionItem?.title = String(localized: "Restart VM")
            vmActionItem?.isEnabled = store.canRestartVirtualMachine
        } else {
            vmActionItem?.title = String(localized: "Start VM")
            vmActionItem?.isEnabled = store.canStartVirtualMachine
        }
        stopVMItem?.isEnabled = store.canStopVirtualMachine
        refreshAttachSubmenu()
        detachItem?.isEnabled = store.canDetachAccessory
        if networkRoute.snapshot?.state == .active {
            networkActionItem?.title = String(
                localized: "Restart Network Routing"
            )
            networkActionItem?.isEnabled = networkRoute.canRestart
        } else {
            networkActionItem?.title = String(
                localized: "Start Network Routing"
            )
            networkActionItem?.isEnabled = networkRoute.canStart
        }
        stopNetworkItem?.isEnabled = networkRoute.canStop
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.setAccessibilityLabel(String(localized: "ThruRNDIS status"))
        guard let image = Self.statusBarImage else {
            button.imagePosition = .noImage
            return
        }

        // AppKit allocates less menu bar space for image-only buttons.
        button.image = image
        button.imagePosition = .imageOnly
        statusDot.frame = button.bounds
        statusDot.autoresizingMask = [.width, .height]
        statusDot.setAccessibilityElement(false)
        button.addSubview(statusDot)
    }

    private func updateStatusButton(status: MenuBarCombinedStatus) {
        guard let button = statusItem.button else { return }
        let title = Self.statusDotTitle(color: statusColor(status.activity))
        if Self.statusBarImage == nil {
            button.attributedTitle = title
        } else {
            statusDot.title = title
        }
        button.setAccessibilityValue(status.title)
        button.toolTip = "ThruRNDIS — \(status.title)"
    }

    private static func statusDotTitle(color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: "●",
            attributes: [
                .font: NSFont.systemFont(ofSize: 6, weight: .medium),
                .foregroundColor: color,
            ]
        )
    }

    private var combinedStatus: MenuBarCombinedStatus {
        MenuBarCombinedStatus(
            hasConfiguredVMAssets: store.hasConfiguredVMAssets,
            isNetworkHelperEnabled: networkRoute.helper.isAvailable,
            vmRuntimeState: store.runtimeState,
            isUSBAttached: store.usbSession.attachedAccessoryID != nil,
            guestIPv4Address: networkRoute.guestIPv4Address,
            vznatGatewayIPv4Address:
                networkRoute.vznatGatewayIPv4Address,
            isRNDISRouteReady: networkRoute.isRNDISRouteReady,
            isNetworkRouteTransitioning: networkRoute.operation != nil,
            networkRouteSnapshot: networkRoute.snapshot,
            hasBlockingError: vmStatusActivity == .error
                || usbStatusActivity == .error
                || networkStatusActivity == .error
        )
    }

    private var debugStatusPresentations: [(title: String, activity: MenuBarCombinedStatus.Activity)] {
        [
            (vmStatusTitle, vmStatusActivity),
            (usbStatusTitle, usbStatusActivity),
            (networkStatusTitle, networkStatusActivity),
        ]
    }

    private var vmStatusTitle: String {
        String(localized: "VM: \(store.vmDisplayState.localizedName)")
    }

    private var usbStatusTitle: String {
        guard let attachedAccessoryID = store.usbSession.attachedAccessoryID else {
            return String(localized: "USB: Not attached")
        }
        let deviceName = store.usbSession.accessories.first {
            $0.id == attachedAccessoryID
        }?.deviceName ?? String(localized: "USB Device")
        return String(localized: "USB: \(deviceName)")
    }

    private var networkStatusTitle: String {
        let title: String
        if let operation = networkRoute.operation {
            title = operation.title
        } else if let error = networkRoute.lastErrorMessage, !error.isEmpty {
            title = String(localized: "Needs Attention")
        } else {
            switch networkRoute.snapshot?.state {
            case .active:
                title = String(localized: "Active")
            case .degraded:
                title = String(localized: "Needs Attention")
            case .inactive:
                title = String(localized: "Stopped")
            case nil:
                title = networkRoute.helper.isAvailable
                    ? String(localized: "Waiting")
                    : String(localized: "Helper Problem")
            }
        }
        return String(localized: "Network Routing: \(title)")
    }

    private var vmStatusActivity: MenuBarCombinedStatus.Activity {
        // A disabled Start action can also mean a normal lifecycle transition.
        // Only missing prerequisites and recorded failures require attention.
        if !store.hasConfiguredVMAssets
            || !store.runtimeEntitlements.virtualization
            || !store.portForwarding.isReadyForVMStart
            || store.runtimeState == .failed {
            return .error
        }
        if store.isRestartingVirtualMachine { return .partiallyActive }
        return switch store.runtimeState {
        case .running:
            .active
        case .starting, .stopping:
            .partiallyActive
        case .idle, .stopped:
            .inactive
        case .failed:
            .error
        }
    }

    private var usbStatusActivity: MenuBarCombinedStatus.Activity {
        if !store.runtimeEntitlements.accessoryAccessUSB
            || store.usbSession.accessoryMonitoringErrorMessage != nil {
            return .error
        }
        if store.usbSession.attachedAccessoryID != nil {
            return .active
        }
        return .inactive
    }

    private var networkStatusActivity: MenuBarCombinedStatus.Activity {
        if networkRoute.helper.isOperationInProgress {
            return .partiallyActive
        }
        guard networkRoute.helper.isAvailable else { return .error }
        if networkRoute.operation == .starting || networkRoute.operation == .stopping {
            return .partiallyActive
        }
        if networkRoute.lastErrorMessage != nil { return .error }
        switch networkRoute.snapshot?.state {
        case .active:
            return .active
        case .degraded:
            return .error
        case .inactive, nil:
            return .inactive
        }
    }

    private func statusColor(_ activity: MenuBarCombinedStatus.Activity) -> NSColor {
        switch activity {
        case .inactive:
            .systemGray
        case .partiallyActive:
            .systemOrange
        case .active:
            .systemGreen
        case .error:
            .systemRed
        }
    }

    private func refreshAttachSubmenu() {
        guard let attachSubmenu else { return }
        attachSubmenu.removeAllItems()
        guard !store.usbSession.accessories.isEmpty else {
            let empty = NSMenuItem(
                title: String(localized: "No USB devices"),
                action: nil,
                keyEquivalent: ""
            )
            empty.isEnabled = false
            attachSubmenu.addItem(empty)
            return
        }
        for accessory in store.usbSession.accessories {
            let item = actionItem(
                title: Self.shortDeviceTitle(accessory),
                action: #selector(attachUSB(_:))
            )
            item.representedObject = NSNumber(value: accessory.id)
            item.state = accessory.id == store.usbSession.attachedAccessoryID
                ? .on : .off
            item.isEnabled = store.canChooseAccessoryForAttachment(accessory.id)
            attachSubmenu.addItem(item)
        }
    }

    private func attachMenuItem() -> NSMenuItem {
        let title = String(localized: "Attach USB")
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        submenu.autoenablesItems = false
        parent.submenu = submenu
        return parent
    }

    private func statusItemLine(title: String, dotColor: NSColor) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = MenuBarStatusDotImageFactory.makeImage(color: dotColor)
        item.preferredImageVisibility = .visible
        item.isEnabled = false
        return item
    }

    private func updateStatusItem(
        _ item: NSMenuItem?,
        title: String,
        dotColor: NSColor
    ) {
        item?.title = title
        item?.image = MenuBarStatusDotImageFactory.makeImage(color: dotColor)
    }

    private func actionItem(
        title: String,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(
            title: title,
            action: action,
            keyEquivalent: keyEquivalent
        )
        item.target = self
        return item
    }

    private func clearMenuReferences() {
        combinedStatusItem = nil
        debugStatusSeparatorItem = nil
        debugStatusItems.removeAll()
        vmActionItem = nil
        stopVMItem = nil
        attachSubmenu = nil
        detachItem = nil
        networkActionItem = nil
        stopNetworkItem = nil
    }

    @objc private func startOrRestartVM() {
        if store.runtimeState == .running {
            store.restartVirtualMachine()
        } else {
            store.startVirtualMachine()
        }
    }

    @objc private func stopVM() { store.stopVirtualMachine() }

    @objc private func attachUSB(_ sender: NSMenuItem) {
        guard let accessoryID = (sender.representedObject as? NSNumber)?.uint64Value
        else { return }
        store.requestAttachAccessory(id: accessoryID)
    }

    @objc private func detachUSB() { store.detachAccessory() }

    @objc private func startOrRestartNetworkRouting() {
        if networkRoute.snapshot?.state == .active {
            networkRoute.restartManually()
        } else {
            networkRoute.startManually()
        }
    }

    @objc private func stopNetworkRouting() { networkRoute.stopManually() }
    @objc private func showSettings() { openSettings() }
    @objc private func quit() { NSApp.terminate(nil) }

    private static func shortDeviceTitle(_ accessory: USBAccessoryRecord) -> String {
        "\(accessory.usbIDText) ⋅ \(accessory.deviceName)"
    }
}

private final class MenuBarStatusDotView: NSView {
    var title = NSAttributedString() {
        didSet { needsDisplay = true }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        // Match the gap and baseline of the native image-and-title layout.
        let origin = NSPoint(
            x: bounds.midX + 9,
            y: bounds.midY - title.size().height / 2 - 2
        )
        title.draw(at: origin)
    }
}
