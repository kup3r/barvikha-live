// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

/// Main-thread decision state; contains no UIKit, timers or network operations.
struct BarvikhaRoadGate {
    struct Sample: Equatable {
        let admission: UUID?
        let placeID: Int
        let destination: SIMD2<Float>
        let origin: SIMD2<Float>
        var valid: Bool {
            origin.x.isFinite && origin.y.isFinite && destination.x.isFinite && destination.y.isFinite
        }
        func sameTarget(_ other: Self) -> Bool {
            admission == other.admission && placeID == other.placeID && destination == other.destination
        }
        func movement(from other: Self) -> Float { hypot(origin.x-other.origin.x,origin.y-other.origin.y) }
    }
    struct Ticket { let id: UInt64; let sample: Sample }
    private(set) var last: Ticket?
    private var serial: UInt64 = 0
    private var submittedAt = -Double.infinity
    mutating func clear() { last=nil; submittedAt = -Double.infinity }
    mutating func submit(_ sample: Sample, now: Double) -> Ticket? {
        guard sample.valid, now.isFinite else {clear(); return nil}
        if let current=last?.sample, current.sameTarget(sample),
           now-submittedAt < 2 || sample.movement(from:current) < 20 { return nil }
        serial &+= 1; let next=Ticket(id:serial,sample:sample)
        last=next; submittedAt=now; return next
    }
    /// Read the live owner again before painting; the map timer alone is not a fence.
    func accepts(_ ticket: Ticket, live: Sample?) -> Bool {
        guard last?.id == ticket.id, let live, live.valid, live.sameTarget(ticket.sample) else { return false }
        return live.movement(from:ticket.sample) < 65
    }
}
