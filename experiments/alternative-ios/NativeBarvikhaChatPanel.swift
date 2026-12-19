// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// Click the HUD chat to open. Real iPhone keyboard, channel tabs above input.
final class NativeChatPanel:UIViewController,UITextFieldDelegate,UITextViewDelegate {
    var onSend:((String)->Bool)?
    var recents=BarvikhaChatRecents()
    var onFontSizeChanged:(()->Void)?
    private var fontSize=BarvikhaChatFontSize.saved()
    private let fontMenu=UIButton(type:.system)
    private let history=UITextView(),input=UITextField(),card=UIView(),tabs=UIScrollView(),row=UIStackView(),hint=UILabel()
    private var lines=[String](),buttons=[BarvikhaChatChannel:UIButton]()
    private let recentButton=UIButton(type:.system),latestButton=UIButton(type:.system)
    private var followsNewest=true,layingOutHistory=false
    private struct Anchor {let character:Int,dy:CGFloat}
    private var channel=BarvikhaChatChannel(rawValue:UserDefaults.standard.string(forKey:"barvikha.chatChannel") ?? "") ?? .ordinary
    override var prefersStatusBarHidden:Bool{true}
    override func viewDidLoad(){
        super.viewDidLoad();view.backgroundColor=UIColor.black.withAlphaComponent(0.06);card.backgroundColor=UIColor(red:0.10,green:0.12,blue:0.18,alpha:0.88);card.layer.cornerRadius=12;card.layer.borderWidth=1;card.layer.borderColor=UIColor.white.withAlphaComponent(0.65).cgColor
        view.addSubview(history);view.addSubview(tabs);view.addSubview(card);view.addSubview(fontMenu);history.backgroundColor = .clear;history.isEditable=false;history.isSelectable=true;history.font=BarvikhaArt.font(fontSize.historyPoints,bold:true);history.textColor = .white;history.accessibilityIdentifier="barvikha.chat.history";history.delegate=self
        history.contentInsetAdjustmentBehavior = .never
        history.textContainerInset.right=48
        recentButton.setImage(BarvikhaTheme.symbol("clock.arrow.circlepath"),for:.normal)
        recentButton.tintColor = .white;recentButton.accessibilityLabel="Недавние сообщения и команды"
        recentButton.accessibilityIdentifier="barvikha.chat.recent"
        recentButton.showsMenuAsPrimaryAction=true
        latestButton.setImage(BarvikhaTheme.symbol("arrow.down"),for:.normal)
        latestButton.tintColor = .white;latestButton.backgroundColor=BarvikhaArt.panel;latestButton.layer.cornerRadius=8
        latestButton.accessibilityLabel="К последним сообщениям";latestButton.accessibilityIdentifier="barvikha.chat.latest"
        latestButton.addTarget(self,action:#selector(jumpToLatest),for:.touchUpInside)
        latestButton.isHidden=true;view.addSubview(latestButton)
        fontMenu.setImage(BarvikhaTheme.symbol("textformat.size"),for:.normal)
        fontMenu.tintColor = .white;fontMenu.backgroundColor=BarvikhaArt.panel;fontMenu.layer.cornerRadius=9
        fontMenu.accessibilityIdentifier="barvikha.chat.fontSize"
        fontMenu.accessibilityLabel="Размер текста чата"
        fontMenu.accessibilityHint="Меняет текст истории и чата на игровом экране"
        fontMenu.showsMenuAsPrimaryAction=true
        refreshFontMenu()
        row.axis = .horizontal;row.spacing=8;tabs.addSubview(row);tabs.showsHorizontalScrollIndicator=false
        for value in BarvikhaChatChannel.allCases{let b=BarvikhaTheme.button(value.title);b.titleLabel?.font=BarvikhaArt.font(14,bold:true);b.widthAnchor.constraint(greaterThanOrEqualToConstant:90).isActive=true;b.addAction(UIAction{[weak self] _ in self?.channel=value;UserDefaults.standard.set(value.rawValue,forKey:"barvikha.chatChannel");self?.updateTabs()},for:.touchUpInside);row.addArrangedSubview(b);buttons[value]=b}
        let close=UIButton(type:.system),send=UIButton(type:.system),name=UIButton(type:.system),players=UIButton(type:.system)
        for (b,symbol,label,action) in [(close,"chevron.down","Закрыть чат",#selector(closeChat)),(send,"arrow.up.circle.fill","Отправить",#selector(sendChat)),(name,"person.crop.circle","Имя персонажа",#selector(openName)),(players,"person.3","Список игроков TAB",#selector(openPlayers))]{b.setImage(BarvikhaTheme.symbol(symbol),for:.normal);b.tintColor = .white;b.accessibilityLabel=label;b.addTarget(self,action:action,for:.touchUpInside)}
        input.attributedPlaceholder=NSAttributedString(string:"Сообщение или /команда",attributes:[.foregroundColor:UIColor.lightGray]);input.textColor = .white;input.font=BarvikhaArt.font(20,bold:true);input.autocorrectionType = .no;input.autocapitalizationType = .none;input.smartQuotesType = .no;input.smartDashesType = .no;input.returnKeyType = .send;input.enablesReturnKeyAutomatically=true;input.delegate=self;input.accessibilityIdentifier="barvikha.chat.input";input.addTarget(self,action:#selector(updateHint),for:.editingChanged)
        hint.font=BarvikhaArt.font(10);hint.textColor = .lightGray
        for v in [input,send,close,name,players,hint,recentButton]{card.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        for v in [history,tabs,row,card,fontMenu,latestButton]{v.translatesAutoresizingMaskIntoConstraints=false}
        NSLayoutConstraint.activate([card.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor,constant:12),card.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-12),card.bottomAnchor.constraint(equalTo:view.keyboardLayoutGuide.topAnchor,constant:-4),card.heightAnchor.constraint(equalToConstant:68),tabs.leadingAnchor.constraint(equalTo:card.leadingAnchor),tabs.trailingAnchor.constraint(equalTo:fontMenu.leadingAnchor,constant:-8),fontMenu.trailingAnchor.constraint(equalTo:card.trailingAnchor),fontMenu.centerYAnchor.constraint(equalTo:tabs.centerYAnchor),fontMenu.widthAnchor.constraint(equalToConstant:44),fontMenu.heightAnchor.constraint(equalToConstant:44),tabs.bottomAnchor.constraint(equalTo:card.topAnchor,constant:-6),tabs.heightAnchor.constraint(equalToConstant:36),row.leadingAnchor.constraint(equalTo:tabs.contentLayoutGuide.leadingAnchor),row.trailingAnchor.constraint(equalTo:tabs.contentLayoutGuide.trailingAnchor),row.topAnchor.constraint(equalTo:tabs.contentLayoutGuide.topAnchor),row.bottomAnchor.constraint(equalTo:tabs.contentLayoutGuide.bottomAnchor),row.heightAnchor.constraint(equalTo:tabs.frameLayoutGuide.heightAnchor),history.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:6),history.leadingAnchor.constraint(equalTo:card.leadingAnchor),history.trailingAnchor.constraint(equalTo:card.trailingAnchor),history.bottomAnchor.constraint(equalTo:tabs.topAnchor,constant:-4),input.leadingAnchor.constraint(equalTo:card.leadingAnchor,constant:14),input.trailingAnchor.constraint(equalTo:send.leadingAnchor,constant:-6),input.topAnchor.constraint(equalTo:card.topAnchor,constant:4),input.heightAnchor.constraint(equalToConstant:42),send.trailingAnchor.constraint(equalTo:close.leadingAnchor,constant:-2),close.trailingAnchor.constraint(equalTo:card.trailingAnchor,constant:-4),send.topAnchor.constraint(equalTo:input.topAnchor),close.topAnchor.constraint(equalTo:input.topAnchor),send.widthAnchor.constraint(equalToConstant:36),send.heightAnchor.constraint(equalToConstant:42),close.widthAnchor.constraint(equalToConstant:36),close.heightAnchor.constraint(equalToConstant:42),hint.leadingAnchor.constraint(equalTo:input.leadingAnchor),hint.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-6),hint.trailingAnchor.constraint(equalTo:recentButton.leadingAnchor,constant:-8),recentButton.trailingAnchor.constraint(equalTo:name.leadingAnchor,constant:-8),recentButton.bottomAnchor.constraint(equalTo:name.bottomAnchor),recentButton.widthAnchor.constraint(equalToConstant:27),recentButton.heightAnchor.constraint(equalToConstant:24),latestButton.trailingAnchor.constraint(equalTo:history.trailingAnchor,constant:-5),latestButton.topAnchor.constraint(equalTo:history.topAnchor,constant:5),latestButton.widthAnchor.constraint(equalToConstant:36),latestButton.heightAnchor.constraint(equalToConstant:36),name.trailingAnchor.constraint(equalTo:players.leadingAnchor,constant:-8),players.trailingAnchor.constraint(equalTo:card.trailingAnchor,constant:-12),name.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-2),players.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-2),name.widthAnchor.constraint(equalToConstant:26),players.widthAnchor.constraint(equalToConstant:26),name.heightAnchor.constraint(equalToConstant:22),players.heightAnchor.constraint(equalToConstant:22)])
        updateTabs();refreshRecents();renderHistory(anchor:nil)
    }
    override func viewDidAppear(_ animated:Bool){super.viewDidAppear(animated);input.becomeFirstResponder()}
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        if followsNewest && !layingOutHistory {scrollToBottom()}
    }
    func update(_ values:[String]){
        let incoming=BarvikhaChatScrollback.window(values)
        guard incoming != lines else{if isViewLoaded && incoming.isEmpty {refreshRecents()};return}
        var anchor:Anchor?
        if isViewLoaded && !followsNewest,
           let old=topAnchor(),
           let removed=BarvikhaChatScrollback.removedPrefix(lines,incoming,displayLength:{
               BarvikhaChatStyle.spans($0).reduce(0){$0+$1.text.utf16.count}
           }) {
            anchor=Anchor(character:max(0,old.character-removed),dy:old.character<removed ? 0:old.dy)
        } else {followsNewest=true}
        lines=incoming
        guard isViewLoaded else{return}
        renderHistory(anchor:anchor);refreshRecents()
    }
    private func topAnchor()->Anchor?{
        guard history.attributedText.length>0 else{return nil}
        let manager=history.layoutManager,container=history.textContainer
        manager.ensureLayout(for:container)
        guard manager.numberOfGlyphs>0 else{return nil}
        let y=max(0,history.contentOffset.y-history.textContainerInset.top)
        let glyph=min(manager.numberOfGlyphs-1,manager.glyphIndex(for:CGPoint(x:0,y:y),in:container))
        let top=manager.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil).minY+history.textContainerInset.top
        return Anchor(character:manager.characterIndexForGlyph(at:glyph),dy:history.contentOffset.y-top)
    }
    private var bottomOffset:CGFloat{
        max(-history.adjustedContentInset.top,history.contentSize.height-history.bounds.height+history.adjustedContentInset.bottom)
    }
    private func scrollToBottom(){
        guard history.bounds.height>0 else{return}
        if abs(history.contentOffset.y-bottomOffset)>0.5 {history.setContentOffset(CGPoint(x:0,y:bottomOffset),animated:false)}
    }
    private func renderHistory(anchor:Anchor?){
        layingOutHistory=true
        defer {layingOutHistory=false;latestButton.isHidden=followsNewest || lines.isEmpty}
        history.attributedText=BarvikhaChatStyle.attributed(lines,font:BarvikhaArt.font(fontSize.historyPoints,bold:true))
        history.layoutManager.ensureLayout(for:history.textContainer)
        history.layoutIfNeeded()
        if followsNewest {scrollToBottom()}
        else if let anchor,history.attributedText.length>0 {
            let glyph=history.layoutManager.glyphIndexForCharacter(at:min(anchor.character,history.attributedText.length-1))
            let y=history.layoutManager.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil).minY+history.textContainerInset.top+anchor.dy
            history.setContentOffset(CGPoint(x:0,y:max(-history.adjustedContentInset.top,min(bottomOffset,y))),animated:false)
        }
    }
    func scrollViewDidScroll(_ scrollView:UIScrollView){
        guard scrollView===history,!layingOutHistory,history.isTracking || history.isDragging || history.isDecelerating else{return}
        followsNewest=BarvikhaChatScrollback.followsNewest(distance:Double(bottomOffset-history.contentOffset.y))
        latestButton.isHidden=followsNewest || lines.isEmpty
    }
    @objc private func jumpToLatest(){followsNewest=true;scrollToBottom();latestButton.isHidden=true}
    private func refreshRecents(){
        recentButton.isEnabled = !recents.entries.isEmpty
        recentButton.menu=UIMenu(title:"Недавние · эта сессия",children:recents.entries.map{entry in
            UIAction(title:entry.draft,subtitle:entry.draft.hasPrefix("/") ? "Команда":entry.channel.title){[weak self] _ in
                guard let self else{return}
                self.input.text=entry.draft;self.channel=entry.channel;self.updateTabs();self.input.becomeFirstResponder()
            }
        })
    }
    private func refreshFontMenu(){
        fontMenu.accessibilityValue=fontSize.title
        fontMenu.menu=UIMenu(title:"Размер текста чата",children:BarvikhaChatFontSize.allCases.map{size in
            UIAction(title:size.title,state:size==fontSize ? .on:.off){[weak self] _ in self?.selectFontSize(size)}
        })
    }
    private func selectFontSize(_ value:BarvikhaChatFontSize){
        guard value != fontSize else{return}
        let anchor=followsNewest ? nil:topAnchor()
        fontSize=value;value.save()
        renderHistory(anchor:anchor);refreshFontMenu();onFontSizeChanged?()
    }
    private func updateTabs(){for (value,b) in buttons{b.backgroundColor=value==channel ? BarvikhaTheme.red.withAlphaComponent(0.9):UIColor(red:0.14,green:0.17,blue:0.24,alpha:0.8);b.layer.borderWidth=1;b.layer.borderColor=UIColor.white.withAlphaComponent(0.55).cgColor};updateHint()}
    @objc private func updateHint(){let text=input.text ?? "";hint.textColor = .lightGray;do{if !text.isEmpty{_ = try BarvikhaChatRouting.wireText(text,channel:channel)};hint.text=text.hasPrefix("/") ? "Команда серверу":channel.hint+" · \(text.count)/100"}catch let error as BarvikhaChatRouting.Failure{hint.text=error.rawValue;hint.textColor = .systemOrange}catch{hint.text="Проверьте текст"}}
    func textFieldShouldReturn(_ textField:UITextField)->Bool{sendChat();return false}
    @objc private func sendChat(){
        let draft=input.text ?? ""
        do{
            let line=try BarvikhaChatRouting.wireText(draft,channel:channel)
            guard onSend?(line)==true else{hint.text="Нет игровой сессии. Сообщение не отправлено.";hint.textColor = .systemOrange;return}
            recents.record(draft,channel:channel);closeChat()
        }catch{updateHint()}
    }
    @objc private func closeChat(){input.resignFirstResponder();dismiss(animated:true)}
    @objc private func openName(){if onSend?("/nick")==true{closeChat()}}
    @objc private func openPlayers(){if onSend?("/tab")==true{closeChat()}}
}


