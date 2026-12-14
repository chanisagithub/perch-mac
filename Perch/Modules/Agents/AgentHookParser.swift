import Foundation

/// Pure parser for loopback HTTP requests and coding agent hook JSON payloads.
/// Strictly whitelists session metadata and never stores, forwards, or logs prompts or code.
enum AgentHookParser {
    struct HTTPRequest: Equatable, Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    enum HTTPParseResult: Equatable, Sendable {
        case incomplete
        case malformed
        case payloadTooLarge
        case complete(HTTPRequest)
    }

    static let maxRequestBytes = 8 * 1024

    /// Incrementally parses a raw HTTP/1.1 request buffer.
    static func parseHTTPRequest(from data: Data, maxBytes: Int = maxRequestBytes) -> HTTPParseResult {
        if data.count > maxBytes {
            return .payloadTooLarge
        }

        let separator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        guard let headerEndRange = data.range(of: separator) else {
            return .incomplete
        }

        let headerData = data[data.startIndex..<headerEndRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return .malformed
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return .malformed
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .malformed
        }

        let method = String(parts[0]).uppercased()
        let path = String(parts[1])

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                headers[name] = value
            }
        }

        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0 else {
                return .malformed
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }

        let bodyStart = headerEndRange.upperBound
        let totalNeeded = data.distance(from: data.startIndex, to: bodyStart) + contentLength
        if totalNeeded > maxBytes {
            return .payloadTooLarge
        }

        let availableBodyBytes = data.distance(from: bodyStart, to: data.endIndex)
        guard availableBodyBytes >= contentLength else {
            return .incomplete
        }

        let bodyEnd = data.index(bodyStart, offsetBy: contentLength)
        let body = Data(data[bodyStart..<bodyEnd])
        return .complete(HTTPRequest(method: method, path: path, headers: headers, body: body))
    }

    /// Constant-time string comparison for bearer token verification.
    static func constantTimeTokenEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count, !a.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[i] ^ b[i]
        }
        return diff == 0
    }

    /// Validates an `Authorization: Bearer <token>` header in constant time.
    static func isAuthorized(headers: [String: String], expectedToken: String) -> Bool {
        guard let auth = headers["authorization"] else { return false }
        let prefix = "Bearer "
        guard auth.hasPrefix(prefix) else { return false }
        let supplied = String(auth.dropFirst(prefix.count))
        return constantTimeTokenEquals(supplied, expectedToken)
    }

    /// Parses a hook JSON payload (either pre-stripped by `perch-agent-hook.sh` or raw Claude/Codex stdin JSON).
    /// Explicitly ignores prompts, tool inputs/outputs, assistant responses, and transcripts.
    static func parseHookPayload(_ body: Data) -> AgentHookEvent? {
        guard !body.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return nil
        }

        let agentRaw = (json["agent"] as? String)?.lowercased() ?? "claude"
        let agent = CodingAgentKind(rawValue: agentRaw) ?? .claudeCode

        guard let rawSessionID = (json["session_id"] as? String) ?? (json["sessionId"] as? String) else {
            return nil
        }
        let sessionID = sanitizeIdentifier(rawSessionID)
        guard !sessionID.isEmpty else { return nil }

        guard let eventName = (json["hook_event_name"] as? String) ?? (json["event"] as? String),
              !eventName.isEmpty else {
            return nil
        }

        let notificationType = (json["notification_type"] as? String) ?? (json["matcher"] as? String)
        guard let transition = mapTransition(eventName: eventName, notificationType: notificationType) else {
            return nil
        }

        let projectName = extractProjectFolderName(
            explicitProject: json["project"] as? String,
            cwd: json["cwd"] as? String
        )

        return AgentHookEvent(
            agent: agent,
            sessionID: sessionID,
            projectName: projectName,
            transition: transition
        )
    }

    /// Maps documented Claude Code & Codex lifecycle hook event names to session transitions.
    static func mapTransition(eventName: String, notificationType: String?) -> AgentSessionTransition? {
        switch eventName {
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "SubagentStart":
            return .working

        case "PermissionRequest":
            return .needsInput

        case "Notification":
            switch notificationType {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input":
                return .needsInput
            case "idle_prompt", "agent_completed":
                return .done
            default:
                return nil
            }

        case "Stop", "StopFailure", "Interrupt":
            return .done

        case "SessionEnd":
            return .ended

        default:
            return nil
        }
    }

    /// Extracts ONLY the final project folder name (never retains full filesystem paths or code).
    static func extractProjectFolderName(explicitProject: String?, cwd: String?) -> String {
        let candidate = (explicitProject?.isEmpty == false ? explicitProject : cwd) ?? ""
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Session" }

        let base = URL(fileURLWithPath: trimmed).lastPathComponent
        let cleaned = base
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if cleaned.isEmpty || cleaned == "/" {
            return "Session"
        }
        return String(cleaned.prefix(64))
    }

    private static func sanitizeIdentifier(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_:."))
        let filtered = trimmed.unicodeScalars.filter { allowed.contains($0) }
        return String(String.UnicodeScalarView(filtered).prefix(96))
    }
}
