// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

private enum BackpackStyle {
    static let gold=UIColor(red:1,green:0.76,blue:0.25,alpha:1)
    static func label(_ text:String,size:CGFloat=13)->UILabel {
        let v=BarvikhaArt.label(text,size:size,bold:true);v.textColor=UIColor.white.withAlphaComponent(0.65);return v
    }
    static func icon(_ symbol:String,_ label:String)->UIButton {
        let b=UIButton(type:.system);b.setImage(BarvikhaTheme.symbol(symbol),for:.normal)
        b.tintColor=UIColor.white.withAlphaComponent(0.8);b.accessibilityLabel=label;return b
    }
}
final class BarvikhaItemCell:UICollectionViewCell {
    private let icon=UIImageView(),name=UILabel(),count=UILabel()
    override init(frame:CGRect){
        super.init(frame:frame);icon.tintColor = .white;icon.contentMode = .scaleAspectFit
        name.textColor = .white;name.font=BarvikhaArt.font(9,bold:true);name.numberOfLines=2
        count.textColor = .white;count.font=BarvikhaArt.font(10,bold:true);count.textAlignment = .right
        for v in [icon,name,count]{contentView.addSubview(v)}
    }
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override func layoutSubviews(){
        super.layoutSubviews();icon.frame=bounds.insetBy(dx:10,dy:14)
        name.frame=CGRect(x:3,y:bounds.height-24,width:bounds.width-6,height:22)
        count.frame=CGRect(x:3,y:3,width:bounds.width-6,height:14)
    }
    func update(_ item:BarvikhaItem?,selected:Bool){
        icon.image=item.flatMap{BarvikhaTheme.symbol($0.symbol)};name.text=item?.name
        count.text=item.map{$0.quantity>1 ? "×\($0.quantity)":""}
        contentView.layer.borderWidth=selected ? 2:0.8
        contentView.layer.borderColor=(selected ? BackpackStyle.gold:UIColor.white.withAlphaComponent(0.5)).cgColor
        contentView.backgroundColor=selected ? BackpackStyle.gold.withAlphaComponent(0.10):.clear
        accessibilityLabel=item.map{"\($0.name), \($0.quantity)"} ?? "Пустая ячейка"
    }
}

