import XCTest
@testable import WhoAskedCore

private let node = "/Users/me/.nvm/versions/node/v24.14.0/bin/node"

/// Same shape as the lines macOS logged for a real dialog.
private func line(_ message: String, tccd: Int = 694, from path: String = "/System/Library/PrivateFrameworks/TCC.framework/Support/tccd") -> String {
    let json: [String: Any] = ["eventMessage": message, "processID": tccd, "processImagePath": path, "timestamp": "2026-12-30 08:39:04.392074+0530"]
    return String(decoding: try! JSONSerialization.data(withJSONObject: json), as: UTF8.self)
}
private func attribution(_ id: String = "54235.22") -> String {
    "AUTHREQ_ATTRIBUTION: msgID=\(id), attribution={responsible={TCCDProcess: identifier=node, pid=57791, auid=501, euid=501, responsible_path=\(node), binary_path=\(node)}, accessing={TCCDProcess: identifier=node, pid=57834, auid=501, euid=501, binary_path=\(node)}, requesting={TCCDProcess: identifier=com.apple.sandboxd, pid=54235, auid=0, euid=0, binary_path=/usr/libexec/sandboxd}, },"
}
private func prompting(_ id: String = "54235.22", _ service: String = "kTCCServiceSystemPolicyRemovableVolumes") -> String {
    "AUTHREQ_PROMPTING: msgID=\(id), service=\(service), subject=Sub:{\(node)}Resp:{TCCDProcess: identifier=node, pid=57791, auid=501, euid=501, responsible_path=\(node), binary_path=\(node)},"
}
private let firebase = ProcessSnapshot(pid: 57834, parent: 57791, path: node,
    arguments: ["node", "/Users/me/.npm/_npx/ba4f/node_modules/.bin/firebase", "mcp"], folder: "/")
private let claudeChain = [
    firebase,
    ProcessSnapshot(pid: 57791, parent: 57790, path: node, arguments: ["npm exec firebase-tools@latest mcp"], folder: "/"),
    ProcessSnapshot(pid: 57790, parent: 57262, path: "/Applications/Claude.app/Contents/Helpers/disclaimer"),
    ProcessSnapshot(pid: 57262, parent: 1, path: "/Applications/Claude.app/Contents/MacOS/Claude"),
]
private func request(_ chain: [ProcessSnapshot], _ service: String = "kTCCServiceSystemPolicyRemovableVolumes") -> PermissionRequest {
    PermissionRequest(service: service, date: Date(), responsible: LoggedProcess(identifier: "node", pid: 57791, path: node),
                      accessing: LoggedProcess(identifier: "node", pid: 57834, path: node), chain: chain)
}
private func explain(_ chain: [ProcessSnapshot], _ service: String = "kTCCServiceSystemPolicyRemovableVolumes") -> Explanation {
    Explainer.explain(request(chain, service), volumes: [Volume(name: "CAMERA", isNetwork: false), Volume(name: "NAS", isNetwork: true)], home: "/Users/me")
}

final class LogTests: XCTestCase {
    func testReadsRealAttribution() {
        let p = { LoggedProcess(identifier: "node", pid: $0, path: node) }
        XCTAssertEqual(TCCLogParser.parse(line: line(attribution())), .attribution(key: "694/54235.22", responsible: p(57791), accessing: p(57834)))
    }
    func testReadsRealPrompt() {
        guard case let .prompting(key, service, responsible, date)? = TCCLogParser.parse(line: line(prompting())) else { return XCTFail() }
        XCTAssertEqual(key, "694/54235.22")
        XCTAssertEqual(service, "kTCCServiceSystemPolicyRemovableVolumes")
        XCTAssertEqual(responsible?.pid, 57791)
        XCTAssertEqual(date.timeIntervalSince1970, 1_798_600_144.392, accuracy: 0.01)
    }
    func testAttributionWithoutResponsible() {
        let m = "AUTHREQ_ATTRIBUTION: msgID=1.2, attribution={accessing={TCCDProcess: identifier=us.zoom.xos, pid=9, auid=501, euid=501, binary_path=/Applications/zoom.us.app/Contents/MacOS/zoom.us}, },"
        XCTAssertEqual(TCCLogParser.parse(line: line(m)), .attribution(key: "694/1.2", responsible: nil,
            accessing: LoggedProcess(identifier: "us.zoom.xos", pid: 9, path: "/Applications/zoom.us.app/Contents/MacOS/zoom.us")))
    }
    func testIgnoresLookAlikeMessagesFromOtherPrograms() {
        XCTAssertNil(TCCLogParser.parse(line: line(prompting(), from: "/tmp/tccd")))
    }
    func testIgnoresOtherLines() {
        for s in ["", "Filtering the log data using ...", "{\"count\":0,\"finished\":1}", "{broken", line("AUTHREQ_RESULT: msgID=1.1, authValue=0")] {
            XCTAssertNil(TCCLogParser.parse(line: s))
        }
    }
}

