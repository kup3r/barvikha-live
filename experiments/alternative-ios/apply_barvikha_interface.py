"""Native Barvikha artwork, pause/settings, HUD and published-cache entry."""
from pathlib import Path
import shutil

def patch(app:Path):
    here=Path(__file__).resolve().parent
    def edit(file,before,after):
        path=app/file;text=path.read_text(encoding='utf-8')
        if text.count(before)!=1:raise ValueError('Interface patch anchor: '+file+' / '+before[:70])
        path.write_text(text.replace(before,after),encoding='utf-8')
    def method(file,marker,new,scope=''):
        path=app/file;text=path.read_text(encoding='utf-8');start=text.index(marker,text.index(scope) if scope else 0)
        brace=text.index('{',start);end=brace+1;depth=1
        while depth:
            depth+=(text[end]=='{')-(text[end]=='}');end+=1
        path.write_text(text[:start]+new+text[end:],encoding='utf-8')
    target=app/'BarvikhaLauncher'
    shutil.copy2(here/'NativeBarvikhaInterface.swift',target/'NativeBarvikhaInterface.swift')
    shutil.copy2(here/'NativeBarvikhaPauseActions.swift',target/'NativeBarvikhaPauseActions.swift')
    for name in ('NativeBarvikhaQuickDeck.swift','NativeBarvikhaQuickDeckPanel.swift'):
        shutil.copy2(here/name,target/name)
    shutil.copy2(here/'NativeBarvikhaLatency.swift',target/'NativeBarvikhaLatency.swift')
    shutil.copy2(here/'NativeBarvikhaWorldEvidence.swift',target/'NativeBarvikhaWorldEvidence.swift')
    art=here.parent/'embedded-launcher/Resources'
    dest=app/'BarvikhaResources/BarvikhaArt';shutil.copytree(art/'HUD',dest,dirs_exist_ok=True)
    shutil.copy2(art/'engine_loading.png',dest/'engine_loading.png')
    shutil.copy2(here/'public-cache.json',app/'BarvikhaResources/public-cache.json')
    shutil.copy2(here/'public-full-cache.json',app/'BarvikhaResources/public-full-cache.json')

    file='NativeResourceStore.swift'
    edit(file,'import Darwin','import Darwin\nimport ZIPFoundation')
    path=app/file;path.write_text(path.read_text(encoding='utf-8')+'\n'+(here/'NativePublishedCache.inc.swift').read_text(encoding='utf-8'),encoding='utf-8')

    file='NativeGameHUD.swift'
    edit(file,'    let weaponIcon = UIImageView()',(here/'NativeBarvikhaHUD.inc.swift').read_text(encoding='utf-8')+'\n    let weaponIcon = UIImageView()')
    edit(file,'    var font: UIFont = .systemFont(ofSize: 16)', '    var useBarvikhaFont=false\n    var font: UIFont = .systemFont(ofSize: 16)')
    edit(file,'        Self.draw(text ?? "", in: rect, font: font, colour: textColor,','''        if useBarvikhaFont {
            let paragraph=NSMutableParagraphStyle();paragraph.alignment=textAlignment
            (text ?? "").draw(in:rect,withAttributes:[.font:font,.foregroundColor:textColor,.paragraphStyle:paragraph]);return
        }
        Self.draw(text ?? "", in: rect, font: font, colour: textColor,''')
    method(file,'    override var intrinsicContentSize: CGSize {','    override var intrinsicContentSize: CGSize {super.intrinsicContentSize}',scope='class NativeHUDTextLabel:')
    method(file,'    override func drawText(in rect: CGRect) {','    override func drawText(in rect: CGRect) {super.drawText(in:rect)}',scope='class NativeHUDTextLabel:')
    method(file,'    override func layoutSubviews() {','    override func layoutSubviews() {super.layoutSubviews();layoutBarvikhaHUD()}',scope='final class NativeGameHUD:')
    edit(file,'        armour.accessibilityLabel = "Armour \\(protection)"','''        armour.accessibilityLabel = "Armour \\(protection)"
        barvikhaHealth.text="\\(life)%";barvikhaArmour.text="\\(protection)%"''')
    edit(file,'        currentCash = amount','        currentCash = amount;cash.text=Self.barvikhaMoney(amount)')
    edit(file,'        wanted.setLevel(wantedLevel)','        wanted.setLevel(wantedLevel);updateBarvikhaStars(wantedLevel)')
    method(file,'    func loadWeaponIcon(server: ServerAddress, weapon id: Int) {',
           '    func loadWeaponIcon(server: ServerAddress, weapon id: Int) {weaponIcon.image=barvikhaWeapon(id)}')
    method(file,'    override func draw(_ rect: CGRect) {','''    override func draw(_ rect:CGRect) {
        UIColor.black.withAlphaComponent(0.55).setFill();UIBezierPath(roundedRect:rect,cornerRadius:rect.height/2).fill()
        let width=rect.width*CGFloat(max(0,min(1,progress)))
        if width>0 {colour.setFill();UIBezierPath(roundedRect:CGRect(x:0,y:0,width:width,height:rect.height),cornerRadius:rect.height/2).fill()}
    }''',scope='final class NativeHUDBar:')

    file='NativeGameViewController.swift'
    edit(file,'chatFeed.topAnchor.constraint(equalTo: objective.bottomAnchor, constant: 5)',
         'chatFeed.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10)')
    edit(file,'chatFeed.widthAnchor.constraint(lessThanOrEqualToConstant: 390)',
         'chatFeed.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -248)')
    edit(file,'        chatFeed.heavy = UserDefaults.standard.bool(forKey:"boldGameFont")',
         '        chatFeed.heavy = UserDefaults.standard.bool(forKey:"boldGameFont");chatFeed.font=BarvikhaArt.font(11,bold:chatFeed.heavy)')
    method(file,'    @objc private func openPause() {','''    @objc private func openPause() {
        guard presentedViewController==nil else{return};resetControls();synchronizeBarvikhaGeneration()
        let samp=(network.legacy as? NativeSAMPWorldConnection)?.client
        let nick=samp?.nickname ?? UserDefaults.standard.string(forKey:"nickname") ?? "Игрок"
        let id=samp?.localID.map{String($0)} ?? "—"
        let profile=BarvikhaPauseProfile(nickname:nick,id:id,cash:String(network.cash),health:network.health,armour:network.armour)
        let panel=NativeBarvikhaPauseController(profile:profile)
        panel.onMap={[weak self] in self?.openMap()};panel.onOptions={[weak self] in self?.openOptions()}
        panel.onLeave={[weak self] in self?.close()}
        panel.worldEvidence={[weak self] in
            guard let self,!self.gameStopped,self.sessionPlayable else{return nil}
            return BarvikhaWorldEvidence.make(report:self.barvikhaGameplayReport(),
                version:Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String,
                build:Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String,
                cache:NativeResourceStore.shared.snapshot.installedContentID)
        }
        if sessionPlayable,let samp,samp.state == .spawned,!samp.spectating {
            let pausedGeneration=samp.gameplayGeneration
            panel.onQuickDeck={[weak self,weak samp] in
                guard let self,let samp,self.isCurrentBarvikhaMapSession(samp,pausedGeneration) else{return}
                _ = self.accessBarvikhaDeck()
            }
            if let target=barvikhaClientState.activeWaypoint {
                panel.routePreviewTitle=target.displayTitle
                panel.onRoutePreview={[weak self,weak samp] in
                    guard let self,let samp,self.viewIfLoaded?.window != nil,
                          self.presentedViewController==nil,self.legacyDialog==nil,
                          self.isCurrentBarvikhaMapSession(samp,pausedGeneration),samp.state == .spawned,!samp.spectating,
                          self.barvikhaClientState.activeWaypoint==target else{return}
                    self.openBarvikhaMap(focus:target)
                }
            }
            panel.onShortcut={[weak self,weak samp] shortcut in
                guard let self,let samp,!self.gameStopped,self.viewIfLoaded?.window != nil,self.legacyDialog==nil,
                      let active=(self.network.legacy as? NativeSAMPWorldConnection)?.client,active===samp,
                      let command=shortcut.command(openedGeneration:pausedGeneration,currentGeneration:active.gameplayGeneration,
                                                   playable:self.sessionPlayable && active.state == .spawned && !active.spectating,
                                                   uncovered:self.presentedViewController==nil) else{return}
                self.network.sendChat(command)
            }
        }
        panel.modalPresentationStyle = .overFullScreen;present(panel,animated:false)
    }''')
    method(file,'    @objc private func openOptions() {','''    @objc private func openOptions() {
        guard presentedViewController==nil else{return}
        let panel=NativeBarvikhaOptionsController(settings:appSettings)
        panel.modalPresentationStyle = .overFullScreen;present(panel,animated:false)
    }''')
    edit(file,'mapButton.addTarget(self, action: #selector(openMap), for: .touchUpInside)',
         'mapButton.addTarget(self, action: #selector(openPause), for: .touchUpInside)')
    edit(file,'mapButton.leadingAnchor.constraint(equalTo: gameHUD.radar.leadingAnchor)',
         'mapButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor,constant:12)')
    edit(file,'mapButton.topAnchor.constraint(equalTo: gameHUD.radar.topAnchor)',
         'mapButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor,constant:21)')
    edit(file,'mapButton.widthAnchor.constraint(equalTo: gameHUD.radar.widthAnchor)',
         'mapButton.widthAnchor.constraint(equalToConstant:118)')
    edit(file,'mapButton.heightAnchor.constraint(equalTo: gameHUD.radar.heightAnchor)',
         'mapButton.heightAnchor.constraint(equalToConstant:118)')
    edit(file,'    private let worldLoading = NativeWorldLoadingView()',
         '''    private let worldLoading = NativeWorldLoadingView()
    private let barvikhaLoading=BarvikhaEngineLoadingView(frame:.zero)
    private var barvikhaLoadComplete=false
    private var barvikhaFPSStart:Double=0
    private var barvikhaDrawStart=0''')
    edit(file,'    private var barvikhaDrawStart=0','    private var barvikhaDrawStart=0\n    private let barvikhaLatency=BarvikhaServerLatency()')
    edit(file,'        configureMobileControls()','''        configureMobileControls()
        configureBarvikhaPresentation(menu:menu,missions:missions,chat:chat)''')
    edit(file,'    @objc private func tick(_ link: CADisplayLink) {',
         '    @objc private func tick(_ link: CADisplayLink) {\n        updateBarvikhaPresentation(link)')
    edit(file,'        let snapshot = appSettings.snapshot',
         '        let snapshot = appSettings.snapshot\n        applyBarvikhaTouchAppearance()')
    edit(file,'        let icon = name.flatMap { UIImage(named: $0) }','''        let own:String?
        if button === gasButton {own="accelerate"} else if button === brakeButton {own="brake"}
        else if button === handbrakeButton {own="handbrake"} else if button === vehicleButton {own="hud_car"}
        else if button === crouchButton {own="hud_crouch"} else if button === weaponButton {own="hud_swapgun"}
        else if button === attackButton {own="hud_weapon_unarmed"} else if button === aimButton {own="hud_lockon"}
        else if button === mobileSteerLeft {own="s_turn_left"} else if button === mobileSteerRight {own="s_turn_right"}
        else {own=nil}
        let icon = own.flatMap{BarvikhaArt.image($0)} ?? name.flatMap { UIImage(named: $0) }''')
    methods=(here/'NativeBarvikhaPresentation.inc.swift').read_text(encoding='utf-8')
    edit(file,'    private func styleControl',methods+'\n    private func styleControl')
    edit(file,'gameHUD.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 60)',
         'gameHUD.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 5)')
    edit(file,'status.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12)',
         'status.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 148)')

    file='NativeWorldRenderer.swift'
    edit(file,'    func draw(in view: MTKView) {','    private(set) var barvikhaDrawCount=0\n    func draw(in view: MTKView) {\n        barvikhaDrawCount &+= 1')
    methods=(here/'NativeBarvikhaRuntimeReport.inc.swift').read_text(encoding='utf-8')
    edit(file,'    func dragMobileLook(',methods+'\n    func dragMobileLook(')
