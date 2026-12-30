import Foundation
import WhoAskedCore

/// Past requests, already redacted, in a file only this user can read.
final class History {
    private(set) var items: [Explanation] = []
    private let file: URL
    private let limit = 50

    init() {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WhoAsked")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        file = folder.appendingPathComponent("history.json")
        if let data = try? Data(contentsOf: file) { items = (try? JSONDecoder().decode([Explanation].self, from: data)) ?? [] }
    }

    func add(_ e: Explanation) {
        items = Array(([e] + items).prefix(limit))
        save()
    }

    func clear() { items = []; save() }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
