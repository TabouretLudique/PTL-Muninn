import AppKit
import SwiftUI

/// The raven's moments as films, for review: each made with the window's own screens and
/// the stage that plays them in the app, on a film clock, sixty pictures a second. Made-up
/// answers only: nothing is ejected, no drive or file is touched. `PTLMuninn --film <folder>`
/// with MUNINN_FILM_ONLY="raven" (all) or "raven07" (one); MUNINN_FILM_SIZE="small" draws
/// the smallest window.
extension Snapshots {
    static func ravenFilms(into out: URL, wanted: (String) -> Bool) {
        let pace = 60
        let small = ProcessInfo.processInfo.environment["MUNINN_FILM_SIZE"] == "small"
        let size = small ? RootView.least : RootView.usual
        let suffix = small ? "-small" : ""
        let language = L10n.shared.language == "en" ? "" : "-" + L10n.shared.language

        func sample(_ name: String) -> AppModel {
            (samples() + rest() + home()).first { $0.0 == name }!.1
        }
        /// Once, at the first picture at or after `at`.
        final class Once { var done = Set<String>() }
        let once = Once()
        /// A new stage on the film's clock, its dice fixed, Huginn's memory apart.
        func stage(seed: UInt64 = 7) -> RavenStage {
            let s = RavenStage()
            s.filmTime = 0
            s.dice = Dice(seed: seed)
            s.featherChance = 0
            let store = UserDefaults(suiteName: "muninn-film")!
            store.removePersistentDomain(forName: "muninn-film")
            s.ledger = DuetLedger(store: store)
            return s
        }
        func film(_ name: String, seconds: Double, _ frame: @escaping (Double) -> RootView) {
            // Each film's moments happen once in that film.
            once.done.removeAll()
            let file = out.appendingPathComponent(name + language + suffix + ".mp4")
            mp4(file, Int(seconds * Double(pace)), fps: pace, size: size) { i in frame(Double(i) / Double(pace)) }
        }
        func at(_ key: String, _ t: Double, _ time: Double, _ work: () -> Void) {
            if t >= time, !once.done.contains(key) {
                once.done.insert(key)
                work()
            }
        }
        func root(_ model: AppModel, _ s: RavenStage, still: Double? = nil, motion: Bool = true) -> RootView {
            RootView(model: model, still: still, fixed: size, stage: s, stillMotion: !motion)
        }
        /// What the window drew where the raven stands at rest, once laid out.
        func settle(_ model: AppModel, _ s: RavenStage) { _ = draw(root(model, s), wait: 0.05, size: size) }

        // 01: a card goes in; the raven leaves the card it waits on and becomes the raven
        // that flies round the card being read.
        if wanted("raven01") {
            let waiting = sample("08-no-card")
            let reading = model(.reading) { $0.readTotal = 1216 }
            let s = stage()
            film("01-reading-and-natural-flight", seconds: 6.2) { t in
                s.filmTime = t
                if t < 0.8 { return root(waiting, s) }
                at("in", t, 0.8) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                let since = s.act?.since ?? 0.8
                s.filmOrbitTime = t - since
                reading.readDone = Int(min(1216, (t - 0.8) * 240))
                return root(reading, s, still: (t - since) / OrbitPath.period)
            }
        }

        // 04, 05: the card is ejected from the done screen: the raven goes home into the logo.
        // 09, 10: the same with a feather coming loose as it takes off.
        func eject(_ name: String, feather: Bool, seconds: Double) {
            let done = sample("17-done")
            let after = model(.noCard) { $0.overview = overview(cull: 486) }
            let s = stage(seed: feather ? 5 : 7)
            s.featherChance = feather ? 1 : 0
            film(name, seconds: seconds) { t in
                s.filmTime = t
                if t < 0.7 { return root(done, s) }
                at(name, t, 0.7) {
                    s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: done.doneOutcome))
                }
                return root(after, s)
            }
        }
        if wanted("raven04") || wanted("raven05") {
            eject("04-ejection-and-return-to-rune", feather: false, seconds: 3.6)
        }
        if wanted("raven09") || wanted("raven10") {
            eject("09-golden-feather", feather: true, seconds: 4.6)
        }

        // 06: "Clear the rest" left nothing to sort: the guardian comes to the inbox.
        if wanted("raven06") {
            let inbox = sample("34-inbox-all-caught-up")
            let s = stage()
            film("06-inbox-landing", seconds: 3.4) { t in
                s.filmTime = t
                at("cleared", t, 0.4) { s.inboxCleared(caughtUp: true) }
                return root(inbox, s)
            }
        }

        // 07, 08: the end of a copy that leaves two checked copies: Huginn and Muninn.
        if wanted("raven07") || wanted("raven08") {
            let safe = sample("18-done-safe")
            let eligible = DuetCheck.eligible(runs: [safe.before, safe.result], safe: safe.safe)
            if !eligible { print("18-done-safe is not one Huginn would come for") }
            let ending = copyEnding(size)
            let s = stage()
            film("07-huginn-and-muninn", seconds: 4.4) { t in
                s.filmTime = t
                if t < 0.5 { return ending(t, s) }
                at("done", t, 0.5) {
                    s.screenChanged(from: .running, to: .done, .init(
                        spot: RavenSpot.lastSeen, duetEligible: eligible, outcome: safe.doneOutcome))
                }
                return root(safe, s)
            }
        }

        // 11: the mouse comes near the raven that waits: it looks, tilts its head, looks
        // the other way, and back to rest once the mouse goes.
        if wanted("raven11") {
            let waiting = sample("08-no-card")
            let s = stage()
            settle(waiting, s)
            let rest = s.restMuninn(s.seen, screen: .noCard)!.sprite.pose
            let head = Perches.head(rest, mirrored: false)
            let far = CGPoint(x: head.x + 190, y: head.y + 210)
            let left = CGPoint(x: head.x - 62, y: head.y - 14)
            let right = CGPoint(x: head.x + 58, y: head.y - 8)
            let away = CGPoint(x: head.x + 230, y: head.y + 180)
            func path(_ t: Double) -> CGPoint {
                let legs: [(Double, CGPoint)] = [(0, far), (0.5, far), (1.4, left), (3.0, left), (3.7, right),
                                                 (5.0, right), (5.8, away), (9, away)]
                for i in 1..<legs.count where t <= legs[i].0 {
                    let k = RavenPose.ease((t - legs[i - 1].0) / (legs[i].0 - legs[i - 1].0))
                    return Motion.mix(legs[i - 1].1, legs[i].1, k)
                }
                return away
            }
            film("11-curious-raven", seconds: 7.2) { t in
                s.filmTime = t
                let p = path(t)
                s.filmPointer = p
                s.filmCursor(hypot(p.x - head.x, p.y - head.y) <= 90 ? p : nil)
                return root(waiting, s)
            }
        }

        // 12: one click, a hop; a second, once round and back, and a tilt of the head.
        if wanted("raven12") {
            let waiting = sample("08-no-card")
            let s = stage()
            settle(waiting, s)
            let body = s.tapTarget(s.seen, screen: .noCard) ?? .zero
            let click = CGPoint(x: body.midX, y: body.midY)
            film("12-shy-raven", seconds: 5.4) { t in
                s.filmTime = t
                s.filmPointer = CGPoint(x: click.x + 30 * (1 - Motion.e(t, 0, 0.4)), y: click.y + 40 * (1 - Motion.e(t, 0, 0.4)))
                at("one", t, 0.5) { s.ravenTapped() }
                at("two", t, 1.5) { s.ravenTapped() }
                return root(waiting, s)
            }
        }

        // 13: nothing happens for a long while (here, at once): it looks round, blinks, fluffs,
        // tucks its head and sleeps. A card goes in: it wakes, stretches, and flies to it.
        if wanted("raven13") {
            let waiting = sample("08-no-card")
            let reading = model(.reading) { $0.readTotal = 1216 }
            let s = stage()
            film("13-sleeping-and-waking", seconds: 9.0) { t in
                s.filmTime = t
                at("doze", t, 0.3) { s.film(.doze) }
                at("asleep", t, 0.3 + PerchMoments.dozeLength) { s.filmEndMoment(asleep: true) }
                if t < 5.4 { return root(waiting, s) }
                at("in", t, 5.4) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                let since = s.act?.since ?? 5.4
                s.filmOrbitTime = t - since
                reading.readDone = Int(min(1216, (t - 5.4) * 240))
                return root(reading, s, still: (t - since) / OrbitPath.period)
            }
        }

        // 14: a new card's screen left a while: the raven looks down at the card, tilts its
        // head, blinks, and rests.
        if wanted("raven14") {
            let card = sample("10-card")
            let s = stage()
            film("14-impatient-raven", seconds: 4.2) { t in
                s.filmTime = t
                at("one", t, 0.5) { s.film(.glance) }
                at("two", t, 2.4) { s.film(.glance) }
                return root(card, s)
            }
        }

        // 15: a click on the logo's raven: the rune comes alive a moment and is the logo again.
        if wanted("raven15") {
            let waiting = sample("08-no-card")
            let s = stage()
            settle(waiting, s)
            let tile = s.seen.logo.map { LogoGeometry.tile(in: $0) } ?? .zero
            film("15-hidden-logo-interaction-full", seconds: 2.0) { t in
                s.filmTime = t
                s.filmPointer = CGPoint(x: tile.midX + 6, y: tile.midY + 4)
                at("click", t, 0.4) { s.logoTapped() }
                return root(waiting, s)
            }
        }

        // 16: Reduce Motion: what stays is the raven standing, and nothing flies or plays.
        if wanted("raven16") {
            let done = sample("17-done")
            let after = model(.noCard) { $0.overview = overview(cull: 486) }
            let inbox = sample("34-inbox-all-caught-up")
            let reading = model(.reading) { $0.readDone = 512; $0.readTotal = 1216 }
            let waiting = sample("08-no-card")
            let s = stage()
            s.setReduceMotion(true)
            film("16-reduced-motion-examples", seconds: 9.0) { t in
                s.filmTime = t
                switch t {
                case ..<1.6: return root(done, s, motion: false)
                case ..<3.2:
                    at("eject", t, 1.6) { s.screenChanged(from: .done, to: .noCard, .init(ejected: true)) }
                    return root(after, s, motion: false)
                case ..<5.2:
                    at("inbox", t, 3.2) { s.screenChanged(from: .noCard, to: .noCard, .init()) }
                    at("cleared", t, 3.9) { s.inboxCleared(caughtUp: true) }
                    return root(inbox, s, motion: false)
                case ..<7.0:
                    at("reading", t, 5.2) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                    return root(reading, s, still: 0.4, motion: false)
                default:
                    at("waiting", t, 7.0) { s.screenChanged(from: .reading, to: .noCard, .init()) }
                    return root(waiting, s, motion: false)
                }
            }
        }

        // The whole way: waiting, a card in, read, its screen, the import, two checked
        // copies (Huginn the first time), the eject, home into the logo.
        if wanted("raven-journey") {
            let waiting = sample("08-no-card")
            let reading = model(.reading) { $0.readTotal = 1216 }
            let card = sample("10-card-both-drives")
            let copying = model(.running) { $0.runIsOfPlan = true }
            let safe = sample("18-done-safe")
            let after = model(.noCard) { $0.overview = overview(cull: 486) }
            let flight = BarFlight()
            let s = stage()
            let cardIn = 0.9, cardShown = 3.5, copyStart = 5.0, copyLength = 5.5
            let done = copyStart + copyLength + 0.35, ejectAt = done + 4.2
            film("00-journey", seconds: ejectAt + 3.0) { t in
                s.filmTime = t
                if t < cardIn { return root(waiting, s) }
                if t < cardShown {
                    at("in", t, cardIn) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                    let since = s.act?.since ?? cardIn
                    s.filmOrbitTime = t - since
                    reading.readDone = Int(min(1216, (t - cardIn) * 480))
                    return root(reading, s, still: (t - since) / OrbitPath.period)
                }
                if t < copyStart {
                    at("card", t, cardShown) { s.screenChanged(from: .reading, to: .card, .init()) }
                    return root(card, s)
                }
                if t < done {
                    at("copy", t, copyStart) { s.screenChanged(from: .card, to: .running, .init()) }
                    let k = min(max((t - copyStart) / copyLength, 0), 1)
                    // The engine's words every 80 ms, as it sends them.
                    let said = (floor((t - copyStart) / 0.08) * 0.08) / copyLength
                    let x = min(max(said, 0), 1) * 0.995 + (k >= 1 ? 0.005 : 0)
                    let step = Int((t - copyStart) / 0.6) % 3
                    copying.progress = JSONValue.parse("""
                        {"phase": "\(["copy", "check", "name"][step])", "file": "DCIM/100MSDCF/A7V0\(8650 + Int(x * 517)).ARW",
                         "files_done": \(Int(x * 517)), "files_total": 517,
                         "bytes_done": \(Int(x * 11_001_827_488)), "bytes_total": 11001827488}
                        """)
                    return RootView(model: copying, still: t, fixed: size, filmFlight: flight, stage: s)
                }
                if t < ejectAt {
                    at("done", t, done) {
                        s.screenChanged(from: .running, to: .done, .init(
                            spot: RavenSpot.lastSeen, duetEligible: DuetCheck.eligible(runs: [safe.before, safe.result], safe: safe.safe),
                            outcome: safe.doneOutcome))
                    }
                    return root(safe, s)
                }
                at("eject", t, ejectAt) {
                    s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: safe.doneOutcome))
                }
                return root(after, s)
            }
        }
    }

    /// The last half second of a copy, ending on a full bar: the raven's last place is
    /// where a flight to the done screen starts.
    private static func copyEnding(_ size: CGSize) -> (Double, RavenStage) -> RootView {
        let ending = model(.running) { $0.runIsOfPlan = true }
        let total = 11_001_827_488.0
        return { t, s in
            let done = min(0.95 + t / 0.5 * 0.05, 1)
            ending.progress = JSONValue.parse("""
                {"phase": "copy", "file": "DCIM/100MSDCF/A7V0912\(Int(t * 20) % 10).ARW",
                 "files_done": \(Int(done * 517)), "files_total": 517,
                 "bytes_done": \(Int(done * total)), "bytes_total": \(Int(total))}
                """)
            return RootView(model: ending, still: 40 + t, fixed: size, stage: s)
        }
    }
}
