import XCTest
@testable import Perch

@MainActor
final class ModuleHostTests: XCTestCase {
    private final class StubModule: IslandModule {
        let id: String
        let displayName: String
        let shouldThrowOnStart: Bool
        var startCount = 0
        var stopCount = 0

        init(id: String, shouldThrowOnStart: Bool = false) {
            self.id = id
            self.displayName = id
            self.shouldThrowOnStart = shouldThrowOnStart
        }

        func start(publish: @escaping @MainActor (ModuleAction) -> Void) throws {
            startCount += 1
            if shouldThrowOnStart {
                throw NSError(domain: "StubModule", code: 42)
            }
            publish(.publish(IslandEvent(
                id: "\(id).evt",
                moduleID: id,
                priority: .nowPlaying,
                kind: .systemNotice(title: "Running", detail: "", symbolName: "checkmark")
            )))
        }

        func stop() {
            stopCount += 1
        }
    }

    func testDisabledModuleNeverAllocatesAndDisablingDeallocatesIt() {
        let suiteName = "com.perch.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        var actions: [(String, ModuleAction)] = []
        let host = ModuleHost { moduleID, action in
            actions.append((moduleID, action))
        }

        var enabledFlag = false
        var allocations = 0
        weak var weakInstance: StubModule?

        host.register(ModuleDescriptor(
            id: "stub.lazy",
            displayName: "Stub",
            isEnabled: { _ in enabledFlag },
            makeInstance: {
                allocations += 1
                let instance = StubModule(id: "stub.lazy")
                weakInstance = instance
                return instance
            }
        ))

        host.reconcile(with: settings)
        XCTAssertEqual(allocations, 0, "Disabled module must allocate nothing")
        XCTAssertTrue(host.activeModuleIDs.isEmpty)

        enabledFlag = true
        host.reconcile(with: settings)
        XCTAssertEqual(allocations, 1)
        XCTAssertNotNil(weakInstance)
        XCTAssertEqual(host.activeModuleIDs, ["stub.lazy"])

        enabledFlag = false
        host.reconcile(with: settings)
        XCTAssertTrue(host.activeModuleIDs.isEmpty)
        XCTAssertNil(weakInstance, "Disabled module must be deallocated immediately")
        XCTAssertEqual(actions.count, 2)
    }

    func testFailingModuleDoesNotCrashHostOrBlockSiblings() {
        let suiteName = "com.perch.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SettingsStore(defaults: defaults)
        let host = ModuleHost { _, _ in }

        host.register(ModuleDescriptor(
            id: "stub.failing",
            displayName: "Failing",
            isEnabled: { _ in true },
            makeInstance: { StubModule(id: "stub.failing", shouldThrowOnStart: true) }
        ))
        host.register(ModuleDescriptor(
            id: "stub.healthy",
            displayName: "Healthy",
            isEnabled: { _ in true },
            makeInstance: { StubModule(id: "stub.healthy", shouldThrowOnStart: false) }
        ))

        host.reconcile(with: settings)
        XCTAssertEqual(host.activeModuleIDs, ["stub.healthy"])
    }
}
