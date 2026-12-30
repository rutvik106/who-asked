import Foundation

/// What the window shows. Already redacted, so it is safe to display, copy and save.
public struct Explanation: Codable, Equatable {
    public var startedBy: String
    public var running: String
    public var command: String?
    public var wants: String
    public var connected: [String]
    public var date: Date
    /// A guess. Nil when there is no good clue.
    public var likelyWhy: String?
    public var folder: String?
    /// Outermost first, for example ["Claude", "claude", "npx", "node"].
    public var chain: [String]

    public init(startedBy: String, running: String, command: String?, wants: String, connected: [String],
                date: Date, likelyWhy: String?, folder: String?, chain: [String]) {
        self.startedBy = startedBy; self.running = running; self.command = command; self.wants = wants
        self.connected = connected; self.date = date; self.likelyWhy = likelyWhy; self.folder = folder; self.chain = chain
    }

    public var plainText: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var lines = ["Started by: \(startedBy)", "Running: \(running)"]
        if let command { lines.append("Command: \(command)") }
        lines.append("Wants: \(wants)")
        if !connected.isEmpty { lines.append("Connected: \(connected.joined(separator: ", "))") }
        lines.append("When: \(f.string(from: date))")
        lines.append("Likely why (a guess): \(likelyWhy ?? "Unknown")")
        if let folder { lines.append("Working folder: \(folder)") }
        if chain.count > 1 { lines.append("Launch chain: \(chain.joined(separator: " > "))") }
        return lines.joined(separator: "\n")
    }
}

public enum Explainer {
    public static func explain(_ r: PermissionRequest, volumes: [Volume] = [], home: String = NSHomeDirectory(),
                               serviceLabel: (Int32) -> String? = { _ in nil }) -> Explanation {
        let asker = r.chain.first
        let path = asker?.path ?? r.accessing?.path ?? r.responsible?.path ?? ""
        let connected: [String]
        switch r.service {
        case "kTCCServiceSystemPolicyRemovableVolumes": connected = volumes.filter { !$0.isNetwork }.map(\.name)
        case "kTCCServiceSystemPolicyNetworkVolumes": connected = volumes.filter(\.isNetwork).map(\.name)
        default: connected = []
        }
        return Explanation(
            startedBy: startedBy(r, serviceLabel: serviceLabel),
            running: asker.map(running) ?? "\(name(path)) (it had already closed, so details are limited)",
            command: asker.flatMap { command($0, home: home) },
            wants: wants(r.service), connected: connected, date: r.date,
            likelyWhy: asker.flatMap { reason($0, service: r.service, home: home) },
            folder: asker?.folder.map { short($0, home) },
            chain: r.chain.reversed().map { outerApp($0.path) == nil || $0 == r.chain.first ? name($0.path) : appOrTool($0) })
    }

    // MARK: Started by

    static func startedBy(_ r: PermissionRequest, serviceLabel: (Int32) -> String?) -> String {
        guard let first = r.chain.first, let top = r.chain.last else {
            // Nothing left to trace, but the log still names the program.
            let path = r.responsible?.path ?? r.accessing?.path ?? ""
            return outerApp(path) ?? "Unknown (it closed before it could be traced)"
        }
        if let app = r.chain.reversed().lazy.compactMap({ outerApp($0.path) }).first {
            return outerApp(first.path) == app ? "\(app) (the app itself)" : "\(app) (app)"
        }
        if let label = serviceLabel(top.pid) { return "Background service: \(label)" }
        return "Unknown (the program that started it has closed)"
    }

    /// "/Applications/Claude.app/Contents/Helpers/x" gives "Claude": the outermost app wins.
    static func outerApp(_ path: String) -> String? {
        path.split(separator: "/").first { $0.hasSuffix(".app") }.map { String($0.dropLast(4)) }
    }

    private static func appOrTool(_ p: ProcessSnapshot) -> String {
        let app = outerApp(p.path)!, tool = name(p.path)
        return app == tool ? app : "\(app) (\(tool))"
    }

    // MARK: Running

    private static let interpreters = ["node", "deno", "bun", "python", "ruby", "perl", "php", "java", "osascript", "bash", "zsh", "sh", "fish"]
    private static let genericNames: Set = ["index", "main", "cli", "server", "app", "start", "run", "__main__", "mcp"]
    private static let genericFolders: Set = ["bin", "lib", "dist", "build", "src", "out", "server", ".bin"]

