/*
Copyright (C) 2026 Afcoo.
*/

import Foundation

struct ConsoleOutputState: Equatable {
    static let defaultMaximumBytes = 4_000_000

    var data = Data()
    var startOffset = 0
    var resetSequence = 0

    mutating func append(_ bytes: Data, maximumBytes: Int = Self.defaultMaximumBytes) {
        data.append(bytes)
        let discarded = data.count - maximumBytes
        if discarded > 0 {
            data.removeFirst(discarded)
            startOffset += discarded
        }
    }

    mutating func clear() {
        self = Self(resetSequence: resetSequence &+ 1)
    }

    var plainText: String {
        String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: Self.controlSequences, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    // CSI, OSC, other escape strings, and control characters outside tabs and line breaks.
    private static let controlSequences =
        #"\x1B\[[0-?]*[ -/]*(?:[@-~]|\z)"#
        + #"|\x1B\][^\x07\x1B]*(?:\x07|\x1B\\|\z)"#
        + #"|\x1B[PX^_][^\x1B]*(?:\x1B\\|\z)"#
        + #"|\x1B[ -/]*[0-~]|[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]"#
}
