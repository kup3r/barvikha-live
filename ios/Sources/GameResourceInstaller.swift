import Foundation
import CryptoKit
import ZIPFoundation

struct ResourcePackage: Codable {
    let url: URL
    let bytes: Int64
    let sha256: String
    let platform: String
    let unpacked_bytes: Int64
    let files: Int
    let complete: Bool
    let notice: String
}

enum ResourceError: LocalizedError {
    case invalidPackage, invalidResponse, hashMismatch, unsafePath, archiveLimit, damagedFiles, noSpace
    var errorDescription: String? {
        switch self {
        case .invalidPackage: return "Некорректный пакет ресурсов."
        case .invalidResponse: return "Сервер не отдал полный архив."
        case .hashMismatch: return "Контрольная сумма архива не совпала."
        case .unsafePath: return "Небезопасный путь в архиве."
        case .archiveLimit: return "Состав архива не совпал с проверенным пакетом."
        case .damagedFiles: return "Часть установленных файлов повреждена. Переустанови базовые файлы."
        case .noSpace: return "Недостаточно свободного места для установки."
        }
    }
}

struct ResourceFile: Codable { let path: String; let bytes: Int64; let sha256: String }
struct ResourceReceipt: Codable {
    let directory: String
    let archiveSHA256: String
    let platform: String
    let complete: Bool
    let files: [ResourceFile]
}

/// Downloads data only. No executable code is loaded from downloaded packages.
private final class ResourceDownload: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?
    private var task: URLSessionDownloadTask?
    private var session: URLSession?
    private var cancelled = false
    private let destination: URL
    private let size: Int64
    private let progress: (Int64) -> Void
    private var lastUpdate = Date.distantPast
    init(destination: URL, size: Int64, progress: @escaping (Int64) -> Void) {
        self.destination = destination; self.size = size; self.progress = progress
    }
    func download(_ url: URL) async throws -> URL {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                if cancelled { lock.unlock(); continuation.resume(throwing: CancellationError()); return }
                self.continuation = continuation
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = 30
                configuration.timeoutIntervalForResource = 3600
                session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                var request = URLRequest(url: url)
                request.setValue("BarvikhaRevival/0.4", forHTTPHeaderField: "User-Agent")
                task = session!.downloadTask(with: request)
                task!.resume(); lock.unlock()
            }
        }, onCancel: { self.cancel() })
    }
    private func cancel() { lock.lock(); cancelled = true; let current = task; lock.unlock(); current?.cancel() }
    private func finish(_ result: Result<URL, Error>) {
        lock.lock(); let current = continuation; continuation = nil; lock.unlock()
        current?.resume(with: result); session?.finishTasksAndInvalidate()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url?.scheme == "https" ? request : nil)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > size || (totalBytesExpectedToWrite > 0 && totalBytesExpectedToWrite != size) {
            downloadTask.cancel(); finish(.failure(ResourceError.invalidResponse)); return
        }
        if Date().timeIntervalSince(lastUpdate) > 0.2 || totalBytesWritten == size {
            lastUpdate = Date(); progress(totalBytesWritten)
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200,
                  response.url?.scheme == "https",
                  (try FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value == size
            else { throw ResourceError.invalidResponse }
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch { finish(.failure(error)) }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { finish(.failure(error)) }
    }
}

