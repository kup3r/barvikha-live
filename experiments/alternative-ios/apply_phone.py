"""Wire the local phone launcher to already existing game command/dialog transport."""
from pathlib import Path
import shutil


def patch(app:Path):
    here=Path(__file__).resolve().parent
    for name in ['NativeBarvikhaPhone.swift','NativeBarvikhaPhoneActions.swift']:
        shutil.copy2(here/name,app/'BarvikhaLauncher'/name)

    def edit(name,before,after):
        path=app/name;text=path.read_text(encoding='utf-8')
        assert text.count(before)==1,(name,before[:85])
        path.write_text(text.replace(before,after),encoding='utf-8')

    game='NativeGameViewController.swift'
    edit(game,'    private let barvikhaClientState=BarvikhaClientState()',
        '    private let barvikhaClientState=BarvikhaClientState()\n    private weak var barvikhaPhonePanel:NativeBarvikhaPhoneController?')
    edit(game,'        gameplayTouchControls.addSubview(inventory)','''        gameplayTouchControls.addSubview(inventory)
        let phone=button("",action:#selector(openBarvikhaPhone))
        phone.setImage(BarvikhaTheme.symbol("iphone"),for:.normal);phone.tintColor = .white
        phone.backgroundColor=BarvikhaArt.panel;phone.layer.cornerRadius=9
        phone.accessibilityLabel="Телефон";phone.accessibilityIdentifier="barvikha.hud.phone"
        gameplayTouchControls.addSubview(phone)
        NSLayoutConstraint.activate([phone.leadingAnchor.constraint(equalTo:inventory.trailingAnchor,constant:10),phone.topAnchor.constraint(equalTo:inventory.topAnchor),phone.widthAnchor.constraint(equalToConstant:35),phone.heightAnchor.constraint(equalToConstant:35)])''')
    edit(game,'            let panel=NativeBarvikhaInventoryController(snapshot:value,name:name)','''            let panel=NativeBarvikhaInventoryController(snapshot:value,name:name)
            panel.updatePhoneSupport(barvikhaClientState.phoneSupported)''')
    edit(game,'        case .closed:break','''        case .phoneCharm(let shown):barvikhaPhonePanel?.updateCharm(shown)
        case .phoneSupport:
            barvikhaPhonePanel?.updateSupport(true);barvikhaInventoryPanel?.updatePhoneSupport(true)
        case .closed:break''')
    edit(game,'            barvikhaObservedClient=client;barvikhaGeneration=generation;barvikhaClientState.reset()','''            barvikhaObservedClient=client;barvikhaGeneration=generation;barvikhaClientState.reset()
            barvikhaPhonePanel?.invalidate();barvikhaPhonePanel=nil''')
    edit(game,'    @objc private func openBarvikhaInventory()', '''    @objc private func openBarvikhaPhone(){
        guard sessionPlayable,!gameStopped,presentedViewController==nil else{return}
        synchronizeBarvikhaGeneration();resetControls()
        let client=barvikhaObservedClient,generation=barvikhaGeneration
        let panel=NativeBarvikhaPhoneController(supported:barvikhaClientState.phoneSupported)
        panel.updateCharm(barvikhaClientState.compassCharm)
        panel.onApp={[weak self,weak client] app in
            guard let self,self.isCurrentBarvikhaMapSession(client,generation),self.barvikhaClientState.phoneSupported,
                  self.presentedViewController==nil,self.legacyDialog==nil else{return}
            let send:(String)->Void={[weak self,weak client] command in
                guard let self,self.isCurrentBarvikhaMapSession(client,generation),self.barvikhaClientState.phoneSupported,
                      self.legacyDialog==nil else{return}
                self.network.sendChat(command)
            }
            if let command=app.command {send(command)}
            else {self.showBarvikhaPhoneComposer(app,send:send)}
        }
        barvikhaPhonePanel=panel;present(panel,animated:false)
    }
    private func showBarvikhaPhoneComposer(_ app:BarvikhaPhoneApp,send:@escaping(String)->Void){
        let prompt=app.needsAmount ? "Сумма: от 1 до 10 000 игровых рублей. Подтверждение будет в меню сервера." :
            app.needsText ? "Одна строка, до 80 символов.":"Введите игровой номер: 5 или 6 цифр."
        let form=UIAlertController(title:app.title,message:prompt,preferredStyle:.alert)
        if app.needsNumber {form.addTextField{field in field.placeholder="Игровой номер";field.keyboardType = .numberPad;field.accessibilityIdentifier="barvikha.phone.number"}}
        if app.needsText {form.addTextField{field in field.placeholder="Текст";field.accessibilityIdentifier="barvikha.phone.message"}}
        if app.needsAmount {form.addTextField{field in field.placeholder="Игровые рубли";field.keyboardType = .numberPad;field.accessibilityIdentifier="barvikha.phone.amount"}}
        func command(from form:UIAlertController)->String?{
            let fields=form.textFields ?? []
            let number=app.needsNumber ? fields.first?.text ?? "":""
            let text=app.needsText ? fields.last?.text ?? "":""
            let amount=app.needsAmount ? fields.first?.text ?? "":""
            return app.compose(number:number,text:text,amount:amount)
        }
        let submit=UIAlertAction(title:app.needsAmount ? "Дальше" : app == .call ? "Позвонить":"Отправить",style:.default){[weak form] _ in
            guard let form,let command=command(from:form)else{return}
            form.textFields?.forEach{$0.text=nil}
            send(command)
        }
        submit.isEnabled=false
        for field in form.textFields ?? []{
            field.addAction(UIAction{[weak form,weak submit] _ in
                guard let form,let submit else{return};submit.isEnabled=command(from:form) != nil
            },for:.editingChanged)
        }
        form.addAction(UIAlertAction(title:"Отмена",style:.cancel))
        form.addAction(submit)
        present(form,animated:true)
    }
    @objc private func openBarvikhaInventory()''')
    # Visual only. Keep layout, targets, radii and all input handlers unchanged.
    edit(game,'        if button === gasButton {own="accelerate"} else if button === brakeButton {own="brake"}','''        if button === gasButton {own=fallback=="pedal.accelerator.fill" ? "accelerate":nil}
        else if button === brakeButton {own=fallback=="minus.circle.fill" ? "brake":nil}''')
    edit(game,'''        button.accessibilityLabel = accessibility
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        button.layer.cornerRadius = 24
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.3).cgColor''','''        button.accessibilityLabel = accessibility
        let pedalTint:UIColor? = own=="accelerate" ? UIColor(red:0.44,green:1,blue:0.79,alpha:1) :
            own=="brake" ? UIColor(red:1,green:0.57,blue:0.61,alpha:1):nil
        button.tintColor=pedalTint ?? .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        button.layer.cornerRadius = 24
        button.layer.borderWidth = 1
        button.layer.borderColor=(pedalTint ?? .white).withAlphaComponent(pedalTint == nil ? 0.3:0.62).cgColor''')
    edit('NativeVirtualStick.swift','''        ring.layer.borderWidth = 2; ring.layer.borderColor = UIColor.white.withAlphaComponent(0.35).cgColor
        ring.backgroundColor = UIColor.black.withAlphaComponent(0.12)
        knob.layer.cornerRadius = NativeVirtualStickState.knobRadius
        knob.backgroundColor = UIColor.white.withAlphaComponent(0.5)''','''        let aqua=UIColor(red:0.59,green:0.90,blue:0.94,alpha:1)
        ring.layer.borderWidth = 2; ring.layer.borderColor = aqua.withAlphaComponent(0.56).cgColor
        ring.backgroundColor = UIColor(red:0.02,green:0.10,blue:0.15,alpha:0.39)
        knob.layer.cornerRadius = NativeVirtualStickState.knobRadius
        knob.backgroundColor = aqua.withAlphaComponent(0.68)
        knob.layer.borderWidth=1;knob.layer.borderColor=UIColor.white.withAlphaComponent(0.42).cgColor''')
