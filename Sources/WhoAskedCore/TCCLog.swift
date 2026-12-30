import Foundation

/// A process as macOS's privacy log describes it.
public struct LoggedProcess: Equatable {
    public let identifier: String
    public let pid: Int32
    public let path: String
    public init(identifier: String, pid: Int32, path: String) {
        self.identifier = identifier; self.pid = pid; self.path = path
    }
}

public enum TCCEvent: Equatable {
    /// Who is behind a permission check. Logged a few milliseconds before any dialog.
    case attribution(key: String, responsible: LoggedProcess?, accessing: LoggedProcess?)
    /// macOS is about to show a dialog.
    case prompting(key: String, service: String, responsible: LoggedProcess?, date: Date)
}

public enum TCCLogParser {
    public static let predicate = """
        process == "tccd" AND subsystem == "com.apple.TCC" AND (eventMessage BEGINSWITH "AUTHREQ_ATTRIBUTION" \
        OR eventMessage BEGINSWITH "AUTHREQ_PROMPTING")
        """

    /// Any program can write look-alike messages to the log, so only believe the real macOS daemon.
    /// /System is read-only, so nothing else can run from this path.
    static let daemon = "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd"

    /// Parses one line of `log stream --style ndjson`. Returns nil for anything else.
    public static func parse(line: String) -> TCCEvent? {
        guard line.hasPrefix("{"),
              let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              json["processImagePath"] as? String == daemon,
              let message = json["eventMessage"] as? String,
              let msgID = firstMatch(#"msgID=([0-9.]+)"#, in: message)?.first
        else { return nil }
        // Two tccd daemons run at once (system and user) and can use the same msgID.
        let key = "\((json["processID"] as? NSNumber)?.intValue ?? 0)/\(msgID)"

        if message.hasPrefix("AUTHREQ_ATTRIBUTION") {
            return .attribution(key: key,
                                responsible: process(after: "responsible=", in: message),
                                accessing: process(after: "accessing=", in: message))
        }
        if message.hasPrefix("AUTHREQ_PROMPTING"),
           let service = firstMatch(#"service=(kTCCService\w+)"#, in: message)?.first {
            return .prompting(key: key, service: service,
                              responsible: process(after: "Resp:", in: message),
                              date: (json["timestamp"] as? String).flatMap(date) ?? Date())
        }
        return nil
    }

    private static func process(after label: String, in message: String) -> LoggedProcess? {
        let pattern = NSRegularExpression.escapedPattern(for: label)
            + #"\{TCCDProcess: identifier=(.*?), pid=(\d+),.*?binary_path=(.*?)\}"#
        guard let m = firstMatch(pattern, in: message), m.count == 3, let pid = Int32(m[1]) else { return nil }
        return LoggedProcess(identifier: m[0], pid: pid, path: m[2])
    }

    static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: text).map { String(text[$0]) } }
    }

    private static func date(_ text: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return f.date(from: text)
    }
}

public struct PermissionRequest {
    public let service: String
    public let date: Date
    public let responsible: LoggedProcess?
    public let accessing: LoggedProcess?
    /// The asking process first, then its parent, and so on. Empty if it had already exited.
    public let chain: [ProcessSnapshot]
    public init(service: String, date: Date, responsible: LoggedProcess?, accessing: LoggedProcess?, chain: [ProcessSnapshot]) {
        self.service = service; self.date = date; self.responsible = responsible
        self.accessing = accessing; self.chain = chain
    }
}

/// Joins the "who" line to the "showing a dialog" line that follows it.
public final class RequestTracker {
    private struct Pending { let responsible: LoggedProcess?; let accessing: LoggedProcess?; let chain: [ProcessSnapshot] }
    private var pending: [String: Pending] = [:]
    private var order: [String] = []
    private let lookup: (Int32) -> [ProcessSnapshot]
    private let limit = 200

    public init(lookup: @escaping (Int32) -> [ProcessSnapshot] = ProcessLookup.chain) { self.lookup = lookup }

    public func handle(_ event: TCCEvent) -> PermissionRequest? {
        switch event {
        case let .attribution(key, responsible, accessing):
            // Look the process up now: it may be gone by the time a dialog is on screen.
            let chain = verifiedChain(accessing ?? responsible)
            if pending.updateValue(Pending(responsible: responsible, accessing: accessing, chain: chain), forKey: key) == nil {
                order.append(key)
            }
            if order.count > limit { pending[order.removeFirst()] = nil }
            return nil
        case let .prompting(key, service, responsible, date):
            let known = pending[key]
            let who = known?.responsible ?? responsible
            var chain = known?.chain ?? []
            if chain.isEmpty { chain = verifiedChain(who) }
            return PermissionRequest(service: service, date: date, responsible: who,
                                     accessing: known?.accessing ?? who, chain: chain)
        }
    }

    /// Process IDs get reused, so only trust a lookup that matches the path in the log.
    private func verifiedChain(_ process: LoggedProcess?) -> [ProcessSnapshot] {
        guard let process else { return [] }
        let chain = lookup(process.pid)
        return chain.first?.path == process.path ? chain : []
    }
}
