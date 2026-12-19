import Foundation

/// All geometry is real road geometry in map-world XY metres, not screen pixels.
/// The line starts and ends on the road. No off-road leg is invented.
struct BarvikhaRoadRoute: Sendable {
    let points: [SIMD2<Float>]
    let travelSeconds: Double
    let roadMeters: Double
}

/// Immutable and safe to share between background route requests.
/// Version 1 stores directed straight segments. Curves need intermediate nodes.
/// Times are static, authoritative travel seconds, not straight-line distances.
struct BarvikhaRoadGraph: Sendable {
    static let maxFileBytes = 16 * 1024 * 1024
    static let maxNodeCount = 75_000
    static let maxEdgeCount = 180_000
    private static let maxWorldCoordinate: Float = 100_000

    enum LoadError: Error {
        case size, version, map, invalidNode, invalidEdge
    }
    private struct Node: Decodable { let id: Int; let x, y: Float }
    private struct Edge: Decodable { let from, to: Int; let seconds: Double }
    private struct File: Decodable {
        enum Keys: String, CodingKey { case version, mapID, nodes, edges }
        let mapID: String
        let nodes: [Node]
        let edges: [Edge]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            guard try c.decode(Int.self, forKey: .version) == 1 else { throw LoadError.version }
            mapID = try c.decode(String.self, forKey: .mapID)
            func bounded<T: Decodable>(_ key: Keys, _ limit: Int, _: T.Type) throws -> [T] {
                var a = try c.nestedUnkeyedContainer(forKey: key)
                guard a.count.map({ $0 <= limit }) ?? true else { throw LoadError.size }
                var rows: [T] = []
                rows.reserveCapacity(a.count ?? 0)
                while !a.isAtEnd {
                    guard rows.count < limit else { throw LoadError.size }
                    rows.append(try a.decode(T.self))
                }
                return rows
            }
            nodes = try bounded(.nodes, BarvikhaRoadGraph.maxNodeCount, Node.self)
            edges = try bounded(.edges, BarvikhaRoadGraph.maxEdgeCount, Edge.self)
        }
    }

    private struct Arc: Sendable { let to: Int; let seconds: Double }
    // Each physical segment has at most two arcs. Different layers that cross
    // in XY must use distinct node IDs and do not become connected by geometry.
    private struct Pair: Hashable, Sendable {
        let a, b: Int
        init(_ x: Int, _ y: Int) { a = min(x, y); b = max(x, y) }
    }
    private struct Segment: Sendable {
        let a, b: Int // dense indices; ordered by external ID
        var forward, reverse: Double?
    }
    private let xy: [SIMD2<Double>]
    private let ids: [Int]
    private let arcs: [[Arc]]
    private let segments: [Segment]

    init(data: Data, expectedMapID: String) throws {
        guard !data.isEmpty, data.count <= Self.maxFileBytes else { throw LoadError.size }
        guard !expectedMapID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              expectedMapID.utf8.count <= 256 else { throw LoadError.map }
        let f = try JSONDecoder().decode(File.self, from: data)
        guard f.mapID.utf8.elementsEqual(expectedMapID.utf8) else { throw LoadError.map }
        guard f.nodes.count >= 2, !f.edges.isEmpty else { throw LoadError.size }

        var index: [Int: Int] = [:]
        index.reserveCapacity(f.nodes.count)
        var positions: [SIMD2<Double>] = []
        positions.reserveCapacity(f.nodes.count)
        for n in f.nodes {
            guard n.id >= 0, n.id <= Int(Int32.max),
                  n.x.isFinite, n.y.isFinite,
                  abs(n.x) <= Self.maxWorldCoordinate, abs(n.y) <= Self.maxWorldCoordinate,
                  index.updateValue(positions.count, forKey: n.id) == nil else { throw LoadError.invalidNode }
            positions.append(SIMD2(Double(n.x), Double(n.y)))
        }
        var outgoing = Array(repeating: [Arc](), count: positions.count)
        var segmentIndex: [Pair: Int] = [:]
        var roads: [Segment] = []
        for e in f.edges {
            guard let from = index[e.from], let to = index[e.to], from != to,
                  positions[from] != positions[to], e.seconds.isFinite, e.seconds >= 0.000001,
                  e.seconds <= 86_400 else { throw LoadError.invalidEdge }
            let p = Pair(e.from, e.to)
            let i: Int
            if let known = segmentIndex[p] {
                i = known
            } else {
                i = roads.count
                segmentIndex[p] = i
                let ascending = e.from == p.a
                roads.append(Segment(a: ascending ? from : to, b: ascending ? to : from,
                                     forward: nil, reverse: nil))
            }
            if e.from == p.a {
                guard roads[i].forward == nil else { throw LoadError.invalidEdge }
                roads[i].forward = e.seconds
            } else {
                guard roads[i].reverse == nil else { throw LoadError.invalidEdge }
                roads[i].reverse = e.seconds
            }
            outgoing[from].append(Arc(to: to, seconds: e.seconds))
        }
        xy = positions
        ids = f.nodes.map(\.id)
        arcs = outgoing
        segments = roads
    }

    private struct Snap {
        let seg: Int
        let t: Double     // fraction in Segment.a -> Segment.b order
        let xy: SIMD2<Double>
    }

    private func project(_ pos: SIMD2<Double>, onto i: Int) -> Snap {
        let s = segments[i], a = xy[s.a], b = xy[s.b], d = b - a, ap = pos - a
        let t = min(1, max(0, (ap.x*d.x + ap.y*d.y) / (d.x*d.x + d.y*d.y)))
        return Snap(seg: i, t: t, xy: t == 1 ? b : a + d*t)
    }

    private func endpoint(of snap: Snap) -> Int? {
        let s = segments[snap.seg]
        if snap.t == 0 { return s.a }
        if snap.t == 1 { return s.b }
        return nil
    }

    // Two bounded XY scans: find the nearest projection, then disambiguate only
    // coincident projections. Equal distances to *different* locations are not
    // ambiguous road levels; their tie still uses stable external endpoint IDs.
    private func snap(_ raw: SIMD2<Float>, radius: Double, cancelled: () -> Bool) -> Snap? {
        guard raw.x.isFinite, raw.y.isFinite else { return nil }
        let pos = SIMD2(Double(raw.x), Double(raw.y))
        var minD2 = radius * radius
        var hit: Snap?
        for (i, s) in segments.enumerated() {
            if i & 255 == 0, cancelled() { return nil }
            let a = xy[s.a], b = xy[s.b]
            // Skip candidates outside the search envelope.
            if pos.x + radius < min(a.x, b.x) || pos.x - radius > max(a.x, b.x) ||
               pos.y + radius < min(a.y, b.y) || pos.y - radius > max(a.y, b.y) { continue }
            let candidate = project(pos, onto: i)
            let delta = pos - candidate.xy, d2 = delta.x*delta.x + delta.y*delta.y
            guard d2 <= minD2 else { continue }
            if let old = hit, d2 == minD2 {
                let prior = segments[old.seg]
                if (ids[prior.a], ids[prior.b]) <= (ids[s.a], ids[s.b]) { continue }
            }
            minD2 = d2
            hit = candidate
        }
        guard let hit else { return nil }
        // Projecting the same XY via two different edge vectors can differ by
        // a few Double roundoff bits. At world limits this is <10^-9 metres;
        // unlike the snap radius it cannot conflate neighboring carriageways.
        let roundoffScale = 32 * Double.ulpOfOne
        let broadTolerance = roundoffScale * Double(Self.maxWorldCoordinate)
        let chosen = segments[hit.seg], p = hit.xy
        let u = xy[chosen.a], v = xy[chosen.b]
        let chosenScale = max(1, abs(u.x), abs(u.y), abs(v.x), abs(v.y))
        let sharedEndpoint = endpoint(of: hit)
        for (i, road) in segments.enumerated() where i != hit.seg {
            if i & 255 == 0, cancelled() { return nil }
            let a = xy[road.a], b = xy[road.b]
            if p.x + broadTolerance < min(a.x, b.x) || p.x - broadTolerance > max(a.x, b.x) ||
               p.y + broadTolerance < min(a.y, b.y) || p.y - broadTolerance > max(a.y, b.y) { continue }
            let other = project(pos, onto: i)
            // Roundoff scales with the input vertices (which may be far from
            // the origin even where the two projected positions are at zero).
            let tolerance = roundoffScale * max(chosenScale, abs(a.x), abs(a.y), abs(b.x), abs(b.y))
            guard abs(other.xy.x - p.x) <= tolerance, abs(other.xy.y - p.y) <= tolerance else { continue }
            guard let sharedEndpoint, endpoint(of: other) == sharedEndpoint else { return nil }
        }
        return hit
    }

    private struct Step {
        let n: Int
        let cost: Double
    }
    private func legs(_ s: Snap, depart: Bool) -> [Step] {
        let e = segments[s.seg]
        if s.t == 0 { return [Step(n: e.a, cost: 0)] }
        if s.t == 1 { return [Step(n: e.b, cost: 0)] }
        var options: [Step] = []
        if let seconds = depart ? e.reverse : e.forward {
            options.append(Step(n: e.a, cost: seconds * s.t))
        }
        if let seconds = depart ? e.forward : e.reverse {
            options.append(Step(n: e.b, cost: seconds * (1-s.t)))
        }
        return options
    }

    private struct Heap {
        var a: [Step] = []
        mutating func push(_ x: Step) {
            a.append(x)
            var i = a.count - 1
            while i > 0 {
                let p = (i - 1) / 2
                guard a[p].cost > x.cost else { break }
                a[i] = a[p]; i = p
            }
            a[i] = x
        }
        mutating func pop() -> Step? {
            guard let first = a.first else { return nil }
            let last = a.removeLast()
            guard !a.isEmpty else { return first }
            var i = 0
            while i * 2 + 1 < a.count {
                var j = i * 2 + 1
                if j + 1 < a.count, a[j+1].cost < a[j].cost { j += 1 }
                guard a[j].cost < last.cost else { break }
                a[i] = a[j]; i = j
            }
            a[i] = last
            return first
        }
    }

    /// Dijkstra in seconds, with virtual origin and destination on projected road
    /// segments. Directions constrain the partial first/last edge, too. Cancelling,
    /// exceeding the snap radius, or finding no connected path returns nil.
    func fastest(from: SIMD2<Float>, to: SIMD2<Float>, maxSnap: Float = 60,
                 isCancelled: () -> Bool = { false }) -> BarvikhaRoadRoute? {
        guard maxSnap.isFinite, maxSnap >= 0, maxSnap <= 500,
              let start = snap(from, radius: Double(maxSnap), cancelled: isCancelled),
              let end = snap(to, radius: Double(maxSnap), cancelled: isCancelled) else { return nil }
        let exits = legs(end, depart: false)
        var best = Double.infinity, endNode: Int?
        // A direct *road segment* candidate can itself lose to a faster detour.
        if start.seg == end.seg {
            let diff = end.t - start.t
            if diff == 0 { best = 0 }
            else if let s = diff > 0 ? segments[start.seg].forward : segments[start.seg].reverse {
                best = abs(diff) * s
            }
        }
        var d = Array(repeating: Double.infinity, count: xy.count)
        var pred = Array(repeating: -1, count: xy.count)
        var heap = Heap()
        for s in legs(start, depart: true) { d[s.n] = s.cost; heap.push(s) }
        var pops = 0
        while let v = heap.pop() {
            if pops & 255 == 0, isCancelled() { return nil }
            pops += 1
            if v.cost >= best { break }
            if v.cost != d[v.n] { continue }
            for e in exits where e.n == v.n {
                let total = v.cost + e.cost
                if total < best { best = total; endNode = v.n }
            }
            if v.cost >= best { continue }
            for (k, a) in arcs[v.n].enumerated() {
                if k & 1023 == 1023, isCancelled() { return nil }
                let next = v.cost + a.seconds
                if next < d[a.to], next < best {
                    pred[a.to] = v.n; d[a.to] = next
                    heap.push(Step(n: a.to, cost: next))
                }
            }
        }
        guard best.isFinite, !isCancelled() else { return nil }
        var reversePath: [Int] = []
        if var n = endNode {
            while n >= 0 {
                if reversePath.count & 1023 == 0, isCancelled() { return nil }
                guard reversePath.count < xy.count else { return nil }
                reversePath.append(n); n = pred[n]
            }
        }
        var points: [SIMD2<Float>] = []
        var metres = 0.0, prior: SIMD2<Double>?
        func append(_ p: SIMD2<Double>) {
            if let q = prior {
                if q == p { return }
                metres += hypot(p.x - q.x, p.y - q.y)
            }
            let f = SIMD2(Float(p.x), Float(p.y))
            if points.last != f { points.append(f) }
            prior = p
        }
        append(start.xy)
        for n in reversePath.reversed() { append(xy[n]) }
        append(end.xy)
        return BarvikhaRoadRoute(points: points, travelSeconds: best, roadMeters: metres)
    }
}
