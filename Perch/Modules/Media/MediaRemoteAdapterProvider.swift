import CoreGraphics
import Darwin
import Foundation
import OSLog
import os

/// Tracks spawned helper PIDs so an unexpected exit still sends SIGTERM to child processes.
private final class MediaSubprocessCleanupRegistry: @unchecked Sendable {
    static let shared = MediaSubprocessCleanupRegistry()

    private let lock = OSAllocatedUnfairLock(initialState: Set<pid_t>())

    private init() {
        atexit {
            MediaSubprocessCleanupRegistry.shared.terminateAllImmediately()
        }
    }

    func register(_ pid: pid_t) {
        guard pid > 0 else { return }
        lock.withLock { _ = $0.insert(pid) }
    }

    func unregister(_ pid: pid_t) {
        guard pid > 0 else { return }
        lock.withLock { _ = $0.remove(pid) }
    }

    func terminateAllImmediately() {
        let pids = lock.withLock { current -> Set<pid_t> in
            let copy = current
            current.removeAll()
            return copy
        }
        for pid in pids where pid > 0 {
            kill(pid, SIGTERM)
        }
    }
}

/// `MediaProvider` backed by `ungive/mediaremote-adapter` in `stream` mode.
///
/// PRIVATE / UNDOCUMENTED API NOTICE:
/// `mediaremote-adapter` spawns Apple's platform binary `/usr/bin/perl` (which carries
/// macOS's `com.apple.*` MediaRemote access) and dynamically loads the bundled
/// `MediaRemoteAdapter.framework`, which calls Apple's private `MediaRemote.framework`.
/// Wrapped behind `MediaProvider` so it can be replaced cleanly if Apple restricts it.
final class MediaRemoteAdapterProvider: MediaProvider, @unchecked Sendable {
    struct BundlePaths: Sendable {
        let perlPath: String
        let scriptPath: String
        let frameworkPath: String
        let testClientPath: String

        static func fromMainBundle() -> BundlePaths? {
            guard let base = Bundle.main.resourceURL?.appendingPathComponent("MediaRemoteAdapter", isDirectory: true) else {
                return nil
            }
            let script = base.appendingPathComponent("mediaremote-adapter.pl").path
            let framework = base.appendingPathComponent("MediaRemoteAdapter.framework").path
            let testClient = base.appendingPathComponent("MediaRemoteAdapterTestClient").path

            let fm = FileManager.default
            guard fm.fileExists(atPath: "/usr/bin/perl"),
                  fm.fileExists(atPath: script),
                  fm.fileExists(atPath: framework) else {
                return nil
            }
            return BundlePaths(
                perlPath: "/usr/bin/perl",
                scriptPath: script,
                frameworkPath: framework,
                testClientPath: testClient
            )
        }
    }

    private let paths: BundlePaths?
    private let workQueue = DispatchQueue(label: "com.perch.media.adapter.stream", qos: .utility)
    private let commandQueue = DispatchQueue(label: "com.perch.media.adapter.cmd", qos: .userInitiated)
    private let activePIDLock = OSAllocatedUnfairLock<pid_t>(initialState: 0)

    // All properties below are strictly confined to `workQueue`.
    private var desiredRunning = false
    private var streamProcess: Process?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var backoffWorkItem: DispatchWorkItem?
    private var backoffAttempt = 0
    private var lastLaunchDate: Date?
    private var parser = MediaStreamParser()
    private var lineBuffer = StreamLineBuffer()
    private let artworkCache = ArtworkCache(maxPixelSize: 128)
    private var lastEmittedArtworkKey: String?

    private var onUpdate: (@Sendable (MediaUpdate) -> Void)?
    private var onHealthChanged: (@Sendable (MediaProviderHealth) -> Void)?

    init(paths: BundlePaths? = BundlePaths.fromMainBundle()) {
        self.paths = paths
    }

    deinit {
        terminateActivePIDSynchronously()
    }

    static func backoffDelay(forAttempt attempt: Int) -> TimeInterval {
        let clamped = max(1, min(attempt, 6))
        return min(30.0, pow(2.0, Double(clamped - 1)))
    }

    func start(
        onUpdate: @escaping @Sendable (MediaUpdate) -> Void,
        onHealthChanged: @escaping @Sendable (MediaProviderHealth) -> Void
    ) {
        workQueue.async { [weak self] in
            guard let self else { return }
            self.onUpdate = onUpdate
            self.onHealthChanged = onHealthChanged

            guard self.paths != nil else {
                PerchLog.modules.error("MediaRemoteAdapter resources missing from bundle")
                onHealthChanged(.unavailable("Adapter bundle missing"))
                return
            }

            guard !self.desiredRunning else { return }
            self.desiredRunning = true
            self.backoffAttempt = 0
            self.launchStreamLocked()
        }
    }

