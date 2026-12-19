// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

enum BarvikhaArt {
    private static let cache=NSCache<NSString,UIImage>()
    static func image(_ name:String)->UIImage? {
        if let image=cache.object(forKey:name as NSString){return image}
        guard let url=Bundle.main.url(forResource:name,withExtension:"png",subdirectory:"BarvikhaArt") ??
            Bundle.main.url(forResource:name,withExtension:"png") else{return nil}
        guard let image=UIImage(contentsOfFile:url.path) else{return nil}
        cache.setObject(image,forKey:name as NSString);return image
    }
    static let gold=UIColor(red:1,green:0.76,blue:0.30,alpha:1)
    static let panel=UIColor(red:0.08,green:0.11,blue:0.13,alpha:0.88)
    static func font(_ size:CGFloat,bold:Bool=false)->UIFont {UIFont(name:bold ? "TTNorms-Bold":"TTNorms-ExtraLight",size:size) ?? .systemFont(ofSize:size,weight:bold ? .bold:.regular)}
    static func label(_ text:String,size:CGFloat=16,bold:Bool=false)->UILabel {
        let label=UILabel();label.text=text;label.textColor = .white;label.font=font(size,bold:bold);return label
    }
    static func button(_ title:String,symbol:String?=nil)->UIButton {
        let button=UIButton(type:.system)
        var config=UIButton.Configuration.plain();config.title=title
        if let symbol {config.image=UIImage(systemName:symbol);config.imagePadding=18}
        config.baseForegroundColor = .white;config.contentInsets=NSDirectionalEdgeInsets(top:8,leading:18,bottom:8,trailing:14)
        config.titleTextAttributesTransformer=UIConfigurationTextAttributesTransformer{ attributes in
            var attributes=attributes;attributes.font=font(18,bold:true);return attributes
        }
        button.configuration=config;button.contentHorizontalAlignment = .leading
        button.backgroundColor=UIColor.black.withAlphaComponent(0.56)
        button.layer.cornerRadius=13;button.layer.borderWidth=1;button.layer.borderColor=UIColor.white.withAlphaComponent(0.20).cgColor
        return button
    }
    static func background(in view:UIView)->UIImageView {
        let image=UIImageView(image:self.image("pause_background"));image.contentMode = .scaleToFill
        image.frame=view.bounds;image.autoresizingMask=[.flexibleWidth,.flexibleHeight];view.addSubview(image);return image
    }
}

struct BarvikhaPauseProfile {
    let nickname:String,id:String,cash:String,health:Int,armour:Int
}

