import Foundation
import CryptoKit
import Combine
import UIKit

struct Server: Codable, Identifiable, Equatable {
    let id: Int
    let name: String
    let host: String
    let port: Int
    var address: String { "\(host):\(port)" }
}

struct CachePackage: Codable {
    let version: Int
    let url: URL
    let bytes: Int64
    let sha256: String
    let platform: String
}

struct LauncherConfig: Codable {
    let serversUrl: URL
    let servers: [Server]
    let iosCache: CachePackage?
    let news: [ProjectNews]
    let gameResources: ResourcePackage
}

struct ProjectNews: Codable, Identifiable {
    let text: String
    let image: URL
    var id: String { image.absoluteString }
}

struct RemoteServer: Codable {
    let address: String
    let players: Int
    let maxplayers: Int
}

enum LauncherError: LocalizedError {
    case invalidResponse, noIOSPackage, invalidPackage, hashMismatch, badNickname
    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Сервис вернул некорректный ответ."
        case .noIOSPackage: return "Кэш для iOS ещё не опубликован. Android-кэш не является игровым клиентом iOS."
        case .invalidPackage: return "Пакет не предназначен для iOS или имеет неверный размер."
        case .hashMismatch: return "Контрольная сумма архива не совпала."
        case .badNickname: return "Ник: 3–24 латинских символа, цифры и _. Первый символ — буква."
        }
    }
}

enum LauncherValidation {
    static func validNickname(_ name: String) -> Bool {
        name.range(of: #"\A[A-Za-z][A-Za-z0-9_]{2,23}\z"#, options: .regularExpression) != nil
    }
    static func serverInfo(_ server: Server, in list: [RemoteServer]) -> RemoteServer? {
        list.first { $0.address == server.address }
    }
    static func validate(_ package: CachePackage) throws {
        guard package.platform == "ios", package.url.scheme == "https", package.bytes > 0,
              package.sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
        else { throw LauncherError.invalidPackage }
    }
    static func sha256(of file: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var hasher = SHA256()
        while let chunk = try input.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor final class LauncherModel: ObservableObject {
    let config: LauncherConfig
    @Published var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: "nickname") }
    }
    @Published var selectedID: Int {
        didSet { UserDefaults.standard.set(selectedID, forKey: "server") }
    }
    @Published var online = "Данные сервера ещё не запрошены"
    @Published var status = "Кэш для iOS ещё не опубликован"
    @Published var refreshing = false
    @Published var downloading = false
    @Published var alert: String?
    @Published var needsReSAInstall = false
    @Published var serverCounts: [String: RemoteServer] = [:]
    @Published var fps = UserDefaults.standard.object(forKey: "fps") as? Int ?? 60 { didSet { UserDefaults.standard.set(fps, forKey: "fps") } }
    @Published var chatLines = UserDefaults.standard.object(forKey: "chatLines") as? Int ?? 8 { didSet { UserDefaults.standard.set(chatLines, forKey: "chatLines") } }
    @Published var boldGameFont = UserDefaults.standard.bool(forKey: "boldGameFont") { didSet { UserDefaults.standard.set(boldGameFont, forKey: "boldGameFont") } }
    @Published var resourceBusy = false
    @Published var resourceProgress = 0.0
    @Published var resourceStatus = "Полный кэш ещё не установлен"
    @Published var installedResources: ResourceReceipt?
    private var resourceTask: Task<Void, Never>?
    var resourceRoot: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BarvikhaResources") }
    private var downloadTask: Task<Void, Never>?

    init() {
        do {
            guard let url = Bundle.main.url(forResource: "launcher", withExtension: "json") else {
                throw LauncherError.invalidResponse
            }
            config = try JSONDecoder().decode(LauncherConfig.self, from: Data(contentsOf: url))
        } catch { fatalError("Cannot load bundled launcher.json: \(error)") }
        nickname = UserDefaults.standard.string(forKey: "nickname") ?? ""
        let stored = UserDefaults.standard.integer(forKey: "server")
        selectedID = config.servers.contains(where: { $0.id == stored }) ? stored : (config.servers.first?.id ?? 1)
        installedResources = GameResourceInstaller.receipt(in: resourceRoot)
        if let receipt = installedResources { resourceStatus = receipt.complete ? "Кэш установлен: \(receipt.files.count) файлов. Движок пока не подключён." : "Установлена только база. Нужен полный кэш." }
    }

    var selected: Server? { config.servers.first { $0.id == selectedID } }

    func selectionChanged() {
        online = "Статус не проверен"
    }

