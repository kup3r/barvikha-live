// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import CoreGraphics
import CryptoKit

/// Immutable path in game-world coordinates. Build it once off the main queue;
/// pan/zoom redraws only change the radar's affine transform.
struct BarvikhaRoadDrawing {
    let path: CGPath?
    let caption: String
    init?(_ route: BarvikhaRoadRoute, cancelled: () -> Bool) {
        guard let first=route.points.first, let meters=Int(exactly:route.roadMeters.rounded()),
              let seconds=Int(exactly:route.travelSeconds.rounded(.up)), meters>=0,seconds>=0 else {return nil}
        let p=CGMutablePath()
        p.move(to:CGPoint(x:CGFloat(first.x),y:CGFloat(first.y)))
        for (i,point) in route.points.dropFirst().enumerated() {
            if i.isMultiple(of:256), cancelled(){return nil}
            p.addLine(to:CGPoint(x:CGFloat(point.x),y:CGFloat(point.y)))
        }
        path=route.points.count > 1 ? p.copy() : nil
        let eta=seconds < 60 ? "\(seconds) с" : "\(Int(ceil(Double(seconds)/60))) мин"
        caption="По дорогам: \(meters) м · ≈ \(eta)"
    }
}

final class BarvikhaRoadWorker {
    final class Token {
        private let lock=NSLock()
        private var stopped=false
        func cancel(){lock.lock();stopped=true;lock.unlock()}
        var cancelled:Bool { lock.lock();defer{lock.unlock()};return stopped }
    }
    private let queue=DispatchQueue(label:"relive.citymap.road",qos:.userInitiated)
    // Owned only by the serial queue. Cache failure as well, until the installed admission changes.
    private var admission:UUID?,graph:BarvikhaRoadGraph?
    private static let graphPath="game/world/road-graph-v1.json"
    private struct Descriptor:Decodable {let version:Int, bytes:Int, sha256:String, mapID:String}
    private static func bundledGraph(mapID:String) throws -> Data? {
        func read(_ name:String,limit:Int)throws -> Data? {
            guard let url=Bundle.main.url(forResource:name,withExtension:"json") else{return nil}
            let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
            guard let data=try file.read(upToCount:limit+1),!data.isEmpty,data.count<=limit else{return nil}
            return data
        }
        guard let meta=try read("barvikha-road-graph-info",limit:2048) else{return nil}
        let spec=try JSONDecoder().decode(Descriptor.self,from:meta)
        guard spec.version==1,spec.mapID==mapID,NativeResourceManifest.validDigest(spec.sha256),
              (1...BarvikhaRoadGraph.maxFileBytes).contains(spec.bytes),
              let data=try read("barvikha-road-graph",limit:spec.bytes),data.count==spec.bytes,
              SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==spec.sha256 else{return nil}
        return data
    }
    private static func load(_ id:UUID?) -> BarvikhaRoadGraph? {
        let store=NativeResourceStore.shared, binding=store.runtimeBinding
        guard binding.generation==id, binding.mode == .installed, binding.playable,binding.contentID != nil else{return nil}
        let local=ServerAddress.installedResources
        do {
            guard let index=try store.localResource(for:local.path("game/world/index.json"),maximumBytes:2*1024*1024),
                  let world=try JSONSerialization.jsonObject(with:index.0) as? [String:Any],
                  world["sourceProfile"] as? String == "barvikha-mobile-v16" else{return nil}
            let bytes:Data?
            do {
                bytes=try store.localResource(for:local.path(graphPath),maximumBytes:Int64(BarvikhaRoadGraph.maxFileBytes))?.0
            } catch NativeResourceStore.Failure.missing(let path) where path==graphPath {
                // Absence is normal for older caches. A broken/invalid admission is never bypassed.
                guard store.runtimeBinding==binding else{return nil}
                bytes=try bundledGraph(mapID:index.1.sha256)
            }
            guard let bytes,store.runtimeBinding==binding else{return nil}
            let decoded=try BarvikhaRoadGraph(data:bytes,expectedMapID:index.1.sha256)
            return store.runtimeBinding==binding ? decoded : nil
        } catch { return nil }
    }
    func request(_ sample:BarvikhaRoadGate.Sample,token:Token,completion:@escaping (BarvikhaRoadDrawing?) -> Void) {
        queue.async { [self] in
            guard !token.cancelled else{return}
            if admission != sample.admission {
                graph=Self.load(sample.admission);admission=sample.admission
            }
            guard !token.cancelled else{return}
            let route=graph?.fastest(from:sample.origin,to:sample.destination,isCancelled:{token.cancelled})
            let result=route.flatMap{BarvikhaRoadDrawing($0,cancelled:{token.cancelled})}
            guard !token.cancelled else{return}
            DispatchQueue.main.async {if !token.cancelled{completion(result)}}
        }
    }
}
