import Foundation
import WhoAskedCore

/// Follows macOS's privacy log and reports each dialog as it is about to appear.
final class LogStream {
    private let queue = DispatchQueue(label: "local.who-asked.log")
    private let tracker = RequestTracker()
    private let executable: String
    private let onRequest: (PermissionRequest) -> Void
    private let onWorking: (Bool) -> Void
    private var process: Process?
    private var buffer = Data()
    private var stopped = false

    /// `onWorking` reports whether the log can be read. macOS only lets admin accounts follow it.
    init(executable: String = "/usr/bin/log", onRequest: @escaping (PermissionRequest) -> Void, onWorking: @escaping (Bool) -> Void) {
        self.executable = executable; self.onRequest = onRequest; self.onWorking = onWorking
    }

    func start() { queue.async { self.launch() } }

    func stop() {
        queue.sync { stopped = true; process?.terminate() }
    }

    private func launch() {
        guard !stopped else { return }
        buffer.removeAll()
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = ["stream", "--style", "ndjson", "--predicate", TCCLogParser.predicate]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            self?.queue.async { self?.receive(data) }
        }
        p.terminationHandler = { [weak self] _ in
            // The log service can restart. Pause first so a persistent failure doesn't spin.
            self?.queue.async { if self?.stopped == false { self?.onWorking(false) } }
            self?.queue.asyncAfter(deadline: .now() + 5) { self?.launch() }
        }
        do { try p.run(); process = p } catch {
            onWorking(false)
            queue.asyncAfter(deadline: .now() + 30) { self.launch() }
        }
    }

    private func receive(_ data: Data) {
        onWorking(true)
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...end)
            if let event = TCCLogParser.parse(line: line), let request = tracker.handle(event) { onRequest(request) }
        }
    }
}

enum Launchd {
    /// The background service that owns a process, such as "homebrew.mxcl.mysql".
    static func label(for pid: Int32) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["list"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        for line in text.split(separator: "\n") {
            let columns = line.split(separator: "\t", maxSplits: 2)
            if columns.count == 3, Int32(columns[0]) == pid { return String(columns[2]) }
        }
        return nil
    }
}