    static func name(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        return last.isEmpty ? "Unknown" : last
    }

    static func isInterpreter(_ path: String) -> Bool {
        let n = name(path).lowercased()
        return interpreters.contains { n == $0 || (n.hasPrefix($0) && n.dropFirst($0.count).allSatisfy { $0.isNumber || $0 == "." }) }
    }

    static func running(_ p: ProcessSnapshot) -> String {
        let tool = name(p.path)
        guard isInterpreter(p.path) else { return isMCP(p) ? "\(tool), an AI tool connector (MCP)" : tool }
        guard let script = scriptName(p) else { return "\(tool) (no script named)" }
        return isMCP(p) ? "\(script), an AI tool connector (MCP), using \(tool)" : "\(script), using \(tool)"
    }

    static func isMCP(_ p: ProcessSnapshot) -> Bool {
        p.arguments.dropFirst().contains { a in
            let n = name(a).lowercased()
            return n == "mcp" || n.contains("mcp-server") || n.contains("server-mcp") || n.contains("-mcp") || n.hasPrefix("mcp-")
        }
    }

    static func scriptName(_ p: ProcessSnapshot) -> String? {
        let args = Array(p.arguments.dropFirst())
        for (i, a) in args.enumerated() {
            if ["-e", "-c", "--eval", "-p"].contains(a) { return "a one-off script" }
            if ["-m", "-jar"].contains(a) { return i + 1 < args.count ? name(args[i + 1]) : nil }
            if a.hasPrefix("-") { continue }
            return friendly(a)
        }
        return nil
    }

