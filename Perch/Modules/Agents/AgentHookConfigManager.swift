import Darwin
import Foundation

/// Safe backup, diff preview, idempotent merge, and clean uninstall for Claude Code
/// (`~/.claude/settings.json`) and optional Codex (`~/.codex/hooks.json`) hooks.
enum AgentHookConfigManager {
    static let hookScriptFilename = "perch-agent-hook.sh"

    /// Documented Claude Code lifecycle events needed to track working / needs input / done.
    static let claudeEvents: [String] = [
        "UserPromptSubmit",
        "PostToolUse",
        "PostToolUseFailure",
        "PermissionRequest",
        "Notification",
        "Stop",
        "StopFailure",
        "SessionEnd",
    ]

    /// Documented Codex lifecycle events (`~/.codex/hooks.json`).
    static let codexEvents: [String] = [
        "UserPromptSubmit",
        "PostToolUse",
        "PermissionRequest",
        "Stop",
        "Interrupt",
        "SessionEnd",
    ]

    struct InstallResult: Equatable, Sendable {
        let configURL: URL
        let backupURL: URL?
        let diff: String
    }

    static var defaultHookScriptURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Perch", isDirectory: true)
            .appendingPathComponent(hookScriptFilename)
    }

    static var defaultClaudeSettingsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    static var defaultCodexHooksURL: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".codex", isDirectory: true)
            .appendingPathComponent("hooks.json")
    }

    /// Embedded hook helper script written to `~/Library/Application Support/Perch/perch-agent-hook.sh`.
    static let hookScriptSource = #"""
#!/bin/sh
# Perch coding agent hook helper — fast, non-blocking, loopback-only, privacy-preserving.
# Exits cleanly (< 6 ms) when Perch is not running.
CFG="$HOME/Library/Application Support/Perch/agent-listener.json"
[ -r "$CFG" ] || exit 0