    func stop() {
        // Fast synchronous SIGTERM path so applicationWillTerminate never leaves an orphan perl child.
        terminateActivePIDSynchronously()

        workQueue.sync {
            self.desiredRunning = false
            self.backoffWorkItem?.cancel()
            self.backoffWorkItem = nil
            self.teardownStreamProcessLocked(forceKillFallback: true)
            self.parser.reset()
            self.lineBuffer.reset()
            self.artworkCache.clear()
            self.lastEmittedArtworkKey = nil
            let healthCallback = self.onHealthChanged
            self.onUpdate = nil
            self.onHealthChanged = nil
            healthCallback?(.stopped)
        }
    }

    func send(_ command: MediaCommand) {
        guard let paths else { return }

        let extraArgs: [String]
        switch command {
        case .play:
            extraArgs = ["send", "0"]
        case .pause:
            extraArgs = ["send", "1"]
        case .togglePlayPause:
            extraArgs = ["send", "2"]
        case .nextTrack:
            extraArgs = ["send", "4"]
        case .previousTrack:
            extraArgs = ["send", "5"]
        case let .seek(seconds):
            let micros = max(0, Int64((seconds * 1_000_000.0).rounded()))
            extraArgs = ["seek", "\(micros)"]
        }

        commandQueue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: paths.perlPath)
            process.arguments = [paths.scriptPath, paths.frameworkPath] + extraArgs
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice

            do {
                try process.run()
            } catch {
                PerchLog.modules.error("Failed to dispatch media command: \(error.localizedDescription, privacy: .public)")
                return
            }

            let pid = process.processIdentifier
            MediaSubprocessCleanupRegistry.shared.register(pid)

