import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import AIRaceCore

/// Any bytes as a document for `fileExporter` (JSON, CSV or PNG).
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText, .png]
    var data: Data
    var name: String
    init(data: Data, name: String) { self.data = data; self.name = name }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        name = configuration.file.filename ?? "file"
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let w = FileWrapper(regularFileWithContents: data)
        w.preferredFilename = name
        return w
    }
}

@MainActor
enum Exporter {
    /// Renders a view to PNG at 2x, at a fixed width like the published images.
    static func png(_ view: some View, width: CGFloat = 1200) -> Data? {
        let r = ImageRenderer(content: view.frame(width: width).environment(\.colorScheme, .dark))
        r.scale = 2
        guard let cg = r.cgImage else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// The images in the style of the PDF (board, standings, one per continent), plus dispositions and strategies when a scenario has them.
    static func images(_ s: Scenario) -> [ExportFile] {
        var out: [ExportFile] = []
        if let d = png(BoardCard(scenario: s), width: 1400) { out.append(ExportFile(data: d, name: "ai-race-board.png")) }
        if let d = png(StandingsCard(scenario: s), width: 1000) { out.append(ExportFile(data: d, name: "standings.png")) }
        if !s.relations.isEmpty, let d = png(DispositionsExportCard(scenario: s), width: 1100) { out.append(ExportFile(data: d, name: "dispositions.png")) }
        if s.hasStrategies, let d = png(StrategiesCard(scenario: s), width: 1000) { out.append(ExportFile(data: d, name: "strategies.png")) }
        for c in s.continents {
            if let d = png(ContinentCard(scenario: s, continent: c), width: 700) { out.append(ExportFile(data: d, name: "\(c.id).png")) }
        }
        return out
    }

    static func json(_ s: Scenario) -> ExportFile? {
        (try? ScenarioStore.encode(s)).map { ExportFile(data: $0, name: "\(Scenario.makeID(s.name, taken: [String]())).json") }
    }
}