final class NativeBarvikhaPauseController:UIViewController {
    let profile:BarvikhaPauseProfile
    var onMap:(()->Void)?,onOptions:(()->Void)?,onLeave:(()->Void)?
    var onShortcut:((BarvikhaPauseShortcut)->Void)?
    var onQuickDeck:(()->Void)?
    var routePreviewTitle:String?,onRoutePreview:(()->Void)?
    var worldEvidence:(()->String?)?
    private var transition=BarvikhaPauseTransition()
    private let titleLabel=BarvikhaArt.label("Пауза  Ⅱ",size:22,bold:true)
    private let card=UIView(),portrait=UIImageView(image:BarvikhaArt.image("pause_portrait"))
    private let rows=UIStackView(),info=UIStackView(),infoScroll=UIScrollView()
    init(profile:BarvikhaPauseProfile) {self.profile=profile;super.init(nibName:nil,bundle:nil)}
    required init?(coder:NSCoder){fatalError("Programmatic pause")}
    override var prefersStatusBarHidden:Bool {true}
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
    override func viewDidLoad() {
        super.viewDidLoad();_ = BarvikhaArt.background(in:view)
        titleLabel.accessibilityTraits.insert(.header);view.addSubview(titleLabel)
        rows.axis = .vertical;rows.spacing=9;rows.distribution = .fillEqually;view.addSubview(rows)
        let titles=["Продолжить","Карта","Настройки","Статистика","Справка","Выход из игры"]
        let symbols=["play.fill","map","gearshape","chart.bar.fill","questionmark.circle","rectangle.portrait.and.arrow.right"]
        for i in 0..<titles.count {
            let button=BarvikhaArt.button(titles[i],symbol:symbols[i]);button.tag=i
            if i==0 {button.backgroundColor=BarvikhaArt.gold.withAlphaComponent(0.32);button.layer.borderColor=BarvikhaArt.gold.cgColor}
            button.addTarget(self,action:#selector(selectRow(_:)),for:.touchUpInside);rows.addArrangedSubview(button)
        }
        card.backgroundColor=UIColor.black.withAlphaComponent(0.62);card.layer.cornerRadius=24
        card.layer.borderColor=BarvikhaArt.gold.withAlphaComponent(0.5).cgColor;card.layer.borderWidth=1
        card.clipsToBounds=true;view.addSubview(card);portrait.contentMode = .scaleAspectFit;card.addSubview(portrait)
        infoScroll.contentInsetAdjustmentBehavior = .never
        card.addSubview(infoScroll);infoScroll.addSubview(info)
        info.axis = .vertical;info.spacing=8;info.translatesAutoresizingMaskIntoConstraints=false
        NSLayoutConstraint.activate([
            info.leadingAnchor.constraint(equalTo:infoScroll.contentLayoutGuide.leadingAnchor),
            info.trailingAnchor.constraint(equalTo:infoScroll.contentLayoutGuide.trailingAnchor),
            info.topAnchor.constraint(equalTo:infoScroll.contentLayoutGuide.topAnchor),
            info.bottomAnchor.constraint(equalTo:infoScroll.contentLayoutGuide.bottomAnchor),
            info.widthAnchor.constraint(equalTo:infoScroll.frameLayoutGuide.widthAnchor)
        ])
        showProfile()

    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews();let safe=view.bounds.inset(by:view.safeAreaInsets)
        rows.frame=CGRect(x:safe.minX+safe.width*0.055,y:safe.minY+safe.height*0.23,width:safe.width*0.35,height:safe.height*0.72)
        card.frame=CGRect(x:safe.minX+safe.width*0.46,y:safe.minY+safe.height*0.25,width:safe.width*0.49,height:safe.height*0.62)
        portrait.frame=CGRect(x:0,y:14,width:card.bounds.width*0.48,height:card.bounds.height-14)
        infoScroll.frame=CGRect(x:card.bounds.width*0.49,y:14,width:card.bounds.width*0.46,height:max(0,card.bounds.height-26))
        titleLabel.frame=CGRect(x:safe.maxX-135,y:safe.minY+15,width:130,height:32)
    }
    private func clearInfo(){
        info.arrangedSubviews.forEach{info.removeArrangedSubview($0);$0.removeFromSuperview()}
        infoScroll.setContentOffset(.zero,animated:false)
    }
    private func line(_ text:String,_ size:CGFloat=15,_ bold:Bool=false){let label=BarvikhaArt.label(text,size:size,bold:bold);label.numberOfLines=0;info.addArrangedSubview(label)}
    private func showProfile() {
        clearInfo();line(profile.nickname,22,true);line("ID: "+profile.id)
        if let onQuickDeck {
            let deck=BarvikhaArt.button("Пульт игрока")
            deck.accessibilityIdentifier="barvikha.pause.quickDeck"
            deck.accessibilityHint="Открывает ваши закреплённые экраны и каталог игровых действий"
            deck.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive=true
            deck.addAction(UIAction{[weak self] _ in self?.leavePanel(onQuickDeck)},for:.touchUpInside)
            info.addArrangedSubview(deck)
        }
        if let onShortcut {info.addArrangedSubview(shortcutButton(.quests,symbol:"list.bullet",dispatch:onShortcut))}
        line("Уровень: —    Опыт: —")
        line("₽ "+profile.cash,19,true)
        guard let onShortcut else {line("Задания, банк и VIP доступны онлайн.",13);return}
        let shortcuts=UIStackView();shortcuts.axis = .horizontal;shortcuts.distribution = .fillEqually;shortcuts.spacing=6
        for shortcut in BarvikhaPauseShortcut.profilePair {shortcuts.addArrangedSubview(shortcutButton(shortcut,dispatch:onShortcut))}
        info.addArrangedSubview(shortcuts)
    }
    private func shortcutButton(_ shortcut:BarvikhaPauseShortcut,symbol:String?=nil,dispatch:@escaping(BarvikhaPauseShortcut)->Void)->UIButton {
        let button=BarvikhaArt.button(shortcut.title,symbol:symbol)
        if var config=button.configuration {
            config.contentInsets=NSDirectionalEdgeInsets(top:4,leading:4,bottom:4,trailing:4)
            if symbol != nil {config.imagePadding=6}
            config.titleTextAttributesTransformer=UIConfigurationTextAttributesTransformer { attributes in
                var value=attributes;value.font=BarvikhaArt.font(14,bold:true);return value
            }
            button.configuration=config
        }
        button.contentHorizontalAlignment = .center
        button.accessibilityIdentifier="barvikha.pause."+shortcut.rawValue
        button.accessibilityHint=shortcut.accessibilityHint
        button.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive=true
        button.addAction(UIAction{[weak self] _ in self?.leavePanel{dispatch(shortcut)}},for:.touchUpInside)
        return button
    }
    private func addProfileBack() {
        let back=BarvikhaArt.button("К профилю")
        back.accessibilityIdentifier="barvikha.pause.profile"
        back.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive=true
        back.addAction(UIAction{[weak self] _ in self?.showProfile()},for:.touchUpInside)
        info.addArrangedSubview(back)
    }
    private func leavePanel(_ callback:(()->Void)?=nil){
        guard transition.begin() else{return}
        view.isUserInteractionEnabled=false
        dismiss(animated:false,completion:callback)
    }
    @objc private func selectRow(_ sender:UIButton) {
        switch sender.tag {
        case 0:leavePanel()
        case 1:leavePanel(onMap)
        case 2:leavePanel(onOptions)
        case 3:
            clearInfo();line("Статистика",21,true);line(profile.nickname,18,true);line("ID: "+profile.id)
            line("Здоровье: \(profile.health)%");line("Броня: \(profile.armour)%");line("₽ "+profile.cash,18,true);addProfileBack()
        case 4:
            clearInfo();line("Справка",21,true)
            if let onShortcut {
                info.addArrangedSubview(shortcutButton(.journal,symbol:"list.bullet.rectangle",dispatch:onShortcut))
                if let routePreviewTitle,let onRoutePreview {
                    line("Цель GPS: "+routePreviewTitle,14,true)
                    let preview=BarvikhaArt.button("Показать на карте",symbol:"mappin.circle")
                    preview.accessibilityIdentifier="barvikha.pause.routePreview"
                    preview.accessibilityHint="Открывает карту, не меняя текущую метку GPS"
                    preview.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive=true
                    preview.addAction(UIAction{[weak self] _ in self?.leavePanel(onRoutePreview)},for:.touchUpInside)
                    info.addArrangedSubview(preview)
                }
                info.addArrangedSubview(shortcutButton(.help,symbol:"questionmark.circle",dispatch:onShortcut))
            }
            if worldEvidence != nil {
                let report=BarvikhaArt.button("Отчёт о текстурах",symbol:"square.and.arrow.up")
                report.accessibilityIdentifier="barvikha.pause.worldEvidence"
                report.heightAnchor.constraint(greaterThanOrEqualToConstant:44).isActive=true
                report.addAction(UIAction{[weak self,weak report] _ in
                    guard let self,let report,self.presentedViewController==nil,!self.transition.finishing else{return}
                    guard let evidence=self.worldEvidence?() else {
                        let alert=UIAlertController(title:"Участок карты ещё не загружен",message:"Вернись в игру и встань рядом с проблемным зданием.",preferredStyle:.alert)
                        alert.addAction(UIAlertAction(title:"ОК",style:.cancel))
                        self.present(alert,animated:true);return
                    }
                    let share=UIActivityViewController(activityItems:[evidence],applicationActivities:nil)
                    share.popoverPresentationController?.sourceView=report
                    share.popoverPresentationController?.sourceRect=report.bounds
                    self.present(share,animated:true)
                },for:.touchUpInside)
                info.addArrangedSubview(report)
            }
            line("Управление",16,true)
            line("Стик слева — движение.\nСвайп справа — камера.\nУдерживай бег для спринта.\nВ машине: стрелки — руль, справа — педали.");addProfileBack()
        default:
            clearInfo();line("Выйти из игры?",20,true);line("Ты вернёшься в лаунчер.")
            let yes=BarvikhaArt.button("Выйти",symbol:"rectangle.portrait.and.arrow.right")
            yes.addAction(UIAction{[weak self]_ in guard let self else{return};self.leavePanel(self.onLeave)},for:.touchUpInside)
            let no=BarvikhaArt.button("Отмена")
            no.addAction(UIAction{[weak self]_ in self?.showProfile()},for:.touchUpInside)
            info.addArrangedSubview(yes);info.addArrangedSubview(no)
        }
    }
}

final class NativeBarvikhaOptionsController:UIViewController {
    private let settings:NativeAppSettings
    private let tabs=UISegmentedControl(items:["Управление","Графика","Звук"])
    private let scroll=UIScrollView(),column=UIStackView()
    private let header=BarvikhaArt.label("Настройки",size:25,bold:true)
    private let back=BarvikhaArt.button("Назад",symbol:"chevron.left")
    init(settings:NativeAppSettings){self.settings=settings;super.init(nibName:nil,bundle:nil)}
    required init?(coder:NSCoder){fatalError("Programmatic settings")}
    override var prefersStatusBarHidden:Bool {true}
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask {.landscape}
    override func viewDidLoad() {
        super.viewDidLoad();_ = BarvikhaArt.background(in:view)
        let shade=UIView(frame:view.bounds);shade.backgroundColor=UIColor.black.withAlphaComponent(0.45)
        shade.autoresizingMask=[.flexibleWidth,.flexibleHeight];view.addSubview(shade)
        view.addSubview(header);view.addSubview(back)
        back.addAction(UIAction{[weak self]_ in self?.dismiss(animated:false)},for:.touchUpInside)
        tabs.selectedSegmentIndex=0;tabs.selectedSegmentTintColor=BarvikhaArt.gold
        tabs.setTitleTextAttributes([.foregroundColor:UIColor.white],for:.normal)
        tabs.setTitleTextAttributes([.foregroundColor:UIColor.black],for:.selected)
        tabs.addTarget(self,action:#selector(reload),for:.valueChanged);view.addSubview(tabs)
        scroll.backgroundColor=UIColor.black.withAlphaComponent(0.6);scroll.layer.cornerRadius=18;view.addSubview(scroll)
        column.axis = .vertical;column.spacing=16;column.translatesAutoresizingMaskIntoConstraints=false;scroll.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo:scroll.contentLayoutGuide.leadingAnchor,constant:22),
            column.trailingAnchor.constraint(equalTo:scroll.contentLayoutGuide.trailingAnchor,constant:-22),
            column.topAnchor.constraint(equalTo:scroll.contentLayoutGuide.topAnchor,constant:18),
            column.bottomAnchor.constraint(equalTo:scroll.contentLayoutGuide.bottomAnchor,constant:-20),
            column.widthAnchor.constraint(equalTo:scroll.frameLayoutGuide.widthAnchor,constant:-44)])
        reload()
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews();let safe=view.bounds.inset(by:view.safeAreaInsets)
        header.frame=CGRect(x:safe.minX+safe.width*0.40,y:safe.minY+12,width:230,height:34)
        back.frame=CGRect(x:safe.maxX-170,y:safe.minY+10,width:150,height:38)
        tabs.frame=CGRect(x:safe.minX+safe.width*0.20,y:safe.minY+57,width:safe.width*0.60,height:36)
        scroll.frame=CGRect(x:safe.minX+safe.width*0.12,y:safe.minY+106,width:safe.width*0.76,height:safe.height-120)
    }
    private func slider(_ title:String,value:Double,range:ClosedRange<Double>,apply:@escaping(Double)->Void) {
        let label=BarvikhaArt.label(title,size:16,bold:true)
        let control=UISlider();control.minimumValue=Float(range.lowerBound);control.maximumValue=Float(range.upperBound)
        control.value=Float(value);control.minimumTrackTintColor=BarvikhaArt.gold
        control.addAction(UIAction{[weak control]_ in if let control {apply(Double(control.value))}},for:.valueChanged)
        column.addArrangedSubview(label);column.addArrangedSubview(control)
    }
    private func toggle(_ title:String,value:Bool,identifier:String?=nil,apply:@escaping(Bool)->Void) {
        let row=UIStackView();row.axis = .horizontal;row.distribution = .equalSpacing
        let control=UISwitch();control.isOn=value;
        if let identifier {control.accessibilityIdentifier=identifier;control.accessibilityLabel=title}
        control.onTintColor=BarvikhaArt.gold
        control.addAction(UIAction{[weak control]_ in if let control {apply(control.isOn)}},for:.valueChanged)
        row.addArrangedSubview(BarvikhaArt.label(title,size:16,bold:true));row.addArrangedSubview(control);column.addArrangedSubview(row)
    }
    @objc private func reload() {
        column.arrangedSubviews.forEach{column.removeArrangedSubview($0);$0.removeFromSuperview()}
        let s=settings.snapshot
        switch tabs.selectedSegmentIndex {
        case 0:
            slider("Чувствительность камеры",value:s.cameraSensitivity,range:0.25...3){[weak self]v in self?.settings.update{$0.cameraSensitivity=v}}
            slider("Чувствительность прицела",value:s.aimSensitivity,range:0.25...3){[weak self]v in self?.settings.update{$0.aimSensitivity=v}}
            toggle("Инверсия камеры по вертикали",value:s.invertY){[weak self]v in self?.settings.update{$0.invertY=v}}
            let opacity=UserDefaults.standard.object(forKey:"barvikha.touchOpacity") as? Double ?? 0.82
            slider("Непрозрачность кнопок",value:opacity,range:0.4...1){[weak self]v in
                UserDefaults.standard.set(v,forKey:"barvikha.touchOpacity")
                if let self {self.settings.update{$0.touchControlsAlwaysVisible=true}}
            }
        case 1:
            slider("Разрешение",value:s.renderScale,range:0.5...1){[weak self]v in self?.settings.update{$0.renderScale=v}}
            let fps=UISegmentedControl(items:["30 FPS","60 FPS"]);fps.selectedSegmentIndex=s.frameRate<60 ? 0:1
            fps.selectedSegmentTintColor=BarvikhaArt.gold
            fps.addAction(UIAction{[weak self,weak fps]_ in
                guard let fps else{return};let limit=fps.selectedSegmentIndex==0 ? 30:60
                UserDefaults.standard.set(limit,forKey:"fps")
                self?.settings.update{$0.frameRate=limit}
            },for:.valueChanged)
            column.addArrangedSubview(BarvikhaArt.label("Ограничение кадров",bold:true));column.addArrangedSubview(fps)
            toggle("Показывать мини-карту",value:s.radarVisible){[weak self]v in self?.settings.update{$0.radarVisible=v}}
            toggle("До цели GPS по прямой",value:s.gpsDistanceVisible,identifier:"barvikha.options.gpsDistance"){[weak self]v in
                self?.settings.update{$0.gpsDistanceVisible=v}
            }
        default:
            slider("Общая громкость",value:s.masterVolume,range:0...1){[weak self]v in self?.settings.update{$0.masterVolume=v}}
            slider("Звуковые эффекты",value:s.effectsVolume,range:0...1){[weak self]v in self?.settings.update{$0.effectsVolume=v}}
            slider("Радио",value:s.radioVolume,range:0...1){[weak self]v in self?.settings.update{$0.radioVolume=v}}
        }
    }
}

