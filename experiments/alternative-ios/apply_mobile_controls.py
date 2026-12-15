"""Use native GTA camera/animation paths and separate mobile touch owners."""
from pathlib import Path

def patch(app: Path):
    def edit(name, before, after):
        path=app/name; text=path.read_text(encoding='utf-8')
        if text.count(before)!=1: raise ValueError('Mobile patch anchor: '+name+' / '+before[:80])
        path.write_text(text.replace(before,after),encoding='utf-8')

    edit('NativeGameViewController.swift','guard installedWorld != nil, !gameStopped, acceptsHeldInput, let renderer,',
         'guard !gameStopped, acceptsHeldInput, let renderer,')
    edit('NativeGameViewController.swift','    private let lookStick = VirtualStick()',
         '    private let lookStick = VirtualStick()\n    private let mobileSteerLeft = NativeIconButton(), mobileSteerRight = NativeIconButton()\n    private var mobileLeftHeld = false, mobileRightHeld = false')
    edit('NativeGameViewController.swift','        run = false; gasPressed = false; brakePressed = false; handbrakePressed = false',
         '        mobileLeftHeld=false;mobileRightHeld=false\n        run = false; gasPressed = false; brakePressed = false; handbrakePressed = false')
    edit('NativeGameViewController.swift','handbrakeButton.trailingAnchor.constraint(equalTo: crouchButton.leadingAnchor, constant: -10)',
         'handbrakeButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24)')
    start='''        look.onDrag = { [weak self] travel in'''
    path=app/'NativeGameViewController.swift';text=path.read_text(encoding='utf-8')
    a=text.index(start);b=text.index('        // A newly admitted look touch',a)
    text=text[:a]+'''        background.showsControl=false;background.directTouchesOnly=true
        background.isAccessibilityElement=false;background.accessibilityElementsHidden=true
        background.acceptsPoint = { [weak self] point in
            guard let self else{return false}
            return point.x>=self.backgroundLook.bounds.width*0.42
        }
        background.onDrag = { [weak self] travel in
            guard let self,self.acceptsHeldInput,!self.gameplayTouchControls.isHidden,
                  self.gameplayTouchControls.isUserInteractionEnabled else{return}
            self.renderer?.dragMobileLook(travel,viewportHeight:self.view.bounds.height)
        }
        look.acceptsPoint = {_ in false};look.isHidden=true
'''+text[b:]
    path.write_text(text,encoding='utf-8')
    edit('NativeGameViewController.swift','        let analogLook = usesFootLookDrag(in: context.mode) ? CGPoint.zero : lookStick.value',
         '        let analogLook = CGPoint.zero // Touch camera deltas never become movement or steering axes.')
    edit('NativeGameViewController.swift','''        if acceptsInput, installedWorld == .offline || (installedWorld == .multiplayer && !network.usesOriginalWorldProtocol),''',
         '''        if acceptsInput, installedWorld == .offline || network.legacy != nil || (installedWorld == .multiplayer && !network.usesOriginalWorldProtocol),''')
    edit('NativeGameViewController.swift','            steering = sideways;lookVertical = forward;forward = 0',
         '''            steering = sideways;lookVertical = forward;forward = 0
            if mobileRoadSteering {
                steering=Float((mobileRightHeld ? 1:0)-(mobileLeftHeld ? 1:0))
                lookVertical=0;sideways=0
            }''')
    edit('NativeGameViewController.swift','        runButton.isHidden = driving || flight',
         '''        mobileSteerLeft.isHidden = !mobileRoadSteering
        mobileSteerRight.isHidden = !mobileRoadSteering
        stick.isHidden = mobileRoadSteering
        if !mobileRoadSteering {mobileLeftHeld=false;mobileRightHeld=false}
        runButton.isHidden = driving || flight''')
    methods=(Path(__file__).with_name('NativeMobileControls.inc.swift')).read_text(encoding='utf-8')
    edit('NativeGameViewController.swift','''        ])
    }

    private func styleControl''','''        ])
        configureMobileControls()
    }

'''+methods+'\n    private func styleControl')
    edit('NativeGameViewController.swift','''private final class NativeIconButton: UIButton {
''','''private final class NativeIconButton: UIButton {
    override func layoutSubviews() {super.layoutSubviews();layer.cornerRadius=min(bounds.width,bounds.height)/2}
''')
    edit('NativeVirtualStick.swift','    var showsControl = true','    var showsControl = true\n    var showsIdleControl = false')
    edit('NativeVirtualStick.swift','ring.isHidden = true; knob.isHidden = true; setNeedsLayout(); onReset?()',
         'ring.isHidden = !showsIdleControl; knob.isHidden = !showsIdleControl; setNeedsLayout(); onReset?()')
    edit('NativeVirtualStick.swift','let center = NativeVirtualStickState.displayOrigin(state.origin, bounds: bounds)',
         '''let center = NativeVirtualStickState.displayOrigin(state.active ? state.origin:CGPoint(x:bounds.midX,y:bounds.midY), bounds: bounds)
        ring.isHidden = !showsControl || (!state.active && !showsIdleControl)
        knob.isHidden = ring.isHidden''')

    edit('NativeWorldRenderer.swift','    private var usesClassicPlayerMovement: Bool { installedPlayerMode?.usesClassicMovement == true }',
         '''    private var preparedBarvikhaGameplay = false
    private var usesClassicPlayerMovement: Bool { preparedBarvikhaGameplay || installedPlayerMode?.usesClassicMovement == true }''')
    edit('NativeWorldRenderer.swift','''                    let detail = (document["detail"] as? [String:Any])?["cells"] as? [[String:Any]] ?? []''',
         '''                    if !self.preparedBarvikhaGameplay {
                        self.preparedBarvikhaGameplay=true
                        self.gameCamera.setInstalledWorldProfile(true)
                        self.legacyFollowCamera.setInstalledWorldProfile(true)
                        _ = self.groundVehicle?.world.setOriginalGravityProfile(true)
                        self.configureInstalledStamina();self.configureInstalledBreath()
                        self.footAnimator=nil;self.footAnimationFrame=nil;self.prepareFootAnimation()
                    }
                    let detail = (document["detail"] as? [String:Any])?["cells"] as? [[String:Any]] ?? []''')
    edit('NativeWorldRenderer.swift','''        footStyle(for:model,library:library)?.usingPlayerAnimations(legacyPlayerPedAnimations == true)
            .usingOriginalPlayerTiming(usesClassicPlayerMovement)''',
         '''        let style=footStyle(for:model,library:library) ?? (preparedBarvikhaGameplay ? NativeFootAnimationStyle():nil)
        return style?.usingPlayerAnimations(legacyPlayerPedAnimations == true)
            .usingOriginalPlayerTiming(usesClassicPlayerMovement)''')
    edit('NativeWorldRenderer.swift','''            let original = footAnimationFrame != nil && skeletalActors[name] != nil''',
         '''            let original = (footAnimationFrame != nil || preparedBarvikhaGameplay) && skeletalActors[name] != nil''')
    edit('NativeWorldRenderer.swift','''                footAnimationFrame.map { localFootPose(actor:actor,library:library,frame:$0,at:riderTime) }''',
         '''                if let frame=footAnimationFrame {return localFootPose(actor:actor,library:library,frame:frame,at:riderTime)}
                guard preparedBarvikhaGameplay else{return nil}
                let clip=ownClip.contains("/") ? ownClip:"ped/"+ownClip
                return actor.originalPose(blends:[.init(clip:library.contains(clip) ? clip:"ped/idle_stance",time:ownClipTime,weight:1)],library:library)''')
    edit('NativeWorldRenderer.swift','''    func dragFootLook(_ travel: CGPoint, viewportHeight: CGFloat) {''',
         '''    func dragMobileLook(_ travel: CGPoint, viewportHeight: CGFloat) {
        guard acceptsMouseLook,viewportHeight.isFinite,viewportHeight>0 else{return}
        if driving {
            let scale=Float(600/viewportHeight)
            gameCamera.lookTouch(x:Float(travel.x)*scale,y:Float(travel.y)*scale,driving:true,
                sensitivity:Float(appPreferences.cameraSensitivity),inverted:appPreferences.invertY)
        } else {dragFootLook(travel,viewportHeight:viewportHeight)}
    }
    func dragFootLook(_ travel: CGPoint, viewportHeight: CGFloat) {''')

