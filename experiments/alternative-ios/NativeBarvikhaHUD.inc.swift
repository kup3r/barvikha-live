    private let barvikhaClockCard=UIView(),barvikhaVitalsCard=UIView(),barvikhaCashCard=UIView()
    private let barvikhaHealth=BarvikhaArt.label("100%",size:10,bold:true)
    private let barvikhaArmour=BarvikhaArt.label("0%",size:10,bold:true)
    private let barvikhaFood=BarvikhaArt.label("—",size:10,bold:true)
    private let barvikhaDate=BarvikhaArt.label("",size:8,bold:true)
    private let barvikhaMetrics=BarvikhaArt.label("PING: —  FPS: —",size:8,bold:true)
    private let barvikhaRouteBadge=BarvikhaArt.label("",size:10,bold:true)
    private let barvikhaStars=UILabel()
    private let barvikhaNorth=BarvikhaArt.label("N",size:10,bold:true)
    private var barvikhaIcons=[UIImageView]()
    private var barvikhaTracks=[UIView]()
    private var barvikhaReady=false
    func configureBarvikhaHUD() {
        guard !barvikhaReady else{return};barvikhaReady=true
        for panel in [barvikhaClockCard,barvikhaVitalsCard,barvikhaCashCard] {
            panel.backgroundColor=BarvikhaArt.panel;panel.layer.cornerRadius=10;stats.insertSubview(panel,at:0)
        }
        // Empty armour / unavailable food retain a visible neutral track.
        for _ in 0..<3 {
            let track=UIView();track.backgroundColor=UIColor.black.withAlphaComponent(0.55);track.layer.cornerRadius=3
            stats.insertSubview(track,aboveSubview:barvikhaVitalsCard);barvikhaTracks.append(track)
        }
        for label in [clock,cash,weapon,vehicle,cashChange] {
            label.useBarvikhaFont=true;label.outline=0;label.textColor = .white
        }
        health.colour=UIColor(red:1,green:0.20,blue:0.37,alpha:1)
        armour.colour=UIColor(red:0.05,green:0.64,blue:0.94,alpha:1)
        breath.colour=BarvikhaArt.gold
        for label in [barvikhaHealth,barvikhaArmour,barvikhaFood,barvikhaDate,barvikhaStars] {stats.addSubview(label)}
        barvikhaStars.font=BarvikhaArt.font(10,bold:true);barvikhaDate.textAlignment = .right
        addSubview(barvikhaMetrics)
        barvikhaRouteBadge.textAlignment = .center
        barvikhaRouteBadge.backgroundColor=UIColor.black.withAlphaComponent(0.78)
        barvikhaRouteBadge.layer.cornerRadius=7;barvikhaRouteBadge.clipsToBounds=true
        barvikhaRouteBadge.accessibilityIdentifier="barvikha.hud.gpsDistance"
        barvikhaRouteBadge.accessibilityTraits.insert(.updatesFrequently)
        barvikhaRouteBadge.isHidden=true;addSubview(barvikhaRouteBadge)
        addSubview(barvikhaNorth);barvikhaNorth.textAlignment = .center
        barvikhaNorth.backgroundColor=BarvikhaArt.panel;barvikhaNorth.layer.cornerRadius=8;barvikhaNorth.clipsToBounds=true
        for name in ["hud1_icon_health","hud2_icon_armour","hud2_icon_satiety","global_wallet_icon"] {
            let icon=UIImageView(image:BarvikhaArt.image(name));icon.contentMode = .scaleAspectFit
            stats.addSubview(icon);barvikhaIcons.append(icon)
        }
        UIDevice.current.isBatteryMonitoringEnabled=true
        radar.layer.cornerRadius=12;radar.layer.borderWidth=1
        radar.layer.borderColor=UIColor.white.withAlphaComponent(0.65).cgColor;radar.clipsToBounds=true
        weaponIcon.layer.cornerRadius=10;weaponIcon.layer.borderWidth=1
        weaponIcon.layer.borderColor=UIColor.white.withAlphaComponent(0.3).cgColor
        let date=DateFormatter();date.dateFormat="dd.MM.yyyy";barvikhaDate.text=date.string(from:Date())
        updateBarvikhaMetrics(fps:nil)
    }
    func setBarvikhaRouteRange(_ range:String?) {
        let hidden=range==nil
        if barvikhaRouteBadge.isHidden != hidden {barvikhaRouteBadge.isHidden=hidden}
        guard let range else{return}
        let text="GPS · "+range
        if barvikhaRouteBadge.text != text {
            barvikhaRouteBadge.text=text
            barvikhaRouteBadge.accessibilityLabel="До цели GPS по прямой: "+range
        }
    }
    func updateBarvikhaMetrics(fps:Int?,ping:Int?=nil) {
        let battery=UIDevice.current.batteryLevel
        let percent=battery<0 ? "—":String(Int((battery*100).rounded()))+"%"
        barvikhaMetrics.text="▰ \(percent)  PING: \(ping.map(String.init) ?? "—")  FPS: \(fps.map(String.init) ?? "—")"
    }
    func layoutBarvikhaHUD() {
        configureBarvikhaHUD()
        stats.frame=CGRect(x:bounds.maxX-220,y:8,width:220,height:142)
        barvikhaClockCard.frame=CGRect(x:31,y:0,width:189,height:26)
        barvikhaVitalsCard.frame=CGRect(x:0,y:33,width:220,height:61)
        barvikhaCashCard.frame=CGRect(x:78,y:102,width:142,height:26)
        clock.frame=CGRect(x:41,y:1,width:70,height:24);clock.font=BarvikhaArt.font(17,bold:true);clock.textAlignment = .left
        barvikhaDate.frame=CGRect(x:132,y:2,width:80,height:10)
        barvikhaStars.frame=CGRect(x:132,y:13,width:80,height:10)
        for (index,bar) in [health,armour,breath].enumerated() {bar.frame=CGRect(x:27,y:45+CGFloat(index)*15,width:101,height:6)}
        for (index,track) in barvikhaTracks.enumerated() {track.frame=CGRect(x:27,y:45+CGFloat(index)*15,width:101,height:6)}
        for (index,label) in [barvikhaHealth,barvikhaArmour,barvikhaFood].enumerated(){label.frame=CGRect(x:135,y:40+CGFloat(index)*15,width:34,height:16)}
        if barvikhaIcons.count==4 {
            for index in 0..<3 {barvikhaIcons[index].frame=CGRect(x:9,y:41+CGFloat(index)*15,width:12,height:12)}
            barvikhaIcons[3].frame=CGRect(x:51,y:105,width:20,height:20)
        }
        weaponIcon.frame=CGRect(x:171,y:38,width:43,height:49)
        weapon.frame=CGRect(x:171,y:81,width:43,height:12);weapon.font=BarvikhaArt.font(8,bold:true)
        cash.frame=CGRect(x:85,y:103,width:128,height:24);cash.font=BarvikhaArt.font(18,bold:true)
        cashChange.frame=CGRect(x:78,y:131,width:140,height:18);cashChange.font=BarvikhaArt.font(13,bold:true)
        vehicle.frame=CGRect(x:0,y:150,width:220,height:18);vehicle.font=BarvikhaArt.font(12,bold:true)
        wanted.isHidden=true
        barvikhaMetrics.frame=CGRect(x:0,y:0,width:190,height:13)
        radar.frame=CGRect(x:0,y:16,width:118,height:118)
        // Inside the lower map edge, not over the inventory/phone touch row.
        barvikhaRouteBadge.frame=CGRect(x:radar.frame.minX+12,y:radar.frame.maxY-24,width:radar.frame.width-24,height:17)
        updateBarvikhaNorth()
        aim.frame=bounds
    }
    func updateBarvikhaNorth() {
        let x = -sin(radar.bearing),y = -cos(radar.bearing),edge=radar.bounds.width/2/max(0.001,max(abs(x),abs(y)))
        barvikhaNorth.frame=CGRect(x:radar.frame.midX+x*edge-8,y:radar.frame.midY+y*edge-8,width:16,height:16)
        barvikhaNorth.isHidden=radar.isHidden
    }
    private static func barvikhaMoney(_ amount:Int)->String {
        let format=NumberFormatter();format.numberStyle = .decimal;format.groupingSeparator=".";format.maximumFractionDigits=0
        return format.string(from:NSNumber(value:amount)) ?? String(amount)
    }
    private func updateBarvikhaStars(_ level:Int) {
        let text=NSMutableAttributedString(string:"")
        for i in 0..<6 {text.append(NSAttributedString(string:"★",attributes:[.foregroundColor:i<level ? BarvikhaArt.gold:UIColor.white.withAlphaComponent(0.24)]))}
        barvikhaStars.attributedText=text
    }
    private func barvikhaWeapon(_ id:Int)->UIImage? {
        let names=[0:"hud_weapon_unarmed",1:"hud_weapon_brassknuckle",2:"hud_weapon_golfclub",3:"hud_weapon_nightstick",
            4:"hud_weapon_knife",5:"hud_weapon_baseballbat",6:"hud_weapon_shovel",7:"hud_weapon_poolcue",8:"hud_weapon_katana",
            9:"hud_weapon_chainsaw",16:"hud_weapon_grenade",17:"hud_weapon_teargas",18:"hud_weapon_molotov",
            22:"hud_weapon_pistol",23:"hud_weapon_pistol_silenced",24:"hud_weapon_desert_eagle",25:"hud_weapon_shotgun",
            26:"hud_weapon_sawnoff",27:"hud_weapon_spas12",28:"hud_weapon_micro_uzi",29:"hud_weapon_mp5",30:"hud_weapon_ak47",
            31:"hud_weapon_m4",32:"hud_weapon_tec9",33:"hud_weapon_countryrifle",34:"hud_weapon_sniperrifle",
            35:"hud_weapon_rlauncher",36:"hud_weapon_rlauncher_hs",37:"hud_weapon_fthrower",38:"hud_weapon_minigun",
            39:"hud_weapon_satchel_charge",40:"hud_weapon_detonator",41:"hud_weapon_spraycan",42:"hud_weapon_extinguisher",43:"hud_weapon_camera"]
        return BarvikhaArt.image(names[id] ?? "fist") ?? BarvikhaArt.image("fist")
    }