final class BarvikhaEngineLoadingView:UIView {
    let back=BarvikhaArt.button("В лаунчер",symbol:"chevron.left")
    private let status=BarvikhaArt.label("Загрузка движка…",size:19,bold:true)
    private let percent=BarvikhaArt.label("0%",size:19,bold:true)
    private let meter=UIView(),meterFill=UIView()
    private let meterGradient=CAGradientLayer()
    private var progress:CGFloat=0
    override init(frame:CGRect) {
        super.init(frame:frame);backgroundColor = .black
        let artwork=UIImageView(image:BarvikhaArt.image("engine_loading"))
        artwork.contentMode = .scaleToFill;artwork.frame=bounds;artwork.autoresizingMask=[.flexibleWidth,.flexibleHeight];addSubview(artwork)
        addSubview(status);addSubview(percent);addSubview(meter);addSubview(back)
        meter.backgroundColor=UIColor.white.withAlphaComponent(0.10)
        meter.layer.borderColor=UIColor.white.withAlphaComponent(0.22).cgColor;meter.layer.borderWidth=1
        meter.layer.cornerRadius=7;meter.clipsToBounds=true
        meterFill.layer.cornerRadius=7;meterFill.clipsToBounds=true;meter.addSubview(meterFill)
        meterGradient.colors=[UIColor(red:0.65,green:0.45,blue:0.10,alpha:1).cgColor,
            UIColor(red:1,green:0.88,blue:0.55,alpha:1).cgColor,BarvikhaArt.gold.cgColor]
        meterGradient.startPoint=CGPoint(x:0,y:0.5);meterGradient.endPoint=CGPoint(x:1,y:0.5)
        meterFill.layer.addSublayer(meterGradient)
        percent.textAlignment = .right;isUserInteractionEnabled=true
    }
    required init?(coder:NSCoder){fatalError("Programmatic loading")}
    override func layoutSubviews() {
        super.layoutSubviews();let safe=bounds.inset(by:safeAreaInsets)
        status.frame=CGRect(x:safe.minX+safe.width*0.25,y:safe.minY+safe.height*0.68,width:safe.width*0.47,height:28)
        percent.frame=CGRect(x:safe.minX+safe.width*0.70,y:status.frame.minY,width:safe.width*0.08,height:28)
        meter.frame=CGRect(x:safe.minX+safe.width*0.25,y:status.frame.maxY+10,width:safe.width*0.53,height:14)
        meterFill.frame=CGRect(x:0,y:0,width:meter.bounds.width*progress,height:meter.bounds.height)
        meterGradient.frame=meterFill.bounds
        back.frame=CGRect(x:safe.maxX-200,y:safe.maxY-49,width:190,height:38)
    }
    func update(completed:Int,total:Int,connected:Bool,failure:String?,step:String?=nil) {
        if let failure {status.text=failure;status.font=BarvikhaArt.font(13,bold:true);percent.text="";return}
        let all=max(1,total+1),done=completed+(connected ? 1:0)
        progress=CGFloat(done)/CGFloat(all);percent.text="\(Int(progress*100))%";setNeedsLayout()
        status.text=completed==total && !connected ? "Подключение к серверу…":step.map{"Подготовка: "+$0} ?? "Загрузка движка…"
    }
}