enum GameResourceInstaller {
    static func safeURL(root: URL, path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
              !path.contains("\0"), !parts.contains(".."), !parts.contains(".") else { throw ResourceError.unsafePath }
        let url = root.appendingPathComponent(path).standardizedFileURL
        guard url.path.hasPrefix(root.standardizedFileURL.path + "/") else { throw ResourceError.unsafePath }
        return url
    }
    static func receipt(in root: URL) -> ResourceReceipt? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("active.json")),
              let value = try? JSONDecoder().decode(ResourceReceipt.self, from: data),
              value.directory.hasPrefix("cache-"), UUID(uuidString: String(value.directory.dropFirst(6))) != nil,
              FileManager.default.fileExists(atPath: root.appendingPathComponent(value.directory).path) else { return nil }
        return value
    }
    static func install(_ package: ResourcePackage, root: URL,
                        progress: @escaping (Double, String) -> Void) async throws -> ResourceReceipt {
        guard package.platform == "android-assets", package.url.scheme == "https", package.bytes > 0,
              package.unpacked_bytes > 0, package.files > 0, package.files <= 100000,
              package.sha256.range(of: "^[a-f0-9]{64}$", options: .regularExpression) != nil
        else { throw ResourceError.invalidPackage }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let free = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free >= package.bytes + package.unpacked_bytes + 64 * 1024 * 1024 else { throw ResourceError.noSpace }
        let job = root.appendingPathComponent("staging-" + UUID().uuidString)
        try fm.createDirectory(at: job, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: job) }
        let archiveURL = job.appendingPathComponent("payload.zip")
        let transfer = ResourceDownload(destination: archiveURL, size: package.bytes) { bytes in
            progress(Double(bytes) / Double(package.bytes) * 0.7, "Загрузка: \(bytes / 1048576) / \(package.bytes / 1048576) МБ")
        }
        _ = try await transfer.download(package.url)
        try Task.checkCancellation()
        progress(0.7, "Проверка SHA-256…")
        guard try LauncherValidation.sha256(of: archiveURL) == package.sha256 else { throw ResourceError.hashMismatch }
        let staging = job.appendingPathComponent("files")
        let files = try extract(archiveURL, to: staging, maxBytes: package.unpacked_bytes, fileCount: package.files) { bytes in
            progress(0.75 + Double(bytes) / Double(package.unpacked_bytes) * 0.25, "Распаковка: \(bytes / 1048576) / \(package.unpacked_bytes / 1048576) МБ")
        }
        try Task.checkCancellation()
        let directory = "cache-" + UUID().uuidString
        let active = root.appendingPathComponent(directory)
        let old = receipt(in: root)
        try fm.moveItem(at: staging, to: active)
        let value = ResourceReceipt(directory: directory, archiveSHA256: package.sha256, platform: package.platform,
                                    complete: package.complete, files: files)
        do { try JSONEncoder().encode(value).write(to: root.appendingPathComponent("active.json"), options: .atomic) }
        catch { try? fm.removeItem(at: active); throw error }
        if let old { try? fm.removeItem(at: root.appendingPathComponent(old.directory)) }
        progress(1, "Базовые файлы установлены: \(files.count) файлов. Обновления неполные.")
        return value
    }
    static func extract(_ archiveURL: URL, to staging: URL, maxBytes: Int64, fileCount: Int,
                        progress: (Int64) -> Void) throws -> [ResourceFile] {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: staging.path) else { throw ResourceError.unsafePath }
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            let archive = try Archive(url: archiveURL, accessMode: .read)
            var seen = Set<String>(), files: [ResourceFile] = [], total: Int64 = 0, entries = 0
            for entry in archive {
                try Task.checkCancellation(); entries += 1
                guard entries <= 100000, entry.type != .symlink,
                      entry.uncompressedSize <= UInt64(maxBytes) else { throw ResourceError.archiveLimit }
                let url = try safeURL(root: staging, path: entry.path)
                guard seen.insert(url.path.lowercased()).inserted else { throw ResourceError.unsafePath }
                if entry.type == .directory { try fm.createDirectory(at: url, withIntermediateDirectories: true); continue }
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: url.path, contents: nil) else { throw ResourceError.unsafePath }
                let output = try FileHandle(forWritingTo: url)
                var hasher = SHA256(), count: Int64 = 0
                do {
                    let crc = try archive.extract(entry, bufferSize: 128 * 1024) { data in
                        try Task.checkCancellation(); total += Int64(data.count); count += Int64(data.count)
                        guard total <= maxBytes else { throw ResourceError.archiveLimit }
                        hasher.update(data: data); try output.write(contentsOf: data)
                    }
                    try output.close()
                    guard crc == entry.checksum, count == Int64(entry.uncompressedSize) else { throw ResourceError.damagedFiles }
                } catch { try? output.close(); throw error }
                files.append(ResourceFile(path: entry.path, bytes: count, sha256: hasher.finalize().map { String(format: "%02x", $0) }.joined()))
                progress(total)
            }
            guard total == maxBytes, files.count == fileCount else { throw ResourceError.archiveLimit }
            return files
        } catch { try? fm.removeItem(at: staging); throw error }
    }
    static func verify(_ receipt: ResourceReceipt, root: URL, progress: (Double, String) -> Void) throws {
        let directory = try safeURL(root: root, path: receipt.directory)
        for (index, file) in receipt.files.enumerated() {
            try Task.checkCancellation()
            let url = try safeURL(root: directory, path: file.path)
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.size] as? NSNumber)?.int64Value == file.bytes,
                  try LauncherValidation.sha256(of: url) == file.sha256 else { throw ResourceError.damagedFiles }
            progress(Double(index + 1) / Double(receipt.files.count), "Проверка: \(index + 1) / \(receipt.files.count)")
        }
    }
}
