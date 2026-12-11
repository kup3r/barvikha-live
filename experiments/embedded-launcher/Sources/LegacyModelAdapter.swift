import Foundation

// Fixed asset codecs in the supplied old APK's libclient.so, SHA256
// 2174f80fef3f44b89ae44e2f8d935a5ac47651b3bf92314b620c4ac38c6a4c6f.
// No executable, account, session or launch-proof processing occurs here.
enum LegacyModelAdapter {
    static let paths = ["texdb/gta3.img", "texdb/gta_int.img", "texdb/samp.img", "texdb/player.img", "texdb/SAMPCOL.img"]
    private static let keys: [UInt32: [UInt32]] = [
        0xac134af0: [437858185,4065044607,3868540918,2594741846],
        0x9c128a90: [445656969,4164659503,3845578532,715345443],
        0x9c138a90: [437858185,4065044607,3868581718,2594741846],
        0x15128934: [4196494291,1904456495,354828067,675418659],
        0x15128970: [445656969,4164659503,3845578532,715345443,1711730998,2083322766,3803885367,606745722]
    ]
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private static func word(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) | UInt32(data[offset+1]) << 8 | UInt32(data[offset+2]) << 16 | UInt32(data[offset+3]) << 24
    }
    private static func rotateLeft(_ word: UInt32, _ amount: UInt32) -> UInt32 {
        (word << amount) | (word >> (32 - amount))
    }
    private static func decode128(_ buffer: UnsafeMutableRawBufferPointer, length: Int, key: [UInt32]) {
        for offset in stride(from: 0, to: length, by: 16) {
            var a = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) ^ key[4]
            var b = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset+4, as: UInt32.self)) ^ key[5]
            var c = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset+8, as: UInt32.self)) ^ key[6]
            var d = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset+12, as: UInt32.self)) ^ key[7]
            var sum: UInt32 = 0x9e3779b9 &* 32
            for _ in 0..<32 {
                var index = Int((sum >> 11) & 3)
                let nextC = b &- ((a &+ sum) ^ (rotateLeft(key[index|4], c & 31) &+ (c << 4)) ^ (rotateLeft(key[index], c >> 27) &+ (c >> 5)))
                sum = sum &- 0x9e3779b9
                index = Int(sum & 3)
                let nextA = d &- ((c &+ sum) ^ (rotateLeft(key[index|4], a & 31) &+ (a << 4)) ^ (rotateLeft(key[index], a >> 27) &+ (a >> 5)))
                (a,b,c,d) = (nextA,a,nextC,c)
            }
            for (index, value) in [a,b,c,d].enumerated() {
                buffer.storeBytes(of: (value &- key[index]).littleEndian, toByteOffset: offset + index * 4, as: UInt32.self)
            }
        }
    }
    static func decode(_ data: Data) throws -> Data? {
        guard data.count >= 4, let key = keys[word(data, 0)] else { return nil }
        let xtea = word(data, 0) == 0x15128934
        let start = xtea ? 12 : 16
        guard data.count >= start else { throw Failure(message: "Обрезан заголовок модели") }
        let length = Int(word(data, xtea ? 8 : 4)), blocks = Int(word(data, xtea ? 4 : 8))
        guard length > 0, length <= data.count - start, blocks <= length / 2048 else { throw Failure(message: "Неверные границы модели старого кэша") }
        var payload = Data(data[start..<(start + length)])
        payload.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            if word(data, 0) == 0x15128970 { decode128(buffer, length: blocks * 2048, key: key); return }
            let delta: UInt32 = xtea ? 0x11fa8275 : 0x9e3779b9
            let rounds = xtea ? 16 : 8
            for offset in stride(from: 0, to: blocks * 2048, by: 8) {
                var a = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                var b = UInt32(littleEndian: buffer.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self))
                var sum = delta &* UInt32(rounds)
                for _ in 0..<rounds {
                    if xtea {
                        b = b &- ((((a << 4) ^ (a >> 5)) &+ a) ^ (sum &+ key[Int((sum >> 11) & 3)]))
                        sum = sum &- delta
                        a = a &- ((((b << 4) ^ (b >> 5)) &+ b) ^ (sum &+ key[Int(sum & 3)]))
                    } else {
                        b = b &- (((a << 4) &+ key[2]) ^ (a &+ sum) ^ ((a >> 5) &+ key[3]))
                        a = a &- (((b << 4) &+ key[0]) ^ (b &+ sum) ^ ((b >> 5) &+ key[1]))
                        sum = sum &- delta
                    }
                }
                buffer.storeBytes(of: a.littleEndian, toByteOffset: offset, as: UInt32.self)
                buffer.storeBytes(of: b.littleEndian, toByteOffset: offset + 4, as: UInt32.self)
            }
        }
        // Preserve decoded legacy empty entries too; never invent geometry.
        if payload.count >= 12, (1...0x40).contains(word(payload, 0)), word(payload, 8) == 0x1803ffff {
            guard UInt64(word(payload, 4)) + 12 <= UInt64(payload.count) else { throw Failure(message: "Обрезана геометрия RenderWare") }
        }
        return payload
    }
    static func adapt(_ location: URL, progress: (Double) -> Void = { _ in }) throws -> [String: Any] {
        let size = (try FileManager.default.attributesOfItem(atPath: location.path)[.size] as! NSNumber).uint64Value
        let file = try FileHandle(forUpdating: location)
        defer { try? file.close() }
        let header = try file.read(upToCount: 8) ?? Data()
        guard header.count == 8, header.prefix(4) == Data("VER2".utf8) else { throw Failure(message: "Неизвестный архив моделей: \(location.lastPathComponent)") }
        let count = Int(word(header, 4))
        guard count <= 100000, UInt64(8 + count * 32) <= size else { throw Failure(message: "Неверный индекс IMG") }
        let directory = try file.read(upToCount: count * 32) ?? Data()
        guard directory.count == count * 32 else { throw Failure(message: "Обрезан индекс IMG") }
        var converted: [String: Int] = [:], kinds: [String: Int] = [:]
        var examples: [[String: Any]] = []
        for index in 0..<count {
            try autoreleasepool {
            let entry = index * 32
            let offset = UInt64(word(directory, entry)) * 2048
            let streaming = UInt64(directory[entry+4]) | UInt64(directory[entry+5]) << 8
            let archived = UInt64(directory[entry+6]) | UInt64(directory[entry+7]) << 8
            let bytes = (archived == 0 ? streaming : archived) * 2048
            guard offset <= size, bytes <= size - offset, bytes == 0 || offset >= 8 + UInt64(count * 32) else { throw Failure(message: "Модель выходит за границы IMG") }
            if bytes == 0 { return }
            try file.seek(toOffset: offset)
            let prefix = try file.read(upToCount: 4) ?? Data()
            guard prefix.count == 4 else { throw Failure(message: "Обрезана запись IMG") }
            let magic = word(prefix, 0)
            if keys[magic] != nil {
                guard bytes <= 64 * 1024 * 1024 else { throw Failure(message: "Слишком большая модель") }
                try file.seek(toOffset: offset)
                let original = try file.read(upToCount: Int(bytes)) ?? Data()
                guard UInt64(original.count) == bytes, let payload = try decode(original) else { throw Failure(message: "Не удалось прочитать модель") }
                try file.seek(toOffset: offset)
                try file.write(contentsOf: payload)
                try file.write(contentsOf: Data(repeating: 0, count: Int(bytes) - payload.count))
                converted[String(format: "%08x", magic), default: 0] += 1
                if payload.count >= 4 { kinds[String(format: "%08x", word(payload, 0)), default: 0] += 1 }
                if examples.count < 6 {
                    let name = String(decoding: directory[(entry+8)..<(entry+32)].prefix { $0 != 0 }, as: UTF8.self)
                    examples.append(["file":name,"bytes":payload.count])
                }
            }
            if index % 100 == 0 || index + 1 == count { progress(Double(index + 1) / Double(max(1, count))) }
            }
        }
        return ["bytes":size,"entries":count,"converted":converted,"decodedKinds":kinds,"examples":examples]
    }
    static func prepare(root: URL, progress: (Double, String) -> Void = { _,_ in }) throws {
        var reports: [[String: Any]] = []
        for (index, path) in paths.enumerated() {
            var report = try autoreleasepool { try adapt(root.appendingPathComponent(path)) { fraction in
                progress((Double(index) + fraction) / Double(paths.count), "Модели \(index + 1)/\(paths.count): \(Int(fraction * 100))%")
            } }
            report["path"] = path
            reports.append(report)
        }
        let report: [String: Any] = ["codecVersion":1,"archives":reports,"gameplayConfirmed":false]
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted,.sortedKeys]).write(to: root.appendingPathComponent("model-conversion-report.json"), options: .atomic)
    }
}
