import Darwin
import Foundation
import Network
import OSLog
import Security
import os

/// Removes the runtime listener discovery file on unexpected process termination.
private final class AgentListenerCleanupRegistry: @unchecked Sendable {
    static let shared = AgentListenerCleanupRegistry()

    private let lock = OSAllocatedUnfairLock<String?>(initialState: nil)

    private init() {
        atexit {
            AgentListenerCleanupRegistry.shared.removeFileImmediately()
        }
    }

    func setPath(_ path: String?) {
        lock.withLock { $0 = path }
    }

    func removeFileImmediately() {
        let path = lock.withLock { current -> String? in
            let copy = current
            current = nil
            return copy
        }
        if let path {
            unlink(path)
        }
    }
}

/// Loopback-only (`127.0.0.1`) HTTP listener protected by a random 256-bit bearer token.
/// Completely event-driven via `Network.framework` (`NWListener`) — zero polling, zero idle wake-ups.
final class AgentHookServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.perch.agents.server", qos: .utility)
    private let discoveryFileURL: URL

    // Confined strictly to `queue`.
    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
    private var token: String = ""
    private var isStarted: Bool = false
    private var onEvent: (@Sendable (AgentHookEvent) -> Void)?
    private var onHealthChanged: (@Sendable (AgentListenerHealth) -> Void)?

    static var defaultDiscoveryFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Perch", isDirectory: true)
            .appendingPathComponent("agent-listener.json")
    }

    init(discoveryFileURL: URL = AgentHookServer.defaultDiscoveryFileURL) {
        self.discoveryFileURL = discoveryFileURL
    }

    deinit {
        AgentListenerCleanupRegistry.shared.removeFileImmediately()
    }

    func start(
        onEvent: @escaping @Sendable (AgentHookEvent) -> Void,
        onHealthChanged: @escaping @Sendable (AgentListenerHealth) -> Void
    ) {
        queue.async { [weak self] in
            guard let self, !self.isStarted else { return }
            self.isStarted = true
            self.onEvent = onEvent
            self.onHealthChanged = onHealthChanged

            guard let randomToken = Self.generateRandomToken() else {
                PerchLog.modules.error("Failed to generate random token for agent hook listener")
                self.isStarted = false
                onHealthChanged(.failed("Token generation failed"))
                return
            }
            self.token = randomToken

            let parameters = NWParameters.tcp
            parameters.acceptLocalOnly = true
            parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)

            do {
                let listener = try NWListener(using: parameters)
                self.listener = listener

                listener.stateUpdateHandler = { [weak self] state in
                    self?.handleListenerState(state)
                }
                listener.newConnectionHandler = { [weak self] connection in
                    self?.handleNewConnection(connection)
                }
                listener.start(queue: self.queue)
            } catch {
                PerchLog.modules.error("Failed to start loopback agent listener: \(error.localizedDescription, privacy: .public)")
                self.isStarted = false
                onHealthChanged(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        AgentListenerCleanupRegistry.shared.removeFileImmediately()

        queue.sync {
            guard self.isStarted || self.listener != nil else { return }
            self.isStarted = false

            self.listener?.stateUpdateHandler = nil
            self.listener?.newConnectionHandler = nil
            self.listener?.cancel()
            self.listener = nil

            for connection in self.activeConnections.values {
                connection.cancel()
            }
            self.activeConnections.removeAll()

            self.removeDiscoveryFile()
            self.token = ""

            let healthCallback = self.onHealthChanged
            self.onEvent = nil
            self.onHealthChanged = nil
            healthCallback?(.stopped)
        }
    }

    // MARK: - Listener Lifecycle (queue only)

    private func handleListenerState(_ state: NWListener.State) {
        switch state {
        case .ready:
            guard let port = listener?.port?.rawValue, port > 0 else {
                onHealthChanged?(.failed("No port assigned"))
                return
            }
            do {
                try writeDiscoveryFile(port: port, token: token)
                PerchLog.modules.info("Agent hook listener bound to 127.0.0.1:\(port, privacy: .public)")
                onHealthChanged?(.listening(port: port))
            } catch {
                PerchLog.modules.error("Failed to write listener discovery file: \(error.localizedDescription, privacy: .public)")
                onHealthChanged?(.failed("Could not write listener config"))
            }

        case let .failed(error):
            PerchLog.modules.error("Agent hook listener failed: \(error.localizedDescription, privacy: .public)")
            removeDiscoveryFile()
            onHealthChanged?(.failed(error.localizedDescription))

        case .cancelled:
            removeDiscoveryFile()

        default:
            break
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        // Defense-in-depth: reject any non-loopback peer even though listener binds 127.0.0.1 only.
        if case let .hostPort(host, _) = connection.endpoint, !Self.isLoopbackHost(host) {
            connection.cancel()
            return
        }

        let key = ObjectIdentifier(connection)
        activeConnections[key] = connection

        connection.stateUpdateHandler = { [weak self] state in
            if case .cancelled = state {
                self?.activeConnections.removeValue(forKey: key)
            } else if case .failed = state {
                self?.activeConnections.removeValue(forKey: key)
            }
        }

        connection.start(queue: queue)
        receiveChunk(on: connection, accumulated: Data())
    }

    private func receiveChunk(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: AgentHookParser.maxRequestBytes) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }

            if error != nil {
                connection.cancel()
                return
            }

            var buffer = accumulated
            if let data {
                buffer.append(data)
            }

            switch AgentHookParser.parseHTTPRequest(from: buffer) {
            case .incomplete:
                if isComplete {
                    self.sendResponse(status: "400 Bad Request", on: connection)
                } else {
                    self.receiveChunk(on: connection, accumulated: buffer)
                }

            case .payloadTooLarge:
                self.sendResponse(status: "413 Payload Too Large", on: connection)

            case .malformed:
                self.sendResponse(status: "400 Bad Request", on: connection)

            case let .complete(request):
                self.handleHTTPRequest(request, on: connection)
            }
        }
    }

    private func handleHTTPRequest(_ request: AgentHookParser.HTTPRequest, on connection: NWConnection) {
        guard request.method == "POST", request.path == "/event" else {
            sendResponse(status: "404 Not Found", on: connection)
            return
        }

        guard AgentHookParser.isAuthorized(headers: request.headers, expectedToken: token) else {
            sendResponse(status: "401 Unauthorized", on: connection)
            return
        }

        if let event = AgentHookParser.parseHookPayload(request.body) {
            onEvent?(event)
        }

        sendResponse(status: "204 No Content", on: connection)
    }

    private func sendResponse(status: String, on connection: NWConnection) {
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - Discovery File (0600)

    private func writeDiscoveryFile(port: UInt16, token: String) throws {
        let fm = FileManager.default
        let dir = discoveryFileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])

        let payload: [String: Any] = [
            "port": Int(port),
            "token": token,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])

        let tmpURL = dir.appendingPathComponent(".\(discoveryFileURL.lastPathComponent).tmp")
        fm.createFile(atPath: tmpURL.path, contents: data, attributes: [.posixPermissions: 0o600])
        chmod(tmpURL.path, 0o600)

        if fm.fileExists(atPath: discoveryFileURL.path) {
            try fm.removeItem(at: discoveryFileURL)
        }
        try fm.moveItem(at: tmpURL, to: discoveryFileURL)
        chmod(discoveryFileURL.path, 0o600)
        AgentListenerCleanupRegistry.shared.setPath(discoveryFileURL.path)
    }

    private func removeDiscoveryFile() {
        AgentListenerCleanupRegistry.shared.setPath(nil)
        try? FileManager.default.removeItem(at: discoveryFileURL)
    }

    private static func generateRandomToken() -> String? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func isLoopbackHost(_ host: NWEndpoint.Host) -> Bool {
        switch host {
        case let .ipv4(addr):
            return addr == .loopback
        case let .ipv6(addr):
            return addr == .loopback
        case let .name(name, _):
            return name == "127.0.0.1" || name == "localhost"
        @unknown default:
            return false
        }
    }
}
