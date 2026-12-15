// SPDX-License-Identifier: AGPL-3.0-only
// CPU conversion shared by the owner-local cache tool and native import work.
import Foundation
import CryptoKit
import CoreGraphics
import ImageIO
import simd

enum NativeBarvikhaVehicleExport {
    enum Invalid: Error { case input(String), geometry, texture, json }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    static func json(_ value: Any, to url: URL) throws {
        func portable(_ value: Any) -> Any {
            if let p = value as? SIMD3<Float> { return [p.x,p.y,p.z] }
            if let p = value as? SIMD3<Double> { return [p.x,p.y,p.z] }
            if let a = value as? [Any] { return a.map(portable) }
            if let d = value as? [String:Any] { return d.mapValues(portable) }
            return value
        }
        let result = portable(value)
        guard JSONSerialization.isValidJSONObject(result) else { throw Invalid.json }
        try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]).write(to: url, options: .atomic)
    }
    static func export(game: URL, inputs: URL) throws {
        try FileManager.default.createDirectory(at:game.appendingPathComponent("native/models"),withIntermediateDirectories:true)
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: inputs.appendingPathComponent("vehicles.json"))) as! [[String:Any]]
        var physics = [String:Any](), riders = [String:Any](), seating = [String:Any]()
        let libraryURL=game.appendingPathComponent("native/models/animations.clips.bin")
        let library=(try? Data(contentsOf:libraryURL)).flatMap{NativeSkeletalAnimationLibrary(data:$0)}
        for row in rows {
            guard let id = row["id"] as? Int, let name = row["model"] as? String,
                  let identifier = row["handling"] as? String else { throw Invalid.input("vehicle identity") }
            let dff = try Data(contentsOf: game.appendingPathComponent(name+".dff"))
            let decoded = try NativeRenderWareDFF.decode(dff)
            let dictionary = try NativeRenderWareTXD.decode(Data(contentsOf: game.appendingPathComponent(name+".txd")))
            let ide = try Data(contentsOf: inputs.appendingPathComponent("vehicles.ide"))
            let handlingTable=try Data(contentsOf:inputs.appendingPathComponent("handling.cfg"))
            let handling = try NativeOriginalVehicleHandling(table:handlingTable, identifier: identifier)
            let sourceClass=row["type"] as? String ?? "car"
            let bicycle = ["bike","bmx"].contains(sourceClass) ? try NativeOriginalVehicleHandling.bicycleParameters(table:handlingTable,identifier:identifier):nil
            let boat = sourceClass=="boat" ? try NativeOriginalVehicleHandling.boatParameters(table:handlingTable,identifier:identifier):nil
            let flight = ["plane","heli"].contains(sourceClass) ? try NativeOriginalVehicleHandling.flightParameters(table:handlingTable,identifier:identifier):nil
            let body = try NativeOriginalCarPhysics.make(ide: ide, dff: dff, handling: handling, decodedModel: decoded,
                                                        modelID: id,bicycleParameters:bicycle,boatParameters:boat,flightParameters:flight, modelOrigin: .personalReplacement)
            let plan = try NativeRenderWareVehicle.prepare(model: decoded, own: dictionary, shared: dictionary,
                wheelHandlingFlags: handling.values["modelFlags"] as? Int, modelID: id)
            for diagnostic in plan.diagnostics {
                if case .missingTexture(_,_,let texture) = diagnostic { throw Invalid.input("missing vehicle texture: "+texture) }
            }
            let joint = try NativeInstalledVehicleRig(model: decoded, plan: plan, modelID: id)
            let base = game.appendingPathComponent("native/models/"+name)
            let origin = (body["origin"] as? Double) ?? 0
            guard let paint = NativeVehiclePaint(original:try Data(contentsOf:inputs.appendingPathComponent("carcols.dat")),
                modelName:name,allowUnlistedModel:true) else { throw Invalid.input("source vehicle color table") }
            try writeFamily(plan: plan, joint: joint, name: name, base: base, paint:paint)
            physics[String(id)] = body
            let low = ((handling.values["modelFlags"] as? Int) ?? 0) & 4 != 0
            let clips = ["sit": low ? "ped/car_lsit":"ped/car_sit", "still":low ? "ped/car_lsit":"ped/car_sit",
                "passenger":low ? "ped/car_sitplo":"ped/car_sitp", "left":low ? "ped/drive_lo_l":"ped/drive_l",
                "right":low ? "ped/drive_lo_r":"ped/drive_r", "entry":"ped/car_getin_lhs", "exit":"ped/car_getout_lhs"]
            let rawSeats = body["seatPositions"] as? [SIMD3<Float>] ?? []
            guard !rawSeats.isEmpty else { throw Invalid.input("no authored vehicle seats") }
            // Rider playback retains the original GTA Z-up locators. Body-space
            // conversion is separate from the prepared rider's pose coordinates.
            let seats: [[String:Any]] = rawSeats.enumerated().map { n,p in
                ["at":[Double(p.x),Double(p.y),Double(p.z)],"side":p.x < 0 ? -1:1,
                 "rear":n>=2,"opens":true,"door":n+2]
            }
            riders[String(id)] = ["model":name,"astride":false,"clips":clips,"seats":seats,"origin":origin]
            if let library {
                let kind=body["kind"] as? String ?? "car"
                let type=body["type"] as? String ?? kind
                let doors=body["doorPositions"] as? [SIMD3<Float>] ?? []
                let flags=handling.values["modelFlags"] as? Int ?? 0
                let animation=row["animation"] as? String ?? ""
                var definition:NativeRiderDefinitions.Definition?
                if kind=="bike" || animation=="quad" {
                    let parameters=(body["bike"] as? [String:Double]) ?? [:]
                    definition=NativeInstalledCarRider.twoWheeler(model:name,animationGroup:animation,seats:rawSeats,
                        pedalled:type=="bicycle",origin:origin,parameters:parameters,library:library,
                        originalVehicleAnimationGroup:handling.animationGroup)
                } else if kind=="train" {
                    definition=NativeInstalledCarRider.rail(model:name,seats:rawSeats,origin:Float(origin),library:library)
                } else {
                    definition=NativeInstalledCarRider.definition(seats:rawSeats,doors:doors,origin:Float(origin),modelFlags:flags,
                        library:library,modelName:name,animationGroup:handling.animationGroup,special:handling.doorTiming?.flags ?? 0,
                        afloat:kind=="boat",aircraftCabin:["heli","plane"].contains(kind) && NativeOriginalCarPhysics.cabinCapacity(modelID:id) != nil)
                    if let timing=handling.doorTiming {
                        definition?.group?.getInTime=timing.getIn;definition?.group?.getOutTime=timing.getOut
                        definition?.group?.doorOpenOut=timing.openOut;definition?.group?.doorCloseIn=timing.closeIn
                        definition?.group?.doorOpenIn=timing.openIn;definition?.group?.doorCloseOut=timing.closeOut
                    }
                }
                guard let definition else {throw Invalid.input("authored rider definition unavailable for "+name)}
                riders[String(id)]=try JSONSerialization.jsonObject(with:JSONEncoder().encode(definition))
            }
            seating[String(id)] = ["astride":false,"clips":clips,"boarding":["getIn":["ped/car_getin_lhs","ped/car_getin_rhs"],
                "getOut":["ped/car_getout_lhs","ped/car_getout_rhs"]]]
            print("Converted native vehicle",id,name,"instances",plan.instances.count,"seats",seats.count)
        }
        try json(["version":1,"models":physics],to:game.appendingPathComponent("native/vehicles.physics.json"))
        try json(["version":1,"models":riders],to:game.appendingPathComponent("native/riders.json"))
        try json(["version":1,"models":seating],to:game.appendingPathComponent("native/seating.json"))
    }
    private static func writeFamily(plan: NativeRenderWareModel.Plan, joint: NativeInstalledVehicleRig,
                                    name: String, base: URL, paint:NativeVehiclePaint) throws {
        var nodes = joint.rig.document.nodes
        let root = nodes.count
        let identity = (0..<16).map { Double($0 % 5 == 0 ? 1:0) }
        nodes.append(.init(name:"barvikha_static_body",parent:-1,position:[0,0,0],rotation:[0,0,0,1],scale:[1,1,1],
            matrix:identity,matrixAutoUpdate:false,visible:true,wheel:false,damaged:false,lowDetail:false,hub:nil,node:nil,extra:nil))
        var draws = [[String:Any]](), points = [SIMD3<Float>](), normals = [SIMD3<Float>](), uv = [SIMD2<Float>]()
        var tint = [SIMD4<UInt8>](), layer = [UInt16](), indices = [UInt32]()
        var basePoints = [SIMD3<Float>]()
        for draw in plan.draws {
            let instance = plan.instances[draw.instance], geometry = plan.geometries[instance.geometry]
            let part = geometry.parts[draw.part], material = geometry.materials[part.material]
            let paintSlot = NativeRenderWareVehicle.paintSlot(material.source.color)
            let binding = joint.exportBindings[draw.instance]
            let local = (binding?.inverseRest ?? matrix_identity_float4x4) * instance.frameTransform
            let normalMatrix = simd_transpose(simd_inverse(simd_float3x3(SIMD3(local[0].x,local[0].y,local[0].z),
                SIMD3(local[1].x,local[1].y,local[1].z),SIMD3(local[2].x,local[2].y,local[2].z))))
            var remap = [UInt32:UInt32]()
            let start = indices.count
            for offset in part.indexStart..<(part.indexStart+part.indexCount) {
                let source = geometry.indices[offset]
                if remap[source] == nil {
                    let vertex = geometry.vertices[Int(source)], p = local * SIMD4(vertex.position,1)
                    let world = instance.frameTransform * SIMD4(vertex.position,1)
                    let normal = normalMatrix * vertex.normal
                    remap[source] = UInt32(points.count)
                    points.append(SIMD3(p.x,p.y,p.z)); basePoints.append(SIMD3(world.x,world.y,world.z))
                    normals.append(simd_length_squared(normal)>0.000001 ? simd_normalize(normal):SIMD3(0,0,1))
                    uv.append(vertex.uv)
                    var color = vertex.color
                    if material.modulatesMaterial && paintSlot == nil { color *= SIMD4<Float>(material.source.color)/255 }
                    color.w = vertex.color.w * Float(material.source.color.w)/255
                    tint.append(SIMD4<UInt8>(clamping:SIMD4<Int32>(simd_clamp(color,.zero,SIMD4(repeating:1))*255)))
                    layer.append(UInt16((material.textureIndex ?? -1)+1))
                }
                indices.append(remap[source]!)
            }
            draws.append(["node":binding?.node ?? root,"start":start,"count":indices.count-start,"materialVisible":true,
                "lens":NativeRenderWareVehicle.lightSlot(material.source) ?? -1,"texture":(material.textureIndex ?? -1)+1,
                "litTexture":NativeRenderWareVehicle.lightSlot(material.source) == nil ? 0:(plan.textures.firstIndex{$0.lookupName=="vehiclelightson128"}.map{$0+1} ?? 0),
                "alphaTest":material.usesBlending ? 0.1:0,"glass":material.usesBlending,
                "paint":paintSlot ?? -1,"color":[Double(material.source.color.x)/255,Double(material.source.color.y)/255,Double(material.source.color.z)/255]])
        }
        guard points.count>0,points.count<1_000_000,indices.count<3_000_000,plan.textures.count<2048 else { throw Invalid.geometry }
        func little<T:FixedWidthInteger>(_ value:T,to data:inout Data) { var v=value.littleEndian;withUnsafeBytes(of:&v){data.append(contentsOf:$0)} }
        func floats(_ values:[Float],to data:inout Data) { for v in values { little(v.bitPattern,to:&data) } }
        func mesh(_ positions:[SIMD3<Float>]) -> Data {
            var data = Data("WRL2".utf8)
            little(UInt32(points.count),to:&data);little(UInt32(indices.count),to:&data);little(UInt32(plan.textures.count+1),to:&data)
            for p in positions { floats([p.x,p.y,p.z],to:&data) }
            for p in uv { floats([p.x,p.y],to:&data) }
            for i in indices { little(i,to:&data) }
            for c in tint { data.append(contentsOf:[c.x,c.y,c.z,c.w]) }
            for l in layer { little(l,to:&data) }; if points.count%2 != 0 { little(UInt16(0),to:&data) }
            for c in tint { data.append(contentsOf:[c.x,c.y,c.z,255]) }
            data.append(Data(repeating:0,count:(plan.textures.count+1)*2));return data
        }
        var binary = mesh(points)
        binary.replaceSubrange(0..<4,with:Data("VPC2".utf8))
        let normalData = normals.reduce(into:Data()){ data,p in floats([p.x,p.y,p.z],to:&data) }
        try binary.write(to:URL(fileURLWithPath:base.path+".rig.bin"),options:.atomic)
        try mesh(basePoints).write(to:URL(fileURLWithPath:base.path+".bin"),options:.atomic)
        try normalData.write(to:URL(fileURLWithPath:base.path+".rig.normals.bin"),options:.atomic)
        let atlas = try atlasPNG(plan.textures)
        try atlas.write(to:URL(fileURLWithPath:base.path+".rig.png"),options:.atomic)
        try atlas.write(to:URL(fileURLWithPath:base.path+".png"),options:.atomic)
        var object = try JSONSerialization.jsonObject(with:JSONEncoder().encode(joint.rig.document)) as! [String:Any]
        object["nodes"] = try JSONSerialization.jsonObject(with:JSONEncoder().encode(nodes))
        object["draws"] = draws;object["model"] = name
        object["version"] = 2;object["binaryEncoding"] = "VPC2"
        object["paint"] = try JSONSerialization.jsonObject(with:JSONEncoder().encode(paint.metadata))
        object["binarySHA256"] = digest(binary);object["atlasSHA256"] = digest(atlas);object["normalsSHA256"] = digest(normalData)
        let rigURL=URL(fileURLWithPath:base.path+".rig.json")
        try json(object,to:rigURL)
        guard let decoded=NativeVehicleRig(data:try Data(contentsOf:rigURL)),
              decoded.document.id==joint.rig.document.id,
              decoded.validatesAssetFamily(binary:binary,atlas:atlas),
              decoded.meshData(binary)?.prefix(4)==Data("WRL2".utf8),
              decoded.document.joints.wheels.count==joint.rig.document.joints.wheels.count,
              decoded.document.draws.allSatisfy({$0.start+$0.count<=indices.count}) else {
            throw Invalid.input("native vehicle family did not round-trip through its actual runtime decoder")
        }
        print("PASS native VPC2 rig/paint/atlas decoder",name,"draws",decoded.document.draws.count)
    }
    private static func atlasPNG(_ textures:[NativeRenderWareTXD.Texture]) throws -> Data {
        let width=1024,height=((textures.count+1+7)/8)*128
        guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Invalid.texture }
        context.setFillColor(CGColor(red:1,green:1,blue:1,alpha:1));context.fill(CGRect(x:0,y:0,width:width,height:height))
        for (n,texture) in textures.enumerated() {
            guard let mip=texture.mipLevels.first,let pixels=mip.rgba8,
                  let provider=CGDataProvider(data:pixels as CFData),let image=CGImage(width:mip.width,height:mip.height,
                    bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:mip.width*4,space:CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.last.rawValue),provider:provider,decode:nil,
                    shouldInterpolate:true,intent:.defaultIntent) else { throw Invalid.texture }
            let slot=n+1
            // PNG row zero must match the atlas slot's UV row, including alpha.
            context.saveGState();context.translateBy(x:CGFloat((slot%8)*128),y:CGFloat(height-(slot/8+1)*128))
            context.clear(CGRect(x:0,y:0,width:128,height:128));context.interpolationQuality = .high
            context.draw(image,in:CGRect(x:0,y:0,width:128,height:128));context.restoreGState()
        }
        guard let image=context.makeImage() else { throw Invalid.texture }
        let data=NSMutableData()
        guard let destination=CGImageDestinationCreateWithData(data,"public.png" as CFString,1,nil) else { throw Invalid.texture }
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination) else { throw Invalid.texture };return data as Data
    }
}
