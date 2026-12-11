import Foundation
import CryptoKit
import CommonCrypto

enum LegacyTextureAdapter {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private static let databases = [("game", "gta3", "dxt"), ("interiors", "gta_int", "dxt"), ("multiplayer", "samp", "dxt"), ("menu", "menu", "dxt"), ("mobile", "mobile", "dxt"), ("player", "player", "pvr"), ("txd", "txd", "dxt")]
    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xedb88320 : 0) }
        return crc
    }
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffffffff
        for byte in data { crc = (crc >> 8) ^ crcTable[Int((crc ^ UInt32(byte)) & 255)] }
        return ~crc
    }
    static func descriptor(_ data: Data, database: String) throws -> Data {
        if data.starts(with: Data("cat=".utf8)) { return data }
        // Fixed old-APK asset codec, scoped to the exact verified samp.txt.
        // These constants are resource-format data, never account credentials.
        guard database == "samp", SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == "066c446083530eadf7bab1c91c47c2c58d16839eab03e9252e507d9a16869348" else {
            throw Failure(message: "Неизвестный формат описания текстур: \(database)")
        }
        let key: [UInt8] = [0xa8,0x1a,0x94,0xfd,0x23,0x9f,0x15,0x19,0x9a,0xfa,0x05,0xaf,0x82,0xab,0x02,0x92]
        let iv: [UInt8] = [0x10,0x2f,0x0a,0x04,0xaf,0xdf,0x10,0x5f,0x38,0x9d,0xa0,0xbf,0xdc,0x0f,0x00,0xaa]
        let length = data.count / 32 * 32
        var output = [UInt8](repeating: 0, count: length + 16), written = 0
        let status = data.withUnsafeBytes { source in
            key.withUnsafeBytes { keyBytes in
                iv.withUnsafeBytes { ivBytes in
                    output.withUnsafeMutableBytes { destination in
                        CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(0), keyBytes.baseAddress, key.count, ivBytes.baseAddress, source.baseAddress, length, destination.baseAddress, destination.count, &written)
                    }
                }
            }
        }
        guard status == kCCSuccess, written == length else { throw Failure(message: "Не удалось прочитать описание samp") }
        var decoded = Data(output.prefix(written)); decoded.append(data.suffix(data.count - length))
        guard SHA256.hash(data: decoded).map({ String(format: "%02x", $0) }).joined() == "23563c484710364baf3c689d0e887283db32d52ede5bb391d243c453693bc6a1" else {
            throw Failure(message: "Контрольная сумма описания samp не совпала")
        }
        return decoded
    }
    static func prepare(root: URL, destinationRoot: URL? = nil, progress: (Double, String) -> Void = { _,_ in }) throws {
        let outputRoot = destinationRoot ?? root
        var reports: [[String: Any]] = []
        for (index, item) in databases.enumerated() {
            let (target, database, variant) = item
            progress(Double(index) / 7, "Текстуры \(index + 1)/7: \(database)")
            reports.append(try autoreleasepool { try wrap(root: root, destination: outputRoot.appendingPathComponent("textures/\(target).bin"), database: database, variant: variant) { written, total in
                let fraction = Double(written) / Double(max(1, total))
                progress((Double(index) + fraction) / 7, "Текстуры \(index + 1)/7: \(database) · \(Int(fraction * 100))%")
            } })
        }
        let report: [String: Any] = ["complete": true, "gameWorldConfirmed": false, "containers": reports]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: outputRoot.appendingPathComponent("texture-conversion-report.json"), options: .atomic)
    }
    private static func sha256(_ url: URL) throws -> String {
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try stream.read(upToCount: 1_048_576), !data.isEmpty else { return false }
            hash.update(data: data)
            return true
        }) {}
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
    private static func word(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) | UInt32(data[offset+1]) << 8 | UInt32(data[offset+2]) << 16 | UInt32(data[offset+3]) << 24
    }
    static func wrap(root: URL, destination: URL, database: String, variant: String, progress: (UInt64, UInt64) -> Void = { _,_ in }) throws -> [String: Any] {
        let fm = FileManager.default
        let folder = root.appendingPathComponent("texdb/\(database)")
        let text = try descriptor(Data(contentsOf: folder.appendingPathComponent(database + ".txt")), database: database)
        guard let string = String(data: text, encoding: .utf8), !text.contains(0) else { throw Failure(message: "Неподдерживаемое описание \(database)") }
        let entries = string.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("\"") }
        let toc = try Data(contentsOf: folder.appendingPathComponent("\(database).\(variant).toc"))
        guard (1...131072).contains(entries.count), toc.count == (entries.count + 1) * 4 else { throw Failure(message: "Индекс текстур \(database) не совпадает с описанием") }
        let dataURL = folder.appendingPathComponent("\(database).\(variant).dat")
        let thumbsURL = folder.appendingPathComponent("\(database).\(variant).tmb")
        let size = try fm.attributesOfItem(atPath: dataURL.path)[.size] as! NSNumber
        let thumbnailSize = try fm.attributesOfItem(atPath: thumbsURL.path)[.size] as! NSNumber
        let dataSize = size.uint64Value, thumbSize = thumbnailSize.uint64Value
        guard dataSize >= 16, dataSize < 2_147_483_648, UInt64(word(toc, 0)) == dataSize else { throw Failure(message: "Неверный размер базы \(database)") }
        let reader = try FileHandle(forReadingFrom: dataURL)
        defer { try? reader.close() }
        let supported: Set<UInt32> = [0x83f0,0x83f1,0x83f2,0x83f3,0x1401,0x8363,0x8033,0x8034]
        for (index, entry) in entries.enumerated() {
            let offset = word(toc, (index + 1) * 4)
            if offset == UInt32.max {
                guard entry.contains("affiliate=") else { throw Failure(message: "Пропущенная текстура в \(database)") }
                continue
            }
            guard UInt64(offset) <= dataSize - 16 else { throw Failure(message: "Текстура за пределами \(database)") }
            try reader.seek(toOffset: UInt64(offset))
            guard let record = try reader.read(upToCount: 12), record.count == 12 else { throw Failure(message: "Оборванная база \(database)") }
            let codec = word(record, 0) >> 16, dimensions = word(record, 4), length = word(record, 8)
            guard supported.contains(codec), dimensions & 0xffff > 0, dimensions >> 16 & 0x7fff > 0, length >= 4, UInt64(offset) + 12 + UInt64(length) <= dataSize else { throw Failure(message: "Неподдерживаемая запись текстуры в \(database)") }
        }
        let total = UInt64(64 + text.count + toc.count) + dataSize + thumbSize
        guard total < 2_147_483_648 else { throw Failure(message: "База \(database) слишком велика") }
        let tocOffset = UInt32(64 + text.count), dataOffset = tocOffset + UInt32(toc.count), thumbOffset = dataOffset + UInt32(dataSize)
        let words: [UInt32] = [0x31435352, 1, 64, UInt32(total), UInt32(entries.count), 2, 64, UInt32(text.count), crc32(text), tocOffset, UInt32(toc.count), crc32(toc), dataOffset, UInt32(dataSize), thumbOffset, UInt32(thumbSize)]
        var header = Data()
        for word in words { var little = word.littleEndian; Swift.withUnsafeBytes(of: &little) { header.append(contentsOf: $0) } }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard !fm.fileExists(atPath: destination.path) else { throw Failure(message: "Контейнер уже существует") }
        let temporary = destination.appendingPathExtension(UUID().uuidString + ".partial")
        guard fm.createFile(atPath: temporary.path, contents: nil) else { throw Failure(message: "Не удалось создать текстурный контейнер") }
        do {
            let writer = try FileHandle(forWritingTo: temporary)
            do {
                try writer.write(contentsOf: header); try writer.write(contentsOf: text); try writer.write(contentsOf: toc)
                var written = UInt64(header.count + text.count + toc.count), lastReported = written
                for input in [dataURL, thumbsURL] {
                    let stream = try FileHandle(forReadingFrom: input)
                    do {
                        while try autoreleasepool(invoking: {
                            guard let block = try stream.read(upToCount: 1_048_576), !block.isEmpty else { return false }
                            try writer.write(contentsOf: block)
                            written += UInt64(block.count)
                            if written - lastReported >= 32 * 1024 * 1024 || written == total { progress(written, total); lastReported = written }
                            return true
                        }) {}
                        try stream.close()
                    } catch { try? stream.close(); throw error }
                }
                try writer.close()
            } catch { try? writer.close(); throw error }
            let actual = try fm.attributesOfItem(atPath: temporary.path)[.size] as! NSNumber
            guard actual.uint64Value == total else { throw Failure(message: "Неполная запись текстур") }
            let hash = try sha256(temporary)
            try fm.moveItem(at: temporary, to: destination)
            return ["database": database, "variant": variant, "textures": entries.count, "bytes": total, "sha256": hash, "thumbnailFormat": "legacy-preserved", "runtimeConfirmed": false]
        } catch { try? fm.removeItem(at: temporary); throw error }
    }
}
