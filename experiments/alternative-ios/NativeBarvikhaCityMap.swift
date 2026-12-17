// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import simd

/// Entire screen is a correctly scaled map, with a collapsible GPS catalogue.
/// Catalogue coordinates come from the authenticated server snapshot.
final class NativeCityMapViewController:UIViewController,UITableViewDataSource,UITableViewDelegate {
    private let map=NativeRadarView(),sidebar=BarvikhaCard(),table=UITableView(frame:.zero,style:.plain)
    private let location:SIMD2<Float>
    private let onWaypoint:((SIMD2<Float>?)->Void)?
    var onGPS:((Int)->Void)?
    var onClosed:((BarvikhaMapIntent.Selection)->Void)?
    private var intent=BarvikhaMapIntent()
    private var places=[BarvikhaPlace](),expanded=Set([0]),panStart=SIMD2<Float>.zero,pinchStart:CGFloat=6000,initialLayout=true
    private let titleLabel=BarvikhaArt.label("Карта · GPS",size:21,bold:true),info=BarvikhaArt.label("Сведите пальцы для масштаба",size:12)
    private let close=BarvikhaTheme.button("Закрыть"),gps=BarvikhaTheme.button("☰ GPS"),centre=BarvikhaTheme.button("Я"),clear=BarvikhaTheme.button("Снять метку"),zoomIn=BarvikhaTheme.button("+"),zoomOut=BarvikhaTheme.button("−")
    init(image:UIImage?,installedTiles:[Int:Data]?=nil,installedSprites:[String:UIImage]=[:],position:SIMD2<Float>,players:[SIMD2<Float>],vehicles:[SIMD2<Float>],target:SIMD2<Float>?,markers:[NativeRadarMarker]=[],heading:Float=0,waypoint:SIMD2<Float>?=nil,onWaypoint:((SIMD2<Float>?)->Void)?=nil){
        location=position;self.onWaypoint=onWaypoint;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen
        map.mapImage=image;if let installedTiles{map.useInstalledTiles(installedTiles,sprites:installedSprites)};map.position = .zero;map.playerPosition=position;map.players=players;map.vehicles=vehicles;map.target=target;map.markers=markers;map.heading=heading;map.waypoint=waypoint;map.span=6000;map.circular=false
    }
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override var prefersStatusBarHidden:Bool{true}
    override func viewDidLoad(){super.viewDidLoad();view.backgroundColor=UIColor(white:0.08,alpha:1);view.addSubview(map);map.isUserInteractionEnabled=true
        map.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(pan(_:))));map.addGestureRecognizer(UIPinchGestureRecognizer(target:self,action:#selector(pinch(_:))));map.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(tap(_:))))
        for v in [sidebar,close,gps,centre,clear,zoomIn,zoomOut,info]{view.addSubview(v)};sidebar.addSubview(titleLabel);sidebar.addSubview(table);info.backgroundColor=BarvikhaTheme.panel;info.layer.cornerRadius=8;info.clipsToBounds=true;info.numberOfLines=2
        table.dataSource=self;table.delegate=self;table.backgroundColor = .clear;table.separatorColor=UIColor.white.withAlphaComponent(0.05);table.rowHeight=42;table.sectionHeaderHeight=36
        close.addTarget(self,action:#selector(closeMap),for:.touchUpInside);gps.addTarget(self,action:#selector(toggleGPS),for:.touchUpInside);centre.addTarget(self,action:#selector(findPlayer),for:.touchUpInside);clear.addTarget(self,action:#selector(clearWaypoint),for:.touchUpInside);zoomIn.addTarget(self,action:#selector(increase),for:.touchUpInside);zoomOut.addTarget(self,action:#selector(decrease),for:.touchUpInside)
        map.accessibilityLabel="Полная карта Барвихи";map.accessibilityHint="Перемещение одним пальцем, масштаб двумя. GPS слева.";table.accessibilityIdentifier="barvikha.gps.catalogue"
    }
    private var maximumSpan:CGFloat{6000*max(1,map.bounds.width/max(1,map.bounds.height))}
    override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();map.frame=view.bounds;let s=view.bounds.inset(by:view.safeAreaInsets);sidebar.frame=CGRect(x:s.minX+10,y:s.minY+54,width:min(238,s.width*0.32),height:max(80,s.height-112));titleLabel.frame=CGRect(x:16,y:10,width:sidebar.bounds.width-32,height:32);table.frame=CGRect(x:8,y:48,width:sidebar.bounds.width-16,height:sidebar.bounds.height-56)
        gps.frame=CGRect(x:s.minX+10,y:s.minY+8,width:108,height:36);close.frame=CGRect(x:s.maxX-122,y:s.minY+8,width:112,height:36);centre.frame=CGRect(x:s.maxX-52,y:s.midY-22,width:42,height:40);zoomIn.frame=CGRect(x:s.maxX-52,y:s.midY+26,width:42,height:40);zoomOut.frame=CGRect(x:s.maxX-52,y:s.midY+74,width:42,height:40);clear.frame=CGRect(x:s.maxX-142,y:s.maxY-48,width:132,height:36);info.frame=CGRect(x:s.minX+10,y:s.maxY-48,width:min(420,s.width-170),height:36)
        if initialLayout{map.span=maximumSpan;initialLayout=false}
    }
    func updatePlaces(_ values:[BarvikhaPlace]){places=values;if isViewLoaded{table.reloadData()}}
    func serverWaypoint(_ place:BarvikhaPlace?){guard !intent.hasPersonal else{return};let point=place.map{SIMD2($0.x,$0.y)};map.waypoint=point;onWaypoint?(point);info.text=place.map{"  GPS: \($0.name)"} ?? "  GPS отключён"}
    private func clamp(){map.position=SIMD2(max(-3000,min(3000,map.position.x)),max(-3000,min(3000,map.position.y)))}
    @objc private func pan(_ g:UIPanGestureRecognizer){if g.state == .began{panStart=map.position};let t=g.translation(in:map),scale=Float(map.span/max(1,map.bounds.width));map.position=panStart+SIMD2(-Float(t.x)*scale,Float(t.y)*scale);clamp()}
    @objc private func pinch(_ g:UIPinchGestureRecognizer){if g.state == .began{pinchStart=map.span};map.span=max(150,min(maximumSpan,pinchStart/max(0.01,g.scale)));clamp()}
    @objc private func tap(_ g:UITapGestureRecognizer){let point=map.world(at:g.location(in:map));guard BarvikhaMapIntent.cell(point) != nil else{return};intent.personal(point);map.waypoint=point;onWaypoint?(point);info.text=String(format:"  Метка: %.0f, %.0f",point.x,point.y)}
    @objc private func toggleGPS(){sidebar.isHidden.toggle()}
    @objc private func findPlayer(){map.position=location;map.span=1200;clamp()}
    @objc private func increase(){map.span=max(150,map.span/1.5)}
    @objc private func decrease(){map.span=min(maximumSpan,map.span*1.5)}
    @objc private func clearWaypoint(){intent.clear();map.waypoint=nil;onWaypoint?(nil);onGPS?(0);info.text="  Метка снята"}
    @objc private func closeMap(){let selection=intent.take(),callback=onClosed;dismiss(animated:true){if let selection{callback?(selection)}}}
    func numberOfSections(in tableView:UITableView)->Int{BarvikhaPlace.categories.count}
    func tableView(_ tableView:UITableView,numberOfRowsInSection section:Int)->Int{expanded.contains(section) ? places.filter{$0.category==section}.count:0}
    func tableView(_ tableView:UITableView,viewForHeaderInSection section:Int)->UIView?{let b=BarvikhaTheme.button((expanded.contains(section) ? "⌄  ":"›  ")+BarvikhaPlace.categories[section]);b.titleLabel?.font=BarvikhaArt.font(14,bold:true);b.addAction(UIAction{[weak self] _ in guard let self else{return};if self.expanded.contains(section){self.expanded.remove(section)}else{self.expanded.insert(section)};self.table.reloadSections(IndexSet(integer:section),with:.automatic)},for:.touchUpInside);return b}
    func tableView(_ tableView:UITableView,cellForRowAt indexPath:IndexPath)->UITableViewCell{let cell=UITableViewCell(style:.default,reuseIdentifier:nil);let row=places.filter{$0.category==indexPath.section}[indexPath.row];cell.textLabel?.text=row.name;cell.textLabel?.font=BarvikhaArt.font(13);cell.textLabel?.textColor = .white;cell.textLabel?.numberOfLines=2;cell.backgroundColor = .clear;return cell}
    func tableView(_ tableView:UITableView,didSelectRowAt indexPath:IndexPath){let row=places.filter{$0.category==indexPath.section}[indexPath.row];intent.gps(row.id);map.position=SIMD2(row.x,row.y);map.span=1200;info.text="  Выбрано: \(row.name). Запрос GPS…";onGPS?(row.id)}
}