            let timeoutItem = DispatchWorkItem {
                if process.isRunning {
                    process.terminate()
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3.0, execute: timeoutItem)

            process.waitUntilExit()
            timeoutItem.cancel()
            MediaSubprocessCleanupRegistry.shared.unregister(pid)
        }
    }

    func runSelfTest() async -> Bool {
        guard let paths, FileManager.default.fileExists(atPath: paths.testClientPath) else {
            return false
        }

        return await withCheckedContinuation { continuation in
            commandQueue.async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: paths.perlPath)
                process.arguments = [paths.scriptPath, paths.frameworkPath, paths.testClientPath, "test"]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: false)
                    return
                }

                let pid = process.processIdentifier
                MediaSubprocessCleanupRegistry.shared.register(pid)
                let timeout = DispatchWorkItem {
                    if process.isRunning { process.terminate() }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8.0, execute: timeout)

                process.waitUntilExit()
                timeout.cancel()
                MediaSubprocessCleanupRegistry.shared.unregister(pid)
                continuation.resume(returning: process.terminationStatus == 0)
            }
        }
    }

    // MARK: - Stream Supervision (workQueue only)

    private func launchStreamLocked() {
        guard desiredRunning, let paths else { return }

        teardownStreamProcessLocked(forceKillFallback: false)
        parser.reset()
        lineBuffer.reset()
        lastEmittedArtworkKey = nil

        onHealthChanged?(.starting)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: paths.perlPath)
        process.arguments = [
            paths.scriptPath,
            paths.frameworkPath,
            "stream",
            "--debounce=120",
            "--micros",
        ]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.workQueue.async { [weak self] in
                self?.consumeStdoutChunkLocked(chunk)
            }
        }

        stderr.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            // Drain stderr silently; adapter documents non-fatal stderr lines when exit code == 0.
        }

        process.terminationHandler = { [weak self] terminated in
            let pid = terminated.processIdentifier
            let status = terminated.terminationStatus
            let reason = terminated.terminationReason
            MediaSubprocessCleanupRegistry.shared.unregister(pid)

            self?.workQueue.async { [weak self] in
                self?.handleStreamTerminationLocked(pid: pid, status: status, reason: reason)
            }
        }

        do {
            try process.run()
        } catch {
            PerchLog.modules.error("Failed to launch mediaremote-adapter stream: \(error.localizedDescription, privacy: .public)")
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            scheduleReconnectLocked()
            return
        }

        let pid = process.processIdentifier
        activePIDLock.withLock { $0 = pid }
        MediaSubprocessCleanupRegistry.shared.register(pid)

        self.streamProcess = process
        self.stdoutPipe = stdout
        self.stderrPipe = stderr
        self.lastLaunchDate = Date()

        PerchLog.modules.info("Started mediaremote-adapter stream (pid=\(pid, privacy: .public))")
        onHealthChanged?(.streaming)
    }

    private func consumeStdoutChunkLocked(_ chunk: Data) {
        guard desiredRunning else { return }

        let lines = lineBuffer.append(chunk)
        for line in lines {
            switch parser.parseLine(line) {
            case .ignored:
                continue

            case .cleared:
                lastEmittedArtworkKey = nil
                onUpdate?(MediaUpdate(track: nil, artwork: nil, artworkChanged: true))

            case let .updated(track, incomingArtworkBase64):
                var resolvedArtwork: CGImage?
                var artworkChanged = false

                if let artworkKey = track.artworkKey {
                    if let cached = artworkCache.image(forKey: artworkKey) {
                        resolvedArtwork = cached
                        artworkChanged = (lastEmittedArtworkKey != artworkKey)
                        lastEmittedArtworkKey = artworkKey
                    } else if let base64 = incomingArtworkBase64,
                              let decoded = artworkCache.decodeAndCache(base64: base64, forKey: artworkKey) {
                        resolvedArtwork = decoded
                        artworkChanged = true
                        lastEmittedArtworkKey = artworkKey
                    }
                } else {
                    if lastEmittedArtworkKey != nil {
                        artworkChanged = true
                        lastEmittedArtworkKey = nil
                    }
                }

                onUpdate?(MediaUpdate(track: track, artwork: resolvedArtwork, artworkChanged: artworkChanged))
            }
        }
    }

    private func handleStreamTerminationLocked(pid: pid_t, status: Int32, reason: Process.TerminationReason) {
        activePIDLock.withLock { current in
            if current == pid { current = 0 }
        }

        if streamProcess?.processIdentifier == pid {
            stdoutPipe?.fileHandleForReading.readabilityHandler = nil
            stderrPipe?.fileHandleForReading.readabilityHandler = nil
            streamProcess = nil
            stdoutPipe = nil
            stderrPipe = nil
        }

        guard desiredRunning else { return }

        // If the stream ran cleanly for at least 15 seconds, reset backoff.
        if let lastLaunchDate, Date().timeIntervalSince(lastLaunchDate) >= 15.0 {
            backoffAttempt = 0
        }

        PerchLog.modules.warning(
            "mediaremote-adapter stream exited unexpectedly (status=\(status, privacy: .public), reason=\(reason.rawValue, privacy: .public))"
        )
        // Clear stale track state while reconnecting so we never show phantom playback.
        lastEmittedArtworkKey = nil
        onUpdate?(MediaUpdate(track: nil, artwork: nil, artworkChanged: true))
        scheduleReconnectLocked()
    }

    private func scheduleReconnectLocked() {
        guard desiredRunning else { return }

        backoffWorkItem?.cancel()
        backoffAttempt += 1
        let delay = Self.backoffDelay(forAttempt: backoffAttempt)
        onHealthChanged?(.backingOff(attempt: backoffAttempt, retryIn: delay))

        let work = DispatchWorkItem { [weak self] in
            self?.launchStreamLocked()
        }
        backoffWorkItem = work
        workQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func teardownStreamProcessLocked(forceKillFallback: Bool) {
        stdoutPipe?.fileHandleForReading.readabilityHandler = nil
        stderrPipe?.fileHandleForReading.readabilityHandler = nil
        try? stdoutPipe?.fileHandleForReading.close()
        try? stderrPipe?.fileHandleForReading.close()
        stdoutPipe = nil
        stderrPipe = nil

        guard let process = streamProcess else { return }
        streamProcess = nil

        let pid = process.processIdentifier
        activePIDLock.withLock { current in
            if current == pid { current = 0 }
        }

        if process.isRunning {
            process.terminate()
            if forceKillFallback, pid > 0 {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.4) {
                    if process.isRunning {
                        kill(pid, SIGKILL)
                    }
                    MediaSubprocessCleanupRegistry.shared.unregister(pid)
                }
            }
        } else {
            MediaSubprocessCleanupRegistry.shared.unregister(pid)
        }
    }

    private func terminateActivePIDSynchronously() {
        let pid = activePIDLock.withLock { current -> pid_t in
            let copy = current
            current = 0
            return copy
        }
        if pid > 0 {
            kill(pid, SIGTERM)
            MediaSubprocessCleanupRegistry.shared.unregister(pid)
        }
    }
}
