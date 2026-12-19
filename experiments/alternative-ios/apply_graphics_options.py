"""Real renderer quality controls for the pinned native launcher."""
from pathlib import Path


def edit(path: Path, old: str, new: str):
    text = path.read_text(encoding='utf-8')
    if text.count(old) != 1:
        raise ValueError(f'Pinned graphics anchor mismatch: {path.name}: {old[:64]}')
    path.write_text(text.replace(old, new), encoding='utf-8')


def patch(app: Path):
    settings = app / 'NativeAppSettings.swift'
    edit(settings, '        var radarVisible = true\n',
         '        var radarVisible = true\n        var gpsDistanceVisible = false\n')
    edit(settings, '            case radarVisible, radarCircular,',
         '            case gpsDistanceVisible, radarVisible, radarCircular,')
    old = '            radarVisible = (try? values.decode(Bool.self, forKey: .radarVisible)) ?? radarVisible\n'
    edit(settings, old, old+'            gpsDistanceVisible = (try? values.decode(Bool.self, forKey: .gpsDistanceVisible)) ?? gpsDistanceVisible\n')
    edit(settings, '        var renderScale: Double = 1\n',
         '        var renderScale: Double = 1\n        var groundShadows = true\n')
    edit(settings, '            case renderScale, frameRate, cameraSensitivity, invertY, footView, vehicleView\n',
         '            case renderScale, frameRate, groundShadows, cameraSensitivity, invertY, footView, vehicleView\n')
    edit(settings, '            renderScale = (try? values.decode(Double.self, forKey: .renderScale)) ?? renderScale\n',
         '            renderScale = (try? values.decode(Double.self, forKey: .renderScale)) ?? renderScale\n'
         '            groundShadows = (try? values.decode(Bool.self, forKey: .groundShadows)) ?? groundShadows\n')
    edit(settings, '        /// A request is a cap, not a measured frame-rate promise.', r'''        static func graphicsCaps(maximum: Int, saved: Int) -> [Int] {
            let ceiling = max(1, min(120, maximum))
            return Array(Set([30, 60, 120, min(120, max(30, saved))].map { min(ceiling, $0) })).sorted()
        }

        mutating func applyGraphicsPreset(_ preset: Int) {
            switch preset {
            case 0: renderScale = 0.65; frameRate = 30; groundShadows = false
            case 1: renderScale = 0.85; frameRate = 60; groundShadows = true
            case 2: renderScale = 1; frameRate = 60; groundShadows = true
            default: break
            }
        }

        /// A request is a cap, not a measured frame-rate promise.''')
    renderer = app / 'NativeWorldRenderer.swift'
    edit(renderer, '                        if let bounds = originalCar.physics?.bounds,\n'
         '                           let shadow = NativeSimpleShadows.vehicle',
         '                        if appPreferences.groundShadows, let bounds = originalCar.physics?.bounds,\n'
         '                           let shadow = NativeSimpleShadows.vehicle')
    edit(renderer, '        eye: SIMD3<Float>, delta: Double) -> NativeSimpleShadows.Footprint? {\n'
         '        let sun = atmosphereSnapshot?.sunDirection',
         '        eye: SIMD3<Float>, delta: Double) -> NativeSimpleShadows.Footprint? {\n'
         '        guard appPreferences.groundShadows else { return nil }\n'
         '        let sun = atmosphereSnapshot?.sunDirection')
    edit(renderer, '        installedGroundShadowTriangles = 0\n        guard let renderer = simpleShadowRenderer,',
         '        installedGroundShadowTriangles = 0\n        guard appPreferences.groundShadows, let renderer = simpleShadowRenderer,')
    interface = app / 'BarvikhaLauncher' / 'NativeBarvikhaInterface.swift'
    before = r'''            slider("Разрешение",value:s.renderScale,range:0.5...1){[weak self]v in self?.settings.update{$0.renderScale=v}}
            let fps=UISegmentedControl(items:["30 FPS","60 FPS"]);fps.selectedSegmentIndex=s.frameRate<60 ? 0:1
            fps.selectedSegmentTintColor=BarvikhaArt.gold
            fps.addAction(UIAction{[weak self,weak fps]_ in
                guard let fps else{return};let limit=fps.selectedSegmentIndex==0 ? 30:60
                UserDefaults.standard.set(limit,forKey:"fps")
                self?.settings.update{$0.frameRate=limit}
            },for:.valueChanged)
            column.addArrangedSubview(BarvikhaArt.label("Ограничение кадров",bold:true));column.addArrangedSubview(fps)'''
    edit(interface, before, r'''            column.addArrangedSubview(BarvikhaArt.label("Быстрые настройки графики",bold:true))
            let presets = UIStackView(); presets.axis = .horizontal; presets.spacing = 10; presets.distribution = .fillEqually
            for (index,title) in ["Лёгкий","Баланс","Чёткий"].enumerated() {
                let button = BarvikhaArt.button(title)
                button.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    self.settings.update { $0.applyGraphicsPreset(index) }
                    UserDefaults.standard.set(self.settings.snapshot.frameRate,forKey:"fps")
                    self.reload()
                },for:.touchUpInside)
                presets.addArrangedSubview(button)
            }
            column.addArrangedSubview(presets)
            let scaleLabel = BarvikhaArt.label("Масштаб кадра: \(Int((s.renderScale * 100).rounded()))%",size:16,bold:true)
            let scale = UISlider(); scale.minimumValue = 0.5; scale.maximumValue = 1
            scale.value = Float(s.renderScale); scale.minimumTrackTintColor = BarvikhaArt.gold; scale.isContinuous = false
            scale.accessibilityLabel = "Масштаб кадра"
            scale.addAction(UIAction { [weak self,weak scale,weak scaleLabel] _ in
                guard let scale else { return }
                let value = (Double(scale.value) * 20).rounded() / 20
                scale.value = Float(value)
                scaleLabel?.text = "Масштаб кадра: \(Int((value * 100).rounded()))%"
                self?.settings.update { $0.renderScale = value }
            },for:.valueChanged)
            column.addArrangedSubview(scaleLabel); column.addArrangedSubview(scale)
            let maximum = (view.window?.screen ?? UIScreen.main).maximumFramesPerSecond
            let caps = NativeAppSettings.Snapshot.graphicsCaps(maximum: maximum,saved: s.frameRate)
            let fps = UISegmentedControl(items:caps.map { "\($0) FPS" })
            fps.selectedSegmentIndex = caps.firstIndex(of:s.effectiveFrameRate(maximum:maximum)) ?? 0
            fps.selectedSegmentTintColor = BarvikhaArt.gold
            fps.accessibilityLabel = "Ограничение кадров"
            fps.addAction(UIAction { [weak self,weak fps] _ in
                guard let fps, caps.indices.contains(fps.selectedSegmentIndex) else { return }
                let limit = caps[fps.selectedSegmentIndex]
                UserDefaults.standard.set(limit,forKey:"fps")
                self?.settings.update { $0.frameRate = limit }
            },for:.valueChanged)
            column.addArrangedSubview(BarvikhaArt.label("Ограничение кадров",bold:true)); column.addArrangedSubview(fps)
            toggle("Тени от машин и персонажей",value:s.groundShadows){[weak self]v in self?.settings.update{$0.groundShadows=v}}''')
    launcher = app / 'BarvikhaLauncher' / 'BarvikhaLauncherApp.swift'
    edit(launcher, 'import SwiftUI\n', 'import SwiftUI\nimport UIKit\n')
    edit(launcher, '                choices([30,60,90], value: $model.fps, prefix: "FPS", x: x+199, y: 185)',
         r'''                let maximum = max(1, min(120, UIScreen.main.maximumFramesPerSecond))
                let caps = NativeAppSettings.Snapshot.graphicsCaps(maximum:maximum,saved:model.fps)
                choices(caps, value: Binding(get:{min(maximum,max(30,model.fps))},set:{model.fps=$0}), prefix: "FPS", x: x+199, y: 185)''')
