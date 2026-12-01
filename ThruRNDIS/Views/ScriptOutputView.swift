/*
Copyright (C) 2026 Afcoo.
*/

import SwiftUI

struct ScriptOutputView: View {
    @ObservedObject var store: ScriptOutputStore
    let resize: @MainActor (Int, Int) -> Void

    var body: some View {
        TerminalOutputView(
            title: "Script Output",
            status: store.status.title,
            output: store.output,
            clear: store.clear,
            resize: resize
        )
    }
}
