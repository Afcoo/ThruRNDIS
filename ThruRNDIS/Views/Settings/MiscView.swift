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

                Picker("Trigger", selection: scriptTrigger) {
                    Text("When a USB device is attached").tag(ConnectionScriptTrigger.usb)
                    Text("When Network Routing starts").tag(ConnectionScriptTrigger.routing)
                }
                .pickerStyle(.menu)
                .disabled(!appPreferences.isConnectionScriptEnabled)

                if appPreferences.isConnectionScriptEnabled {
                    ShellScriptEditor(text: scriptText)
                        .frame(height: 90)
                }
            } header: {
                Text("Run Script After Connecting")
            } footer: {
                Text("The script runs on this Mac as your user using /bin/sh.")
            }
            .disabled(!canEditConnectionScript)
        }
        .onAppear { networkRoute.refresh() }
    }

    private var canEditConnectionScript: Bool {
        usbSession.attachedAccessoryID == nil && !networkRoute.isManagingNetwork
    }

    private var scriptEnabled: Binding<Bool> {
        Binding(
            get: { appPreferences.isConnectionScriptEnabled },
            set: { enabled in
                guard canEditConnectionScript else { return }
                appPreferences.isConnectionScriptEnabled = enabled
            }
        )
    }

    private var scriptTrigger: Binding<ConnectionScriptTrigger> {
        Binding(
            get: { appPreferences.selectedConnectionScriptTrigger },
            set: { trigger in
                guard canEditConnectionScript, appPreferences.isConnectionScriptEnabled else { return }
                appPreferences.connectionScriptTrigger = trigger
            }
        )
    }

    private var scriptText: Binding<String> {
        Binding(
            get: { appPreferences.connectionScript },
            set: { text in
                guard canEditConnectionScript, appPreferences.isConnectionScriptEnabled else { return }
                appPreferences.connectionScript = text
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
