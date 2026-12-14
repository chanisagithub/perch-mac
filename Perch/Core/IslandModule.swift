import Foundation
import OSLog

/// Actions a module can publish to the central island coordinator.
enum ModuleAction: Sendable {
    case publish(IslandEvent)
    case revoke(eventID: String)
    case revokeAll
}

/// Unified lifecycle protocol implemented by every feature module.
/// A disabled module is never instantiated, allocates nothing, and runs nothing.
@MainActor
protocol IslandModule: AnyObject {
    var id: String { get }
    var displayName: String { get }

    func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws
    func stop()
}

/// Lazy factory descriptor so disabled modules allocate zero memory.
@MainActor
struct ModuleDescriptor {
    let id: String
    let displayName: String
    let isEnabled: (SettingsStore) -> Bool
    let makeInstance: () -> any IslandModule
}

/// Manages active modules with fault isolation so a failing module never crashes Perch.
@MainActor
final class ModuleHost {
    private var descriptors: [String: ModuleDescriptor] = [:]
    private var runningModules: [String: any IslandModule] = [:]
    private let onAction: @MainActor (String, ModuleAction) -> Void

    init(onAction: @escaping @MainActor (String, ModuleAction) -> Void) {
        self.onAction = onAction
    }

    var activeModuleIDs: Set<String> {
        Set(runningModules.keys)
    }

    func runningModule<T: IslandModule>(id: String, as type: T.Type = T.self) -> T? {
        runningModules[id] as? T
    }

    func register(_ descriptor: ModuleDescriptor) {
        descriptors[descriptor.id] = descriptor
    }

    /// Reconciles running modules against current settings.
    /// Disabled modules are stopped and deallocated immediately.
    func reconcile(with settings: SettingsStore) {
        for (id, descriptor) in descriptors {
            let shouldRun = descriptor.isEnabled(settings)
            let isRunning = runningModules[id] != nil

            if shouldRun && !isRunning {
                startModule(descriptor)
            } else if !shouldRun && isRunning {
                stopModule(id: id)
            }
        }
    }

    func stopAll() {
        let ids = Array(runningModules.keys)
        for id in ids {
            stopModule(id: id)
        }
    }

    private func startModule(_ descriptor: ModuleDescriptor) {
        let module = descriptor.makeInstance()
        let moduleID = descriptor.id
        do {
            try module.start { [weak self] action in
                self?.onAction(moduleID, action)
            }
            runningModules[moduleID] = module
            PerchLog.modules.info("Started module \(moduleID, privacy: .public)")
        } catch {
            module.stop()
            onAction(moduleID, .revokeAll)
            PerchLog.modules.error("Module \(moduleID, privacy: .public) failed to start: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func stopModule(id: String) {
        guard let module = runningModules.removeValue(forKey: id) else { return }
        module.stop()
        onAction(id, .revokeAll)
        PerchLog.modules.info("Stopped module \(id, privacy: .public)")
    }
}
