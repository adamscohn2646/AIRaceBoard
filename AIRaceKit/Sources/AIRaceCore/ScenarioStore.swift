import Foundation

/// Loads built-in scenarios from the bundle and reads/writes the user's own as JSON files.
public struct ScenarioStore: Sendable {
    public static let builtInNames = ["strength", "cash", "amazon"]
    public let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory ?? URL.applicationSupportDirectory.appending(path: "AIRaceBoard/Scenarios", directoryHint: .isDirectory)
    }

    public static func builtIns() -> [Scenario] {
        builtInNames.compactMap { name in
            guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return try? decode(data)
        }
    }

    public static func isBuiltIn(_ id: String) -> Bool { builtInNames.contains(id) }

    public func load() -> [Scenario] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? Self.decode(Data(contentsOf: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func save(_ s: Scenario) throws {
        precondition(!Self.isBuiltIn(s.id), "built-in scenarios are read-only")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.encode(s).write(to: url(s.id), options: .atomic)
    }

    public func delete(_ id: String) throws {
        let u = url(id)
        if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
    }

    func url(_ id: String) -> URL { directory.appending(path: "\(id).json") }

    public static func encode(_ s: Scenario) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(s)
    }

    public static func decode(_ data: Data) throws -> Scenario { try JSONDecoder().decode(Scenario.self, from: data) }
}

/// Autosave slot for a game in progress.
public enum GameSave {
    public static var url: URL { URL.applicationSupportDirectory.appending(path: "AIRaceBoard/savedgame.json") }

    public static func write(_ g: GameState, to url: URL = url) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(g).write(to: url, options: .atomic)
    }

    public static func read(from url: URL = url) -> GameState? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(GameState.self, from: d)
    }

    public static func clear(at url: URL = url) { try? FileManager.default.removeItem(at: url) }
}