AGENT="${1:-claude}"
/usr/bin/perl -MJSON::PP -MIO::Socket::INET -MIO::Select -MFile::Basename -e '
  use strict;
  use warnings;
  my ($cfg_path, $agent) = @ARGV;
  eval {
    open my $cf, "<", $cfg_path or exit 0;
    local $/;
    my $cfg = decode_json(<$cf> // "");
    close $cf;
    my $port  = $cfg->{port}  or exit 0;
    my $token = $cfg->{token} or exit 0;

    my $raw = <STDIN> // "";
    exit 0 unless length $raw;
    my $in = decode_json($raw);
    exit 0 unless ref($in) eq "HASH";

    my $sid   = $in->{session_id}      // "";
    my $event = $in->{hook_event_name} // "";
    exit 0 unless length($sid) && length($event);

    my $cwd = $in->{cwd} // "";
    my $project = length($cwd) ? File::Basename::basename($cwd) : "Session";

    # Whitelist strictly non-sensitive metadata; never forward prompts or code.
    my %out = (
      agent           => $agent,
      session_id      => "$sid",
      hook_event_name => "$event",
      project         => "$project",
    );
    $out{notification_type} = "$in->{notification_type}" if defined $in->{notification_type};
    $out{reason}            = "$in->{reason}"            if defined $in->{reason};

    my $body = encode_json(\%out);
    my $sock = IO::Socket::INET->new(
      PeerAddr => "127.0.0.1",
      PeerPort => int($port),
      Proto    => "tcp",
      Timeout  => 0.4,
    ) or exit 0;

    my $req = "POST /event HTTP/1.1\r\n"
            . "Host: 127.0.0.1:$port\r\n"
            . "Authorization: Bearer $token\r\n"
            . "Content-Type: application/json\r\n"
            . "Content-Length: " . length($body) . "\r\n"
            . "Connection: close\r\n\r\n"
            . $body;
    print $sock $req;
    $sock->flush();
    if (IO::Select->new($sock)->can_read(0.3)) {
      my $buf;
      sysread($sock, $buf, 64);
    }
    close $sock;
  };
  exit 0;
' "$CFG" "$AGENT" >/dev/null 2>&1
exit 0
"""#

    // MARK: - Pure JSON Merging (unit-testable)

    static func hookCommand(scriptPath: String, agent: CodingAgentKind) -> String {
        let escaped = scriptPath.replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)' \(agent.rawValue)"
    }

    static func isPerchHookHandler(_ handler: [String: Any]) -> Bool {
        guard let cmd = handler["command"] as? String else { return false }
        return cmd.contains(hookScriptFilename)
    }

    /// Merges Perch's async non-blocking hooks into an existing JSON settings dictionary without
    /// altering unrelated keys or user-defined hooks. Idempotent when run repeatedly.
    static func mergeHooks(
        into existingData: Data?,
        events: [String],
        scriptPath: String,
        agent: CodingAgentKind
    ) throws -> Data {
        var root = try parseRootDictionary(existingData)
        var hooksDict = (root["hooks"] as? [String: Any]) ?? [:]

        let command = hookCommand(scriptPath: scriptPath, agent: agent)
        let perchHandler: [String: Any] = [
            "type": "command",
            "command": command,
            "async": true,
        ]
        let perchGroup: [String: Any] = [
            "hooks": [perchHandler],
        ]

        for event in events {
            var groups = (hooksDict[event] as? [[String: Any]]) ?? []
            // Remove any stale Perch handler first for clean idempotency.
            groups = removePerchHandlers(from: groups)
            groups.append(perchGroup)
            hooksDict[event] = groups
        }

        root["hooks"] = hooksDict
        return try encodePrettyJSON(root)
    }

    /// Removes only Perch-managed hook handlers, preserving every user key and hook.
    static func removeHooks(from existingData: Data) throws -> Data {
        var root = try parseRootDictionary(existingData)
        guard var hooksDict = root["hooks"] as? [String: Any] else {
            return try encodePrettyJSON(root)
        }

        for event in Array(hooksDict.keys) {
            guard let groups = hooksDict[event] as? [[String: Any]] else { continue }
            let cleaned = removePerchHandlers(from: groups)
            if cleaned.isEmpty {
                hooksDict.removeValue(forKey: event)
            } else {
                hooksDict[event] = cleaned
            }
        }

        if hooksDict.isEmpty {
            root.removeValue(forKey: "hooks")
        } else {
            root["hooks"] = hooksDict
        }

        return try encodePrettyJSON(root)
    }

    static func containsPerchHooks(in data: Data?) -> Bool {
        guard let data,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hooksDict = root["hooks"] as? [String: Any] else {
            return false
        }
        for value in hooksDict.values {
            guard let groups = value as? [[String: Any]] else { continue }
            for group in groups {
                guard let handlers = group["hooks"] as? [[String: Any]] else { continue }
                if handlers.contains(where: isPerchHookHandler) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - File Operations (Backup + Diff + Install + Uninstall)

    static func ensureHookScriptInstalled(at scriptURL: URL = defaultHookScriptURL) throws {
        let fm = FileManager.default
        let dir = scriptURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(hookScriptSource.utf8).write(to: scriptURL, options: .atomic)
        chmod(scriptURL.path, 0o700)
    }

    static func isInstalled(at configURL: URL) -> Bool {
        guard let data = try? Data(contentsOf: configURL) else { return false }
        return containsPerchHooks(in: data)
    }

    static func previewMergeDiff(
        configURL: URL,
        events: [String],
        agent: CodingAgentKind,
        scriptURL: URL = defaultHookScriptURL
    ) throws -> String {
        let existingData = FileManager.default.fileExists(atPath: configURL.path)
            ? try Data(contentsOf: configURL)
            : nil
        let mergedData = try mergeHooks(
            into: existingData,
            events: events,
            scriptPath: scriptURL.path,
            agent: agent
        )
        let before = existingData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let after = String(data: mergedData, encoding: .utf8) ?? ""
        return makeSimpleDiff(before: before, after: after, label: configURL.path)
    }

    @discardableResult
    static func installHooks(
        configURL: URL,
        events: [String],
        agent: CodingAgentKind,
        scriptURL: URL = defaultHookScriptURL
    ) throws -> InstallResult {
        try ensureHookScriptInstalled(at: scriptURL)

        let fm = FileManager.default
        let dir = configURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var existingData: Data?
        var backupURL: URL?

        if fm.fileExists(atPath: configURL.path) {
            existingData = try Data(contentsOf: configURL)
            let candidate = Self.uniqueBackupURL(for: configURL, fm: fm)
            try fm.copyItem(at: configURL, to: candidate)
            backupURL = candidate
        }

        let mergedData = try mergeHooks(
            into: existingData,
            events: events,
            scriptPath: scriptURL.path,
            agent: agent
        )

        let before = existingData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let after = String(data: mergedData, encoding: .utf8) ?? ""
        let diff = makeSimpleDiff(before: before, after: after, label: configURL.path)

        try mergedData.write(to: configURL, options: .atomic)
        return InstallResult(configURL: configURL, backupURL: backupURL, diff: diff)
    }

    @discardableResult
    static func uninstallHooks(
        configURL: URL,
        removeHelperScriptIfUnused: Bool = false,
        scriptURL: URL = defaultHookScriptURL
    ) throws -> String {
        let fm = FileManager.default
        guard fm.fileExists(atPath: configURL.path) else {
            return ""
        }
        let existingData = try Data(contentsOf: configURL)
        let cleanedData = try removeHooks(from: existingData)

        let before = String(data: existingData, encoding: .utf8) ?? ""
        let after = String(data: cleanedData, encoding: .utf8) ?? ""
        let diff = makeSimpleDiff(before: before, after: after, label: configURL.path)

        try cleanedData.write(to: configURL, options: .atomic)

        if removeHelperScriptIfUnused {
            try? fm.removeItem(at: scriptURL)
        }
        return diff
    }

    // MARK: - Helpers

    private static func parseRootDictionary(_ data: Data?) throws -> [String: Any] {
        guard let data, !data.isEmpty else { return [:] }
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(
                domain: "Perch.AgentHookConfigManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Existing JSON root must be an object"]
            )
        }
        return object
    }

    private static func removePerchHandlers(from groups: [[String: Any]]) -> [[String: Any]] {
        var result: [[String: Any]] = []
        for var group in groups {
            guard let handlers = group["hooks"] as? [[String: Any]] else {
                result.append(group)
                continue
            }
            let remaining = handlers.filter { !isPerchHookHandler($0) }
            if !remaining.isEmpty {
                group["hooks"] = remaining
                result.append(group)
            }
        }
        return result
    }

    private static func encodePrettyJSON(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(0x0A)
        return data
    }

    private static func uniqueBackupURL(for configURL: URL, fm: FileManager) -> URL {
        let dir = configURL.deletingLastPathComponent()
        let stamp = backupTimestamp()
        let base = "\(configURL.lastPathComponent).perch-backup-\(stamp)"
        var candidate = dir.appendingPathComponent(base)
        var suffix = 1
        while fm.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(base)-\(suffix)")
            suffix += 1
        }
        return candidate
    }

    private static func backupTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }

    static func makeSimpleDiff(before: String, after: String, label: String) -> String {
        let oldLines = before.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let newLines = after.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let diff = newLines.difference(from: oldLines)

        var output: [String] = ["--- \(label) (before)", "+++ \(label) (after)"]
        var removedOffsets = Set<Int>()
        var insertedByOffset: [Int: [String]] = [:]

        for change in diff {
            switch change {
            case let .remove(offset, _, _):
                removedOffsets.insert(offset)
            case let .insert(offset, element, _):
                insertedByOffset[offset, default: []].append(element)
            }
        }

        // Emit readable line-by-line diff
        var newIdx = 0
        for (oldIdx, line) in oldLines.enumerated() {
            if removedOffsets.contains(oldIdx) {
                output.append("-\(line)")
            } else {
                while let inserted = insertedByOffset[newIdx] {
                    for ins in inserted { output.append("+\(ins)") }
                    insertedByOffset.removeValue(forKey: newIdx)
                    newIdx += 1
                }
                output.append(" \(line)")
                newIdx += 1
            }
        }
        for key in insertedByOffset.keys.sorted() {
            for ins in insertedByOffset[key] ?? [] {
                output.append("+\(ins)")
            }
        }
        return output.joined(separator: "\n")
    }
}
