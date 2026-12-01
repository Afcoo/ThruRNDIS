/*
Copyright (C) 2026 Afcoo.
*/

import SwiftUI

struct ConsoleView: View {
    @EnvironmentObject private var store: TetheringStore
    @EnvironmentObject private var consoleSession: ConsoleSessionStore

    var body: some View {
        TerminalOutputView(
            title: "VM serial terminal",
            status: store.vmDisplayState.localizedName,
            output: consoleSession.output,
            clear: consoleSession.clear,
            isInputEnabled: store.canSendConsoleInput,
            sendInput: { store.sendConsoleBytes($0) }
        )
    }
}
