/*
Copyright (C) 2026 Afcoo.
*/

import Combine
import Darwin
import Foundation

enum ConnectionPostScriptTrigger: String, CaseIterable {
    case usb = "USB attach"
    case routing = "Network Routing"

    var logCategory: EventLogCategory {
        self == .usb ? .usb : .network
    }
}

@MainActor
final class ConnectionPostScriptService {
    private struct Session {
        let trigger: ConnectionPostScriptTrigger
        let process: Process
        var lifetime: FileHandle?
    }

    private let preferences: AppPreferencesStore
    private let eventLog: EventLogStore
    private var session: Session?
    private var pendingStart: (trigger: ConnectionPostScriptTrigger, script: String)?
    private var selectionSubscription: AnyCancellable?

    init(preferences: AppPreferencesStore, eventLog: EventLogStore) {
        self.preferences = preferences
        self.eventLog = eventLog
        selectionSubscription = preferences.$connectionPostScriptTrigger.sink { [weak self] selected in
            for trigger in ConnectionPostScriptTrigger.allCases where trigger != selected {
                self?.stop(trigger)
            }
        }
    }

    func start(_ trigger: ConnectionPostScriptTrigger) {
        let script = preferences.connectionPostScript
        guard trigger == preferences.connectionPostScriptTrigger,
              !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard geteuid() != 0 else {
            eventLog.append(
                "Skipped the \(trigger.rawValue) script because the app is running as root.",
                level: .error, category: trigger.logCategory
            )
            return
        }
        if let session {
            if session.lifetime == nil { pendingStart = (trigger, script) }
            return
        }
        launch(script, for: trigger)
    }

    func stop(_ trigger: ConnectionPostScriptTrigger) {
        if pendingStart?.trigger == trigger { pendingStart = nil }
        guard session?.trigger == trigger, let lifetime = session?.lifetime else { return }
        session?.lifetime = nil
        try? lifetime.close()
    }

    private func launch(_ script: String, for trigger: ConnectionPostScriptTrigger) {
        let lifetime = Pipe()
        let result = Pipe()
        let source = Pipe()
        defer { try? source.fileHandleForReading.close() }
        let supervisor = Process()
        supervisor.executableURL = URL(fileURLWithPath: "/bin/sh")
        supervisor.arguments = ["-c", Self.supervise, "thrurndis-script-session"]
        supervisor.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        supervisor.standardInput = lifetime
        supervisor.standardOutput = result
        // Process passes three standard descriptors. The supervisor moves this reader
        // from stderr to fd 3 before launching the user's shell.
        supervisor.standardError = source.fileHandleForReading
        supervisor.terminationHandler = { [weak self] process in
            Task { @MainActor in self?.sessionDidExit(process, for: trigger) }
        }

        do {
            // A script may exit before consuming the entire source pipe.
            guard fcntl(source.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            try supervisor.run()
        } catch {
            eventLog.append(
                "Could not launch the \(trigger.rawValue) script: \(error.localizedDescription)",
                level: .error, category: trigger.logCategory
            )
            return
        }
        let started = Session(trigger: trigger, process: supervisor, lifetime: lifetime.fileHandleForWriting)
        session = started
        sendScript(script, through: source.fileHandleForWriting, for: started)
        eventLog.append("Started the \(trigger.rawValue) script session.", category: trigger.logCategory)
        result.fileHandleForReading.readabilityHandler = { [weak self, weak supervisor] reader in
            reader.readabilityHandler = nil
            let data = try? reader.readToEnd()
            try? reader.close()
            guard let data else { return }
            let line = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let status = Int(line) else { return }
            Task { @MainActor in
                guard let self, let session = self.session, session.process === supervisor,
                      session.lifetime != nil else { return }
                self.eventLog.append(
                    "\(trigger.rawValue) script exited with status \(status).",
                    level: status == 0 ? .info : .error, category: trigger.logCategory
                )
            }
        }
    }

    private func sendScript(_ script: String, through writer: FileHandle, for started: Session) {
        let bytes = Data(script.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        DispatchIO.write(
            toFileDescriptor: writer.fileDescriptor,
            data: bytes,
            runningHandlerOn: .global(qos: .utility)
        ) { [weak self] _, error in
            try? writer.close()
            guard error != 0, error != EPIPE else { return }
            Task { @MainActor in
                guard let self, let current = self.session,
                      current.process === started.process, current.lifetime != nil else { return }
                self.eventLog.append(
                    "Could not deliver the \(started.trigger.rawValue) script (errno \(error)).",
                    level: .error, category: started.trigger.logCategory
                )
                self.stop(started.trigger)
            }
        }
    }

    private func sessionDidExit(_ process: Process, for trigger: ConnectionPostScriptTrigger) {
        guard let session, session.process === process else { return }
        self.session = nil
        if session.lifetime != nil {
            eventLog.append(
                "\(trigger.rawValue) script supervisor exited unexpectedly (\(process.terminationStatus)).",
                level: .error, category: trigger.logCategory
            )
        } else {
            eventLog.append("Stopped the \(trigger.rawValue) script session.", category: trigger.logCategory)
        }
        if let pendingStart {
            self.pendingStart = nil
            launch(pendingStart.script, for: pendingStart.trigger)
        }
    }

    // The supervisor stays the group leader even if the script exits leaving background jobs.
    // Closing the app's pipe (including on app exit) stops only this group. Signal from the
    // live leader so a delayed stop can never target a reused PID or a replacement session.
    private static let supervise = #"""
        exec 3<&2 2>/dev/null
        kill -0 "-$$" || exit 125
        (
            /bin/sh /dev/fd/3 >/dev/null 2>&1
            printf '%s\n' "$?"
        ) </dev/null &
        exec 3<&- 1>&-
        trap '' TERM
        IFS= read -r unused
        kill -TERM "-$$"
        /bin/sleep 0.5
        kill -KILL "-$$"
        """#
}
