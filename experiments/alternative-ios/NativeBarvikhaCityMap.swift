// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import simd

/// Entire screen is a correctly scaled map, with a collapsible GPS catalogue.
/// Catalogue coordinates come from the authenticated server snapshot.
final class NativeCityMapViewController:UIViewController,UITableViewDataSource,UITableViewDelegate,UITextFieldDelegate {
    private let map=NativeRadarView(),sidebar=BarvikhaCard(),table=UITableView(frame:.zero,style:.plain)
    private let location:SIMD2<Float>
    private let onWaypoint:((SIMD2<Float>?)->Void)?
    var onGPS:((Int)->Bool)?
    var onToggleFavorite:((Int)->(BarvikhaGPSFavorites,BarvikhaGPSFavorites.Change)?)?
    var onConfirmedGPS:((BarvikhaPlace)->BarvikhaGPSQuickAccess?)?
    var onPersonalPin:(()->Void)?
    var onClosed:((BarvikhaMapIntent.Selection)->Void)?
    private var intent=BarvikhaMapIntent()
    private var closing=false,gpsRequestSerial:UInt64=0,activeServerGPS:Int?
    private var routeStatus="Сведите пальцы для масштаба"
    private var focusedActiveRoute:BarvikhaPlace?
    // Only supplies the acknowledged server GPS choice, verified current session and actual player position.
    var roadSample:(()->BarvikhaRoadGate.Sample?)?
    private var roadGate=BarvikhaRoadGate(),roadToken:BarvikhaRoadWorker.Token?,roadTimer:Timer?
    private let roadWorker=BarvikhaRoadWorker()
    private var roadCaption:String?
    override func viewDidAppear(_ animated:Bool){
        super.viewDidAppear(animated)
        guard !closing,!serverSessionInvalidated else{return}
        let timer=Timer(timeInterval:1,repeats:true){[weak self] _ in
            Task { @MainActor [weak self] in self?.refreshRoad() }
        }
        timer.tolerance=0.15;roadTimer?.invalidate();roadTimer=timer
        RunLoop.main.add(timer,forMode:.common);refreshRoad()
    }
    override func viewWillDisappear(_ animated:Bool){
        super.viewWillDisappear(animated);stopRoad()
    }
    deinit {roadTimer?.invalidate();roadToken?.cancel()}
    private func stopRoad(){
        roadTimer?.invalidate();roadTimer=nil;resetRoad()
    }
    private func resetRoad(){
        roadToken?.cancel();roadToken=nil;roadGate.clear()
        if roadCaption != nil || map.barvikhaRoadPath != nil {
            roadCaption=nil;map.barvikhaRoadPath=nil;renderPreview()
        }
    }
    private func currentRoadSample()->BarvikhaRoadGate.Sample? {
        guard !closing,!serverSessionInvalidated,!intent.hasPersonal,roadTimer != nil,
              let s=roadSample?(),s.valid,map.waypoint==s.destination else{return nil}
        return s
    }
    private func refreshRoad(){
        guard let sample=currentRoadSample() else{resetRoad();return}
        if map.playerPosition != sample.origin {map.playerPosition=sample.origin}
        let previous=roadGate.last?.sample
        guard let ticket=roadGate.submit(sample,now:ProcessInfo.processInfo.systemUptime) else{
            // A teleport can happen before the next allowed solve; hide the old route immediately.
            if let previous,previous.sameTarget(sample),sample.movement(from:previous)>=65,map.barvikhaRoadPath != nil{
                map.barvikhaRoadPath=nil;roadCaption="Прокладываем маршрут…";renderPreview()
            }
            return
        }
        roadToken?.cancel();let token=BarvikhaRoadWorker.Token();roadToken=token
        if previous?.sameTarget(sample) != true || previous.map({sample.movement(from:$0)>=65}) == true || map.barvikhaRoadPath == nil {
            map.barvikhaRoadPath=nil;roadCaption="Прокладываем маршрут…";renderPreview()
        }
        roadWorker.request(sample,token:token){[weak self] drawing in
            guard let self,self.roadGate.accepts(ticket,live:self.currentRoadSample()) else{return}
            self.map.barvikhaRoadPath=drawing?.path
            self.roadCaption=drawing?.caption ?? "Дорожный маршрут недоступен"
            self.renderPreview()
        }
    }
    private enum Group:Equatable,Hashable{case category(Int),favorites,recent,nearby}
    private struct Section {
        let group:Group,places:[BarvikhaPlace]
    }
    private var places=[BarvikhaPlace](),sections=[Section](),expanded:Set<Group>=[.category(0),.favorites]
    private var favorites=BarvikhaGPSFavorites(),quickGPS=BarvikhaGPSQuickAccess(),serverSessionInvalidated=false
    private var panStart=SIMD2<Float>.zero,pinchStart:CGFloat=6000,initialLayout=true
    private let search=UISearchTextField(),empty=BarvikhaArt.label("",size:13)
    private let filters=UISegmentedControl(items:BarvikhaGPSFilter.allCases.map(\.title))
    private var filter:BarvikhaGPSFilter{BarvikhaGPSFilter(rawValue:filters.selectedSegmentIndex) ?? .all}
    private var searching:Bool{!(search.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    private let info=BarvikhaArt.label("  Сведите пальцы для масштаба",size:12)
    private let setGPS=BarvikhaTheme.button("Поставить GPS"),cancelPreview=BarvikhaTheme.button("Отмена")
    private let previewPin=UIImageView(image:UIImage(systemName:"mappin.circle.fill"))
    private let close=BarvikhaTheme.button("Закрыть"),gps=BarvikhaTheme.button("☰ GPS"),centre=BarvikhaTheme.button("Я"),clear=BarvikhaTheme.button("Снять метку"),zoomIn=BarvikhaTheme.button("+"),zoomOut=BarvikhaTheme.button("−")
    init(image:UIImage?,installedTiles:[Int:Data]?=nil,installedSprites:[String:UIImage]=[:],position:SIMD2<Float>,players:[SIMD2<Float>],vehicles:[SIMD2<Float>],target:SIMD2<Float>?,markers:[NativeRadarMarker]=[],heading:Float=0,waypoint:SIMD2<Float>?=nil,onWaypoint:((SIMD2<Float>?)->Void)?=nil){
        location=position;self.onWaypoint=onWaypoint;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen
        map.mapImage=image;if let installedTiles{map.useInstalledTiles(installedTiles,sprites:installedSprites)};map.position = .zero;map.playerPosition=position;map.players=players;map.vehicles=vehicles;map.target=target;map.markers=markers;map.heading=heading;map.waypoint=waypoint;map.span=6000;map.circular=false
    }
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override var prefersStatusBarHidden:Bool{true}
    override func viewDidLoad(){super.viewDidLoad();view.backgroundColor=UIColor(white:0.08,alpha:1);view.addSubview(map);map.isUserInteractionEnabled=true
        map.addGestureRecognizer(UIPanGestureRecognizer(target:self,action:#selector(pan(_:))));map.addGestureRecognizer(UIPinchGestureRecognizer(target:self,action:#selector(pinch(_:))));map.addGestureRecognizer(UITapGestureRecognizer(target:self,action:#selector(tap(_:))))
        previewPin.isHidden=true;previewPin.isUserInteractionEnabled=false;previewPin.tintColor=BarvikhaArt.gold
        previewPin.bounds=CGRect(x:0,y:0,width:26,height:26);previewPin.contentMode = .scaleAspectFit
        previewPin.backgroundColor=BarvikhaTheme.panel;previewPin.layer.cornerRadius=13;previewPin.clipsToBounds=true
        map.addSubview(previewPin)
        for v in [sidebar,close,gps,centre,clear,zoomIn,zoomOut,info,setGPS,cancelPreview]{view.addSubview(v)};sidebar.addSubview(filters);sidebar.addSubview(search);sidebar.addSubview(table);sidebar.addSubview(empty);info.backgroundColor=BarvikhaTheme.panel;info.layer.cornerRadius=8;info.clipsToBounds=true;info.numberOfLines=2
        table.dataSource=self;table.delegate=self;table.backgroundColor = .clear;table.separatorColor=UIColor.white.withAlphaComponent(0.05);table.rowHeight=44;table.sectionHeaderHeight=36
        table.keyboardDismissMode = .onDrag
        filters.selectedSegmentIndex=BarvikhaGPSFilter.all.rawValue
        filters.selectedSegmentTintColor=BarvikhaArt.gold
        filters.setTitleTextAttributes([.foregroundColor:UIColor.white,.font:BarvikhaArt.font(12,bold:true)],for:.normal)
        filters.setTitleTextAttributes([.foregroundColor:UIColor.black,.font:BarvikhaArt.font(12,bold:true)],for:.selected)
        filters.accessibilityLabel="Фильтр точек GPS";filters.accessibilityIdentifier="barvikha.gps.filters"
        filters.addTarget(self,action:#selector(filterChanged),for:.valueChanged)
        updateSearchPlaceholder()
        search.textColor = .white;search.tintColor = .white;search.font=BarvikhaArt.font(12)
        search.backgroundColor=UIColor.white.withAlphaComponent(0.09);search.overrideUserInterfaceStyle = .dark
        search.autocorrectionType = .no;search.returnKeyType = .search;search.clearButtonMode = .always
        search.delegate=self;search.accessibilityLabel="Поиск точек GPS";search.accessibilityIdentifier="barvikha.gps.search"
        search.addTarget(self,action:#selector(searchChanged),for:.editingChanged)
        empty.textColor=UIColor(white:0.84,alpha:1);empty.numberOfLines=0;empty.accessibilityIdentifier="barvikha.gps.empty"
        sidebar.translatesAutoresizingMaskIntoConstraints=false
        let preferredBottom=sidebar.bottomAnchor.constraint(equalTo:view.safeAreaLayoutGuide.bottomAnchor,constant:-58)
        preferredBottom.priority = .defaultHigh
        let proportionalWidth=sidebar.widthAnchor.constraint(equalTo:view.safeAreaLayoutGuide.widthAnchor,multiplier:0.32)
        proportionalWidth.priority = .defaultHigh
        let preferredMinimum=sidebar.heightAnchor.constraint(greaterThanOrEqualToConstant:66)
        preferredMinimum.priority = UILayoutPriority(760)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor,constant:10),
            sidebar.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:54),
            sidebar.widthAnchor.constraint(lessThanOrEqualToConstant:238),proportionalWidth,preferredBottom,
            sidebar.bottomAnchor.constraint(lessThanOrEqualTo:view.keyboardLayoutGuide.topAnchor,constant:-8),
            preferredMinimum
        ])
        refreshCatalogue()
        close.addTarget(self,action:#selector(closeMap),for:.touchUpInside);gps.addTarget(self,action:#selector(toggleGPS),for:.touchUpInside);centre.addTarget(self,action:#selector(findPlayer),for:.touchUpInside);clear.addTarget(self,action:#selector(clearWaypoint),for:.touchUpInside);zoomIn.addTarget(self,action:#selector(increase),for:.touchUpInside);zoomOut.addTarget(self,action:#selector(decrease),for:.touchUpInside)
        setGPS.isHidden=true;cancelPreview.isHidden=true
        setGPS.accessibilityIdentifier="barvikha.gps.preview.confirm"
        setGPS.accessibilityHint="Запрашивает у сервера метку навигации для выбранного места"
        cancelPreview.accessibilityIdentifier="barvikha.gps.preview.cancel"
        setGPS.addTarget(self,action:#selector(requestPreview),for:.touchUpInside)
        cancelPreview.addTarget(self,action:#selector(dismissPreview),for:.touchUpInside)
        map.accessibilityLabel="Полная карта Барвихи";map.accessibilityHint="Перемещение одним пальцем, масштаб двумя. GPS слева.";table.accessibilityIdentifier="barvikha.gps.catalogue"
        renderPreview()
    }
    private var maximumSpan:CGFloat{6000*max(1,map.bounds.width/max(1,map.bounds.height))}
    override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();map.frame=view.bounds;let s=view.bounds.inset(by:view.safeAreaInsets);let width=sidebar.bounds.width,height=sidebar.bounds.height
        // With a very short keyboard-safe sidebar, keep the search field and results.
        let keyboardCompacts=search.isFirstResponder && height<142,searchTop:CGFloat=keyboardCompacts ? 8:44,listTop=searchTop+40
        filters.isHidden=keyboardCompacts;filters.frame=CGRect(x:8,y:6,width:max(0,width-16),height:34)
        search.frame=CGRect(x:8,y:searchTop,width:max(0,width-16),height:34)
        table.frame=CGRect(x:8,y:listTop,width:max(0,width-16),height:max(0,height-listTop-8))
        empty.frame=CGRect(x:14,y:listTop,width:max(0,width-28),height:max(0,min(68,height-listTop-8)))
        gps.frame=CGRect(x:s.minX+10,y:s.minY+8,width:108,height:36);close.frame=CGRect(x:s.maxX-122,y:s.minY+8,width:112,height:36);centre.frame=CGRect(x:s.maxX-52,y:s.midY-22,width:42,height:40);zoomIn.frame=CGRect(x:s.maxX-52,y:s.midY+26,width:42,height:40);zoomOut.frame=CGRect(x:s.maxX-52,y:s.midY+74,width:42,height:40)
        let footerY=s.maxY-52
        clear.frame=CGRect(x:s.maxX-142,y:footerY,width:132,height:44)
        setGPS.frame=CGRect(x:s.maxX-142,y:footerY,width:132,height:44)
        cancelPreview.frame=CGRect(x:s.maxX-240,y:footerY,width:92,height:44)
        info.frame=CGRect(x:s.minX+10,y:footerY,width:max(0,min(420,s.width-(intent.previewedPlace==nil ? 170:256))),height:44)
        if initialLayout{map.span=maximumSpan;initialLayout=false}
        positionPreviewPin()
    }
    /// Preview the already acknowledged server route. Centering is visual
    /// only: no waypoint request, personal pin or map-close travel intent.
    func focusActiveRoute(_ place:BarvikhaPlace){
        guard !serverSessionInvalidated,!closing,places.contains(place) else{return}
        focusedActiveRoute=place;initialLayout=false
        map.position=SIMD2(place.x,place.y);map.span=1200;map.setNeedsDisplay()
        showStatus("Активная цель: "+place.displayTitle)
    }
    func updatePlaces(_ values:[BarvikhaPlace],favorites:BarvikhaGPSFavorites=BarvikhaGPSFavorites(),quickGPS:BarvikhaGPSQuickAccess=BarvikhaGPSQuickAccess()){
        guard !serverSessionInvalidated else{return}
        places=values;self.favorites=favorites;self.quickGPS=quickGPS
        if let focusedActiveRoute,!values.contains(focusedActiveRoute){
            self.focusedActiveRoute=nil;routeStatus="Цель GPS изменилась или больше недоступна"
        }
        if intent.discardStaleGPS(in:values){routeStatus="Точка GPS изменилась или больше недоступна"}
        if let id=activeServerGPS,!values.contains(where:{$0.id==id}),!intent.hasPersonal {
            activeServerGPS=nil;map.waypoint=nil;onWaypoint?(nil)
        }
        refreshRoad();renderPreview()
        refreshCatalogue()
    }
    func invalidateServerSession(){
        stopRoad();roadSample=nil
        onGPS=nil;onPersonalPin=nil;onToggleFavorite=nil;onConfirmedGPS=nil;onClosed=nil;activeServerGPS=nil;focusedActiveRoute=nil;intent.clear();search.resignFirstResponder()
        map.waypoint=nil;onWaypoint?(nil);updatePlaces([]);serverSessionInvalidated=true
        showStatus("Подключение изменилось. Откройте карту заново.")
    }
    private func refreshCatalogue(resetScroll:Bool=false){
        sections=BarvikhaPlace.catalogue(places,query:search.text ?? "",filter:filter).map{Section(group:.category($0.category),places:$0.places)}
        if filter == .all,!searching{
            let shortcuts:[(Group,[BarvikhaPlace])]=[
                (.favorites,favorites.rows(in:places)),
                (.recent,quickGPS.recent(in:places)),
                (.nearby,BarvikhaGPSQuickAccess.nearby(in:places,from:location))
            ]
            sections.insert(contentsOf:shortcuts.filter{!$0.1.isEmpty}.map{Section(group:$0.0,places:$0.1)},at:0)
        }
        guard isViewLoaded else{return}
        table.isHidden=places.isEmpty || sections.isEmpty
        empty.isHidden = !table.isHidden
        empty.text=places.isEmpty ? "Сервер ещё не передал точки GPS." :
            searching ? "Ничего не найдено. Попробуйте другое название или номер." : filter.emptyText
        table.reloadData()
        if resetScroll {table.setContentOffset(CGPoint(x:0,y:-table.adjustedContentInset.top),animated:false)}
    }
    private func updateSearchPlaceholder(){
        search.attributedPlaceholder=NSAttributedString(string:filter.placeholder,attributes:[.foregroundColor:UIColor(white:0.72,alpha:1)])
    }
    @objc private func filterChanged(){updateSearchPlaceholder();refreshCatalogue(resetScroll:true)}
    @objc private func searchChanged(){refreshCatalogue(resetScroll:true)}
    func textFieldDidBeginEditing(_ textField:UITextField){view.setNeedsLayout()}
    func textFieldDidEndEditing(_ textField:UITextField){view.setNeedsLayout()}
    func textFieldShouldClear(_ textField:UITextField)->Bool{
        textField.text=nil;searchChanged();return false
    }
    func textFieldShouldReturn(_ textField:UITextField)->Bool{
        textField.resignFirstResponder();return true
    }
    func serverWaypoint(_ place:BarvikhaPlace?){
        guard !serverSessionInvalidated,!closing else{return}
        if let focusedActiveRoute,place != focusedActiveRoute {
            self.focusedActiveRoute=nil;routeStatus="Цель GPS изменилась"
        }
        if intent.acknowledgeGPS(place),let place,let updated=onConfirmedGPS?(place){
            quickGPS=updated
            refreshCatalogue()
        }
        guard !intent.hasPersonal else{return}
        activeServerGPS=place?.id
        let point=place.map{SIMD2($0.x,$0.y)}
        map.waypoint=point;onWaypoint?(point);refreshRoad()
        if intent.awaitingGPS==nil {showStatus(place.map{"GPS: \($0.name)"} ?? "GPS отключён")}
    }
    private func showStatus(_ text:String){routeStatus=text;renderPreview()}
    private func renderPreview(){
        guard isViewLoaded else{return}
        let preview=intent.previewedPlace
        setGPS.isHidden=preview==nil;cancelPreview.isHidden=preview==nil;clear.isHidden=preview != nil
        let note=preview.map{"  Просмотр: \($0.displayTitle)"} ?? "  "+routeStatus
        // A previous active route is not a forecast for a preview or an unacknowledged request.
        let roadNote = preview==nil && intent.awaitingGPS==nil ? roadCaption:nil
        info.text=note+(roadNote.map{"\n  "+$0} ?? "")
        positionPreviewPin();view.setNeedsLayout()
    }
    private func positionPreviewPin(){
        guard let place=intent.previewedPlace ?? focusedActiveRoute,!map.bounds.isEmpty else{previewPin.isHidden=true;return}
        let point=map.screen(SIMD2(place.x,place.y),in:map.bounds)
        previewPin.center=point
        previewPin.isHidden = !map.bounds.contains(point)
    }
    @objc private func requestPreview(){
        guard !closing,!serverSessionInvalidated,let onGPS,
              let id=intent.requestPreview(in:places) else{renderPreview();return}
        guard onGPS(id) else{intent.cancelRequest();showStatus("GPS недоступен в этом подключении");return}
        guard intent.awaitingGPS != nil else{return}
        gpsRequestSerial &+= 1
        let serial=gpsRequestSerial
        showStatus("Запрос GPS #\(id)…")
        DispatchQueue.main.asyncAfter(deadline:.now()+4){[weak self] in
            guard let self,!self.closing,self.gpsRequestSerial==serial,self.intent.awaitingGPS?.id==id else{return}
            self.intent.cancelRequest();self.showStatus("GPS не подтверждён. Попробуйте на улице.")
        }
    }
    @objc private func dismissPreview(){intent.cancelPreview();renderPreview()}
    private func clamp(){map.position=SIMD2(max(-3000,min(3000,map.position.x)),max(-3000,min(3000,map.position.y)));positionPreviewPin()}
    @objc private func pan(_ g:UIPanGestureRecognizer){if g.state == .began{panStart=map.position};let t=g.translation(in:map),scale=Float(map.span/max(1,map.bounds.width));map.position=panStart+SIMD2(-Float(t.x)*scale,Float(t.y)*scale);clamp()}
    @objc private func pinch(_ g:UIPinchGestureRecognizer){if g.state == .began{pinchStart=map.span};map.span=max(150,min(maximumSpan,pinchStart/max(0.01,g.scale)));clamp()}
    @objc private func tap(_ g:UITapGestureRecognizer){if search.isFirstResponder{search.resignFirstResponder();return};let point=map.world(at:g.location(in:map));guard !closing,!serverSessionInvalidated,intent.previewedPlace==nil,BarvikhaMapIntent.cell(point) != nil else{return};focusedActiveRoute=nil;intent.personal(point);onPersonalPin?();resetRoad();map.waypoint=point;onWaypoint?(point);showStatus(String(format:"Метка: %.0f, %.0f",point.x,point.y))}
    @objc private func toggleGPS(){sidebar.isHidden.toggle();if sidebar.isHidden{search.resignFirstResponder()}}
    @objc private func findPlayer(){map.position=map.playerPosition ?? location;map.span=1200;clamp()}
    @objc private func increase(){map.span=max(150,map.span/1.5);positionPreviewPin()}
    @objc private func decrease(){map.span=min(maximumSpan,map.span*1.5);positionPreviewPin()}
    @objc private func clearWaypoint(){guard !closing,!serverSessionInvalidated else{return};onPersonalPin?();resetRoad();intent.clear();activeServerGPS=nil;focusedActiveRoute=nil;map.waypoint=nil;onWaypoint?(nil);_=onGPS?(0);showStatus("Метка снята")}
    @objc private func closeMap(){guard !closing else{return};closing=true;stopRoad();search.resignFirstResponder();let selection=intent.take(),callback=onClosed;dismiss(animated:true){if let selection{callback?(selection)}}}
    func numberOfSections(in tableView:UITableView)->Int{sections.count}
    func tableView(_ tableView:UITableView,numberOfRowsInSection section:Int)->Int{
        guard sections.indices.contains(section)else{return 0}
        let group=sections[section]
        if filter == .all,!searching,!expanded.contains(group.group){return 0}
        return group.places.count
    }
    func tableView(_ tableView:UITableView,viewForHeaderInSection section:Int)->UIView?{
        guard sections.indices.contains(section)else{return nil}
        let group=sections[section].group
        let title:String
        if filter != .all{title=filter.title}else{
            switch group {
            case .category(let category):title=BarvikhaPlace.categories[category]
            case .favorites:title="★ Избранное"
            case .recent:title="Недавние"
            case .nearby:title="Рядом"
            }
        }
        if searching || filter != .all || group == .favorites{
            let label=BarvikhaArt.label("  "+title,size:14,bold:true)
            label.backgroundColor=BarvikhaTheme.panel;label.accessibilityTraits.insert(.header);return label
        }
        let opened=expanded.contains(group)
        let b=BarvikhaTheme.button((opened ? "⌄  ":"›  ")+title)
        b.titleLabel?.font=BarvikhaArt.font(14,bold:true)
        b.accessibilityLabel=title;b.accessibilityValue=opened ? "Развёрнуто":"Свернуто"
        switch group {
        case .recent:b.accessibilityIdentifier="barvikha.gps.recent"
        case .nearby:b.accessibilityIdentifier="barvikha.gps.nearby"
        default:break
        }
        b.addAction(UIAction{[weak self] _ in
            guard let self,self.filter == .all,!self.searching,self.sections.indices.contains(section),self.sections[section].group==group else{return}
            if self.expanded.contains(group){self.expanded.remove(group)}else{self.expanded.insert(group)}
            self.table.reloadSections(IndexSet(integer:section),with:.automatic)
        },for:.touchUpInside)
        return b
    }
    private func place(at indexPath:IndexPath)->BarvikhaPlace?{
        guard sections.indices.contains(indexPath.section)else{return nil}
        let rows=sections[indexPath.section].places
        return rows.indices.contains(indexPath.row) ? rows[indexPath.row] : nil
    }
    private func favoriteButton(for place:BarvikhaPlace,source:String)->UIButton{
        let selected=favorites.contains(place.id)
        let button=UIButton(type:.system)
        button.frame=CGRect(x:0,y:0,width:44,height:44)
        button.tintColor=selected ? BarvikhaArt.gold : .white
        button.setImage(UIImage(systemName:selected ? "star.fill":"star"),for:.normal)
        button.accessibilityLabel=(selected ? "Убрать из избранного: ":"Добавить в избранное: ")+place.displayTitle
        button.accessibilityIdentifier="barvikha.gps.favorite.\(source).\(place.id)"
        // Deliberately separate from row selection: no waypoint or map intent.
        button.addAction(UIAction{[weak self] _ in self?.toggleFavorite(place.id)},for:.touchUpInside)
        return button
    }
    private func toggleFavorite(_ id:Int){
        guard let (current,change)=onToggleFavorite?(id)else{return}
        favorites=current;refreshCatalogue()
        switch change {
        case .limit:showStatus("В избранном можно сохранить до \(BarvikhaGPSFavorites.maximum) точек.")
        case .unavailable:showStatus("Точка GPS больше недоступна")
        case .added,.removed:break
        }
    }
    func tableView(_ tableView:UITableView,cellForRowAt indexPath:IndexPath)->UITableViewCell{
        guard let row=place(at:indexPath)else{return UITableViewCell(style:.default,reuseIdentifier:nil)}
        let group=sections[indexPath.section].group
        let cell=UITableViewCell(style:group == .nearby ? .subtitle:.default,reuseIdentifier:nil)
        cell.textLabel?.text=row.displayTitle;cell.textLabel?.font=BarvikhaArt.font(13)
        cell.textLabel?.textColor = .white;cell.textLabel?.numberOfLines=2;cell.backgroundColor = .clear
        if group == .nearby,let distance=BarvikhaGPSQuickAccess.distance(row,from:location){
            cell.detailTextLabel?.text=String(format:"≈ %.0f м по прямой",distance)
            cell.detailTextLabel?.textColor=UIColor(white:0.78,alpha:1)
            cell.detailTextLabel?.font=BarvikhaArt.font(10);cell.textLabel?.numberOfLines=1
        }
        cell.accessibilityHint="Показывает точку на карте без установки GPS"
        if onToggleFavorite != nil{
            let source:String
            switch group {
            case .favorites:source="quick"
            case .recent:source="recent"
            case .nearby:source="nearby"
            case .category:source="list"
            }
            cell.accessoryView=favoriteButton(for:row,source:source)
        }
        return cell
    }
    func tableView(_ tableView:UITableView,didSelectRowAt indexPath:IndexPath){
        tableView.deselectRow(at:indexPath,animated:true)
        guard !closing,!serverSessionInvalidated,let row=place(at:indexPath),onGPS != nil else{return}
        if intent.awaitingGPS != nil {routeStatus="Выберите точку для GPS"}
        search.resignFirstResponder();focusedActiveRoute=nil;intent.preview(row);map.position=SIMD2(row.x,row.y);map.span=1200
        renderPreview()
    }
}
