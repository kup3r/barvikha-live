// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

enum BarvikhaTheme {
    static let red=UIColor(red:0.78,green:0.13,blue:0.18,alpha:1)
    static let panel=UIColor(red:0.10,green:0.09,blue:0.12,alpha:0.97)
    static func button(_ title:String,primary:Bool=false)->UIButton {
        let b=UIButton(type:.system);b.setTitle(title,for:.normal);b.setTitleColor(.white,for:.normal)
        b.titleLabel?.font=BarvikhaArt.font(16,bold:true);b.layer.cornerRadius=11
        b.backgroundColor=primary ? red:UIColor.white.withAlphaComponent(0.07)
        b.heightAnchor.constraint(greaterThanOrEqualToConstant:36).isActive=true;return b
    }
    static func symbol(_ name:String)->UIImage? {UIImage(systemName:name) ?? UIImage(systemName:"square.grid.2x2")}
}
final class BarvikhaCard:UIView {
    private let gradient=CAGradientLayer()
    override init(frame:CGRect){super.init(frame:frame);backgroundColor=BarvikhaTheme.panel;layer.cornerRadius=20;layer.borderWidth=1;layer.borderColor=BarvikhaTheme.red.withAlphaComponent(0.5).cgColor;clipsToBounds=true;gradient.colors=[UIColor.white.withAlphaComponent(0.03).cgColor,BarvikhaTheme.red.withAlphaComponent(0.09).cgColor];layer.insertSublayer(gradient,at:0)}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override func layoutSubviews(){super.layoutSubviews();gradient.frame=bounds}
}
final class BarvikhaDialogCell:UITableViewCell {
    override init(style:UITableViewCell.CellStyle,reuseIdentifier:String?){super.init(style:style,reuseIdentifier:reuseIdentifier);let base=UIView();base.backgroundColor=UIColor.white.withAlphaComponent(0.055);base.layer.cornerRadius=12;backgroundView=base;let selected=UIView();selected.backgroundColor=BarvikhaTheme.red.withAlphaComponent(0.4);selected.layer.cornerRadius=12;selected.layer.borderWidth=1;selected.layer.borderColor=BarvikhaTheme.red.withAlphaComponent(0.7).cgColor;selectedBackgroundView=selected}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override func layoutSubviews(){super.layoutSubviews();backgroundView?.frame=bounds.insetBy(dx:0,dy:3);selectedBackgroundView?.frame=bounds.insetBy(dx:0,dy:3)}
}

