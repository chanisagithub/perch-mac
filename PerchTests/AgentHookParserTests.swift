import Foundation
import XCTest
import os
@testable import Perch

final class AgentHookParserTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    func testHTTPRequestParsingAndBounds() {
        let body = #"{"session_id":"s1","hook_event_name":"Stop","project":"perch_mac"}"#
        let raw = "POST /event HTTP/1.1\r\nHost: 127.0.0.1:9999\r\nAuthorization: Bearer secret123\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"

        // Partial chunk -> incomplete
        let partial = Data(raw.utf8.prefix(raw.utf8.count - 5))
        XCTAssertEqual(AgentHookParser.parseHTTPRequest(from: partial), .incomplete)

        // Complete request
        guard case let .complete(req) = AgentHookParser.parseHTTPRequest(from: Data(raw.utf8)) else {
            return XCTFail("Expected complete HTTP request")
        }
        XCTAssertEqual(req.method, "POST")
        XCTAssertEqual(req.path, "/event")
        XCTAssertEqual(req.body, Data(body.utf8))
        XCTAssertTrue(AgentHookParser.isAuthorized(headers: req.headers, expectedToken: "secret123"))
        XCTAssertFalse(AgentHookParser.isAuthorized(headers: req.headers, expectedToken: "wrong"))
        XCTAssertFalse(AgentHookParser.isAuthorized(headers: [:], expectedToken: "secret123"))

