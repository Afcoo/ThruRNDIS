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
        let terminal: ScriptOutputTerminal
        let control: FileHandle
        var isStopping = false
    }

    let output = ScriptOutputStore()
    private let preferences: AppPreferencesStore
    private let eventLog: EventLogStore
    private var terminalSize = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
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
            if session.isStopping { pendingStart = (trigger, script) }
            return
        }
        launch(script, for: trigger)
    }

    func stop(_ trigger: ConnectionPostScriptTrigger) {
        if pendingStart?.trigger == trigger { pendingStart = nil }
        guard let current = session, current.trigger == trigger, !current.isStopping else { return }
        if output.status == .running { output.status = .stopping }
        session?.isStopping = true
        // EOF tells the supervisor to stop; the opposite direction carries only the shell exit status.
        _ = shutdown(current.control.fileDescriptor, SHUT_WR)
    }

    func resizeOutput(columns: Int, rows: Int) {
        guard columns > 0, rows > 0 else { return }
        terminalSize.ws_col = UInt16(clamping: columns)
        terminalSize.ws_row = UInt16(clamping: rows)
        session?.terminal.resize(terminalSize)
    }

    private func launch(_ script: String, for trigger: ConnectionPostScriptTrigger) {
        output.clear()
        let source = Pipe()
        defer { try? source.fileHandleForReading.close() }
        let supervisor = Process()
        supervisor.executableURL = URL(fileURLWithPath: "/bin/sh")
        supervisor.arguments = ["-c", Self.supervise, "thrurndis-script-session"]
        supervisor.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        // Process passes three standard descriptors. The supervisor moves this reader
        // from stderr to fd 3 before launching the user's shell.
        supervisor.standardError = source.fileHandleForReading
        supervisor.terminationHandler = { [weak self] process in
            Task { @MainActor in self?.sessionDidExit(process, for: trigger) }
        }

        let terminal: ScriptOutputTerminal
        let control: FileHandle
        do {
            let pair = try Self.makeControlSocketPair()
            control = pair.app
            defer { try? pair.supervisor.close() }
            terminal = try ScriptOutputTerminal(size: terminalSize, receive: output.append)
            supervisor.standardInput = pair.supervisor
            supervisor.standardOutput = terminal.slave
            // A script may exit before consuming the entire source pipe.
            guard fcntl(source.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            try supervisor.run()
        } catch {
            output.status = .failed
            eventLog.append(
                "Could not launch the \(trigger.rawValue) script: \(error.localizedDescription)",
                level: .error, category: trigger.logCategory
            )
            return
        }
        let started = Session(trigger: trigger, process: supervisor, terminal: terminal, control: control)
        session = started
        output.status = .running
        sendScript(script, through: source.fileHandleForWriting, for: started)
        eventLog.append("Started the \(trigger.rawValue) script session.", category: trigger.logCategory)
        control.readabilityHandler = { [weak self, weak supervisor] reader in
            reader.readabilityHandler = nil
            // The control socket stays open for the lifetime of background jobs.
            var digits = Data()
            while digits.count < 3 {
                guard let part = try? reader.read(upToCount: 3 - digits.count), !part.isEmpty else { return }
                digits.append(part)
            }
            guard let status = Int(String(decoding: digits, as: UTF8.self)) else { return }
            Task { @MainActor in
                guard let self, let session = self.session, session.process === supervisor,
                      !session.isStopping else { return }
                self.output.status = .exited(status)
                self.eventLog.append(
                    "\(trigger.rawValue) script exited with status \(status).",
                    level: status == 0 ? .info : .error, category: trigger.logCategory
                )
            }
        }
    }

    private static func makeControlSocketPair() throws -> (app: FileHandle, supervisor: FileHandle) {
        var descriptors: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &descriptors) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let app = FileHandle(fileDescriptor: descriptors[0], closeOnDealloc: true)
        let supervisor = FileHandle(fileDescriptor: descriptors[1], closeOnDealloc: true)
        guard fcntl(app.fileDescriptor, F_SETFD, FD_CLOEXEC) != -1,
              fcntl(supervisor.fileDescriptor, F_SETFD, FD_CLOEXEC) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return (app, supervisor)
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
                      current.process === started.process, !current.isStopping else { return }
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
        session.control.readabilityHandler = nil
        session.terminal.finish()
        self.session = nil
        if !session.isStopping {
            output.status = .failed
            eventLog.append(
                "\(trigger.rawValue) script supervisor exited unexpectedly (\(process.terminationStatus)).",
                level: .error, category: trigger.logCategory
            )
        } else {
            if output.status == .stopping { output.status = .stopped }
            eventLog.append("Stopped the \(trigger.rawValue) script session.", category: trigger.logCategory)
        }
        if let pendingStart {
            self.pendingStart = nil
            launch(pendingStart.script, for: pendingStart.trigger)
        }
    }

    // The supervisor stays the group leader even if the script exits leaving background jobs.
    // EOF from the app (including on app exit) stops only this group. Signal from the
    // live leader so a delayed stop can never target a reused PID or a replacement session.
    private static let supervise = #"""
        exec 3<&2 4>&0 2>&1
        kill -0 "-$$" || exit 125
        (
            TERM=xterm-256color PAGER="${PAGER:-cat}" /bin/sh /dev/fd/3 4>&-
            printf '%03d' "$?" >&4
        ) </dev/null &
        exec 3<&- 4>&- 1>&- 2>&-
        trap '' TERM
        IFS= read -r unused
        kill -TERM "-$$"
        /bin/sleep 0.5
        kill -KILL "-$$"
        """#
}
