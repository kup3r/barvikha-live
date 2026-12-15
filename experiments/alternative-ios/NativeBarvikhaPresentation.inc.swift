    private func configureBarvikhaPresentation(menu:UIButton,missions:UIButton,chat:UIButton) {
        let moved=Set([menu,missions,chat].map(ObjectIdentifier.init))
        NSLayoutConstraint.deactivate((view.constraints+gameplayTouchControls.constraints).filter{
            guard let first=$0.firstItem as? UIView else{return false};return moved.contains(ObjectIdentifier(first))
        })
        for (button,x) in [(menu,CGFloat(0)),(missions,CGFloat(45))] {
            NSLayoutConstraint.activate([
                button.leadingAnchor.constraint(equalTo:mapButton.leadingAnchor,constant:x),
                button.topAnchor.constraint(equalTo:mapButton.bottomAnchor,constant:10),
                button.widthAnchor.constraint(equalToConstant:35),button.heightAnchor.constraint(equalToConstant:35)])
        }
        menu.setImage(BarvikhaArt.image("global_settings")?.withRenderingMode(.alwaysTemplate),for:.normal)
        missions.setImage(UIImage(systemName:"calendar"),for:.normal)
        missions.removeTarget(nil,action:nil,for:.allEvents)
        missions.addTarget(self,action:#selector(openBarvikhaStats),for:.touchUpInside)
        missions.accessibilityLabel="Статистика"
        NSLayoutConstraint.activate([
            chat.trailingAnchor.constraint(equalTo:view.safeAreaLayoutGuide.trailingAnchor,constant:-238),
            chat.topAnchor.constraint(equalTo:view.safeAreaLayoutGuide.topAnchor,constant:13),
            chat.widthAnchor.constraint(equalToConstant:29),chat.heightAnchor.constraint(equalToConstant:29)])
        chat.setImage(UIImage(systemName:"envelope"),for:.normal)
        for button in [menu,missions,chat] {button.backgroundColor=BarvikhaArt.panel}
        chatFeed.font=BarvikhaArt.font(11,bold:UserDefaults.standard.bool(forKey:"boldGameFont"));chatFeed.layer.cornerRadius=10;chatFeed.clipsToBounds=true
        chatFeed.backgroundColor=BarvikhaArt.panel
        barvikhaLoading.frame=view.bounds;barvikhaLoading.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        barvikhaLoading.back.addTarget(self,action:#selector(close),for:.touchUpInside)
        view.addSubview(barvikhaLoading)
        applyBarvikhaTouchAppearance()
    }
    @objc private func openBarvikhaStats() {network.sendChat("/stats")}
    private func applyBarvikhaTouchAppearance() {
        let saved=UserDefaults.standard.object(forKey:"barvikha.touchOpacity") as? Double ?? 0.82
        let opacity=CGFloat(min(1,max(0.4,saved)))
        for button in [runButton,jumpButton,gasButton,brakeButton,handbrakeButton,attackButton,aimButton,
                       crouchButton,vehicleButton,weaponButton,reloadButton,mobileSteerLeft,mobileSteerRight] {
            button.alpha=opacity;button.backgroundColor=BarvikhaArt.panel
        }
        stick.alpha=opacity
    }
    private func updateBarvikhaPresentation(_ link:CADisplayLink) {
        guard let renderer else{return}
        gameHUD.updateBarvikhaNorth()
        if sessionPlayable,let client=(network.legacy as? NativeSAMPWorldConnection)?.client {
            barvikhaLatency.poll(endpoint:client.address,now:ProcessInfo.processInfo.systemUptime)
        }
        if !barvikhaLoadComplete {
            let flags=renderer.barvikhaReadySteps
            barvikhaLoading.update(completed:flags.filter{$0}.count,total:flags.count,
                connected:sessionPlayable,failure:(network.legacy as? NativeSAMPWorldConnection)?.client.lastFailure,
                step:renderer.barvikhaLoadingStep)
            if sessionPlayable,flags.allSatisfy({$0}) {
                barvikhaLoadComplete=true;barvikhaLoading.removeFromSuperview()
            }
        }
        status.isHidden=sessionPlayable;players.isHidden=true
        if barvikhaFPSStart==0 {barvikhaFPSStart=link.timestamp;barvikhaDrawStart=renderer.barvikhaDrawCount}
        let elapsed=link.timestamp-barvikhaFPSStart
        if elapsed>=1 {
            let frames=max(0,renderer.barvikhaDrawCount-barvikhaDrawStart)
            gameHUD.updateBarvikhaMetrics(fps:Int((Double(frames)/elapsed).rounded()),ping:barvikhaLatency.milliseconds)
            barvikhaDrawStart=renderer.barvikhaDrawCount;barvikhaFPSStart=link.timestamp
        }
    }
    func barvikhaGameplayReport()->[String:Any] {renderer?.barvikhaGameplayReport() ?? ["rendererReady":false]}
