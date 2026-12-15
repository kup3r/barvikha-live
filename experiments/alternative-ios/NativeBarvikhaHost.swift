// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import UIKit

@MainActor final class NativeBarvikhaHost: ObservableObject {
    weak var presenter: UIViewController?
    let model: LauncherModel
    @Published var message = ""
    @Published var busy = false
    @Published var progress = 0.0
    @Published var panel = false
    private var operation: NativeResourceStore.Operation?
    private let idleOwner = UUID()
    private var evidence = [String:Any]()
    private var events = [[String:Any]]()
    private let defaults = UserDefaults.standard
    init(model: LauncherModel) {
        self.model = model
        if let file = Bundle.main.url(forResource:"native-bootstrap",withExtension:"json"),
           let data = try? Data(contentsOf:file),let seed = try? JSONSerialization.jsonObject(with:data) as? [String:String] {
            for (key,value) in seed where defaults.string(forKey:key)?.isEmpty != false && !value.isEmpty { defaults.set(value,forKey:key) }
        }
        message = NativeResourceStore.shared.snapshot.hasPlayableInstallation ? "Кэш нового движка установлен":"Нужна установка кэша нового движка"
        model.resourceStatus = message
    }
    func openPanel() { panel = true }
    func cancel() { operation?.cancel() }
    func install(then continuation:(()->Void)? = nil) {
        guard !busy else { return }
        let text = (defaults.string(forKey:"barvikha.nativeCacheOrigin") ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url = URL(string:text), let origin = NativeResourceStore.origin(url),
              origin == url || origin.absoluteString+"/" == url.absoluteString else {
            message = "Укажи адрес подготовленного кэша в разделе «Сервер и кэш». Это HTTP-адрес файлов, отдельно от IP игрового сервера."
            panel = true;return
        }
        busy = true;progress = 0;message = "Установка адаптированного кэша…"
        NativeGameplayIdleTimer.shared.setResourceActive(idleOwner,true)
        model.resourceBusy = true;model.resourceProgress = 0;model.resourceStatus = message
        operation = NativeResourceStore.shared.cacheDevelopment(origin:origin,progress:{ [weak self] state in
            DispatchQueue.main.async {
                guard let self else { return }
                self.progress = state.totalBytes>0 ? Double(state.completedBytes)/Double(state.totalBytes):0
                self.message = state.completedBytes==state.totalBytes ? "Проверка карты, скелетов и анимаций…":
                    "Кэш нового движка: \(ByteCountFormatter.string(fromByteCount:state.completedBytes,countStyle:.file)) / \(ByteCountFormatter.string(fromByteCount:state.totalBytes,countStyle:.file))"
                self.model.resourceStatus = self.message;self.model.resourceProgress = self.progress
            }
        },completion:{ [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false;self.operation = nil;self.model.resourceBusy = false
                NativeGameplayIdleTimer.shared.setResourceActive(self.idleOwner,false)
                do {
                    _ = try result.get();try NativeResourceStore.shared.setMode(.installed)
                    guard NativeResourceStore.shared.snapshot.hasPlayableInstallation else { throw CocoaError(.fileReadCorruptFile) }
                    self.message = "Кэш проверен и установлен";self.model.resourceStatus = self.message
                    continuation?()
                } catch { self.message = "Установка не завершена: "+error.localizedDescription;self.panel = true }
            }
        })
    }
    func play() -> Bool {
        guard !busy else { return true }
        guard LauncherValidation.validNickname(model.nickname) else { model.alert = LauncherError.badNickname.localizedDescription;return true }
        if panel { panel=false;DispatchQueue.main.asyncAfter(deadline:.now()+0.5){ [weak self] in _ = self?.play() };return true }
        if !NativeResourceStore.shared.snapshot.hasPlayableInstallation { install { [weak self] in _ = self?.play() };return true }
        do {
            try NativeResourceStore.shared.setMode(.installed)
            let own = (defaults.string(forKey:"customServerHost") ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let port = Int(defaults.string(forKey:"customServerPort") ?? "")
            let endpoint: String
            if !own.isEmpty, let port, (1...65535).contains(port) { endpoint = "\(own):\(port)" }
            else if let selected = model.selected { endpoint = selected.address }
            else { throw CocoaError(.fileReadUnknown) }
            let server = ServerAddress.installedResources
            guard let skinsURL = try NativeResourceStore.shared.installedURL(for:server.path("game/native/samp-skins.json")),
                  let vehicleURL = try NativeResourceStore.shared.installedURL(for:server.path("game/native/vehicles.physics.json")) else { throw CocoaError(.fileNoSuchFile) }
            let skins = try NativeSAMPSkinCatalog(data:Data(contentsOf:skinsURL))
            let coordinates = try NativeSAMPVehicleCoordinates(metadata:Data(contentsOf:vehicleURL))
            let identityKey = "barvikha.nativeInstallationID"
            let identity = defaults.string(forKey:identityKey) ?? String(UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(20))
            defaults.set(identity,forKey:identityKey)
            let installation = try NativeSAMPProtocol.installationID(source:Data(identity.utf8))
            let client = NativeSAMPClient(address:endpoint,nickname:model.nickname,version:.v037,installationID:installation)
            let connection = NativeSAMPWorldConnection(client:client,assetServer:server,vehicleCoordinates:coordinates,skinCatalog:skins)
            attachDiagnostics(to:client,endpoint:endpoint)
            NativeAppSettings.shared.update { $0.frameRate = model.fps }
            let controller = NativeGameViewController(server:server,legacy:connection)
            controller.modalPresentationStyle = .fullScreen
            guard let presenter, presenter.presentedViewController == nil else { panel = false;return true }
            presenter.present(controller,animated:false)
        } catch { message = "Не удалось запустить клиент: "+error.localizedDescription;panel = true }
        return true
    }
    private var reportURL:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("BarvikhaNativeDiagnostics/barvikha-native-report.txt")
    }
    private func attachDiagnostics(to client:NativeSAMPClient,endpoint:String) {
        evidence = ["launchID":UUID().uuidString,"engine":"ZGTA source-native","endpoint":endpoint,
            "version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?",
            "iOS":UIDevice.current.systemVersion,"serverSpawnObserved":false,"ReSAFrameworks":false]
        events = []
        let previousState = client.onState
        client.onState = { [weak self,weak client] state in
            previousState?(state)
            guard let self,let client else { return }
            self.record(client,event:"state:"+state.rawValue)
        }
        let previousRPC = client.onRawRPC
        client.onRawRPC = { [weak self,weak client] rpc in
            previousRPC?(rpc)
            guard let self,let client,rpc.id==61 else { return }
            if var reader = try? NativeSAMPProtocol.Reader(rpc.data,bits:rpc.bits),let id = try? reader.integer(2) {
                self.evidence["lastDialogID"] = Int(id)
            }
            self.record(client,event:"server-dialog")
        }
        let previousSpawn = client.onSpawn
        client.onSpawn = { [weak self,weak client] spawn in
            previousSpawn?(spawn)
            guard let self,let client else { return }
            self.evidence["serverSpawnObserved"] = true;self.evidence["spawnSkin"] = Int(spawn.skin)
            self.evidence["spawnPosition"] = [spawn.position.x,spawn.position.y,spawn.position.z]
            self.record(client,event:"server-spawn")
        }
        record(client,event:"launch")
    }
    private func record(_ client:NativeSAMPClient,event:String) {
        let cache = NativeResourceStore.shared.snapshot
        events.append(["time":ISO8601DateFormatter().string(from:Date()),"event":event])
        if events.count>32 { events.removeFirst(events.count-32) }
        evidence["events"] = events;evidence["state"] = client.state.rawValue
        evidence["InitGameRPC139"] = client.receivedRPCs.contains(139)
        evidence["receivedRPCs"] = client.receivedRPCs.sorted().map(Int.init)
        evidence["lastFailure"] = client.lastFailure.map{$0 as Any} ?? NSNull()
        evidence["cacheContentID"] = cache.installedContentID.map{$0 as Any} ?? NSNull()
        evidence["cacheFiles"] = cache.installedFiles;evidence["cacheBytes"] = cache.installedBytes
        evidence["nativeCacheVerified"] = cache.hasPlayableInstallation
        do {
            try FileManager.default.createDirectory(at:reportURL.deletingLastPathComponent(),withIntermediateDirectories:true)
            try JSONSerialization.data(withJSONObject:evidence,options:[.sortedKeys,.prettyPrinted]).write(to:reportURL,options:.atomic)
        } catch { NSLog("Native diagnostic save failed: %@",error.localizedDescription) }
    }
    func exportReport() {
        guard FileManager.default.fileExists(atPath:reportURL.path),var top = presenter else { message="Отчёт появится после попытки входа в игру";return }
        while let presented = top.presentedViewController { top = presented }
        let share = UIActivityViewController(activityItems:[reportURL],applicationActivities:nil)
        share.popoverPresentationController?.sourceView = top.view
        share.popoverPresentationController?.sourceRect = CGRect(x:top.view.bounds.midX,y:top.view.bounds.midY,width:1,height:1)
        top.present(share,animated:true)
    }
}

@MainActor final class NativeBarvikhaLauncherController: UIViewController {
    private let model = LauncherModel()
    private lazy var host = NativeBarvikhaHost(model:model)
    override func viewDidLoad() {
        super.viewDidLoad();host.presenter = self
        let content = NativeBarvikhaLauncherRoot(model:model,host:host)
        let child = UIHostingController(rootView:content)
        addChild(child);view.addSubview(child.view);child.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([child.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),child.view.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo:view.topAnchor),child.view.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        child.didMove(toParent:self)
    }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
}

private struct NativeBarvikhaLauncherRoot: View {
    @ObservedObject var model:LauncherModel
    @ObservedObject var host:NativeBarvikhaHost
    var body:some View {
        LauncherView(model:model,nativePlay:{host.play()},nativeDiagnostics:{host.openPanel()})
            .preferredColorScheme(.dark)
            .sheet(isPresented:$host.panel) { NativeBarvikhaPanel(host:host) }
    }
}
private struct NativeBarvikhaPanel: View {
    @ObservedObject var host:NativeBarvikhaHost
    @AppStorage("customServerHost") private var server=""
    @AppStorage("customServerPort") private var port="1165"
    @AppStorage("barvikha.nativeCacheOrigin") private var origin=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        NavigationStack {
            Form {
                Section("Свой CRMP / SA-MP сервер") {
                    TextField("IP или домен сервера",text:$server).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("UDP-порт",text:$port).keyboardType(.numberPad)
                    Text("Никнейм берётся с главного экрана. Вход и спавн определяет сервер.").font(.caption)
                }
                Section("Кэш нового движка") {
                    TextField("Адрес подготовленного кэша: http://ПК:порт",text:$origin).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Text(host.message).font(.callout).textSelection(.enabled)
                    if host.busy { ProgressView(value:host.progress);Button("Остановить установку"){host.cancel()} }
                    else { Button("Установить или проверить обновление кэша"){host.install()} }
                    Text("Для первой установки подготовленный кэш передаётся с Windows-ПК в той же Wi-Fi сети. После установки файлы остаются на iPhone. Старый кэш сохраняется отдельно.").font(.caption)
                    Text("Пакет для первого входа: карта Барвихи, персонаж, Divo и такси. Остальные модели и звуки ещё предстоит перенести.").font(.caption)
                }
                Section { Button("Сохранить и играть"){dismiss();DispatchQueue.main.asyncAfter(deadline:.now()+0.4){_ = host.play()}}.disabled(host.busy) }
                Section { Button("Экспорт отчёта о подключении"){host.exportReport()} }
            }.navigationTitle("Сервер и кэш").toolbar { Button("Готово"){dismiss()} }
        }.preferredColorScheme(.dark)
    }
}