// Compact HUD is a viewport, not a UILabel that clips the newest wrapped text.
// It only scrolls programmatically and keeps the existing tap-to-compose target.
final class BarvikhaHUDChatFeed:UITextView {
    var numberOfLines=8 {didSet{invalidateIntrinsicContentSize();setNeedsLayout()}}
    var heavy=false
    private var measured:CGFloat=48
    override var intrinsicContentSize:CGSize{CGSize(width:UIView.noIntrinsicMetric,height:measured)}
    override init(frame:CGRect,textContainer:NSTextContainer?){
        super.init(frame:frame,textContainer:textContainer)
        isEditable=false;isSelectable=false;isScrollEnabled=true;showsVerticalScrollIndicator=false
        contentInsetAdjustmentBehavior = .never;panGestureRecognizer.isEnabled=false
        textContainerInset=UIEdgeInsets(top:5,left:7,bottom:5,right:7)
        self.textContainer.lineFragmentPadding=0
    }
    required init?(coder:NSCoder){fatalError("init(coder:) has not been implemented")}
    func show(_ text:NSAttributedString){attributedText=text;setNeedsLayout()}
    override func layoutSubviews(){
        super.layoutSubviews()
        guard bounds.width>0 else{return}
        layoutManager.ensureLayout(for:textContainer)
        let height=layoutManager.usedRect(for:textContainer).height+textContainerInset.top+textContainerInset.bottom
        let maxHeight=CGFloat(max(1,numberOfLines))*(font?.lineHeight ?? 14)+textContainerInset.top+textContainerInset.bottom
        let next=max(48,min(height,maxHeight))
        if abs(next-measured)>0.5 {measured=next;invalidateIntrinsicContentSize()}
        let y=max(-adjustedContentInset.top,contentSize.height-bounds.height+adjustedContentInset.bottom)
        if abs(contentOffset.y-y)>0.5{setContentOffset(CGPoint(x:0,y:y),animated:false)}
    }
}
