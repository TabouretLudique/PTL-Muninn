import AppKit
import SwiftUI

/// The raven's moments as films, for review: each made with the window's own screens and
/// the stage that plays them in the app, on a film clock, sixty pictures a second. Made-up
/// answers only: nothing is ejected, no drive or file is touched. `PTLMuninn --film <folder>`
/// with MUNINN_FILM_ONLY="raven" (all) or "raven07" (one); MUNINN_FILM_SIZE="small" draws
/// the smallest window.
extension Snapshots {
    static func ravenFilms(into out: URL, wanted: (String) -> Bool) {
        // MUNINN_FILM_FPS=30 for a long film in the smallest window: one process can draw only
        // so many windows, and there every window lays out each size of the card's page.
        let pace = Int(ProcessInfo.processInfo.environment["MUNINN_FILM_FPS"] ?? "") ?? 60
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
        @discardableResult
        func film(_ name: String, seconds: Double, _ frame: @escaping (Double) -> RootView) -> URL? {
            // Each film's moments happen once in that film.
            once.done.removeAll()
            let file = out.appendingPathComponent(name + language + suffix + ".mp4")
            mp4(file, Int(seconds * Double(pace)), fps: pace, size: size) { i in frame(Double(i) / Double(pace)) }
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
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
                at("cleared", t, 0.4) { s.filmCleared(finished: true, hid: false) }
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

        // 12: one click, a hop; a second, a farther hop the same way.
        if wanted("raven12") {
            let waiting = sample("08-no-card")
            let s = stage()
            settle(waiting, s)
            let rest = s.restMuninn(s.seen, screen: .noCard)!.sprite
            let body = Perches.body(rest.pose, mirrored: rest.mirrored)
            let click = CGPoint(x: body.maxX - 3, y: body.midY)
            film("12-two-clicks-two-hops", seconds: 5.0) { t in
                s.filmTime = t
                s.filmPointer = CGPoint(x: click.x + 30 * (1 - Motion.e(t, 0, 0.4)), y: click.y + 40 * (1 - Motion.e(t, 0, 0.4)))
                at("one", t, 0.5) { s.filmTap(at: click) }
                at("two", t, 1.5) { s.filmTap(at: click) }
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

        // 15: a click on the logo's raven, with no raven on the screen: the rune comes alive a
        // moment and is the logo again.
        if wanted("raven15") {
            let waiting = sample("02-setup-drives")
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
                    at("cleared", t, 3.9) { s.filmCleared(finished: true, hid: false) }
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

        // ---- the perches: the card with nothing new, the inbox, the logo between them ----------

        /// What the raven would do by itself by now (out of the logo, a look, sleep), done.
        func auto(_ s: RavenStage, _ t: Double) {
            if let next = s.nextWake(), t >= next.at { s.filmWake() }
        }
        /// A click on the raven's body, on its right (it hops left) or its left. Where it
        /// stands now: in a film the window takes no click (`tapTarget`).
        func click(_ s: RavenStage, _ screen: AppModel.Screen, right: Bool = true) {
            guard let rest = s.restMuninn(s.seen, screen: screen) else { return }
            let body = Perches.body(rest.sprite.pose, mirrored: rest.sprite.mirrored)
            s.filmTap(at: CGPoint(x: right ? body.maxX - 3 : body.minX + 3, y: body.midY))
        }
        /// Out of the done screen as a real eject sends it, then what the window shows after.
        func ejectFromDone(_ s: RavenStage, _ done: AppModel) {
            s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: done.doneOutcome))
        }
        let project = sample("48-home-projects").overview["projects"].array[0]
        let inboxPhotos = model(.noCard) { $0.overview = overview(cull: 486) }

        // 17: a card with nothing new on it: from the flight round the card being read onto the
        // card, then a look at it (he knows it), the mouse near, a look down, a hop.
        if wanted("raven17") {
            let reading = model(.reading) { $0.readTotal = 1216 }
            let known = sample("22-card-nothing-new")
            let s = stage()
            let shown = 2.2
            var head = CGPoint.zero
            film("17-nothing-new-perched", seconds: 14.5) { t in
                s.filmTime = t
                if t < shown {
                    at("in", t, 0) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                    s.filmOrbitTime = t + 1.0
                    reading.readDone = Int(min(1216, t * 600))
                    return root(reading, s, still: (t + 1.0) / OrbitPath.period)
                }
                at("card", t, shown) { s.screenChanged(from: .reading, to: .card, .init()) }
                auto(s, t)
                at("head", t, 6.5) {
                    if let rest = s.restMuninn(s.seen, screen: .card) { head = Perches.head(rest.sprite.pose, mirrored: rest.sprite.mirrored) }
                }
                if t >= 6.6, t < 9.2 {
                    let k = Motion.e(t, 6.6, 0.8) - Motion.e(t, 8.4, 0.8)
                    let p = CGPoint(x: head.x + 40 + 150 * (1 - k), y: head.y + 14 + 160 * (1 - k))
                    s.filmPointer = p
                    s.filmCursor(k > 0.2 ? p : nil)
                } else if t >= 9.2 {
                    s.filmCursor(nil)
                }
                at("glance", t, 10.0) { s.film(.glance) }
                at("hop", t, 12.6) { click(s, .card) }
                return root(known, s)
            }
        }

        // 18: ejected from the card with nothing new: home into the logo, where he rests.
        if wanted("raven18") {
            let known = sample("22-card-nothing-new")
            let s = stage()
            film("18-eject-from-nothing-new", seconds: 5.0) { t in
                s.filmTime = t
                if t < 0.8 { return root(known, s) }
                at("eject", t, 0.8) { s.screenChanged(from: .card, to: .noCard, .init(ejected: true)) }
                auto(s, t)
                return root(inboxPhotos, s)
            }
        }

        // 19: the inbox with work waiting: he already stands on it. A look into it, a tilt and
        // a blink, the mouse near, a hop; much later asleep, and a click wakes him.
        if wanted("raven19") {
            // In the smallest window the long home has no room above its tile: he stays in the
            // logo there. The shorter one has room.
            var inbox = sample("48-home-projects")
            var s = stage()
            settle(inbox, s)
            if s.restMuninn(s.seen, screen: .noCard) == nil {
                inbox = sample("31-inbox-to-cull")
                s = stage()
                settle(inbox, s)
            }
            let rest = s.restMuninn(s.seen, screen: .noCard)?.sprite ?? RavenSprite.facing(RavenPose(), mirrored: false)
            let head = Perches.head(rest.pose, mirrored: rest.mirrored)
            film("19-inbox-perched", seconds: 17.0) { t in
                s.filmTime = t
                at("peer", t, 1.0) { s.film(.peer) }
                at("muse", t, 3.4) { s.film(.muse) }
                if t >= 5.0, t < 8.0 {
                    let k = Motion.e(t, 5.0, 0.8) - Motion.e(t, 7.2, 0.8)
                    let p = CGPoint(x: head.x - 46 - 140 * (1 - k), y: head.y + 10 + 150 * (1 - k))
                    s.filmPointer = p
                    s.filmCursor(k > 0.2 ? p : nil)
                } else if t >= 8.0 {
                    s.filmCursor(nil)
                }
                at("hop", t, 9.0) { click(s, .noCard, right: false) }
                at("doze", t, 11.0) { s.film(.doze) }
                at("asleep", t, 11.0 + PerchMoments.dozeLength) { s.filmEndMoment(asleep: true) }
                at("wake", t, 14.6) { click(s, .noCard) }
                return root(inbox, s)
            }
        }

        // 20, 21: the whole return after an eject: the flight home, the rest in the logo, out of
        // it to the screen's perch. To the inbox with photos waiting (20), with projects only
        // (20p), all caught up (20c), to the card that waits (21).
        func returnFilm(_ name: String, to after: AppModel) {
            let done = sample("17-done")
            let s = stage()
            settle(done, s)
            film(name, seconds: 9.8) { t in
                s.filmTime = t
                if t < 0.7 { return root(done, s) }
                at("eject", t, 0.7) { ejectFromDone(s, done) }
                auto(s, t)
                return root(after, s)
            }
        }
        if wanted("raven20") { returnFilm("20-eject-rest-and-fly-to-inbox", to: inboxPhotos) }
        if wanted("raven20p") {
            returnFilm("20p-eject-rest-and-fly-to-projects", to: model(.noCard) {
                $0.overview = overview(cull: 0, projects: [project])
            })
        }
        if wanted("raven20c") { returnFilm("20c-eject-rest-and-fly-to-all-caught-up", to: sample("34-inbox-all-caught-up")) }
        if wanted("raven21") { returnFilm("21-eject-rest-and-fly-to-waiting-card", to: sample("08-no-card")) }

        // 22: resting in the logo, the logo clicked: out at once, and not a second time later.
        if wanted("raven22") {
            let done = sample("17-done")
            let s = stage()
            settle(done, s)
            let tile = LogoGeometry.tile(in: s.seen.logo ?? .zero)
            film("22-logo-click-calls-him-out", seconds: 9.0) { t in
                s.filmTime = t
                s.filmPointer = CGPoint(x: tile.midX + 6, y: tile.midY + 4)
                if t < 0.7 { return root(done, s) }
                at("eject", t, 0.7) { ejectFromDone(s, done) }
                at("click", t, 3.7) { s.filmLogoTap() }
                auto(s, t)
                return root(inboxPhotos, s)
            }
        }

        // 23: clicks: a hop each, farther each time, to the edge of the card; a look over it,
        // and round the card to its other side. 23i: the same on the inbox, a narrower perch.
        func hopsFilm(_ name: String, _ shown: AppModel, seconds: Double, crop: Bool = false) {
            let s = stage(seed: 11)
            settle(shown, s)
            var clicks = [Double]()
            var c = 0.6
            while c < seconds - 4 { clicks.append(c); c += 0.95 }
            let card = s.seen.waiting ?? s.seen.inbox ?? .zero
            let made = film(name, seconds: seconds) { t in
                s.filmTime = t
                for (i, at0) in clicks.enumerated() {
                    at("click\(i)", t, at0) { if s.act == nil { click(s, .noCard) } }
                }
                return root(shown, s)
            }
            if crop, let made { closeUp(made, around: card.insetBy(dx: -78, dy: -70).offsetBy(dx: 0, dy: 20), size: size) }
        }
        if wanted("raven23") || wanted("raven24") {
            hopsFilm("23-hops-and-edge-flight", sample("08-no-card"), seconds: 11.0, crop: true)
        }
        if wanted("raven23i") { hopsFilm("23i-hops-on-the-inbox", sample("31-inbox-to-cull"), seconds: 9.0) }

        // 25: "Hide for now" on one project, more left to do: he nods. Undo: nothing, he rests.
        if wanted("raven25") {
            let before = sample("48-home-projects")
            let after = sample("48-home-project-done")
            let s = stage()
            settle(before, s)
            film("25-hide-project-nod", seconds: 5.0) { t in
                s.filmTime = t
                if t < 1.0 { return root(before, s) }
                // Told once the new list is laid out, as the window tells it.
                at("hide", t, 1.02) { s.filmCleared(finished: false, hid: true) }
                if t < 3.4 { return root(after, s) }
                return root(before, s)
            }
        }

        // 26: only projects, no inbox ever sorted: hiding the last one ends the work. The guardian.
        if wanted("raven26") {
            let before = model(.noCard) { $0.overview = overview(cull: 0, projects: [project]) }
            let after = model(.noCard) {
                $0.overview = overview(cull: 0)
                $0.doneProject = project
            }
            let s = stage()
            settle(before, s)
            film("26-hide-last-project-guardian", seconds: 6.0) { t in
                s.filmTime = t
                if t < 1.0 { return root(before, s) }
                at("hide", t, 1.02) { s.filmCleared(finished: after.overview.homeClear, hid: true) }
                return root(after, s)
            }
        }

        // 27: "Clear the rest" from the inbox where he stands: its question, back home, the
        // guardian once round from where he stands, and he stays.
        if wanted("raven27") {
            let before = model(.noCard) { $0.overview = overview(cull: 480, kept: 6) }
            let asking = sample("33-clear-the-rest")
            let after = sample("34-inbox-all-caught-up")
            let s = stage()
            settle(before, s)
            film("27-clear-inbox-guardian", seconds: 8.0) { t in
                s.filmTime = t
                if t < 1.0 { return root(before, s) }
                if t < 2.4 {
                    at("ask", t, 1.0) { s.screenChanged(from: .noCard, to: .clear, .init()) }
                    return root(asking, s)
                }
                at("home", t, 2.4) { s.screenChanged(from: .clear, to: .noCard, .init()) }
                at("cleared", t, 2.6) { s.filmCleared(finished: after.overview.homeClear, hid: false) }
                return root(after, s)
            }
        }

        // 28: a card goes in while he rests in the logo: from the logo to the card being read.
        if wanted("raven28") {
            let done = sample("17-done")
            let reading = model(.reading) { $0.readTotal = 1216 }
            let s = stage()
            settle(done, s)
            let cardIn = 4.0
            film("28-card-while-in-logo", seconds: 7.4) { t in
                s.filmTime = t
                if t < 0.7 { return root(done, s) }
                at("eject", t, 0.7) { ejectFromDone(s, done) }
                if t < cardIn { auto(s, t); return root(inboxPhotos, s) }
                at("in", t, cardIn) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                let since = s.act?.since ?? cardIn
                s.filmOrbitTime = t - since
                reading.readDone = Int(min(1216, (t - cardIn) * 240))
                return root(reading, s, still: (t - since) / OrbitPath.period)
            }
        }

        // 29: a card goes in while he stands on the inbox: off the inbox to the card being read.
        if wanted("raven29") {
            let inbox = sample("31-inbox-to-cull")
            let reading = model(.reading) { $0.readTotal = 1216 }
            let s = stage()
            settle(inbox, s)
            film("29-card-while-on-inbox", seconds: 4.6) { t in
                s.filmTime = t
                if t < 0.8 { return root(inbox, s) }
                at("in", t, 0.8) { s.screenChanged(from: .noCard, to: .reading, .init()) }
                let since = s.act?.since ?? 0.8
                s.filmOrbitTime = t - since
                reading.readDone = Int(min(1216, (t - 0.8) * 240))
                return root(reading, s, still: (t - since) / OrbitPath.period)
            }
        }

        // 30: the whole of it: an import done, the eject, home, the rest, out to the inbox, hops
        // and round the inbox, a project hidden (a nod), the rest cleared, the guardian.
        if wanted("raven30") {
            let safe = sample("18-done-safe")
            let ending = copyEnding(size)
            let waits = model(.noCard) { $0.overview = overview(cull: 480, kept: 6, projects: [project]) }
            let hidden = model(.noCard) {
                $0.overview = overview(cull: 480, kept: 6)
                $0.doneProject = project
            }
            let asking = sample("33-clear-the-rest")
            let after = sample("34-inbox-all-caught-up")
            let s = stage(seed: 11)
            let done = 0.5, eject = 3.6, firstClick = 12.6, hide = 19.4, ask = 21.4, home = 22.8
            film("30-perches-journey", seconds: 28.5) { t in
                s.filmTime = t
                if t < done { return ending(t, s) }
                if t < eject {
                    at("done", t, done) {
                        s.screenChanged(from: .running, to: .done, .init(
                            spot: RavenSpot.lastSeen, duetEligible: false, outcome: safe.doneOutcome))
                    }
                    return root(safe, s)
                }
                at("eject", t, eject) { ejectFromDone(s, safe) }
                if t < hide {
                    auto(s, t)
                    var c = firstClick
                    var i = 0
                    while c < hide - 3.4 {
                        at("click\(i)", t, c) { if s.act == nil { click(s, .noCard) } }
                        c += 0.95
                        i += 1
                    }
                    return root(waits, s)
                }
                if t < ask {
                    at("hide", t, hide + 0.02) { s.filmCleared(finished: hidden.overview.homeClear, hid: true) }
                    return root(hidden, s)
                }
                if t < home {
                    at("ask", t, ask) { s.screenChanged(from: .noCard, to: .clear, .init()) }
                    return root(asking, s)
                }
                at("home", t, home) { s.screenChanged(from: .clear, to: .noCard, .init()) }
                at("cleared", t, home + 0.2) { s.filmCleared(finished: after.overview.homeClear, hid: false) }
                return root(after, s)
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

    /// A part of a film, three times larger, beside it: 24-edge-close-up for 23.
    private static func closeUp(_ film: URL, around part: CGRect, size: CGSize) {
        guard let ffmpeg else { return }
        // The film's pictures are drawn at the screen's scale: the part in its pixels.
        let scale = (draw(RootView(model: model(.noCard), still: 0, fixed: size), wait: 0.05, size: size)?.pixelsWide)
            .map { CGFloat($0) / size.width } ?? 1
        func even(_ v: CGFloat) -> Int { Int(v * scale / 2) * 2 }
        let file = film.deletingLastPathComponent().appendingPathComponent(
            film.lastPathComponent.replacingOccurrences(of: "23-hops-and-edge-flight", with: "24-edge-close-up"))
        let task = Process()
        task.executableURL = URL(fileURLWithPath: ffmpeg)
        task.arguments = ["-v", "error", "-y", "-i", film.path,
                          "-vf", "crop=\(even(part.width)):\(even(part.height)):\(even(part.minX)):\(even(part.minY)),"
                              + "scale=trunc(iw*3/2/2)*2:trunc(ih*3/2/2)*2:flags=lanczos",
                          "-c:v", "libx264", "-preset", "slow", "-crf", "15", "-pix_fmt", "yuv420p",
                          "-movflags", "+faststart", file.path]
        guard (try? task.run()) != nil else { return }
        task.waitUntilExit()
        if task.terminationStatus == 0 { print(file.lastPathComponent) }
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
