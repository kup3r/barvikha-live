// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// Click the HUD chat to open. Real iPhone keyboard, channel tabs above input.
final class NativeChatPanel:UIViewController,UITextFieldDelegate {
    var onSend:((String)->Void)?
    var onFontSizeChanged:(()->Void)?
    private var fontSize=BarvikhaChatFontSize.saved()
    private let fontMenu=UIButton(type:.system)
    private let history=UITextView(),input=UITextField(),card=UIView(),tabs=UIScrollView(),row=UIStackView(),hint=UILabel()
    private var lines=[String](),buttons=[BarvikhaChatChannel:UIButton]()
    private var channel=BarvikhaChatChannel(rawValue:UserDefaults.standard.string(forKey:"barvikha.chatChannel") ?? "") ?? .ordinary
    override var prefersStatusBarHidden:Bool{true}
    override func viewDidLoad(){
        super.viewDidLoad();view.backgroundColor=UIColor.black.withAlphaComponent(0.06);card.backgroundColor=UIColor(red:0.10,green:0.12,blue:0.18,alpha:0.88);card.layer.cornerRadius=12;card.layer.borderWidth=1;card.layer.borderColor=UIColor.white.withAlphaComponent(0.65).cgColor
        view.addSubview(history);view.addSubview(tabs);view.addSubview(card);view.addSubview(fontMenu);history.backgroundColor = .clear;history.isEditable=false;history.isSelectable=true;history.font=BarvikhaArt.font(fontSize.historyPoints,bold:true);history.textColor = .white;history.accessibilityIdentifier="barvikha.chat.history"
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
        for v in [input,send,close,name,players,hint]{card.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false}
        for v in [history,tabs,row,card,fontMenu]{v.translatesAutoresizingMaskIntoConstraints=false}
        NSLayoutConstraint.activate([card.leadingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.leadingAnchor,constant:12),card.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-12),card.bottomAnchor.constraint(equalTo:view.keyboardLayoutGuide.topAnchor,constant:-4),card.heightAnchor.constraint(equalToConstant:68),tabs.leadingAnchor.constraint(equalTo:card.leadingAnchor),tabs.trailingAnchor.constraint(equalTo:fontMenu.leadingAnchor,constant:-8),fontMenu.trailingAnchor.constraint(equalTo:card.trailingAnchor),fontMenu.centerYAnchor.constraint(equalTo:tabs.centerYAnchor),fontMenu.widthAnchor.constraint(equalToConstant:44),fontMenu.heightAnchor.constraint(equalToConstant:44),tabs.bottomAnchor.constraint(equalTo:card.topAnchor,constant:-6),tabs.heightAnchor.constraint(equalToConstant:36),row.leadingAnchor.constraint(equalTo:tabs.contentLayoutGuide.leadingAnchor),row.trailingAnchor.constraint(equalTo:tabs.contentLayoutGuide.trailingAnchor),row.topAnchor.constraint(equalTo:tabs.contentLayoutGuide.topAnchor),row.bottomAnchor.constraint(equalTo:tabs.contentLayoutGuide.bottomAnchor),row.heightAnchor.constraint(equalTo:tabs.frameLayoutGuide.heightAnchor),history.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:6),history.leadingAnchor.constraint(equalTo:card.leadingAnchor),history.trailingAnchor.constraint(equalTo:card.trailingAnchor),history.bottomAnchor.constraint(equalTo:tabs.topAnchor,constant:-4),input.leadingAnchor.constraint(equalTo:card.leadingAnchor,constant:14),input.trailingAnchor.constraint(equalTo:send.leadingAnchor,constant:-6),input.topAnchor.constraint(equalTo:card.topAnchor,constant:4),input.heightAnchor.constraint(equalToConstant:42),send.trailingAnchor.constraint(equalTo:close.leadingAnchor,constant:-2),close.trailingAnchor.constraint(equalTo:card.trailingAnchor,constant:-4),send.topAnchor.constraint(equalTo:input.topAnchor),close.topAnchor.constraint(equalTo:input.topAnchor),send.widthAnchor.constraint(equalToConstant:36),send.heightAnchor.constraint(equalToConstant:42),close.widthAnchor.constraint(equalToConstant:36),close.heightAnchor.constraint(equalToConstant:42),hint.leadingAnchor.constraint(equalTo:input.leadingAnchor),hint.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-6),hint.trailingAnchor.constraint(equalTo:name.leadingAnchor,constant:-8),name.trailingAnchor.constraint(equalTo:players.leadingAnchor,constant:-8),players.trailingAnchor.constraint(equalTo:card.trailingAnchor,constant:-12),name.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-2),players.bottomAnchor.constraint(equalTo:card.bottomAnchor,constant:-2),name.widthAnchor.constraint(equalToConstant:26),players.widthAnchor.constraint(equalToConstant:26),name.heightAnchor.constraint(equalToConstant:22),players.heightAnchor.constraint(equalToConstant:22)])
        updateTabs();update(lines)
    }
    override func viewDidAppear(_ animated:Bool){super.viewDidAppear(animated);input.becomeFirstResponder()}
    func update(_ values:[String]){lines=values;guard isViewLoaded else{return};renderHistory()}
    private func renderHistory(){
        history.attributedText=BarvikhaChatStyle.attributed(Array(lines.suffix(40)),font:BarvikhaArt.font(fontSize.historyPoints,bold:true))
        if !history.text.isEmpty{history.scrollRangeToVisible(NSRange(location:history.text.utf16.count-1,length:1))}
    }
    private func refreshFontMenu(){
        fontMenu.accessibilityValue=fontSize.title
        fontMenu.menu=UIMenu(title:"Размер текста чата",children:BarvikhaChatFontSize.allCases.map{size in
            UIAction(title:size.title,state:size==fontSize ? .on:.off){[weak self] _ in self?.selectFontSize(size)}
        })
    }
    private func selectFontSize(_ value:BarvikhaChatFontSize){
        guard value != fontSize else{return}
        fontSize=value;value.save()
        renderHistory();refreshFontMenu();onFontSizeChanged?()
    }
    private func updateTabs(){for (value,b) in buttons{b.backgroundColor=value==channel ? BarvikhaTheme.red.withAlphaComponent(0.9):UIColor(red:0.14,green:0.17,blue:0.24,alpha:0.8);b.layer.borderWidth=1;b.layer.borderColor=UIColor.white.withAlphaComponent(0.55).cgColor};updateHint()}
    @objc private func updateHint(){let text=input.text ?? "";hint.textColor = .lightGray;do{if !text.isEmpty{_ = try BarvikhaChatRouting.wireText(text,channel:channel)};hint.text=text.hasPrefix("/") ? "Команда серверу":channel.hint+" · \(text.count)/100"}catch let error as BarvikhaChatRouting.Failure{hint.text=error.rawValue;hint.textColor = .systemOrange}catch{hint.text="Проверьте текст"}}
    func textFieldShouldReturn(_ textField:UITextField)->Bool{sendChat();return false}
    @objc private func sendChat(){do{let line=try BarvikhaChatRouting.wireText(input.text ?? "",channel:channel);onSend?(line);closeChat()}catch{updateHint()}}
    @objc private func closeChat(){input.resignFirstResponder();dismiss(animated:true)}
    @objc private func openName(){onSend?("/nick");closeChat()}
    @objc private func openPlayers(){onSend?("/tab");closeChat()}
}
