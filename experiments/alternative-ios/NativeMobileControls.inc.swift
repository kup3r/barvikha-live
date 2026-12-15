    // Each touch keeps the UIKit view that received touch-down. Camera deltas
    // belong to the background surface; buttons never donate a held finger.
    private var mobileRoadSteering:Bool {
        currentVehicle != nil && renderer?.isPassenger != true &&
            !["plane","helicopter","train"].contains(renderer?.vehicleKind ?? "car")
    }
    private func configureMobileControls() {
        let moved:[UIView]=[stick,runButton,jumpButton,gasButton,brakeButton,handbrakeButton,
            attackButton,aimButton,crouchButton,vehicleButton,weaponButton,reloadButton]
        let owned=Set(moved.map(ObjectIdentifier.init))
        let old=(view.constraints+gameplayTouchControls.constraints).filter { constraint in
            guard let item=constraint.firstItem as? UIView else{return false}
            return owned.contains(ObjectIdentifier(item))
        }
        NSLayoutConstraint.deactivate(old)
        let safe=view.safeAreaLayoutGuide
        func place(_ control:UIView,right:CGFloat,bottom:CGFloat,size:CGFloat) {
            NSLayoutConstraint.activate([
                control.trailingAnchor.constraint(equalTo:safe.trailingAnchor,constant:-right),
                control.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-bottom),
                control.widthAnchor.constraint(equalToConstant:size),control.heightAnchor.constraint(equalToConstant:size)])
        }
        NSLayoutConstraint.activate([
            stick.leadingAnchor.constraint(equalTo:safe.leadingAnchor,constant:12),
            stick.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-10),
            stick.widthAnchor.constraint(equalToConstant:174),stick.heightAnchor.constraint(equalToConstant:154)])
        stick.showsIdleControl=true;stick.reset()
        place(runButton,right:22,bottom:18,size:64)
        place(jumpButton,right:26,bottom:100,size:56)
        place(attackButton,right:103,bottom:24,size:62)
        place(aimButton,right:180,bottom:32,size:52)
        place(crouchButton,right:105,bottom:105,size:52)
        place(vehicleButton,right:28,bottom:177,size:54)
        place(weaponButton,right:103,bottom:178,size:50)
        place(reloadButton,right:177,bottom:112,size:48)
        place(gasButton,right:20,bottom:18,size:72)
        place(brakeButton,right:110,bottom:20,size:66)
        NSLayoutConstraint.activate([roadHandbrakeAnchor,
            handbrakeButton.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-112),
            handbrakeButton.widthAnchor.constraint(equalToConstant:54),handbrakeButton.heightAnchor.constraint(equalToConstant:54)])
        for (button,left,symbol) in [(mobileSteerLeft,CGFloat(18),"arrow.left"),(mobileSteerRight,CGFloat(103),"arrow.right")] {
            button.translatesAutoresizingMaskIntoConstraints=false
            styleControl(button,icon:nil,fallback:symbol,accessibility:left<50 ? "Steer left":"Steer right")
            gameplayTouchControls.addSubview(button);button.isHidden=true
            NSLayoutConstraint.activate([
                button.leadingAnchor.constraint(equalTo:safe.leadingAnchor,constant:left),
                button.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-30),
                button.widthAnchor.constraint(equalToConstant:68),button.heightAnchor.constraint(equalToConstant:68)])
            button.addTarget(self,action:#selector(mobileSteeringDown(_:)),for:.touchDown)
            button.addTarget(self,action:#selector(mobileSteeringUp(_:)),for:[.touchUpInside,.touchUpOutside,.touchCancel])
        }
        runButton.removeTarget(self,action:#selector(toggleRun),for:.touchUpInside)
        runButton.addTarget(self,action:#selector(mobileSprintDown),for:.touchDown)
        runButton.addTarget(self,action:#selector(mobileSprintUp),for:[.touchUpInside,.touchUpOutside,.touchCancel])
        runButton.accessibilityLabel="Hold to sprint"
    }
    @objc private func mobileSteeringDown(_ button:UIButton) {
        guard acceptsHeldInput,mobileRoadSteering else{return}
        if button === mobileSteerLeft {mobileLeftHeld=true}else{mobileRightHeld=true}
    }
    @objc private func mobileSteeringUp(_ button:UIButton) {
        if button === mobileSteerLeft {mobileLeftHeld=false}else{mobileRightHeld=false}
    }
    @objc private func mobileSprintDown() {
        guard acceptsHeldInput,!jetpackTouchControls,renderer?.wearingJetpack != true else{return}
        run=true;runButton.layer.borderWidth=2.5
    }
    @objc private func mobileSprintUp() {run=false;runButton.layer.borderWidth=1}