final class TrackerTests: XCTestCase {
    private func feed(_ t: RequestTracker, _ lines: [String]) -> [PermissionRequest] {
        lines.compactMap(TCCLogParser.parse).compactMap(t.handle)
    }
    func testUsesTheProcessThatTouchedTheFile() {
        let got = feed(RequestTracker { $0 == 57834 ? claudeChain : [] }, [line(attribution()), line(prompting())])
        XCTAssertEqual(got.count, 1)
        XCTAssertEqual(got.first?.chain, claudeChain)
    }
    func testKeepsDetailsWhenProcessExitsBeforeDialog() {
        var alive = true
        let t = RequestTracker { _ in alive ? claudeChain : [] }
        _ = feed(t, [line(attribution())])
        alive = false
        XCTAssertEqual(feed(t, [line(prompting())]).first?.chain, claudeChain)
    }
    func testReusedProcessIDIsNotTrusted() {
        let stranger = [ProcessSnapshot(pid: 57834, parent: 1, path: "/usr/bin/something-else", arguments: ["something-else"])]
        XCTAssertEqual(feed(RequestTracker { _ in stranger }, [line(attribution()), line(prompting())]).first?.chain, [])
    }
    func testSameMessageIDFromTwoDaemonsStaysSeparate() {
        let other = attribution().replacingOccurrences(of: "57834", with: "11")
        let got = feed(RequestTracker { _ in [] }, [line(attribution(), tccd: 694), line(other, tccd: 429), line(prompting(), tccd: 694)])
        XCTAssertEqual(got.first?.accessing?.pid, 57834)
    }
    func testPromptWithoutAttributionStillReported() {
        XCTAssertEqual(feed(RequestTracker { _ in [] }, [line(prompting())]).first?.responsible?.pid, 57791)
    }
}

final class ExplainTests: XCTestCase {
    func testToolStartedByAnApp() {
        let e = explain(claudeChain)
        XCTAssertEqual(e.startedBy, "Claude (app)")
        XCTAssertEqual(e.running, "firebase, an AI tool connector (MCP), using node")
        XCTAssertEqual(e.command, "node ~/.npm/_npx/ba4f/node_modules/.bin/firebase mcp")
        XCTAssertEqual(e.wants, "Files on a removable volume")
        XCTAssertEqual(e.connected, ["CAMERA"])
        XCTAssertEqual(e.likelyWhy, "Firebase looks for app projects when it starts. It started at the top of your disk, so that search can reach connected volumes.")
    }
    func testExitedProcessSaysSo() {
        let e = explain([])
        XCTAssertTrue(e.running.hasPrefix("node (it had already closed"))
        XCTAssertTrue(e.startedBy.hasPrefix("Unknown"))
        XCTAssertNil(e.command); XCTAssertNil(e.likelyWhy)
    }
    func testAppAskingForItself() {
        let zoom = ProcessSnapshot(pid: 9, parent: 1, path: "/Applications/zoom.us.app/Contents/MacOS/zoom.us", arguments: ["zoom.us"], folder: "/")
        let e = explain([zoom], "kTCCServiceCamera")
        XCTAssertEqual(e.startedBy, "zoom.us (the app itself)")
        XCTAssertEqual(e.wants, "The camera")
        XCTAssertEqual(e.connected, [])
        XCTAssertNil(e.likelyWhy)
    }
    func testBackgroundService() {
        let p = ProcessSnapshot(pid: 5, parent: 1, path: "/opt/homebrew/bin/syncer", arguments: ["syncer"])
        XCTAssertEqual(Explainer.explain(request([p]), serviceLabel: { $0 == 5 ? "local.syncer" : nil }).startedBy, "Background service: local.syncer")
        XCTAssertTrue(explain([p]).startedBy.hasPrefix("Unknown"))
    }
    func testReasonNeedsEvidence() {
        let p = { (args: [String], folder: String?) in ProcessSnapshot(pid: 1, parent: 1, path: "/usr/bin/tool", arguments: ["tool"] + args, folder: folder) }
        let removable = "kTCCServiceSystemPolicyRemovableVolumes", documents = "kTCCServiceSystemPolicyDocumentsFolder"
        XCTAssertEqual(Explainer.reason(p(["/Volumes/USB/a"], "/tmp"), service: removable, home: "/Users/me"), "Its command points at /Volumes/USB/a.")
        XCTAssertEqual(Explainer.reason(p([], "/Users/me/Documents/x"), service: documents, home: "/Users/me"), "It is working in ~/Documents/x.")
        XCTAssertNotNil(Explainer.reason(p([], "/Users/me"), service: documents, home: "/Users/me"))
        XCTAssertNil(Explainer.reason(p([], "/Users/me"), service: removable, home: "/Users/me"))
        XCTAssertNil(Explainer.reason(p([], "/Users/me/code"), service: documents, home: "/Users/me"))
        XCTAssertNil(Explainer.reason(p([], "/Users/me/DocumentsOld"), service: documents, home: "/Users/me"))
    }
    func testScriptNames() {
        let name = { Explainer.scriptName(ProcessSnapshot(pid: 1, parent: 1, path: node, arguments: ["node"] + $0)) }
        XCTAssertEqual(name(["/x/node_modules/@acme/tool/dist/index.js"]), "@acme/tool")
        XCTAssertEqual(name(["/Users/me/code/photo-sync/src/main.py"]), "photo-sync")
        XCTAssertEqual(name(["--inspect", "build.js"]), "build")
        XCTAssertEqual(name(["-e", "doThing()"]), "a one-off script")
        XCTAssertNil(name([]))
        XCTAssertTrue(Explainer.isInterpreter("/usr/bin/python3.12")); XCTAssertFalse(Explainer.isInterpreter("/usr/bin/nodemon"))
    }
    func testUnknownServiceIsReadable() { XCTAssertEqual(Explainer.wants("kTCCServiceVoiceBanking"), "Voice Banking") }

