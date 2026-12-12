import Foundation
import CryptoKit

// Mobile TexDBs are global in the old Android loader. The embedded engine
// also opens a named textures/<IDE texture dictionary>.bin for model materials.
// Build those real dictionaries from the verified cache; never paint substitutes.
enum WorldTextureDictionaries {
    struct Record: Codable {
        let source: String
        let offset: UInt64
        let bytes: Int
        let header: String
        let name: String
        var attributes: String? = nil
    }
    struct Plan: Codable { let version: Int; let dictionaries: [String: [Record]]; let missing: [String: [String]] }
    private struct Receipt: Codable { let planSHA256: String; let files: [String: UInt64] }
    private static func word(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) | UInt32(data[offset+1]) << 8 | UInt32(data[offset+2]) << 16 | UInt32(data[offset+3]) << 24
    }
    private static func words(_ values: [UInt32]) -> Data {
        var data = Data()
        for value in values { var little = value.littleEndian; withUnsafeBytes(of: &little) { data.append(contentsOf: $0) } }
        return data
    }
    static func prepare(root: URL, planData: Data, progress: (Double, String) -> Void = { _,_ in }) throws {
        let fm = FileManager.default
        let hash = SHA256.hash(data: planData).map { String(format: "%02x", $0) }.joined()
        let pointer = root.appendingPathComponent("world-texture-dictionaries.json")
        let plan = try JSONDecoder().decode(Plan.self, from: planData)
        guard plan.version == 1, !plan.dictionaries.isEmpty else { throw ResourceError.unsafePath }
        let reserved: Set<String> = ["game","interiors","multiplayer","mobile","menu","player","txd"]
        for (name, records) in plan.dictionaries {
            guard name.range(of: #"\A[a-z0-9_-]{1,31}\z"#, options: .regularExpression) != nil,
                  !reserved.contains(name), !records.isEmpty else { throw ResourceError.unsafePath }
        }
        if let data = try? Data(contentsOf: pointer), let saved = try? JSONDecoder().decode(Receipt.self, from: data),
           saved.planSHA256 == hash, Set(saved.files.keys) == Set(plan.dictionaries.keys), saved.files.allSatisfy({ name, size in
               let file = root.appendingPathComponent("textures/\(name).bin")
               guard let attrs = try? fm.attributesOfItem(atPath: file.path), attrs[.type] as? FileAttributeType == .typeRegular,
                     (attrs[.size] as? NSNumber)?.uint64Value == size, let stream = try? FileHandle(forReadingFrom: file) else { return false }
               defer { try? stream.close() }
               return (try? stream.read(upToCount: 4)) == Data("RSC1".utf8)
           }) { progress(1, "Словари текстур уже подготовлены"); return }
        var files: [String: UInt64] = [:]
        for (index, name) in plan.dictionaries.keys.sorted().enumerated() {
            files[name] = try autoreleasepool {
                try write(root: root, name: name, records: plan.dictionaries[name]!)
            }
            if index % 25 == 0 || index+1 == plan.dictionaries.count {
                progress(Double(index+1)/Double(plan.dictionaries.count), "Текстуры моделей: \(index+1)/\(plan.dictionaries.count)")
            }
        }
        let saved = Receipt(planSHA256: hash, files: files)
        try JSONEncoder().encode(saved).write(to: pointer, options: .atomic)
        let report: [String: Any] = ["dictionaries": files.count, "payloadBytes": files.values.reduce(0,+), "missingTextureNames": plan.missing,
                                   "pixelPayloads": "original cache records", "runtimeConfirmed": false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: root.appendingPathComponent("world-texture-report.json"), options: .atomic)
    }
    static func write(root: URL, name: String, records: [Record]) throws -> UInt64 {
        let fm = FileManager.default
        let destination = try GameResourceInstaller.safeURL(root: root, path: "textures/\(name).bin")
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var sources: [String: FileHandle] = [:]
        defer { for handle in sources.values { try? handle.close() } }
        var text = "cat=0 name=Default onfoot=5 slow=5 fast=5 defaultformat=2 defaultstream=0\n"
        var offsets: [UInt32] = [], total: UInt64 = 0
        var headers: [Data] = []
        var names: Set<String> = []
        for record in records {
            guard !record.name.isEmpty, record.name.utf8.count <= 31, record.name.utf8.allSatisfy({ $0 >= 32 && $0 < 127 && $0 != 34 && $0 != 92 }),
                  names.insert(record.name.lowercased()).inserted, record.bytes >= 16, record.bytes <= 64*1024*1024 else { throw ResourceError.unsafePath }
            let input = try GameResourceInstaller.safeURL(root: root, path: record.source)
            if sources[record.source] == nil { sources[record.source] = try FileHandle(forReadingFrom: input) }
            let stream = sources[record.source]!
            let size = (try fm.attributesOfItem(atPath: input.path)[.size] as! NSNumber).uint64Value
            guard record.offset <= size, UInt64(record.bytes) <= size-record.offset else { throw ResourceError.unsafePath }
            try stream.seek(toOffset: record.offset)
            let header = try stream.read(upToCount: 16) ?? Data()
            guard header.count == 16, header.map({ String(format: "%02x", $0) }).joined() == record.header,
                  UInt64(word(header, 8))+12 == UInt64(record.bytes) else {
                throw LegacyTextureAdapter.Failure(message: "Запись текстуры изменилась: \(record.name)")
            }
            let width = word(header, 4) & 0xffff, height = word(header, 4) >> 16 & 0x7fff
            guard width > 0, height > 0 else { throw ResourceError.unsafePath }
            let attributes = record.attributes ?? ""
            guard attributes.utf8.allSatisfy({ $0 >= 32 && $0 < 127 && $0 != 34 && $0 != 92 }),
                  !attributes.contains("affiliate=") else { throw ResourceError.unsafePath }
            text += "\"\(record.name)\" width=\(width) height=\(height) \(attributes)\n"
            offsets.append(UInt32(total)); total += UInt64(record.bytes); headers.append(header)
            guard total < 1_500_000_000 else { throw ResourceError.unsafePath }
        }
        let descriptor = Data(text.utf8)
        let toc = words([UInt32(total)] + offsets)
        let tocOffset = UInt32(64 + descriptor.count), dataOffset = tocOffset + UInt32(toc.count)
        let end = UInt64(dataOffset)+total
        // This reader loads pixels from DAT. No fabricated thumbnail pixels.
        let header = words([0x31435352,1,64,UInt32(end),UInt32(records.count),2,64,UInt32(descriptor.count),LegacyTextureAdapter.crc32(descriptor),tocOffset,UInt32(toc.count),LegacyTextureAdapter.crc32(toc),dataOffset,UInt32(total),UInt32(end),0])
        let temporary = destination.appendingPathExtension(UUID().uuidString+".partial")
        guard fm.createFile(atPath: temporary.path, contents: nil) else { throw ResourceError.unsafePath }
        do {
            let writer = try FileHandle(forWritingTo: temporary)
            do {
                try writer.write(contentsOf: header); try writer.write(contentsOf: descriptor); try writer.write(contentsOf: toc)
                for (index, record) in records.enumerated() {
                    let reader = sources[record.source]!
                    try reader.seek(toOffset: record.offset+16)
                    var changed = headers[index]
                    // Affiliated texture names share pixels but have their own name hash.
                    var hash: UInt32 = 0
                    for byte in record.name.lowercased().utf8.prefix(31) { hash = hash &* 33 &+ UInt32(byte) }
                    hash = hash &+ (hash >> 5)
                    changed[0] = UInt8(truncatingIfNeeded: hash); changed[1] = UInt8(truncatingIfNeeded: hash >> 8)
                    try writer.write(contentsOf: changed)
                    var remaining = record.bytes-16
                    while remaining > 0 {
                        try autoreleasepool {
                            let count = min(remaining, 1_048_576)
                            guard let block = try reader.read(upToCount: count), block.count == count else { throw ResourceError.unsafePath }
                            try writer.write(contentsOf: block); remaining -= count
                        }
                    }
                }
                try writer.close()
            } catch { try? writer.close(); throw error }
            guard (try fm.attributesOfItem(atPath: temporary.path)[.size] as! NSNumber).uint64Value == end else { throw ResourceError.unsafePath }
            if fm.fileExists(atPath: destination.path) { _ = try fm.replaceItemAt(destination, withItemAt: temporary) }
            else { try fm.moveItem(at: temporary, to: destination) }
            return end
        } catch {
            try? fm.removeItem(at: temporary); throw error
        }
    }
}
