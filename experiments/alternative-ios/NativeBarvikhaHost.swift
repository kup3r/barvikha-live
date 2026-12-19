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
    private var fullCacheTask:Task<Void,Never>?
    private let idleOwner = UUID()
    private var evidence = [String:Any]()
    private var events = [[String:Any]]()
    private let defaults = UserDefaults.standard
    init(model: LauncherModel) {
        self.model = model
        if defaults.integer(forKey:"barvikha.nativeInterfaceRevision")<2 {
            NativeAppSettings.shared.update{$0.radarCircular=false;$0.touchControlsAlwaysVisible=true}
            defaults.set(2,forKey:"barvikha.nativeInterfaceRevision")
        }
        if let file = Bundle.main.url(forResource:"native-bootstrap",withExtension:"json"),
           let data = try? Data(contentsOf:file),let seed = try? JSONSerialization.jsonObject(with:data) as? [String:String] {
            for (key,value) in seed where defaults.string(forKey:key)?.isEmpty != false && !value.isEmpty { defaults.set(value,forKey:key) }
        }
        message = NativeResourceStore.shared.snapshot.hasPlayableInstallation ? "Кэш нового движка установлен":"Нужна установка кэша нового движка"
        model.resourceStatus = message
    }
    func openPanel() { panel = true }
    func cancel() { operation?.cancel();fullCacheTask?.cancel() }
    private var expectedContentID:String? {
        if let models=BarvikhaBundledExpansion.bundled{return models.contentID}
        return Bundle.main.url(forResource:"public-cache",withExtension:"json").flatMap{try? Data(contentsOf:$0)}
            .flatMap{try? JSONDecoder().decode(BarvikhaPublishedCache.self,from:$0)}?.contentID
    }
    func install(then continuation:(()->Void)? = nil) {
        guard !busy else { return }
        let snapshot=NativeResourceStore.shared.snapshot
        if model.installedResources?.complete == true,snapshot.hasPlayableInstallation,snapshot.installedContentID==expectedContentID {continuation?();return}
        if model.installedResources?.complete != true {installFullCache(then:continuation);return}
        if let models=BarvikhaBundledExpansion.bundled,snapshot.hasPlayableInstallation,snapshot.installedContentID==models.baseContentID {
            installModels(models,then:continuation);return
        }
        if let url=Bundle.main.url(forResource:"public-cache",withExtension:"json"),
           let bytes=try? Data(contentsOf:url),let spec=try? JSONDecoder().decode(BarvikhaPublishedCache.self,from:bytes) {
            installPublished(spec,then:continuation);return
        }
        message="В сборке отсутствует корректный каталог ресурсов. Установи актуальную IPA."
        panel=true
    }
    private func installFullCache(then continuation:(()->Void)?) {
        busy=true;model.resourceBusy=true;progress=0
        message="Загрузка полного кэша Барвихи…";model.resourceStatus=message
        NativeGameplayIdleTimer.shared.setResourceActive(idleOwner,true)
        let root=model.resourceRoot
        let bundled=Bundle.main.url(forResource:"public-full-cache",withExtension:"json").flatMap{try? Data(contentsOf:$0)}
        let package=bundled.flatMap{try? JSONDecoder().decode(ResourcePackage.self,from:$0)} ?? model.config.gameResources
        fullCacheTask=Task { [weak self] in
            guard let self else{return}
            let job=Task.detached(priority:.utility) {
                try await GameResourceInstaller.install(package,root:root) {value,text in
                    Task{@MainActor in
                        self.progress=value;self.message=text
                        self.model.resourceProgress=value;self.model.resourceStatus=text
                    }
                }
            }
            do {
                let receipt=try await withTaskCancellationHandler(operation:{try await job.value},onCancel:{job.cancel()})
                self.model.installedResources=receipt
                self.busy=false;self.model.resourceBusy=false;self.fullCacheTask=nil
                NativeGameplayIdleTimer.shared.setResourceActive(self.idleOwner,false)
                self.install(then:continuation)
            } catch {
                self.busy=false;self.model.resourceBusy=false;self.fullCacheTask=nil
                NativeGameplayIdleTimer.shared.setResourceActive(self.idleOwner,false)
                self.message="Полный кэш не установлен: "+error.localizedDescription;self.panel=true
            }
        }
    }
    private func installPublished(_ spec:BarvikhaPublishedCache,then continuation:(()->Void)?) {
        if NativeResourceStore.shared.snapshot.hasPlayableInstallation,
           NativeResourceStore.shared.snapshot.installedContentID==spec.contentID {
            finishBaseInstall(then:continuation);return
        }
        busy=true;progress=0;message="Загрузка ресурсов движка…";model.resourceBusy=true
        NativeGameplayIdleTimer.shared.setResourceActive(idleOwner,true)
        operation=NativeResourceStore.shared.installPublished(spec,progress:{[weak self] state in
            guard let self else{return}
            self.progress=state.totalBytes>0 ? Double(state.completedBytes)/Double(state.totalBytes):0
            let stage=state.phase=="Загрузка кэша" ? "Загрузка ресурсов движка":"Проверка и установка ресурсов"
            self.message=stage+": "+ByteCountFormatter.string(fromByteCount:state.completedBytes,countStyle:.file)+" / "+ByteCountFormatter.string(fromByteCount:state.totalBytes,countStyle:.file)
            self.model.resourceStatus=self.message;self.model.resourceProgress=self.progress
        },completion:{[weak self] result in
            guard let self else{return};self.busy=false;self.model.resourceBusy=false;self.operation=nil
            NativeGameplayIdleTimer.shared.setResourceActive(self.idleOwner,false)
            do {
                _ = try result.get();try NativeResourceStore.shared.setMode(.installed)
                guard NativeResourceStore.shared.snapshot.hasPlayableInstallation else {throw CocoaError(.fileReadCorruptFile)}
                self.finishBaseInstall(then:continuation)
            } catch {self.message="Установка не завершена: "+error.localizedDescription;self.panel=true}
        })
    }
    private func finishBaseInstall(then continuation:(()->Void)?) {
        if let models=BarvikhaBundledExpansion.bundled {installModels(models,then:continuation);return}
        message="Кэш установлен и проверен";model.resourceStatus=message;continuation?()
    }
    private func installModels(_ spec:BarvikhaBundledExpansion,then continuation:(()->Void)?) {
        busy=true;model.resourceBusy=true;progress=0;message="Установка дополнительных моделей…"
        NativeGameplayIdleTimer.shared.setResourceActive(idleOwner,true)
        operation=NativeResourceStore.shared.installBundled(spec,progress:{[weak self] state in
            guard let self else{return};self.progress=state.totalBytes>0 ? Double(state.completedBytes)/Double(state.totalBytes):0
            self.message="Проверка моделей: \(state.completedFiles) / \(state.totalFiles)";self.model.resourceStatus=self.message;self.model.resourceProgress=self.progress
        },completion:{[weak self] result in
            guard let self else{return};self.busy=false;self.model.resourceBusy=false;self.operation=nil
            NativeGameplayIdleTimer.shared.setResourceActive(self.idleOwner,false)
            do {
                _ = try result.get();try NativeResourceStore.shared.setMode(.installed)
                guard NativeResourceStore.shared.snapshot.hasPlayableInstallation,NativeResourceStore.shared.snapshot.installedContentID==spec.contentID else{throw CocoaError(.fileReadCorruptFile)}
                self.message="Кэш и \(spec.skinCount) скинов установлены";self.model.resourceStatus=self.message;continuation?()
            }catch{self.message="Модели не установлены: "+error.localizedDescription;self.panel=true}
        })
    }
    func play() -> Bool {
        guard !busy else { return true }
        guard LauncherValidation.validNickname(model.nickname) else { model.alert = LauncherError.badNickname.localizedDescription;return true }
        if panel { panel=false;DispatchQueue.main.asyncAfter(deadline:.now()+0.5){ [weak self] in _ = self?.play() };return true }
        let expected=expectedContentID
        if model.installedResources?.complete != true || !NativeResourceStore.shared.snapshot.hasPlayableInstallation ||
            NativeResourceStore.shared.snapshot.installedContentID != expected {
            install { [weak self] in _ = self?.play() };return true
        }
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
            model.fps=defaults.object(forKey:"fps") as? Int ?? model.fps
            NativeAppSettings.shared.update { $0.frameRate = model.fps }
            let controller = NativeGameViewController(server:server,legacy:connection)
            controller.modalPresentationStyle = .fullScreen
            guard let presenter, presenter.presentedViewController == nil else { panel = false;return true }
            presenter.present(controller,animated:false)
            for delay in [8.0,25.0] {
                DispatchQueue.main.asyncAfter(deadline:.now()+delay){[weak self,weak controller,weak client] in
                    guard let self,let controller,let client,controller.viewIfLoaded?.window != nil else{return}
                    self.evidence["gameplay"]=controller.barvikhaGameplayReport();self.record(client,event:"runtime-snapshot")
                }
            }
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
        let observed=Set((evidence["receivedRPCs"] as? [Int] ?? [])+client.receivedRPCs.map(Int.init))
        evidence["InitGameRPC139"] = observed.contains(139)
        evidence["receivedRPCs"] = observed.sorted()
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
                    Text(host.message).font(.callout).textSelection(.enabled)
                    if host.busy { ProgressView(value:host.progress);Button("Остановить установку"){host.cancel()} }
                    else { Button("Установить или проверить обновление кэша"){host.install()} }
                    Text("Полный исходный кэш: 5,55 ГБ, все файлы Барвихи. Загрузка из интернета, ПК не нужен. Уже установленный полный кэш сохраняется.").font(.caption)
                    Text("Подготовленный пакет движка: 1,23 ГБ. Нативный перенос всех 405 машин и 302 скинов учитывается отдельно от загрузки исходников.").font(.caption)
                }
                Section { Button("Сохранить и играть"){dismiss();DispatchQueue.main.asyncAfter(deadline:.now()+0.4){_ = host.play()}}.disabled(host.busy) }
                Section { Button("Экспорт отчёта о подключении"){host.exportReport()} }
            }.navigationTitle("Сервер и кэш").toolbar { Button("Готово"){dismiss()} }
        }.preferredColorScheme(.dark)
    }
}
