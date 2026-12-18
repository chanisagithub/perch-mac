import OSLog

/// Centralized loggers for Perch.
/// Never log inside hot paths (hover tracking, animation frames, or audio/media ticks).
enum PerchLog {
    private static let subsystem = "com.perch.mac"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let window = Logger(subsystem: subsystem, category: "window")
    static let geometry = Logger(subsystem: subsystem, category: "geometry")
    static let state = Logger(subsystem: subsystem, category: "state")
    static let modules = Logger(subsystem: subsystem, category: "modules")
    static let dropZone = Logger(subsystem: subsystem, category: "dropZone")
    static let shortcuts = Logger(subsystem: subsystem, category: "shortcuts")
    static let settings = Logger(subsystem: subsystem, category: "settings")
}
