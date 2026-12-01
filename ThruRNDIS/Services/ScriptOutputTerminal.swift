/*
Copyright (C) 2026 Afcoo.
*/

import Darwin
import Foundation

/// A per-session output terminal. The script keeps /dev/null as its standard input.
@MainActor
final class ScriptOutputTerminal {
    private let master: FileHandle
    // Keep the slave available from launch until the final drain, including gaps between writers.
    let slave: FileHandle
    private let reader: DispatchSourceRead
    private let receive: (Data) -> Void
    private var buffer = [UInt8](repeating: 0, count: 16 * 1024)

    init(size: winsize, receive: @escaping (Data) -> Void) throws {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var size = size
        guard openpty(&masterFD, &slaveFD, nil, nil, &size) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let master = FileHandle(fileDescriptor: masterFD, closeOnDealloc: true)
        self.master = master
        slave = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: true)
        guard fcntl(masterFD, F_SETFD, FD_CLOEXEC) != -1,
              fcntl(slaveFD, F_SETFD, FD_CLOEXEC) != -1,
              fcntl(masterFD, F_SETFL, O_NONBLOCK) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        self.receive = receive
        reader = DispatchSource.makeReadSource(fileDescriptor: masterFD, queue: .main)
        reader.setCancelHandler { try? master.close() }
        reader.setEventHandler { [weak self] in self?.drain(upTo: 128 * 1024) }
        reader.activate()
    }

    deinit {
        reader.cancel()
    }

    func resize(_ size: winsize) {
        guard !reader.isCancelled else { return }
        var size = size
        _ = ioctl(master.fileDescriptor, TIOCSWINSZ, &size)
    }

    func finish() {
        // The exit notification can arrive before the last read event.
        drain(upTo: ConsoleOutputState.defaultMaximumBytes)
        reader.cancel()
        try? slave.close()
    }

    private func drain(upTo limit: Int) {
        guard !reader.isCancelled else { return }
        var bytes = Data()
        while bytes.count < limit {
            let capacity = min(buffer.count, limit - bytes.count)
            let count = Darwin.read(master.fileDescriptor, &buffer, capacity)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else {
                if count == 0 || errno != EAGAIN { reader.cancel() }
                break
            }
            bytes.append(contentsOf: buffer.prefix(count))
        }
        if !bytes.isEmpty { receive(bytes) }
    }
}
