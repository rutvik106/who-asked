import AppKit
import WhoAskedCore

/// A macOS permission dialog on screen, in AppKit coordinates.
struct Dialog: Equatable { let id: CGWindowID; let frame: CGRect }

enum Dialogs {
    /// Programs that draw permission dialogs. Matched by path, because window owner names are translated.
    private static let owners = ["/UserNotificationCenter.app/", "/universalAccessAuthWarn.app/"]

    /// Dialogs already open when the helper started belong to requests it never saw.
    private static let olderThanHelper = Set(list().map(\.id))
    static func rememberExisting() { _ = olderThanHelper }

    static func onScreen() -> [Dialog] { list().filter { !olderThanHelper.contains($0.id) } }

    private static func list() -> [Dialog] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return list.compactMap { w in
            guard let pid = w[kCGWindowOwnerPID as String] as? Int32, let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: bounds),
                  r.width > 100, r.height > 60,
                  let path = ProcessLookup.path(pid), owners.contains(where: path.contains) else { return nil }
            var hasMargin = false
            if #available(macOS 27, *) { hasMargin = true }
            let frame = CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
            return Dialog(id: id, frame: Placement.visiblePart(of: frame, hasMargin: hasMargin))
        }.sorted { $0.id > $1.id }
    }
}
