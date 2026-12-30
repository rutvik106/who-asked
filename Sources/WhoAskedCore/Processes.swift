import Darwin
import Foundation

public struct ProcessSnapshot: Equatable {
    public let pid: Int32
    public let parent: Int32
    public let path: String
    public let arguments: [String]
    public let folder: String?
    public let started: Date?
    public init(pid: Int32, parent: Int32, path: String, arguments: [String] = [], folder: String? = nil, started: Date? = nil) {
        self.pid = pid; self.parent = parent; self.path = path
        self.arguments = arguments; self.folder = folder; self.started = started
    }
}

/// Reads process details from the kernel. Opens no files, so it can never raise a privacy dialog itself.
public enum ProcessLookup {
    public static func chain(from pid: Int32) -> [ProcessSnapshot] {
        var result: [ProcessSnapshot] = []
        var next = pid
        while next > 1, result.count < 30, let p = snapshot(next) {
            // A parent can't be younger than its child: that would be a reused process ID.
            if let child = result.last?.started, let parent = p.started, parent > child { break }
            result.append(p)
            next = p.parent
        }
        return result
    }

    public static func snapshot(_ pid: Int32) -> ProcessSnapshot? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return ProcessSnapshot(
            pid: pid, parent: info.kp_eproc.e_ppid, path: path(pid) ?? "", arguments: arguments(pid), folder: folder(pid),
            started: Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000))
    }

    public static func path(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    private static func folder(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let text = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return text.isEmpty ? nil : text
    }

    private static func arguments(_ pid: Int32) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0, size > 4 else { return [] }
        return parseArguments(Array(data.prefix(size)))
    }

    /// Layout: argument count, executable path, zero padding, then the arguments. The environment
    /// variables that follow are deliberately not read, because they often hold secrets.
    static func parseArguments(_ data: [UInt8]) -> [String] {
        guard data.count > 4 else { return [] }
        let count = Int(data[0]) | Int(data[1]) << 8 | Int(data[2]) << 16 | Int(data[3]) << 24
        var i = 4
        while i < data.count, data[i] != 0 { i += 1 }
        while i < data.count, data[i] == 0 { i += 1 }
        var result: [String] = []
        while result.count < count, i < data.count {
            let start = i
            while i < data.count, data[i] != 0 { i += 1 }
            result.append(String(decoding: data[start..<i], as: UTF8.self))
            i += 1
        }
        return result
    }
}

public struct Volume: Equatable {
    public let name: String
    public let isNetwork: Bool
    public init(name: String, isNetwork: Bool) { self.name = name; self.isNetwork = isNetwork }

    /// Volumes a person can see in Finder, from the mount table. Does not touch the volumes.
    public static func connected() -> [Volume] {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        guard count > 0, let list else { return [] }
        defer { free(list) }
        return (0..<Int(count)).compactMap { i in
            var fs = list[i]
            guard fs.f_flags & UInt32(MNT_DONTBROWSE) == 0 else { return nil }
            let mount = withUnsafeBytes(of: &fs.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            guard mount.hasPrefix("/Volumes/") else { return nil }
            return Volume(name: String(mount.dropFirst("/Volumes/".count)), isNetwork: fs.f_flags & UInt32(MNT_LOCAL) == 0)
        }
    }
}
