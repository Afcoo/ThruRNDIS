/*
Copyright (C) 2026 Afcoo.
*/

import Combine
import Foundation

@MainActor
final class ScriptOutputStore: ObservableObject {
    enum Status: Equatable {
        case idle, running, stopping, stopped, failed
        case exited(Int)

        var title: String {
            switch self {
            case .idle: String(localized: "Not run yet")
            case .running: String(localized: "Running")
            case .stopping: String(localized: "Stopping")
            case .stopped: String(localized: "Stopped")
            case .failed: String(localized: "Failed")
            case .exited(let code): String(localized: "Shell exited with status \(code)")
            }
        }
    }

    @Published private(set) var output = ConsoleOutputState()
    @Published var status: Status = .idle

    func append(_ bytes: Data) {
        output.append(bytes)
    }

    func clear() {
        output.clear()
    }
}