    private static func friendly(_ script: String) -> String {
        var parts = script.split(separator: "/").map(String.init)
        guard let file = parts.popLast() else { return script }
        let base = file.replacingOccurrences(of: #"\.(c|m)?(js|ts|py|rb|pl|php|sh)$"#, with: "", options: .regularExpression)
        guard genericNames.contains(base) else { return base }
        // "node_modules/some-tool/dist/index.js" says more as "some-tool" than as "index".
        if let i = parts.lastIndex(of: "node_modules"), i + 1 < parts.count {
            return parts[i + 1].hasPrefix("@") && i + 2 < parts.count ? "\(parts[i + 1])/\(parts[i + 2])" : parts[i + 1]
        }
        return parts.last { !genericFolders.contains($0) } ?? base
    }

    // MARK: Command

    static func command(_ p: ProcessSnapshot, home: String) -> String? {
        guard !p.arguments.isEmpty else { return nil }
        return redact(p.arguments).map { short($0, home) }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func short(_ text: String, _ home: String) -> String {
        if text == home { return "~" }
        return text.replacingOccurrences(of: home + "/", with: "~/")
    }

    private static let secretWord = #"(?i)(token|secret|passw(?:or)?d|pwd|api[-_]?key|access[-_]?key|private[-_]?key|auth(?:orization)?|bearer|credential|cookie|session)"#

    static func redact(_ arguments: [String]) -> [String] {
        var hideNext = false
        return arguments.map { arg in
            if hideNext {
                hideNext = false
                if !arg.hasPrefix("--") { return "[hidden]" }
            }
            if arg.range(of: #"^-{1,2}[\w-]+$"#, options: .regularExpression) != nil,
               arg.range(of: secretWord, options: .regularExpression) != nil {
                hideNext = true
                return arg
            }
            var s = arg
            // name=value and "Name: value"
            s = s.replacingOccurrences(of: secretWord + #"([\w-]*\s*[=:]\s*).+"#, with: "$1$2[hidden]", options: .regularExpression)
            // "--token abc" inside one longer argument, such as sh -c "..."
            s = s.replacingOccurrences(of: #"(--?[\w-]*"# + secretWord + #"[\w-]*\s+)(?!-)\S+"#, with: "$1[hidden]", options: .regularExpression)
            // scheme://user:password@host
            s = s.replacingOccurrences(of: #"(\w+://[^/\s:@]*):[^@\s/]+@"#, with: "$1:[hidden]@", options: .regularExpression)
            // Known key shapes, and long random-looking strings
            s = s.replacingOccurrences(of: #"\b(sk|pk|rk|ghp|gho|ghs|github_pat|xox[abprs]|AKIA|AIza|ya29|eyJ)[-_.A-Za-z0-9]{12,}"#, with: "[hidden]", options: .regularExpression)
            s = s.replacingOccurrences(of: #"(?<![\w/.-])(?=[A-Za-z0-9+_=-]*[0-9])(?=[A-Za-z0-9+_=-]*[A-Za-z])[A-Za-z0-9+_=-]{32,}(?![\w/.-])"#, with: "[hidden]", options: .regularExpression)
            return s
        }
    }

    // MARK: Wants

    private static let services: [String: String] = [
        "SystemPolicyRemovableVolumes": "Files on a removable volume",
        "SystemPolicyNetworkVolumes": "Files on a network volume",
        "SystemPolicyDesktopFolder": "Files in your Desktop folder",
        "SystemPolicyDocumentsFolder": "Files in your Documents folder",
        "SystemPolicyDownloadsFolder": "Files in your Downloads folder",
        "SystemPolicyAppData": "Data that belongs to other apps",
        "SystemPolicyAppDataDetailed": "Data that belongs to other apps",
        "SystemPolicyAppBundles": "To change or delete other apps",
        "SystemPolicyAllFiles": "All files on this Mac",
        "SystemPolicySysAdminFiles": "Files used to administer this Mac",
        "SystemPolicyDeveloperFiles": "Developer files",
        "FileProviderDomain": "Files in a cloud storage folder",
        "Ubiquity": "Your iCloud files",
        "Camera": "The camera", "Microphone": "The microphone",
        "AudioCapture": "To record audio from other apps",
        "ScreenCapture": "To record the screen", "RemoteDesktop": "To control this Mac remotely",
        "Accessibility": "To control this Mac (Accessibility)",
        "ListenEvent": "To see what you type (Input Monitoring)",
        "PostEvent": "To send keystrokes and clicks",
        "AppleEvents": "To control another app",
        "AddressBook": "Your contacts", "ContactsFull": "Your contacts", "ContactsLimited": "Some of your contacts",
        "Calendar": "Your calendars", "Reminders": "Your reminders",
        "Photos": "Your photos", "PhotosAdd": "To add to your photos", "MediaLibrary": "Your music and media library",
        "SpeechRecognition": "Speech recognition", "Siri": "Siri", "Motion": "Motion and fitness data",
        "BluetoothAlways": "Bluetooth", "BluetoothPeripheral": "Bluetooth", "BluetoothWhileInUse": "Bluetooth",
        "Pasteboard": "The clipboard", "FocusStatus": "Your Focus status",
        "UserTracking": "To track you across apps and websites", "DeveloperTool": "To run unverified software",
    ]

    static func wants(_ service: String) -> String {
        let key = service.replacingOccurrences(of: "kTCCService", with: "")
        if let known = services[key] { return known }
        return key.replacingOccurrences(of: #"(?<=[a-z])(?=[A-Z])"#, with: " ", options: .regularExpression)
    }

    // MARK: Likely why

    /// Only speaks up when the command or working folder points at the protected place.
    static func reason(_ p: ProcessSnapshot, service: String, home: String) -> String? {
        let key = service.replacingOccurrences(of: "kTCCService", with: "")
        let area: String, searchedFromHome: Bool
        switch key {
        case "SystemPolicyRemovableVolumes", "SystemPolicyNetworkVolumes": (area, searchedFromHome) = ("/Volumes", false)
        case "SystemPolicyDesktopFolder": (area, searchedFromHome) = (home + "/Desktop", true)
        case "SystemPolicyDocumentsFolder": (area, searchedFromHome) = (home + "/Documents", true)
        case "SystemPolicyDownloadsFolder": (area, searchedFromHome) = (home + "/Downloads", true)
        default: return nil
        }
        func inside(_ s: String) -> Bool { s == area || s.hasPrefix(area + "/") }

        if let f = p.folder, inside(f) { return "It is working in \(short(f, home))." }
        for arg in redact(Array(p.arguments.dropFirst())) {
            let value = arg.contains("=") ? String(arg.split(separator: "=", maxSplits: 1).last ?? "") : arg
            if inside(value) { return "Its command points at \(short(value, home))." }
        }
        guard let f = p.folder, f == "/" || (f == home && searchedFromHome) else { return nil }
        let place = f == "/" ? "the top of your disk" : "your home folder"
        let reach = area == "/Volumes" ? "connected volumes" : short(area, home)
        if scriptName(p) == "firebase", isMCP(p) {
            return "Firebase looks for app projects when it starts. It started at \(place), so that search can reach \(reach)."
        }
        return "It is running from \(place), so any file search it does can reach \(reach)."
    }
}