        // Oversized payload rejected immediately
        let oversized = Data(repeating: 0x41, count: AgentHookParser.maxRequestBytes + 1)
        XCTAssertEqual(AgentHookParser.parseHTTPRequest(from: oversized), .payloadTooLarge)
    }

    func testClaudeAndCodexPayloadParsingStripsPromptsAndExtractsFolderBasename() {
        let promptPayload = """
        {
          "agent": "claude",
          "session_id": "sess-001",
          "hook_event_name": "UserPromptSubmit",
          "cwd": "/Users/chanisa/Developer/My Portfolio/Mac Apps/perch_mac",
          "prompt": "SECRET USER PROMPT THAT MUST NEVER BE STORED",
          "tool_input": {"command": "rm -rf /secret"}
        }
        """
        let working = AgentHookParser.parseHookPayload(Data(promptPayload.utf8))
        XCTAssertEqual(
            working,
            AgentHookEvent(agent: .claudeCode, sessionID: "sess-001", projectName: "perch_mac", transition: .working)
        )

        let permPayload = """
        {
          "agent": "claude",
          "session_id": "sess-001",
          "hook_event_name": "PermissionRequest",
          "cwd": "/Users/chanisa/Developer/My Portfolio/Mac Apps/perch_mac",
          "tool_name": "Bash",
          "tool_input": {"command": "git push"}
        }
        """
        XCTAssertEqual(
            AgentHookParser.parseHookPayload(Data(permPayload.utf8))?.transition,
            .needsInput
        )

        let notifInput = """
        {
          "agent": "claude",
          "session_id": "sess-001",
          "hook_event_name": "Notification",
          "notification_type": "elicitation_dialog",
          "project": "perch_mac"
        }
        """
        XCTAssertEqual(AgentHookParser.parseHookPayload(Data(notifInput.utf8))?.transition, .needsInput)

        let notifIgnored = """
        {
          "agent": "claude",
          "session_id": "sess-001",
          "hook_event_name": "Notification",
          "notification_type": "auth_success",
          "project": "perch_mac"
        }
        """
        XCTAssertNil(AgentHookParser.parseHookPayload(Data(notifIgnored.utf8)))

        let codexStop = """
        {
          "agent": "codex",
          "session_id": "codex-42",
          "hook_event_name": "Stop",
          "cwd": "/Users/chanisa/Developer/NextJs/chani-portfolio",
          "last_assistant_message": "Done editing secret code"
        }
        """
        XCTAssertEqual(
            AgentHookParser.parseHookPayload(Data(codexStop.utf8)),
            AgentHookEvent(agent: .codex, sessionID: "codex-42", projectName: "chani-portfolio", transition: .done)
        )

        let ended = """
        {"agent":"claude","session_id":"sess-001","hook_event_name":"SessionEnd","project":"perch_mac"}
        """
        XCTAssertEqual(AgentHookParser.parseHookPayload(Data(ended.utf8))?.transition, .ended)
    }

    func testMultiSessionTrackerOrderingExpiryAndDismissal() {
        var tracker = AgentSessionTracker(doneRetention: 180, staleRetention: 2700)

        let r1 = tracker.apply(
            AgentHookEvent(agent: .claudeCode, sessionID: "a", projectName: "perch_mac", transition: .working),
            now: baseDate
        )
        XCTAssertEqual(r1.sessions.count, 1)
        XCTAssertFalse(r1.enteredNeedsInput)

        let r2 = tracker.apply(
            AgentHookEvent(agent: .claudeCode, sessionID: "b", projectName: "api-server", transition: .needsInput),
            now: baseDate.addingTimeInterval(5)
        )
        XCTAssertTrue(r2.enteredNeedsInput)
        XCTAssertEqual(r2.sessions.map(\.projectName), ["api-server", "perch_mac"])

        let r3 = tracker.apply(
            AgentHookEvent(agent: .codex, sessionID: "c", projectName: "portfolio", transition: .working),
            now: baseDate.addingTimeInterval(10)
        )
        let r4 = tracker.apply(
            AgentHookEvent(agent: .codex, sessionID: "c", projectName: "portfolio", transition: .done),
            now: baseDate.addingTimeInterval(20)
        )
        XCTAssertTrue(r4.enteredDone)
        XCTAssertEqual(r3.sessions.count, 3)
        // Needs input first, then working, then done.
        XCTAssertEqual(r4.sessions.map(\.status), [.needsInput, .working, .done])
        XCTAssertEqual(r4.sessions.map(\.projectName), ["api-server", "perch_mac", "portfolio"])

        // Done session auto-expires after 180 s (at baseDate + 200).
        let afterDoneExpiry = tracker.pruneExpired(now: baseDate.addingTimeInterval(201))
        XCTAssertEqual(afterDoneExpiry.sessions.map(\.projectName), ["api-server", "perch_mac"])

        // Manual dismiss removes api-server; SessionEnd removes perch_mac -> zero deadlines remaining.
        let afterDismiss = tracker.dismiss(sessionID: "claude:b", now: baseDate.addingTimeInterval(202))
        XCTAssertEqual(afterDismiss.sessions.map(\.projectName), ["perch_mac"])

        let afterEnd = tracker.apply(
            AgentHookEvent(agent: .claudeCode, sessionID: "a", projectName: "perch_mac", transition: .ended),
            now: baseDate.addingTimeInterval(205)
        )
        XCTAssertTrue(afterEnd.sessions.isEmpty)
        XCTAssertNil(afterEnd.nextDeadline)
    }

    func testClaudeSettingsMergeBackupIdempotencyAndCleanUninstall() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-hooks-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsURL = tempDir.appendingPathComponent("settings.json")
        let scriptURL = tempDir.appendingPathComponent("perch-agent-hook.sh")

        let original = """
        {
          "theme": "dark",
          "permissions": {
            "allow": [
              "mcp__pencil"
            ]
          },
          "hooks": {
            "PreToolUse": [
              {
                "matcher": "Bash",
                "hooks": [
                  {
                    "type": "command",
                    "command": "/usr/local/bin/user-guard.sh"
                  }
                ]
              }
            ]
          }
        }
        """
        try Data(original.utf8).write(to: settingsURL)

        let install1 = try AgentHookConfigManager.installHooks(
            configURL: settingsURL,
            events: AgentHookConfigManager.claudeEvents,
            agent: .claudeCode,
            scriptURL: scriptURL
        )
        XCTAssertNotNil(install1.backupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: install1.backupURL!.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: scriptURL.path))
        XCTAssertTrue(AgentHookConfigManager.isInstalled(at: settingsURL))
        XCTAssertTrue(install1.diff.contains("PermissionRequest"))

        // Re-running install must be idempotent (no duplicate handlers).
        _ = try AgentHookConfigManager.installHooks(
            configURL: settingsURL,
            events: AgentHookConfigManager.claudeEvents,
            agent: .claudeCode,
            scriptURL: scriptURL
        )
        let afterData = try Data(contentsOf: settingsURL)
        let afterJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        XCTAssertEqual(afterJSON["theme"] as? String, "dark")
        let hooks = try XCTUnwrap(afterJSON["hooks"] as? [String: Any])
        let stopGroups = try XCTUnwrap(hooks["Stop"] as? [[String: Any]])
        XCTAssertEqual(stopGroups.count, 1, "Idempotent merge must not duplicate Perch hook entries")
        XCTAssertNotNil(hooks["PreToolUse"], "Existing user hooks must be preserved")

        // Uninstall removes only Perch entries and keeps user theme, permissions, and PreToolUse hook.
        _ = try AgentHookConfigManager.uninstallHooks(
            configURL: settingsURL,
            removeHelperScriptIfUnused: true,
            scriptURL: scriptURL
        )
        XCTAssertFalse(AgentHookConfigManager.isInstalled(at: settingsURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: scriptURL.path))

        let restoredData = try Data(contentsOf: settingsURL)
        let restoredJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: restoredData) as? [String: Any])
        XCTAssertEqual(restoredJSON["theme"] as? String, "dark")
        let restoredHooks = try XCTUnwrap(restoredJSON["hooks"] as? [String: Any])
        XCTAssertNil(restoredHooks["Stop"])
        XCTAssertNotNil(restoredHooks["PreToolUse"])
    }

    func testLoopbackServerEnforcesTokenAuthAndReceivesSanitizedEvents() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("perch-server-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let discoveryURL = tempDir.appendingPathComponent("agent-listener.json")
        let server = AgentHookServer(discoveryFileURL: discoveryURL)

        let readyExp = expectation(description: "listener ready")
        let eventExp = expectation(description: "received event")
        let portBox = OSAllocatedUnfairLock<UInt16>(initialState: 0)
        let eventBox = OSAllocatedUnfairLock<AgentHookEvent?>(initialState: nil)

        server.start(
            onEvent: { event in
                eventBox.withLock { $0 = event }
                eventExp.fulfill()
            },
            onHealthChanged: { health in
                if case let .listening(port) = health {
                    portBox.withLock { $0 = port }
                    readyExp.fulfill()
                }
            }
        )

        await fulfillment(of: [readyExp], timeout: 3.0)
        let listeningPort = portBox.withLock { $0 }
        XCTAssertGreaterThan(listeningPort, 0)

        let cfgData = try Data(contentsOf: discoveryURL)
        let cfg = try XCTUnwrap(JSONSerialization.jsonObject(with: cfgData) as? [String: Any])
        let token = try XCTUnwrap(cfg["token"] as? String)
        XCTAssertEqual(token.count, 64)

        let endpoint = URL(string: "http://127.0.0.1:\(listeningPort)/event")!
        let payload = Data(#"{"agent":"claude","session_id":"live-1","hook_event_name":"PermissionRequest","project":"perch_mac"}"#.utf8)

        // 1) Unauthorized request -> 401
        var badReq = URLRequest(url: endpoint)
        badReq.httpMethod = "POST"
        badReq.setValue("Bearer wrong-token", forHTTPHeaderField: "Authorization")
        badReq.httpBody = payload
        let (_, badResp) = try await URLSession.shared.data(for: badReq)
        XCTAssertEqual((badResp as? HTTPURLResponse)?.statusCode, 401)

        // 2) Authorized request -> 204 & delivers sanitized event
        var okReq = URLRequest(url: endpoint)
        okReq.httpMethod = "POST"
        okReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        okReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        okReq.httpBody = payload
        let (_, okResp) = try await URLSession.shared.data(for: okReq)
        XCTAssertEqual((okResp as? HTTPURLResponse)?.statusCode, 204)

        await fulfillment(of: [eventExp], timeout: 3.0)
        let receivedEvent = eventBox.withLock { $0 }
        XCTAssertEqual(
            receivedEvent,
            AgentHookEvent(agent: .claudeCode, sessionID: "live-1", projectName: "perch_mac", transition: .needsInput)
        )

        // Stopping server removes discovery file cleanly.
        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: discoveryURL.path))
    }
}
