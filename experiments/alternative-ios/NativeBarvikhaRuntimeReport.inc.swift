    var barvikhaReadySteps:[Bool] {
        let name=pedModels[String(localSkin)] ?? ""
        return [preparedBarvikhaGameplay,meshes[activeDetail] != nil,
            groundVehicle?.isCellLoaded(activeDetail)==true,skeletalLibrary != nil,
            skeletalActors[name] != nil,footAnimationFrame != nil]
    }
    var barvikhaLoadingStep:String? {
        let names=["профиль карты","геометрия карты","коллизии карты","библиотека анимаций","модель игрока","анимация игрока"]
        return zip(names,barvikhaReadySteps).first{!$0.1}?.0
    }
    func barvikhaGameplayReport()->[String:Any] {
        var result:[String:Any]=["preparedBarvikha":preparedBarvikhaGameplay,"nativeCamera":gameCamera.hasFootProfile,
            "nativeFootAnimation":footAnimationFrame != nil,"activeCell":activeDetail,"skin":localSkin,
            "feet":[camera.x,camera.y,camera.z],"characterActive":characterActive,
            "characterMovementAvailable":character?.movementAvailable ?? false,"readySteps":barvikhaReadySteps,
            "physicalCellMaterialsReady":groundVehicle?.cellConfiguration(activeDetail).ready ?? false,
            "nativePhysicsWorld":groundVehicle != nil,"visualCollisionLoaded":collisions[activeDetail] != nil,
            "legacySpectating":legacySpectating,
            "driving":driving,"heading":heading,"cameraHeading":gameCamera.heading]
        if let name=pedModels[String(localSkin)],let actor=skeletalActors[name],let library=skeletalLibrary {
            let pose=actor.originalPose(blends:footAnimationFrame?.blends ?? [.init(clip:"ped/idle_stance",time:0,weight:1)],library:library)
            let points=actor.positions(pose:pose)
            var low=SIMD3<Float>(repeating:Float.greatestFiniteMagnitude),high = -low
            for p in points {low=simd_min(low,p);high=simd_max(high,p)}
            result["nativePoseMinimum"]=[low.x,low.y,low.z];result["nativePoseMaximum"]=[high.x,high.y,high.z]
        }
        return result
    }
