// Standalone executable: swiftc NativeBarvikhaRoadGraph.swift check_road_graph.swift -o check && ./check
// Synthetic geometry only. Nothing in this file supplies or implies a Barvikha road.
import Foundation

@main enum RoadGraphTests {
    typealias P = SIMD2<Float>
    typealias Link = (Int, Int, Double)
    struct Failure: Error { let reason: String }
    static let id = "SYNTHETIC-TEST-ONLY"
    static func file(_ points: [P], _ links: [Link], mapID: String = id,
                     version: Int = 1, nodeIDs: [Int]? = nil) throws -> Data {
        let nodes = points.enumerated().map { (i,p) in
            ["id": (nodeIDs?[i] ?? i) as Any, "x": p.x as Any, "y": p.y as Any]
        }
        let edges = links.map { ["from": $0.0 as Any,"to": $0.1 as Any,"seconds": $0.2 as Any] }
        return try JSONSerialization.data(withJSONObject: ["version":version,"mapID":mapID,"nodes":nodes,"edges":edges])
    }
    static func graph(_ p: [P], _ e: [Link]) throws -> BarvikhaRoadGraph {
        try BarvikhaRoadGraph(data: file(p,e), expectedMapID: id)
    }
    static func near(_ x: Double?, _ y: Double) -> Bool { x.map { abs($0 - y) < 0.00001 } ?? false }
    static func rejected(_ d: Data, _ expected: String = id) -> Bool {
        (try? BarvikhaRoadGraph(data:d, expectedMapID:expected)) == nil
    }
    static func main() throws {
        var checks = 0
        func check(_ value: Bool, _ label: String) throws {
            guard value else { throw Failure(reason: label) }
            checks += 1
        }
        let p = [P(0,0),P(100,0),P(100,50),P(0,50)]
        let fast = try graph(p,[(0,1,10),(0,3,1),(3,2,1),(2,1,1)])
        let r = fast.fastest(from:p[0],to:p[1],maxSnap:0)
        try check(r?.points == [p[0],p[3],p[2],p[1]],"longer detour follows all road bends")
        try check(near(r?.travelSeconds,3) && near(r?.roadMeters,200),"objective is time, not distance")
        try check(fast.fastest(from:p[1],to:p[0],maxSnap:0) == nil,"one-way endpoint has no return")

        let both = try graph(Array(p.prefix(2)), [(0,1,10),(1,0,25)])
        let go = both.fastest(from:P(20,3),to:P(75,-10),maxSnap:10)
        try check(go?.points == [P(20,0),P(75,0)],"off-road legs never drawn")
        try check(near(go?.roadMeters,55) && near(go?.travelSeconds,5.5),"fractional cost")
        try check(near(both.fastest(from:P(75,0),to:P(20,0))?.travelSeconds,13.75),"asymmetric reverse cost")
        try check(both.fastest(from:P(20,3),to:P(75,-10),maxSnap:9) == nil,"out-of-radius end rejected")
        try check(both.fastest(from:P(20,3),to:P(75,-10),maxSnap:2) == nil,"out-of-radius start rejected")
        try check(both.fastest(from:P(20,1),to:P(20,-1))?.points == [P(20,0)],"identical projections are zero-length road trip")
        try check(both.fastest(from:P(.nan,0),to:p[1]) == nil,"NaN position")
        try check(both.fastest(from:p[0],to:P(0,.infinity)) == nil,"infinite destination")
        try check(both.fastest(from:p[0],to:p[1],maxSnap:-1) == nil,"negative radius")
        try check(both.fastest(from:p[0],to:p[1],maxSnap:501) == nil,"excessive radius")
        try check(both.fastest(from:p[0],to:p[1],isCancelled:{ true }) == nil,"cancelled request")
        let one = try graph(Array(p.prefix(2)), [(0,1,10)])
        try check(one.fastest(from:P(80,1),to:P(20,1)) == nil,"no reverse traversal across same one-way edge")
        try check(near(one.fastest(from:p[0],to:P(20,0))?.travelSeconds,2),"endpoint-to-interior")
        try check(near(one.fastest(from:P(80,0),to:p[1])?.travelSeconds,2),"interior-to-endpoint")
        try check(one.fastest(from:p[1],to:P(20,0)) == nil,"illegal approach from downstream endpoint")
        let loop = try graph(p,[(0,1,10),(1,2,2),(2,3,3),(3,0,4)])
        let rl = loop.fastest(from:P(80,0),to:P(20,0),maxSnap:0)
        try check(rl?.points == [P(80,0),p[1],p[2],p[3],p[0],P(20,0)],"legal loop instead of reversing")
        try check(near(rl?.travelSeconds,13) && near(rl?.roadMeters,240),"partial edges + detour costs")
        // A same-segment forward path is legal but may be slower than leaving in reverse,
        // going around on faster roads, then entering in reverse.
        let shortcut = try graph(p,[(0,1,100),(1,0,1),(0,3,1),(3,2,1),(2,1,1)])
        let rs = shortcut.fastest(from:P(20,0),to:P(80,0),maxSnap:0)
        try check(near(rs?.travelSeconds,3.4) && rs?.points.count == 6,"same-edge shortcut must compete with network")
        let split = try graph([P(0,0),P(10,0),P(30,0),P(40,0)],[(0,1,1),(2,3,1)])
        try check(split.fastest(from:P(2,0),to:P(35,0)) == nil,"disconnected graph cannot invent direct leg")
        let overpass = try graph([P(-100,0),P(100,0),P(0,-100),P(0,100)],[(2,3,1),(0,1,1)])
        try check(overpass.fastest(from:P(-90,0),to:P(0,90),maxSnap:0) == nil,"crossing geometries without node IDs are not joined")
        try check(overpass.fastest(from:P(0,0),to:P(90,0),maxSnap:0) == nil,"XY-ambiguous overpass has no safely identified departure road")
        try check(overpass.fastest(from:P(0,-90),to:P(0,0),maxSnap:0) == nil,"XY-ambiguous overpass has no safely identified arrival road")
        let wideCrossing = try graph([P(-100,0),P(100,0),P(-29_994,-69_986),P(9_336,21_784)],[(0,1,1),(2,3,1)])
        try check(wideCrossing.fastest(from:P(0,0),to:P(90,0),maxSnap:0) == nil,"projection roundoff cannot hide crossing near origin")
        let stacked = try graph([P(0,0),P(100,0),P(0,0),P(100,0)],[(0,1,1),(2,3,1)])
        try check(stacked.fastest(from:P(0,0),to:P(90,0),maxSnap:0) == nil,"stacked road endpoints with different IDs are not junctions")
        let junction = try graph([P(0,0),P(100,0),P(0,100)],[(0,2,3),(0,1,2)])
        try check(near(junction.fastest(from:P(-2,-2),to:P(50,0),maxSnap:5)?.travelSeconds,1),"coincident projection onto a true junction is legal")
        let parallel = try graph([P(0,1),P(100,1),P(0,-1),P(100,-1)],[(2,3,6),(0,1,2)])
        try check(near(parallel.fastest(from:P(20,0),to:P(80,1),maxSnap:1)?.travelSeconds,1.2),"equidistant distinct projections use stable tie-break")
        let f = try file(Array(p.prefix(2)),[(0,1,2)])
        try check(rejected(f,"WRONG-MAP"),"mismatched map rejected")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,2)],version:2)),"version rejected")
        try check(rejected(Data([0x7b])),"truncated JSON rejected")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,2)],mapID:" ")," "),"blank map identity")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,2)],nodeIDs:[0,0])),"duplicate node")
        try check(rejected(try file(Array(p.prefix(2)),[(0,42,2)])),"missing endpoint")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,2),(0,1,2)])),"duplicate directed pair")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,0)])),"zero time")
        try check(rejected(try file(Array(p.prefix(2)),[(0,1,-1)])),"negative time")
        try check(rejected(try file(Array(p.prefix(2)),[(0,0,1)])),"self-loop")
        try check(rejected(try file([p[0],p[0]],[(0,1,1)])),"zero-length edge")
        try check(rejected(try file([P(100001,0),p[0]],[(0,1,1)])),"out-of-domain coordinate")
        try check(rejected(try file([],[])),"empty graph")
        try check(rejected(Data(repeating:0,count:BarvikhaRoadGraph.maxFileBytes + 1)),"bounded input before decode")
        let sparse = try BarvikhaRoadGraph(data:file([p[0],p[1]],[(200,17,2)],nodeIDs:[200,17]),expectedMapID:id)
        try check(near(sparse.fastest(from:p[0],to:p[1],maxSnap:0)?.travelSeconds,2),"noncontiguous unordered IDs")

        // Independent all-pairs oracle on 10 synthetic directed graphs. A convex
        // polygon makes each origin/destination vertex the unique geometric point.
        let poly = [P(0,10),P(6,8),P(10,0),P(6,-8),P(0,-10),P(-6,-8),P(-10,0),P(-6,8)]
        var state: UInt64 = 42
        func next(_ max: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 32) % UInt64(max))
        }
        for _ in 0..<10 {
            let n = poly.count
            var links: [Link] = [], costs = Array(repeating:Array(repeating:Double.infinity,count:n),count:n)
            for i in 0..<n {
                costs[i][i] = 0
                for j in 0..<n where j != i {
                    if j == (i+1) % n || next(4) == 0 {
                        let sec = Double(1 + next(70))
                        links.append((i,j,sec)); costs[i][j] = sec
                    }
                }
            }
            for k in 0..<n { for i in 0..<n { for j in 0..<n {
                costs[i][j] = min(costs[i][j],costs[i][k] + costs[k][j])
            }}}
            let g = try graph(poly,links)
            for i in 0..<n { for j in 0..<n {
                try check(near(g.fastest(from:poly[i],to:poly[j],maxSnap:0)?.travelSeconds,costs[i][j]),"all pairs oracle: \(i) to \(j)")
            }}
        }
        print("road graph: \(checks) checks passed; synthetic roads only")
    }
}
