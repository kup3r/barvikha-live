// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// In-game launcher only. All account state and transactions remain in server dialogs.
final class NativeBarvikhaPhoneController:UIViewController {
    var onApp:((BarvikhaPhoneApp)->Void)?
    private let shell=UIView(),wallpaper=UIView(),gradient=CAGradientLayer(),orb=UIView()
    private let clock=BarvikhaArt.label("",size:39,bold:true),date=BarvikhaArt.label("",size:11),badge=BarvikhaArt.label("",size:10,bold:true)
    private let close=UIButton(type:.system),footer=BarvikhaArt.label("",size:10)
    private var buttons=[UIButton]()
    private var supported:Bool,closing=false
    init(supported:Bool){self.supported=supported;super.init(nibName:nil,bundle:nil);modalPresentationStyle = .overFullScreen}
    required init?(coder:NSCoder){fatalError("Programmatic phone")}
    override var prefersStatusBarHidden:Bool{true}
    override var supportedInterfaceOrientations:UIInterfaceOrientationMask{.landscape}
    override func viewDidLoad(){
        super.viewDidLoad()
        view.backgroundColor=UIColor.black.withAlphaComponent(0.57)
        shell.backgroundColor=UIColor(red:0.08,green:0.31,blue:0.33,alpha:1)
        shell.layer.cornerRadius=29;shell.layer.borderWidth=1.5
        shell.layer.borderColor=UIColor(red:0.49,green:0.94,blue:0.89,alpha:0.9).cgColor
        shell.layer.shadowColor=UIColor.black.cgColor;shell.layer.shadowOpacity=0.5;shell.layer.shadowRadius=20
        view.addSubview(shell);shell.addSubview(wallpaper)
        wallpaper.clipsToBounds=true;wallpaper.layer.cornerRadius=24
        gradient.colors=[UIColor(red:0.24,green:0.07,blue:0.23,alpha:1).cgColor,UIColor(red:0.83,green:0.20,blue:0.46,alpha:1).cgColor,UIColor(red:0.43,green:0.11,blue:0.39,alpha:1).cgColor]
        gradient.startPoint=CGPoint(x:0,y:0);gradient.endPoint=CGPoint(x:1,y:1)
        wallpaper.layer.addSublayer(gradient)
        orb.backgroundColor=UIColor(red:1,green:0.56,blue:0.74,alpha:0.18);orb.isUserInteractionEnabled=false;wallpaper.addSubview(orb)
        for label in [clock,date,footer]{label.textAlignment = .center;wallpaper.addSubview(label)}
        badge.textColor=UIColor.white.withAlphaComponent(0.9);wallpaper.addSubview(badge)
        footer.numberOfLines=2;footer.textColor=UIColor.white.withAlphaComponent(0.86)
        close.setImage(UIImage(systemName:"xmark.circle.fill"),for:.normal);close.tintColor = .white
        close.accessibilityLabel="Закрыть телефон";close.accessibilityIdentifier="barvikha.phone.close"
        close.addAction(UIAction{[weak self] _ in self?.leave()},for:.touchUpInside);wallpaper.addSubview(close)
        for (i,app) in BarvikhaPhoneApp.allCases.enumerated(){
            let button=UIButton(type:.system)
            var config=UIButton.Configuration.plain()
            config.title=app.title;config.image=UIImage(systemName:app.symbol,withConfiguration:UIImage.SymbolConfiguration(pointSize:21,weight:.semibold))
            config.imagePlacement = .top;config.imagePadding=3
            config.contentInsets=NSDirectionalEdgeInsets(top:3,leading:1,bottom:3,trailing:1)
            config.baseForegroundColor = .white
            config.titleTextAttributesTransformer=UIConfigurationTextAttributesTransformer{ attributes in
                var value=attributes;value.font=BarvikhaArt.font(9,bold:true);return value
            }
            button.configuration=config
            button.backgroundColor=[UIColor(red:0.08,green:0.39,blue:0.35,alpha:0.95),UIColor(red:0.30,green:0.16,blue:0.54,alpha:0.95),UIColor(red:0.62,green:0.19,blue:0.31,alpha:0.95)][i%3]
            button.layer.cornerRadius=11;button.layer.borderWidth=0.7
            button.layer.borderColor=UIColor.white.withAlphaComponent(0.28).cgColor
            button.accessibilityIdentifier="barvikha.phone."+app.rawValue
            button.addAction(UIAction{[weak self] _ in self?.select(app)},for:.touchUpInside)
            wallpaper.addSubview(button);buttons.append(button)
        }
        let now=Date()
        clock.text=DateFormatter.localizedString(from:now,dateStyle:.none,timeStyle:.short)
        date.text=DateFormatter.localizedString(from:now,dateStyle:.medium,timeStyle:.none)
        render()
    }
    override func viewDidLayoutSubviews(){
        super.viewDidLayoutSubviews()
        let s=view.bounds.inset(by:view.safeAreaInsets)
        let h=max(0,min(380,s.height-12)),w=max(0,min(258,min(s.width-24,max(210,h*0.77))))
        shell.frame=CGRect(x:s.midX-w/2,y:s.midY-h/2,width:w,height:h)
        wallpaper.frame=shell.bounds.insetBy(dx:5,dy:5);gradient.frame=wallpaper.bounds
        let width=wallpaper.bounds.width,height=wallpaper.bounds.height
        orb.frame=CGRect(x:-30,y:height*0.32,width:width*0.88,height:width*0.88);orb.layer.cornerRadius=orb.bounds.width/2
        badge.frame=CGRect(x:12,y:7,width:width-58,height:21);close.frame=CGRect(x:width-45,y:0,width:44,height:44)
        let tight=height<300, rowTop:CGFloat=tight ? 96:116,rowGap:CGFloat=7, colGap:CGFloat=7
        clock.frame=CGRect(x:12,y:tight ? 23:31,width:width-24,height:tight ? 42:47)
        date.frame=CGRect(x:12,y:tight ? 67:81,width:width-24,height:20)
        footer.frame=CGRect(x:10,y:height-35,width:width-20,height:30)
        let cellW=max(0,(width-24-2*colGap)/3),cellH=max(0,min(57,(height-rowTop-42-2*rowGap)/3))
        for (i,button) in buttons.enumerated(){
            button.frame=CGRect(x:12+CGFloat(i%3)*(cellW+colGap),y:rowTop+CGFloat(i/3)*(cellH+rowGap),width:cellW,height:cellH)
        }
    }
    func updateSupport(_ value:Bool){supported=value;if isViewLoaded{render()}}
    func invalidate(){onApp=nil;supported=false;leave()}
    private func render(){
        badge.text=supported ? "RELIVE · ТЕЛЕФОН" : "RELIVE · НЕДОСТУПНО"
        footer.text=supported ? "Операции подтверждает игровой сервер" : "Этот сервер не поддерживает телефон."
        for button in buttons{button.isEnabled=supported;button.alpha=supported ? 1:0.42}
    }
    private func select(_ app:BarvikhaPhoneApp){guard supported else{return};let callback=onApp;leave{callback?(app)}}
    private func leave(_ completion:(()->Void)?=nil){
        guard !closing else{return};closing=true;view.isUserInteractionEnabled=false
        dismiss(animated:false,completion:completion)
    }
}
