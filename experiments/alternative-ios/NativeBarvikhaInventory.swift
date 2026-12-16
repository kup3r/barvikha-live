// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

final class BarvikhaItemCell:UICollectionViewCell {
    let icon=UIImageView(),name=UILabel(),count=UILabel()
    override init(frame:CGRect){super.init(frame:frame);contentView.layer.cornerRadius=12;contentView.backgroundColor=UIColor.white.withAlphaComponent(0.04);icon.tintColor = .white;icon.contentMode = .scaleAspectFit;name.textColor = .lightGray;name.font=BarvikhaArt.font(11);name.numberOfLines=2;name.textAlignment = .center;count.textColor = .white;count.font=BarvikhaArt.font(12,bold:true);for v in [icon,name,count]{contentView.addSubview(v)}}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override func layoutSubviews(){super.layoutSubviews();icon.frame=CGRect(x:20,y:10,width:max(10,bounds.width-40),height:max(16,bounds.height-50));name.frame=CGRect(x:4,y:bounds.height-36,width:bounds.width-8,height:30);count.frame=CGRect(x:bounds.width-40,y:4,width:34,height:18)}
    func update(_ item:BarvikhaItem?,selected:Bool){icon.image=item.flatMap{BarvikhaTheme.symbol($0.symbol)};name.text=item?.name ?? "";count.text=item.map{"×\($0.quantity)"} ?? "";contentView.layer.borderWidth=selected ? 2:1;contentView.layer.borderColor=(selected ? BarvikhaTheme.red:UIColor.white.withAlphaComponent(0.06)).cgColor;contentView.backgroundColor=selected ? BarvikhaTheme.red.withAlphaComponent(0.16):UIColor.white.withAlphaComponent(0.04);accessibilityLabel=item.map{"\($0.name), \($0.quantity)"} ?? "Пустая ячейка"}
}
/// No local grants, drag duplicates, predicted quantities or dialog-list facade.
final class NativeBarvikhaInventoryController:UIViewController,UICollectionViewDataSource,UICollectionViewDelegateFlowLayout {
    private var snapshot:BarvikhaInventory
    private let name:String
    var onUse:((Int,Int)->Void)?,onRefresh:(()->Void)?
    private let panel=BarvikhaCard(),titleLabel=UILabel(),detail=UILabel(),hint=UILabel(),use=BarvikhaTheme.button("Использовать",primary:true),refresh=BarvikhaTheme.button("Обновить"),close=BarvikhaTheme.button("Закрыть")
    private let grid=UICollectionView(frame:.zero,collectionViewLayout:UICollectionViewFlowLayout())
    private var selected:Int?,pending=false,requestToken=UUID()
    init(snapshot:BarvikhaInventory,name:String){self.snapshot=snapshot;self.name=name;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override var prefersStatusBarHidden:Bool{true}
    override func viewDidLoad(){super.viewDidLoad();view.backgroundColor=UIColor.black.withAlphaComponent(0.3);view.addSubview(panel);titleLabel.font=BarvikhaArt.font(24,bold:true);titleLabel.textColor = .white;detail.font=BarvikhaArt.font(13);detail.textColor = .lightGray;hint.font=BarvikhaArt.font(13);hint.textColor = .lightGray;hint.numberOfLines=3
        grid.backgroundColor = .clear;grid.dataSource=self;grid.delegate=self;grid.register(BarvikhaItemCell.self,forCellWithReuseIdentifier:"item")
        for v in [titleLabel,detail,grid,hint,use,refresh,close]{panel.addSubview(v)}
        use.addTarget(self,action:#selector(useSelected),for:.touchUpInside);refresh.addTarget(self,action:#selector(reload),for:.touchUpInside);close.addTarget(self,action:#selector(closeInventory),for:.touchUpInside);use.accessibilityIdentifier="barvikha.inventory.use";grid.accessibilityIdentifier="barvikha.inventory.grid";render()
    }
    override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();let s=view.bounds.inset(by:view.safeAreaInsets);panel.frame=s.insetBy(dx:max(12,s.width*0.07),dy:8);let b=panel.bounds
        titleLabel.frame=CGRect(x:22,y:14,width:b.width-150,height:30);detail.frame=CGRect(x:22,y:46,width:b.width-44,height:22)
        close.frame=CGRect(x:b.width-122,y:14,width:100,height:36);grid.frame=CGRect(x:20,y:78,width:b.width*0.67-28,height:b.height-100)
        let x=b.width*0.67+6,w=b.width-x-22;hint.frame=CGRect(x:x,y:82,width:w,height:max(70,b.height-196));use.frame=CGRect(x:x,y:b.height-106,width:w,height:40);refresh.frame=CGRect(x:x,y:b.height-58,width:w,height:36);grid.collectionViewLayout.invalidateLayout()
    }
    func update(_ value:BarvikhaInventory){guard value.token>snapshot.token else{return};snapshot=value;pending=false;requestToken=UUID();if let selected,!value.items.contains(where:{$0.id==selected}){self.selected=nil};if isViewLoaded{render()}}
    func invalidate(){onUse=nil;onRefresh=nil;requestToken=UUID();dismiss(animated:false)}
    private func render(){titleLabel.text="Инвентарь";detail.text="\(name) · \(snapshot.items.count) / \(snapshot.capacity) ячеек";grid.reloadData();let item=snapshot.items.first{$0.id==selected};use.isEnabled=item?.usable==true && !pending;use.alpha=use.isEnabled ? 1:0.4;refresh.isEnabled = !pending
        hint.text=pending ? "Ожидаем подтверждение сервера…":item.map{$0.usable ? "\($0.name)\nКоличество: \($0.quantity)\nВосстанавливает здоровье. При полном здоровье предмет сохранится.":"\($0.name)\nЭтот предмет привязан к заказу. Операции доступны в /job."} ?? "Выберите предмет. Изменения применяются только после подтверждения сервера."
    }
    private func wait(){pending=true;let token=UUID();requestToken=token;render();DispatchQueue.main.asyncAfter(deadline:.now()+6){[weak self] in guard let self,self.requestToken==token,self.pending else{return};self.pending=false;self.render();self.hint.text="Сервер пока не ответил. Нажмите «Обновить», чтобы получить актуальные предметы."}}
    @objc private func useSelected(){guard !pending,let id=selected,snapshot.items.contains(where:{$0.id==id && $0.usable})else{return};wait();onUse?(snapshot.token,id)}
    @objc private func reload(){guard !pending else{return};wait();onRefresh?()}
    @objc private func closeInventory(){requestToken=UUID();dismiss(animated:true)}
    func collectionView(_ collectionView:UICollectionView,numberOfItemsInSection section:Int)->Int{snapshot.capacity}
    func collectionView(_ collectionView:UICollectionView,cellForItemAt indexPath:IndexPath)->UICollectionViewCell{let cell=collectionView.dequeueReusableCell(withReuseIdentifier:"item",for:indexPath) as! BarvikhaItemCell;let item=snapshot.items.indices.contains(indexPath.item) ? snapshot.items[indexPath.item]:nil;cell.update(item,selected:item?.id==selected && selected != nil);return cell}
    func collectionView(_ collectionView:UICollectionView,didSelectItemAt indexPath:IndexPath){guard !pending,snapshot.items.indices.contains(indexPath.item)else{return};selected=snapshot.items[indexPath.item].id;render()}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,sizeForItemAt indexPath:IndexPath)->CGSize{let width=floor((collectionView.bounds.width-24)/4);return CGSize(width:width,height:max(86,min(112,(collectionView.bounds.height-12)/2)))}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,minimumInteritemSpacingForSectionAt section:Int)->CGFloat{8}
    func collectionView(_ collectionView:UICollectionView,layout collectionViewLayout:UICollectionViewLayout,minimumLineSpacingForSectionAt section:Int)->CGFloat{8}
}
