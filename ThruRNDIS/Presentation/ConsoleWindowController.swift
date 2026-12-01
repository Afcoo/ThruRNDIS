/*
Copyright (C) 2026 Afcoo.
*/

import AppKit
import SwiftUI

@MainActor
final class ConsoleWindowController: NSWindowController, NSWindowDelegate {
    static let frameAutosaveName = "ThruRNDISVMConsoleWindow"
    static let scriptOutputFrameAutosaveName = "ThruRNDISScriptOutputWindow"

    private static var openConsoles: Set<ObjectIdentifier> = []
    private static var restoresAccessoryActivationPolicy = false
    private let onClose: (() -> Void)?

    convenience init(store: TetheringStore) {
        self.init(
            content: ConsoleView().environmentObject(store).environmentObject(store.consoleSession),
            title: String(localized: "VM Console"),
            frameName: Self.frameAutosaveName
        )
    }

    convenience init(connectionPostScripts: ConnectionPostScriptService, onClose: @escaping () -> Void) {
        self.init(
            content: ScriptOutputView(store: connectionPostScripts.output, resize: connectionPostScripts.resizeOutput),
            title: String(localized: "Script Output"),
            frameName: Self.scriptOutputFrameAutosaveName,
            onClose: onClose
        )
    }

    private init(content: some View, title: String, frameName: String, onClose: (() -> Void)? = nil) {
        self.onClose = onClose
        let hostingController = NSHostingController(rootView: content)
        let window = NSWindow(contentViewController: hostingController)

        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 960, height: 600))
        window.minSize = NSSize(width: 680, height: 420)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setFrameAutosaveName(frameName)
        window.center()

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        // Keep the Edit menu available until the last terminal window closes.
        Self.openConsoles.insert(ObjectIdentifier(self))
        if NSApp.activationPolicy() == .accessory {
            Self.restoresAccessoryActivationPolicy = NSApp.setActivationPolicy(.regular)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        Self.openConsoles.remove(ObjectIdentifier(self))
        if Self.openConsoles.isEmpty, Self.restoresAccessoryActivationPolicy {
            NSApp.setActivationPolicy(.accessory)
            Self.restoresAccessoryActivationPolicy = false
        }
        onClose?()
    }
}