/// One theme for all actual server dialogs; keeps the original SA-MP response,
/// list indices, secure text input, replacement and one-response semantics.
final class NativeSAMPDialogController:UIViewController,UITableViewDataSource,UITableViewDelegate {
    let dialog:NativeSAMPServerUI.Dialog
    let encoding:NativeSAMPTextCodec.Encoding
    private let submit:(Data)->Bool
    var onAnswered:(()->Void)?
    private var active=true,selectedRow:Int?
    private let field=UITextField(),table=UITableView(frame:.zero,style:.plain),errorLabel=UILabel()
    private let panel=BarvikhaCard(),content=UIScrollView(),body=UIStackView()
    init(dialog:NativeSAMPServerUI.Dialog,encoding:NativeSAMPTextCodec.Encoding = .windows1251,onResponse:@escaping(Data)->Bool){self.dialog=dialog;self.encoding=encoding;submit=onResponse;selectedRow=dialog.rows.isEmpty ? nil:0;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen}
    required init?(coder:NSCoder){fatalError("Programmatic")}
    override var prefersStatusBarHidden:Bool{true}
    override var canBecomeFirstResponder:Bool{true}
    override var keyCommands:[UIKeyCommand]?{[UIKeyCommand(input:UIKeyCommand.inputEscape,modifierFlags:[],action:#selector(cancelDialog)),UIKeyCommand(input:"\r",modifierFlags:[],action:#selector(acceptDialog))]}
    func invalidate(completion:(()->Void)?=nil){active=false;onAnswered=nil;field.text="";field.resignFirstResponder();if presentingViewController != nil,!isBeingDismissed{dismiss(animated:false,completion:completion)}else{completion?()}}
    override func viewDidLoad(){
        super.viewDidLoad();view.backgroundColor=UIColor.black.withAlphaComponent(0.32)
        let header=UIStackView(),titles=UIStackView(),footer=UIStackView()
        let title=BarvikhaArt.label(NativeSAMPTextCodec.stripColors(dialog.title),size:22,bold:true)
        title.numberOfLines=2;let hint=BarvikhaArt.label(dialog.style.isList ? "Выберите пункт из списка":"Барвиха Live · вход в аккаунт сервера",size:12);hint.textColor = .lightGray
        if dialog.style == .password{hint.text=dialog.id==1604 ? "Одноразовый код владельца":dialog.title.lowercased().contains("админ") ? "Отдельный пароль администратора":"Пароль: 8–32 символа"}
        else{hint.text=dialog.style.isList ? "Выберите пункт из списка":"Сообщение сервера"}
        titles.axis = .vertical;titles.spacing=2;titles.addArrangedSubview(title);titles.addArrangedSubview(hint)
        let icon=UIImageView(image:BarvikhaTheme.symbol(dialog.style == .password ? "lock.shield":"list.bullet.rectangle"));icon.tintColor=BarvikhaTheme.red;icon.contentMode = .scaleAspectFit;icon.widthAnchor.constraint(equalToConstant:32).isActive=true
        let cross=UIButton(type:.system);cross.setImage(BarvikhaTheme.symbol("xmark"),for:.normal);cross.tintColor = .white;cross.backgroundColor=UIColor.white.withAlphaComponent(0.05);cross.layer.cornerRadius=10;cross.widthAnchor.constraint(equalToConstant:38).isActive=true;cross.addTarget(self,action:#selector(cancelDialog),for:.touchUpInside);cross.accessibilityLabel="Закрыть"
        header.axis = .horizontal;header.spacing=14;header.addArrangedSubview(icon);header.addArrangedSubview(titles);header.addArrangedSubview(cross)
        footer.axis = .horizontal;footer.spacing=12;footer.distribution = .fillEqually
        if !dialog.button1.isEmpty{let b=BarvikhaTheme.button(NativeSAMPTextCodec.stripColors(dialog.button1),primary:dialog.style != .list && dialog.style != .headers && dialog.style != .tablist);b.addTarget(self,action:#selector(acceptDialog),for:.touchUpInside);footer.addArrangedSubview(b)}
        if !dialog.button2.isEmpty{let b=BarvikhaTheme.button(NativeSAMPTextCodec.stripColors(dialog.button2),primary:dialog.style.isList);b.addTarget(self,action:#selector(cancelDialog),for:.touchUpInside);footer.addArrangedSubview(b)}
        view.addSubview(panel);for v in [header,content,footer]{panel.addSubview(v);v.translatesAutoresizingMaskIntoConstraints=false};panel.translatesAutoresizingMaskIntoConstraints=false
        body.axis = .vertical;body.spacing=10;content.addSubview(body);body.translatesAutoresizingMaskIntoConstraints=false
        if dialog.style.isList{
            table.dataSource=self;table.delegate=self;table.backgroundColor = .clear;table.separatorStyle = .none;table.rowHeight=52;body.addArrangedSubview(table)
            table.heightAnchor.constraint(equalToConstant:max(52,min(312,CGFloat(dialog.rows.count)*52))).isActive=true
            if let text=dialog.header{let label=BarvikhaArt.label(NativeSAMPTextCodec.stripColors(text),size:12);label.frame=CGRect(x:8,y:0,width:400,height:26);table.tableHeaderView=label}
        }else{let text=BarvikhaArt.label(NativeSAMPTextCodec.stripColors(dialog.message),size:14);text.numberOfLines=0;body.addArrangedSubview(text)}
        if dialog.style == .input || dialog.style == .password{
            field.backgroundColor=UIColor.white.withAlphaComponent(0.07);field.textColor = .white;field.layer.cornerRadius=10;field.layer.borderWidth=1;field.layer.borderColor=UIColor.white.withAlphaComponent(0.10).cgColor
            field.leftView=UIView(frame:CGRect(x:0,y:0,width:12,height:1));field.leftViewMode = .always;field.font=BarvikhaArt.font(17);field.isSecureTextEntry=dialog.style == .password
            field.autocorrectionType = .no;field.autocapitalizationType = .none;field.smartQuotesType = .no;field.smartDashesType = .no;field.textContentType = nil;field.returnKeyType = .go
            field.attributedPlaceholder=NSAttributedString(string:dialog.style == .password ? "Введите пароль":"Введите текст",attributes:[.foregroundColor:UIColor.gray]);field.accessibilityIdentifier="barvikha.dialog.input"
            field.addTarget(self,action:#selector(acceptDialog),for:.editingDidEndOnExit);field.heightAnchor.constraint(equalToConstant:40).isActive=true;body.addArrangedSubview(field)
        }
        errorLabel.textColor = .systemOrange;errorLabel.font=BarvikhaArt.font(12);errorLabel.numberOfLines=0;errorLabel.isHidden=true;body.addArrangedSubview(errorLabel)
        let height=panel.heightAnchor.constraint(equalTo:content.contentLayoutGuide.heightAnchor,constant:130);height.priority = .defaultHigh;height.isActive=true
        let centre=panel.centerYAnchor.constraint(equalTo:view.safeAreaLayoutGuide.centerYAnchor);centre.priority = .defaultLow;centre.isActive=true
        let width=panel.widthAnchor.constraint(equalTo:view.safeAreaLayoutGuide.widthAnchor,multiplier:0.7);width.priority = .defaultHigh;width.isActive=true
        NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo:view.centerXAnchor),panel.widthAnchor.constraint(lessThanOrEqualToConstant:620),panel.leadingAnchor.constraint(greaterThanOrEqualTo:view.safeAreaLayoutGuide.leadingAnchor,constant:12),panel.topAnchor.constraint(greaterThanOrEqualTo:view.safeAreaLayoutGuide.topAnchor,constant:8),panel.bottomAnchor.constraint(lessThanOrEqualTo:view.keyboardLayoutGuide.topAnchor,constant:-8),header.leadingAnchor.constraint(equalTo:panel.leadingAnchor,constant:20),header.trailingAnchor.constraint(equalTo:panel.trailingAnchor,constant:-20),header.topAnchor.constraint(equalTo:panel.topAnchor,constant:14),header.heightAnchor.constraint(equalToConstant:48),content.topAnchor.constraint(equalTo:header.bottomAnchor,constant:8),content.leadingAnchor.constraint(equalTo:header.leadingAnchor),content.trailingAnchor.constraint(equalTo:header.trailingAnchor),content.heightAnchor.constraint(greaterThanOrEqualToConstant:28),content.bottomAnchor.constraint(equalTo:footer.topAnchor,constant:-8),footer.leadingAnchor.constraint(equalTo:header.leadingAnchor),footer.trailingAnchor.constraint(equalTo:header.trailingAnchor),footer.bottomAnchor.constraint(equalTo:panel.bottomAnchor,constant:-14),footer.heightAnchor.constraint(equalToConstant:38),body.leadingAnchor.constraint(equalTo:content.contentLayoutGuide.leadingAnchor),body.trailingAnchor.constraint(equalTo:content.contentLayoutGuide.trailingAnchor),body.topAnchor.constraint(equalTo:content.contentLayoutGuide.topAnchor),body.bottomAnchor.constraint(equalTo:content.contentLayoutGuide.bottomAnchor),body.widthAnchor.constraint(equalTo:content.frameLayoutGuide.widthAnchor)])
    }
    override func viewDidAppear(_ animated:Bool){super.viewDidAppear(animated);if dialog.style == .input || dialog.style == .password{field.becomeFirstResponder()}else{becomeFirstResponder()};if let selectedRow{table.selectRow(at:IndexPath(row:selectedRow,section:0),animated:false,scrollPosition:.none)}}
    override func viewDidLayoutSubviews(){super.viewDidLayoutSubviews();if field.isFirstResponder{content.scrollRectToVisible(field.convert(field.bounds,to:body),animated:false)}}
    func tableView(_ tableView:UITableView,numberOfRowsInSection section:Int)->Int{dialog.rows.count}
    func tableView(_ tableView:UITableView,cellForRowAt indexPath:IndexPath)->UITableViewCell{
        let cell=BarvikhaDialogCell(style:.default,reuseIdentifier:nil);cell.backgroundColor = .clear;let text=NativeSAMPTextCodec.stripColors(dialog.rows[indexPath.row]).replacingOccurrences(of:"\t",with:"    ");cell.textLabel?.text=text;cell.textLabel?.textColor = .white;cell.textLabel?.font=BarvikhaArt.font(16,bold:true);cell.textLabel?.numberOfLines=2
        let lower=text.lowercased(),symbol=lower.contains("помах") ? "hand.wave":lower.contains("присест") ? "figure.strengthtraining.functional":lower.contains("сесть") ? "chair.lounge":lower.contains("лечь") ? "bed.double":lower.contains("игрок") ? "person.2":lower.contains("организац") ? "building.2":lower.contains("обращен") ? "envelope":lower.contains("настрой") ? "gearshape":"circle"
        cell.imageView?.image=BarvikhaTheme.symbol(symbol);cell.imageView?.tintColor=UIColor.white.withAlphaComponent(0.55);let arrow=UIImageView(image:BarvikhaTheme.symbol("chevron.right"));arrow.tintColor=UIColor.white.withAlphaComponent(0.4);arrow.frame=CGRect(x:0,y:0,width:12,height:18);cell.accessoryView=arrow;return cell
    }
    func tableView(_ tableView:UITableView,didSelectRowAt indexPath:IndexPath){selectedRow=indexPath.row}
    @objc private func acceptDialog(){answer(true)}
    @objc private func cancelDialog(){answer(false)}
    private func answer(_ accepted:Bool){guard active else{return};do{let packet=try NativeSAMPServerUI.dialogResponse(dialog,accepted:accepted,selectedRow:selectedRow,input:field.text ?? "",encoding:encoding);guard submit(packet)else{errorLabel.text="Нет связи с сервером. Повторите попытку.";errorLabel.isHidden=false;return};active=false;field.text="";field.resignFirstResponder();dismiss(animated:true,completion:onAnswered)}catch{errorLabel.text="Проверьте длину текста и уберите неподдерживаемые символы.";errorLabel.isHidden=false}}
}