/// Equipment slots are intentionally empty. Only real server items appear in
/// the backpack; the reference's accessories, ownership and quantities are not fixtures.
final class NativeBarvikhaInventoryController:UIViewController,UICollectionViewDataSource,UICollectionViewDelegateFlowLayout {
    private var snapshot:BarvikhaInventory
    private let name:String
    var onUse:((Int,Int)->Void)?,onRefresh:(()->Void)?
    private let grid=UICollectionView(frame:.zero,collectionViewLayout:UICollectionViewFlowLayout())
    private let divider=UIView(),rule=UIView(),caption=BackpackStyle.label(""),gearCaption=BackpackStyle.label("АКСЕССУАРЫ")
    private let playerLabel=BackpackStyle.label("",size:10),hint=BackpackStyle.label("",size:11)
    private let close=BackpackStyle.icon("xmark","Закрыть инвентарь"),back=BackpackStyle.icon("chevron.left","Вернуться в игру")
    private let refresh=BackpackStyle.icon("arrow.clockwise","Обновить рюкзак"),use=BarvikhaTheme.button("ИСПОЛЬЗОВАТЬ",primary:true)
    private let active=UIView(),activeIcon=UIImageView(image:BarvikhaTheme.symbol("backpack")),activeTitle=BackpackStyle.label("ИНВЕНТАРЬ",size:9)
    private let tabs=UIView(),tabSelection=CAGradientLayer()
    private let pack=BackpackStyle.label("РЮКЗАК"),craft=BackpackStyle.label("КРАФТ"),trade=BackpackStyle.label("ТРЕЙД")
    private var gearSlots=[UIView](),sideIcons=[UIButton](),storageLabels=[UILabel](),topIcons=[UIButton]()
    private var selected:Int?,pending=false,requestToken=UUID()
    private var backpackSide:CGFloat=48
    private var phoneSupported=false
    func updatePhoneSupport(_ supported:Bool){phoneSupported=supported;if isViewLoaded{render()}}
    init(snapshot:BarvikhaInventory,name:String){self.snapshot=snapshot;self.name=name;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override var prefersStatusBarHidden:Bool{true}
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask{.landscape}
    override func viewDidLoad(){
        super.viewDidLoad();view.backgroundColor=UIColor.black.withAlphaComponent(0.72)
        divider.backgroundColor=BackpackStyle.gold.withAlphaComponent(0.6);rule.backgroundColor=BackpackStyle.gold.withAlphaComponent(0.7)
        grid.backgroundColor = .clear;grid.dataSource=self;grid.delegate=self;grid.indicatorStyle = .white
        grid.register(BarvikhaItemCell.self,forCellWithReuseIdentifier:"item");grid.accessibilityIdentifier="barvikha.inventory.grid"
        hint.numberOfLines=2;playerLabel.text=name
        use.backgroundColor=BackpackStyle.gold.withAlphaComponent(0.85);use.setTitleColor(.black,for:.normal)
        use.layer.cornerRadius=2;use.titleLabel?.font=BarvikhaArt.font(12,bold:true);use.accessibilityIdentifier="barvikha.inventory.use"
        for v in [divider,rule,tabs,caption,gearCaption,playerLabel,hint,grid,close,back,refresh,use,active]{view.addSubview(v)}
        tabSelection.colors=[BackpackStyle.gold.withAlphaComponent(0.35).cgColor,UIColor.clear.cgColor];tabs.layer.addSublayer(tabSelection)
        for v in [pack,craft,trade]{tabs.addSubview(v);v.textAlignment = .center}
        pack.textColor = .white;craft.alpha=0.35;trade.alpha=0.35
        craft.accessibilityHint="Недоступно";trade.accessibilityHint="Недоступно"
        active.backgroundColor=BackpackStyle.gold.withAlphaComponent(0.18);active.layer.borderColor=BackpackStyle.gold.withAlphaComponent(0.75).cgColor;active.layer.borderWidth=1
        activeIcon.tintColor = .white;activeIcon.contentMode = .scaleAspectFit;activeTitle.textColor = .white;activeTitle.textAlignment = .center;activeTitle.adjustsFontSizeToFitWidth=true;activeTitle.minimumScaleFactor=0.7
        active.addSubview(activeIcon);active.addSubview(activeTitle)
        for symbol in ["house.fill","briefcase.fill","trophy.fill"]{let b=BackpackStyle.icon(symbol,"Недоступно");b.isEnabled=false;b.alpha=0.4;sideIcons.append(b);view.addSubview(b)}
        for text in ["БАГАЖНИК","ШКАФ","GUN SKIN"]{let v=BackpackStyle.label(text,size:11);v.alpha=0.45;storageLabels.append(v);view.addSubview(v)}
        for symbol in ["cart","gearshape.fill","headphones"]{let b=BackpackStyle.icon(symbol,"Недоступно");b.isEnabled=false;b.alpha=0.35;topIcons.append(b);view.addSubview(b)}
        for _ in 0..<12{let v=UIView();v.layer.borderWidth=0.8;v.layer.borderColor=UIColor.white.withAlphaComponent(0.4).cgColor;v.accessibilityLabel="Пустой слот аксессуара";gearSlots.append(v);view.addSubview(v)}
        use.addTarget(self,action:#selector(useSelected),for:.touchUpInside);refresh.addTarget(self,action:#selector(reload),for:.touchUpInside)
        close.addTarget(self,action:#selector(closeInventory),for:.touchUpInside);back.addTarget(self,action:#selector(closeInventory),for:.touchUpInside)
        render()
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews();let s=view.bounds.inset(by:view.safeAreaInsets),split=s.minX+s.width*0.43
        back.frame=CGRect(x:s.minX+6,y:s.minY+6,width:30,height:30);close.frame=CGRect(x:s.maxX-30,y:s.minY+2,width:30,height:30)
        for (i,v) in topIcons.enumerated(){v.frame=CGRect(x:s.minX+76+CGFloat(i)*55,y:s.minY+8,width:26,height:26)}
        for (i,v) in storageLabels.enumerated(){v.frame=CGRect(x:s.minX+47+CGFloat(i)*(split-s.minX-50)/3,y:s.minY+52,width:(split-s.minX-50)/3,height:24)}
        tabs.frame=CGRect(x:split+14,y:s.minY+24,width:s.maxX-split-49,height:40)
        let tabWidth=tabs.bounds.width/3;tabSelection.frame=CGRect(x:0,y:0,width:tabWidth,height:40)
        for (i,v) in [pack,craft,trade].enumerated(){v.frame=CGRect(x:CGFloat(i)*tabWidth,y:0,width:tabWidth,height:40)}
        rule.frame=CGRect(x:s.minX+46,y:s.minY+83,width:s.width-46,height:1);divider.frame=CGRect(x:split,y:s.minY+85,width:1,height:s.height-85)
        active.frame=CGRect(x:s.minX+2,y:s.minY+125,width:54,height:57)
        activeIcon.frame=CGRect(x:14,y:6,width:26,height:27);activeTitle.frame=CGRect(x:0,y:35,width:54,height:17)
        for (i,v) in sideIcons.enumerated(){v.frame=CGRect(x:s.minX+10,y:active.frame.maxY+10+CGFloat(i)*46,width:36,height:36)}
        gearCaption.frame=CGRect(x:s.minX+75,y:s.minY+96,width:split-s.minX-82,height:20)
        let gearWidth=split-s.minX-85,gearHeight=max(80,s.height-150),gap:CGFloat=10
        let slot=floor(min((gearWidth-2*gap)/3,(gearHeight-3*gap)/4)),gx=s.minX+75
        for (i,v) in gearSlots.enumerated(){v.frame=CGRect(x:gx+CGFloat(i%3)*(slot+gap),y:s.minY+125+CGFloat(i/3)*(slot+gap),width:slot,height:slot)}
        playerLabel.frame=CGRect(x:gx,y:s.maxY-18,width:max(10,split-gx-8),height:16)
        caption.frame=CGRect(x:split+20,y:s.minY+98,width:s.maxX-split-64,height:22);refresh.frame=CGRect(x:s.maxX-36,y:s.minY+94,width:30,height:30)
        grid.frame=CGRect(x:split+20,y:s.minY+138,width:s.maxX-split-26,height:max(50,s.height-182))
        use.frame=CGRect(x:s.maxX-144,y:s.maxY-37,width:138,height:32);hint.frame=CGRect(x:split+20,y:s.maxY-39,width:max(20,s.maxX-split-172),height:36)
        backpackSide=max(30,min(slot,floor((grid.bounds.width-44)/5)))
        grid.collectionViewLayout.invalidateLayout()
    }
    func update(_ value:BarvikhaInventory){guard value.token>snapshot.token else{return};snapshot=value;pending=false;requestToken=UUID();if let selected,!value.items.contains(where:{$0.id==selected}){self.selected=nil};if isViewLoaded{render()}}
    func invalidate(){onUse=nil;onRefresh=nil;requestToken=UUID();dismiss(animated:false)}
    private func render(){
        caption.text="КОЛИЧЕСТВО ПРЕДМЕТОВ: \(snapshot.items.count) из \(snapshot.capacity)";grid.reloadData()
        let item=snapshot.items.first{$0.id==selected};use.isHidden=item==nil;use.isEnabled=item?.usable(phoneSupported:phoneSupported)==true && !pending;use.alpha=use.isEnabled ? 1:0.4;refresh.isEnabled = !pending
        if pending{hint.text="Ожидаем ответ…"}else if let item{hint.text="\(item.name) · \(item.quantity) шт."}else{hint.text=nil}
    }
    private func wait(){pending=true;let token=UUID();requestToken=token;render();DispatchQueue.main.asyncAfter(deadline:.now()+6){[weak self] in guard let self,self.requestToken==token,self.pending else{return};self.pending=false;self.render();self.hint.text="Нет ответа. Обновите рюкзак."}}
    @objc private func useSelected(){guard !pending,let id=selected,snapshot.items.contains(where:{$0.id==id && $0.usable(phoneSupported:phoneSupported)})else{return};wait();onUse?(snapshot.token,id)}
    @objc private func reload(){guard !pending else{return};wait();onRefresh?()}
    @objc private func closeInventory(){requestToken=UUID();dismiss(animated:true)}
    func collectionView(_ collectionView:UICollectionView,numberOfItemsInSection section:Int)->Int{snapshot.capacity}
    func collectionView(_ collectionView:UICollectionView,cellForItemAt indexPath:IndexPath)->UICollectionViewCell{let cell=collectionView.dequeueReusableCell(withReuseIdentifier:"item",for:indexPath) as! BarvikhaItemCell;let item=snapshot.items.indices.contains(indexPath.item) ? snapshot.items[indexPath.item]:nil;cell.update(item,selected:item?.id==selected && selected != nil);return cell}
    func collectionView(_ collectionView:UICollectionView,didSelectItemAt indexPath:IndexPath){guard !pending,snapshot.items.indices.contains(indexPath.item)else{return};selected=snapshot.items[indexPath.item].id;render()}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,sizeForItemAt indexPath:IndexPath)->CGSize{return CGSize(width:backpackSide,height:backpackSide)}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,minimumInteritemSpacingForSectionAt section:Int)->CGFloat{max(10,floor((collectionView.bounds.width-backpackSide*5)/4))}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,minimumLineSpacingForSectionAt section:Int)->CGFloat{26}
}