    func testSecretsAreHidden() {
        let cases: [([String], String)] = [
            (["--token", "abc"], "--token [hidden]"), (["--api-key=abc"], "--api-key=[hidden]"),
            (["DB_PASSWORD=hunter2"], "DB_PASSWORD=[hidden]"), (["postgres://bob:pw@host/db"], "postgres://bob:[hidden]@host/db"),
            (["Authorization: Bearer abc.def"], "Authorization: [hidden]"), (["sk-" + "test-abcdefghij1234567890"], "[hidden]"),
            (["0123456789abcdef0123456789abcdef"], "[hidden]"),
            (["--token", "--verbose"], "--token --verbose"),
            (["tool login --token abc123 --fast"], "tool login --token [hidden] --fast"),
        ]
        for (input, expected) in cases { XCTAssertEqual(Explainer.redact(input).joined(separator: " "), expected) }
        XCTAssertEqual(Explainer.redact(["/Users/me/.npm/_npx/ba4f1959e38407b5/node_modules/.bin/firebase", "mcp", "--dir", "."]).joined(separator: " "),
                       "/Users/me/.npm/_npx/ba4f1959e38407b5/node_modules/.bin/firebase mcp --dir .")
    }
    func testCopiedTextMarksTheGuess() { XCTAssertTrue(explain([]).plainText.contains("Likely why (a guess): Unknown")) }
}

final class SystemTests: XCTestCase {
    func testLooksUpThisProcess() {
        let chain = ProcessLookup.chain(from: getpid())
        XCTAssertEqual(chain.first?.pid, getpid())
        XCTAssertEqual(chain.first?.arguments, CommandLine.arguments)
        XCTAssertEqual(chain.first?.folder, FileManager.default.currentDirectoryPath)
        XCTAssertGreaterThan(chain.count, 1)
        XCTAssertLessThan(abs(chain[0].started!.timeIntervalSinceNow), 600)
    }
    func testMissingProcess() { XCTAssertEqual(ProcessLookup.chain(from: 999_999), []) }
    func testEnvironmentIsNotRead() {
        let raw: [UInt8] = [2, 0, 0, 0] + Array("/bin/x\0\0\0x\0hello\0SECRET=1\0".utf8)
        XCTAssertEqual(ProcessLookup.parseArguments(raw), ["x", "hello"])
    }
}

final class PlacementTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080), size = CGSize(width: 440, height: 300)
    func testNeverCoversTheDialog() {
        for x in stride(from: CGFloat(0), through: 1660, by: 83) {
            for y in stride(from: CGFloat(0), through: 880, by: 110) {
                let dialog = CGRect(x: x, y: y, width: 260, height: 200)
                let f = Placement.frame(size: size, beside: dialog, in: screen)
                XCTAssertFalse(f.intersects(dialog)); XCTAssertTrue(screen.contains(f))
            }
        }
    }
    func testMeasuredDialogIsNotCovered() {
        // Window measured on macOS 27.2. The dialog you can see is 260 wide, centred in it.
        let window = CGRect(x: 755, y: 605, width: 410, height: 358), visible = CGRect(x: 830, y: 688, width: 260, height: 192)
        let f = Placement.frame(size: size, beside: Placement.visiblePart(of: window, hasMargin: true), in: screen)
        XCTAssertFalse(f.intersects(visible))
        XCTAssertLessThan(f.minX - visible.maxX, 40)
        XCTAssertEqual(Placement.visiblePart(of: window, hasMargin: false), window)
        XCTAssertEqual(Placement.visiblePart(of: visible, hasMargin: true), visible)
    }
    func testTinyScreenStillDoesNotCover() {
        let dialog = CGRect(x: 100, y: 100, width: 260, height: 200)
        XCTAssertFalse(Placement.frame(size: size, beside: dialog, in: CGRect(x: 0, y: 0, width: 400, height: 350)).intersects(dialog))
    }
}
