/*
Copyright (C) 2026 Afcoo.
*/

import SwiftUI

struct MiscView: View {
    @EnvironmentObject private var store: TetheringStore
    @EnvironmentObject private var appPreferences: AppPreferencesStore
    @EnvironmentObject private var usbSession: USBSessionStore
    @EnvironmentObject private var networkRoute: NetworkRouteStore
    @EnvironmentObject private var portForwarding: PortForwardingStore
    @State private var scriptOutputStatus: ScriptOutputStore.Status = .idle

    let openScriptOutput: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Enable Port Forwarding",
                    isOn: Binding(
                        get: { portForwarding.isEnabled },
                        set: portForwarding.setEnabled
                    )
                )
                .disabled(!store.canEditVMConfiguration)

                if portForwarding.isEnabled {
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent("Ports") {
                            TextField(
                                "Ports",
                                text: Binding(
                                    get: { portForwarding.portSpecification },
                                    set: portForwarding.setPortSpecification
                                )
                            )
                            .labelsHidden()
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 180)
                        }

                        Text(
                            "Separate entries with commas and ranges with hyphens."
                        )
                        .foregroundStyle(.secondary)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(!store.canEditVMConfiguration)
                }

                LabeledContent("Status") {
                    SettingsStatusLabel(
                        title: portForwardingStatus.title,
                        appearance: portForwardingStatus.appearance
                    )
                }
                if case .failed(let message) = portForwarding.runtimeState {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("TCP/UDP Port Forwarding")
            }

            Section {
                Toggle("Enable", isOn: scriptEnabled)
                    .toggleStyle(.switch)
                    .accessibilityLabel("Run Script After Connecting")
                    .disabled(!canEditConnectionPostScript)

                if appPreferences.isConnectionPostScriptEnabled {
                    Group {
                        Picker("Trigger", selection: scriptTrigger) {
                            Text("When a USB device is attached").tag(ConnectionPostScriptTrigger.usb)
                            Text("When Network Routing starts").tag(ConnectionPostScriptTrigger.routing)
                        }
                        .pickerStyle(.menu)

                        ShellScriptEditor(text: scriptText)
                            .frame(height: 90)
                    }
                    .disabled(!canEditConnectionPostScript)

                    LabeledContent("Status") {
                        SettingsStatusLabel(
                            title: scriptOutputStatus.title,
                            appearance: scriptStatusAppearance
                        )
                    }

                    Button(action: openScriptOutput) {
                        Label("View Script Output…", systemImage: "terminal")
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } header: {
                Text("Run Script After Connecting")
            } footer: {
                Text("The script runs on this Mac as your user using /bin/sh.")
            }
        }
        .onReceive(store.scriptOutputStatusPublisher) { scriptOutputStatus = $0 }
        .onAppear { networkRoute.refresh() }
    }

    private var canEditConnectionPostScript: Bool {
        usbSession.attachedAccessoryID == nil && !networkRoute.isManagingNetwork
    }

    private var scriptStatusAppearance: SettingsStatusAppearance {
        switch scriptOutputStatus {
        case .idle, .stopped, .exited(0): .stopped
        case .running: .active
        case .stopping: .transitioning
        case .failed, .exited: .failed
        }
    }

    private var scriptEnabled: Binding<Bool> {
        Binding(
            get: { appPreferences.isConnectionPostScriptEnabled },
            set: { enabled in
                guard canEditConnectionPostScript else { return }
                appPreferences.isConnectionPostScriptEnabled = enabled
            }
        )
    }

    private var scriptTrigger: Binding<ConnectionPostScriptTrigger> {
        Binding(
            get: { appPreferences.selectedConnectionPostScriptTrigger },
            set: { trigger in
                guard canEditConnectionPostScript, appPreferences.isConnectionPostScriptEnabled else { return }
                appPreferences.connectionPostScriptTrigger = trigger
            }
        )
    }

    private var scriptText: Binding<String> {
        Binding(
            get: { appPreferences.connectionPostScript },
            set: { text in
                guard canEditConnectionPostScript, appPreferences.isConnectionPostScriptEnabled else { return }
                appPreferences.connectionPostScript = text
            }
        )
    }

    private var activeRNDISIPv4Address: String? {
        guard portForwarding.isEnabled,
              portForwarding.runtimeState == .active,
              networkRoute.lastErrorMessage == nil,
              networkRoute.operation != .stopping,
              networkRoute.snapshot?.state == .active else {
            return nil
        }
        return networkRoute.rndisIPv4Address
    }

    private var portForwardingStatus: (
        title: String,
        appearance: SettingsStatusAppearance
    ) {
        if let validationErrorMessage = portForwarding.validationErrorMessage {
            return (validationErrorMessage, .failed)
        }
        switch portForwarding.runtimeState {
        case .disabled:
            return (String(localized: "Off"), .stopped)
        case .saved:
            return (String(localized: "Saved"), .unknown)
        case .pending:
            return (String(localized: "Pending"), .attention)
        case .active:
            if let activeRNDISIPv4Address {
                return (
                    String(
                        localized: "Listening on \(activeRNDISIPv4Address)"
                    ),
                    .active
                )
            }
            return (String(localized: "Active"), .active)
        case .failed:
            return (String(localized: "Needs Attention"), .failed)
        }
    }
}
