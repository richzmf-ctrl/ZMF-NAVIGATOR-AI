import Foundation
import Observation
import ZMFCore

/// Persists Final Cut productions. Each production has its own folder holding the
/// encrypted document, one encrypted audio file per dialogue segment (so single
/// segments can be regenerated) and the exported mix.
@MainActor
@Observable
final class ProductionStore {
    private(set) var productions: [ProductionDocument] = []

    init() { reload() }

    static func folder(_ id: UUID) -> URL { AppFiles.productions.appendingPathComponent(id.uuidString, isDirectory: true) }
    private static func docURL(_ id: UUID) -> URL { folder(id).appendingPathComponent("production.json.enc") }

    func reload() {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: AppFiles.productions, includingPropertiesForKeys: nil)) ?? []
        var out: [ProductionDocument] = []
        for d in dirs {
            let url = d.appendingPathComponent("production.json.enc")
            guard let data = try? SecureStore.readEncrypted(url),
                  let doc = try? JSONDecoder().decode(ProductionDocument.self, from: data) else { continue }
            out.append(doc)
        }
        productions = out.sorted { $0.updatedAt > $1.updatedAt }
    }

    func doc(_ id: UUID) -> ProductionDocument? { productions.first { $0.id == id } }

    func save(_ doc: ProductionDocument) {
        var d = doc
        d.updatedAt = Date()
        do {
            try FileManager.default.createDirectory(at: Self.folder(d.id), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(d)
            try SecureStore.writeEncrypted(data, to: Self.docURL(d.id))
        } catch {
            return
        }
        if let i = productions.firstIndex(where: { $0.id == d.id }) { productions[i] = d } else { productions.insert(d, at: 0) }
    }

    func update(_ id: UUID, _ change: (inout ProductionDocument) -> Void) {
        guard var d = doc(id) else { return }
        change(&d)
        save(d)
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: Self.folder(id))
        productions.removeAll { $0.id == id }
    }

    func writeSegment(_ samples: [Float], sampleRate: Int, production: UUID, segment: UUID) throws -> String {
        let name = "seg-\(segment.uuidString.prefix(8))-\(Int(Date().timeIntervalSince1970)).wav.enc"
        try FileManager.default.createDirectory(at: Self.folder(production), withIntermediateDirectories: true)
        try SecureStore.writeEncrypted(WAV.encode(samples: samples, sampleRate: sampleRate), to: Self.folder(production).appendingPathComponent(name))
        return name
    }

    func readSegment(_ name: String, production: UUID) throws -> WAV.Decoded {
        try WAV.decode(SecureStore.readEncrypted(Self.folder(production).appendingPathComponent(name)))
    }

    func removeFile(_ name: String?, production: UUID) {
        guard let name else { return }
        try? FileManager.default.removeItem(at: Self.folder(production).appendingPathComponent(name))
    }

    func exportURL(_ doc: ProductionDocument) -> URL? {
        guard let f = doc.exportedFile else { return nil }
        let url = Self.folder(doc.id).appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func playbackItem(_ doc: ProductionDocument) -> PlaybackItem? {
        guard let url = exportURL(doc) else { return nil }
        let subtitle = [doc.division.displayName, doc.showID.map { "\($0) · S\(doc.season)E\(doc.episode)" }].compactMap { $0 }.joined(separator: " · ")
        return PlaybackItem(title: doc.title, subtitle: subtitle, url: url, artworkSymbol: doc.artworkSymbol, isAIGenerated: true,
                            kind: doc.division == .asmr ? .sleep : .spoken)
    }
}
