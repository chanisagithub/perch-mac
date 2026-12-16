import Foundation

/// Protocol for value types persisted directly in `UserDefaults` by `@StoredSetting`.
protocol UserDefaultsStorable {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> Self?
    func writeToDefaults(_ defaults: UserDefaults, key: String)
}

extension Bool: UserDefaultsStorable {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> Bool? {
        defaults.object(forKey: key) != nil ? defaults.bool(forKey: key) : nil
    }

    func writeToDefaults(_ defaults: UserDefaults, key: String) {
        defaults.set(self, forKey: key)
    }
}

extension Int: UserDefaultsStorable {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> Int? {
        defaults.object(forKey: key) != nil ? defaults.integer(forKey: key) : nil
    }

    func writeToDefaults(_ defaults: UserDefaults, key: String) {
        defaults.set(self, forKey: key)
    }
}

extension String: UserDefaultsStorable {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> String? {
        defaults.string(forKey: key)
    }

    func writeToDefaults(_ defaults: UserDefaults, key: String) {
        defaults.set(self, forKey: key)
    }
}

extension UserDefaultsStorable where Self: RawRepresentable, RawValue == String {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> Self? {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:))
    }

    func writeToDefaults(_ defaults: UserDefaults, key: String) {
        defaults.set(rawValue, forKey: key)
    }
}

extension Array: UserDefaultsStorable where Element: Codable {
    static func readFromDefaults(_ defaults: UserDefaults, key: String) -> [Element]? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode([Element].self, from: data)
    }

    func writeToDefaults(_ defaults: UserDefaults, key: String) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: key)
        }
    }
}

/// Host protocol implemented by `@Observable` settings stores backed by `UserDefaults`.
@MainActor
protocol UserDefaultsSettingsHost: AnyObject {
    var defaults: UserDefaults { get }
    var onChange: (@MainActor () -> Void)? { get }
    func observeRead<V>(_ keyPath: KeyPath<Self, V>)
    func observeWrite<V>(_ keyPath: KeyPath<Self, V>, _ mutation: () -> Void)
}

/// Generic `UserDefaults`-backed property wrapper compatible with Swift `@Observable` / `@Bindable`.
///
/// - Lazily reads once from the host's `UserDefaults` and caches in memory (zero I/O on hot reads).
/// - Optionally clamps `Comparable` values to a closed range before persisting.
/// - Emits Observation tracking hooks and `host.onChange?()` strictly when the value changes.
@MainActor
@propertyWrapper
struct StoredSetting<Value: Equatable & UserDefaultsStorable> {
    let key: String
    let defaultValue: Value
    let normalize: (Value) -> Value
    private var cachedValue: Value?

    init(_ key: String, default defaultValue: Value) {
        self.key = key
        self.defaultValue = defaultValue
        self.normalize = { $0 }
    }

    init(_ key: String, default defaultValue: Value, range: ClosedRange<Value>) where Value: Comparable {
        self.key = key
        self.defaultValue = min(max(defaultValue, range.lowerBound), range.upperBound)
        self.normalize = { min(max($0, range.lowerBound), range.upperBound) }
    }

    @available(*, unavailable, message: "@StoredSetting must be declared on a UserDefaultsSettingsHost class")
    var wrappedValue: Value {
        get { fatalError("Accessed through enclosing instance subscript") }
        set { fatalError("Accessed through enclosing instance subscript") }
    }

    static subscript<Host: UserDefaultsSettingsHost>(
        _enclosingInstance instance: Host,
        wrapped wrappedKeyPath: ReferenceWritableKeyPath<Host, Value>,
        storage storageKeyPath: ReferenceWritableKeyPath<Host, StoredSetting<Value>>
    ) -> Value {
        get {
            instance.observeRead(wrappedKeyPath)
            if let cached = instance[keyPath: storageKeyPath].cachedValue {
                return cached
            }
            let storage = instance[keyPath: storageKeyPath]
            let loaded = Value.readFromDefaults(instance.defaults, key: storage.key)
                .map(storage.normalize) ?? storage.defaultValue
            instance[keyPath: storageKeyPath].cachedValue = loaded
            return loaded
        }
        set {
            let storage = instance[keyPath: storageKeyPath]
            let current: Value
            if let cached = storage.cachedValue {
                current = cached
            } else {
                let loaded = Value.readFromDefaults(instance.defaults, key: storage.key)
                    .map(storage.normalize) ?? storage.defaultValue
                instance[keyPath: storageKeyPath].cachedValue = loaded
                current = loaded
            }

            let normalized = storage.normalize(newValue)
            guard normalized != current else { return }

            instance.observeWrite(wrappedKeyPath) {
                instance[keyPath: storageKeyPath].cachedValue = normalized
            }
            normalized.writeToDefaults(instance.defaults, key: storage.key)
            instance.onChange?()
        }
    }
}
