// Compile with NativeBarvikhaRoadGate.swift and NativeBarvikhaRoadGraph.swift.
import Foundation

@main struct RoadMapChecks {
    static func main() throws {
        let id=UUID(), next=UUID()
        func input(_ x:Float=0,_ goal:Int=8,_ generation:UUID?=id,_ y:Float=100)->BarvikhaRoadGate.Sample{
            .init(admission:generation,placeID:goal,destination:SIMD2(100,y),origin:SIMD2(x,0))
        }
        var gate=BarvikhaRoadGate()
        let first=gate.submit(input(),now:0)!
        precondition(gate.accepts(first,live:input()))
        precondition(gate.submit(input(25),now:1)==nil)
        precondition(gate.submit(input(8),now:3)==nil)
        precondition(!gate.accepts(first,live:nil) && !gate.accepts(first,live:input(70)))
        let second=gate.submit(input(25),now:3)!
        precondition(!gate.accepts(first,live:input()))
        precondition(gate.accepts(second,live:input(26)))
        precondition(!gate.accepts(second,live:input(26,8,next)))
        precondition(!gate.accepts(second,live:input(26,8,nil))) // admission revoked in-place
        let newCache=gate.submit(input(26,8,next),now:3.1)!
        precondition(!gate.accepts(newCache,live:input(26,8,next,104)))
        precondition(gate.submit(input(26,8,next,104),now:3.2) != nil)
        precondition(gate.submit(input(26,9,next,104),now:3.3) != nil)
        gate.clear()
        precondition(!gate.accepts(newCache,live:input(26,8,next)))
        precondition(gate.submit(input(.nan),now:4)==nil)
        precondition(gate.submit(input(),now:4) != nil)
        // Test road centreline geometry, not distance between the two screen pins.
        let raw=#"{"version":1,"mapID":"test","nodes":[{"id":1,"x":0,"y":0},{"id":2,"x":0,"y":100},{"id":3,"x":100,"y":100}],"edges":[{"from":1,"to":2,"seconds":9},{"from":2,"to":3,"seconds":4}]}"#
        let graph=try BarvikhaRoadGraph(data:Data(raw.utf8),expectedMapID:"test")
        let route=graph.fastest(from:SIMD2(-3,1),to:SIMD2(101,104))!
        precondition(route.points.count==3 && route.points[1]==SIMD2(0,100))
        precondition(route.points.first==SIMD2(0,1) && route.points.last==SIMD2(100,100))
        precondition(route.roadMeters==199)
        print("PASS: acknowledged route epochs, movement throttle, teleport, invalidation, rebind, curved road polyline; synthetic inputs only")
    }
}
