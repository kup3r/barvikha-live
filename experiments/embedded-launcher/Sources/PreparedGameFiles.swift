import Foundation

enum PreparedGameFiles {
    private struct FileRecord: Codable { let path: String; let bytes: UInt64 }
    private struct Receipt: Codable {
        let version: Int
        let sourceDirectory: String
        let sourceHash: String
        let job: String
        let files: [FileRecord]
    }
    // New working directory also drops native material/streaming caches created
    // before the named texture dictionaries and offline model definitions.
    private static let version = 4
    private static let required = [
        "textures/game.bin", "textures/interiors.bin", "textures/multiplayer.bin", "textures/menu.bin", "textures/mobile.bin", "textures/player.bin", "textures/txd.bin",
        "textures/game.img", "textures/interiors.img", "textures/multiplayer.img", "textures/mpcoll.img", "textures/player.img", "TEXT/american.gxt",
        "models/game.img", "models/gta3.img", "models/interiors.img", "models/gta_int.img", "models/multiplayer.img", "models/multiplayer_col.img", "models/clothes.img", "models/player.img",
        "models/anim.img", "models/cuts.img", "models/carrec.img", "models/script.img", "models/multiplayer_script.img", "data/gta.dat", "data/script/main.scm",
        "model-conversion-report.json", "texture-conversion-report.json", "world-paths.json"
    ]

    static func prepare(_ receipt: ResourceReceipt, source: URL, work: URL, progress: @escaping (Double, String) -> Void) throws -> URL {
        let fm = FileManager.default
        let pointer = work.appendingPathComponent("prepared.json")
        if let data = try? Data(contentsOf: pointer), let saved = try? JSONDecoder().decode(Receipt.self, from: data),
           saved.version == version, saved.sourceDirectory == receipt.directory, saved.sourceHash == receipt.archiveSHA256,
           saved.job.range(of: #"\Ajob-[A-Fa-f0-9-]{36}\z"#, options: .regularExpression) != nil,
           Set(saved.files.map(\.path)) == Set(required) {
            let root = work.appendingPathComponent(saved.job).appendingPathComponent("Documents")
            let intact = saved.files.allSatisfy { item in
                let file = root.appendingPathComponent(item.path)
                guard let attributes = try? fm.attributesOfItem(atPath: file.path), attributes[.type] as? FileAttributeType == .typeRegular,
                      (attributes[.size] as? NSNumber)?.uint64Value == item.bytes else { return false }
                if item.path.hasSuffix(".bin") {
                    guard let reader = try? FileHandle(forReadingFrom: file) else { return false }
                    defer { try? reader.close() }
                    guard let prefix = try? reader.read(upToCount: 4), prefix == Data("RSC1".utf8) else { return false }
                }
                return true
            }
            if intact { progress(1, "Файлы движка уже подготовлены"); return root }
        }
        progress(0, "Подготовка рабочей папки…")
        let root = try NativeProjection.prepare(receipt, source: source, work: work) { value, message in progress(value * 0.2, message) }
        try LegacyTextureAdapter.prepare(root: root) { value, message in progress(0.2 + value * 0.8, message) }
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("model-conversion-report.json").path) else { throw ResourceError.unsafePath }
        let files = try required.map { path -> FileRecord in
            let attributes = try fm.attributesOfItem(atPath: root.appendingPathComponent(path).path)
            guard attributes[.type] as? FileAttributeType == .typeRegular, let size = attributes[.size] as? NSNumber, size.uint64Value > 0 else { throw ResourceError.unsafePath }
            return FileRecord(path: path, bytes: size.uint64Value)
        }
        let saved = Receipt(version: version, sourceDirectory: receipt.directory, sourceHash: receipt.archiveSHA256, job: root.deletingLastPathComponent().lastPathComponent, files: files)
        try JSONEncoder().encode(saved).write(to: pointer, options: .atomic)
        progress(1, "Файлы движка подготовлены")
        return root
    }
}