    func refresh() async {
        guard !refreshing, let selection = selected else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            var request = URLRequest(url: config.serversUrl)
            request.timeoutInterval = 20
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.setValue("BarvikhaRevival/0.4", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1024 * 1024 else {
                throw LauncherError.invalidResponse
            }
            let list = try JSONDecoder().decode([RemoteServer].self, from: data)
            serverCounts = Dictionary(list.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
            guard selectedID == selection.id else { return }
            if let remote = LauncherValidation.serverInfo(selection, in: list) {
                online = "\(remote.players)/\(remote.maxplayers) игроков · по данным API"
            } else { online = "Сервер отсутствует в ответе сервиса" }
        } catch {
            if selectedID == selection.id { online = "Не удалось обновить онлайн: \(error.localizedDescription)" }
        }
    }

    func download() {
        if downloading { downloadTask?.cancel(); return }
        guard let package = config.iosCache else { alert = LauncherError.noIOSPackage.localizedDescription; return }
        downloading = true
        status = "Загрузка архива iOS…"
        // A future iOS package is staged only. Installing game data needs the native client contract.
        downloadTask = Task {
            defer { downloading = false }
            do {
                try LauncherValidation.validate(package)
                var request = URLRequest(url: package.url)
                request.timeoutInterval = 60
                let (temporary, response) = try await URLSession.shared.download(for: request)
                defer { try? FileManager.default.removeItem(at: temporary) }
                guard (response as? HTTPURLResponse)?.statusCode == 200,
                      response.url?.scheme == "https" else { throw LauncherError.invalidResponse }
                let attrs = try FileManager.default.attributesOfItem(atPath: temporary.path)
                guard (attrs[.size] as? NSNumber)?.int64Value == package.bytes else { throw LauncherError.invalidPackage }
                status = "Проверка SHA-256…"
                let digest = try await Task.detached(priority: .utility) {
                    try LauncherValidation.sha256(of: temporary)
                }.value
                try Task.checkCancellation()
                guard digest == package.sha256 else { throw LauncherError.hashMismatch }
                let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
                let destination = root.appendingPathComponent("ios-cache-\(package.version)-\(package.sha256).zip")
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: temporary, to: destination)
                status = "Архив iOS проверен и сохранён. Установка в игру требует нативного клиента."
            } catch {
                status = Task.isCancelled ? "Загрузка отменена" : error.localizedDescription
            }
        }
    }

    func resetGameSettings() { fps = 60; chatLines = 8; boldGameFont = false }

    func installResources() {
        guard !resourceBusy else { return }
        resourceBusy = true; resourceProgress = 0; resourceStatus = "Подготовка загрузки…"
        let root = resourceRoot, package = config.gameResources
        resourceTask = Task {
            let job = Task.detached(priority: .utility) {
                try await GameResourceInstaller.install(package, root: root) { value, text in
                    Task { @MainActor in self.resourceProgress = value; self.resourceStatus = text }
                }
            }
            do {
                installedResources = try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
                resourceStatus = "Кэш установлен: \(installedResources?.files.count ?? 0) файлов. Движок пока не подключён."
            } catch { resourceStatus = Task.isCancelled ? "Загрузка отменена. Прежние файлы сохранены." : error.localizedDescription }
            resourceBusy = false
        }
    }

    func verifyResources() {
        guard !resourceBusy, let receipt = installedResources else { return }
        resourceBusy = true; resourceProgress = 0; resourceStatus = "Проверка файлов…"
        let root = resourceRoot
        resourceTask = Task {
            let job = Task.detached(priority: .utility) {
                try GameResourceInstaller.verify(receipt, root: root) { value, text in
                    Task { @MainActor in self.resourceProgress = value; self.resourceStatus = text }
                }
            }
            do {
                try await withTaskCancellationHandler(operation: { try await job.value }, onCancel: { job.cancel() })
                resourceStatus = "Проверено: \(receipt.files.count) файлов. Движок пока не подключён."
            } catch { resourceStatus = Task.isCancelled ? "Проверка отменена" : error.localizedDescription }
            resourceBusy = false
        }
    }
    func cancelResources() { resourceTask?.cancel() }

    func prepareLaunch() {
        guard let server = selected, let link = ExternalClient.joinLink(for: server) else { return }
        needsReSAInstall = false
        guard UIApplication.shared.canOpenURL(link) else {
            needsReSAInstall = true
            alert = "Установи ReSA с официального сайта и вернись в лаунчер. Совместимость с Барвихой пока не проверена. Ник задаётся в самом ReSA."
            return
        }
        UIApplication.shared.open(link, options: [:]) { [weak self] opened in
            Task { @MainActor in
                guard let self else { return }
                if opened { self.online = "Адрес передан в ReSA. Результат соединения смотри в игровом клиенте." }
                else { self.alert = "Не удалось открыть ReSA. Проверь установку игрового клиента." }
            }
        }
    }

    func openReSADownload() {
        needsReSAInstall = false
        UIApplication.shared.open(ExternalClient.downloadURL)
    }
}
