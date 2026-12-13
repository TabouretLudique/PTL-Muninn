import AppKit
import SwiftUI

/// `PTLMuninn --raven-check`: the raven's rules, checked with no window. Every flight ends
/// exactly where the next picture starts, the logo is the logo again, Huginn comes only on
/// what the engine answered, the chances are what they say, and a seed always falls the
/// same way. It writes nothing but a scratch list of defaults, removed at the end.
@MainActor
enum RavenCheck {
    private static var failures: [String] = []
    private static var count = 0

    static func run() -> Int32 {
        poses()
        flights()
        feathers()
        huginnRules()
        stageRules()
        print(failures.isEmpty ? "raven check: \(count) checks passed"
                               : "raven check: \(failures.count) of \(count) checks failed")
        for f in failures { print("  failed: \(f)") }
        return failures.isEmpty ? 0 : 1
    }

    private static func check(_ ok: Bool, _ what: String) {
        count += 1
        if !ok { failures.append(what) }
    }

    /// Two poses are one picture.
    private static func same(_ a: RavenPose, _ b: RavenPose, _ e: Double = 1e-6) -> Bool {
        let pairs: [(Double, Double)] = [
            (a.center.x, b.center.x), (a.center.y, b.center.y), (a.size, b.size), (a.heading, b.heading),
            (a.bank, b.bank), (a.sweep, b.sweep), (a.sweepTips, b.sweepTips), (a.profile, b.profile),
            (a.fold, b.fold), (a.fan, b.fan), (a.legs, b.legs), (a.perched, b.perched), (a.dip, b.dip),
            (a.look, b.look), (a.tilt, b.tilt), (a.blink, b.blink), (a.gaze, b.gaze), (a.tuck, b.tuck),
            (a.fluff, b.fluff), (a.travel, b.travel)]
        return pairs.allSatisfy { abs($0.0 - $0.1) <= e * max(1, abs($0.0)) }
    }

    private static func finite(_ p: RavenPose) -> Bool {
        [p.center.x, p.center.y, p.size, p.heading, p.bank, p.sweep, p.sweepTips, p.look, p.tilt, p.dip]
            .allSatisfy { $0.isFinite }
    }

    /// From one picture to the next at sixty a second, the raven moves less than `step`
    /// points and changes size by less than a twentieth: no jump anywhere in the flight.
    private static func smooth(_ name: String, length: Double, step: Double = 26, _ pose: (Double) -> RavenPose) {
        var last = pose(0), worst = 0.0, grow = 0.0, broken = false
        var t = 1.0 / 60
        while t <= length + 0.2 {
            let p = pose(t)
            if !finite(p) { broken = true }
            worst = max(worst, hypot(p.center.x - last.center.x, p.center.y - last.center.y))
            grow = max(grow, abs(p.size / max(last.size, 0.0001) - 1))
            last = p
            t += 1.0 / 60
        }
        check(!broken, "\(name): every picture is a number")
        check(worst < step, "\(name): no jump (largest step \(String(format: "%.1f", worst)) pt)")
        check(grow < 0.05, "\(name): no jump in size (largest \(String(format: "%.3f", grow)))")
    }

    // ---- poses ---------------------------------------------------------------------------

    private static let logo = CGRect(x: 30, y: 12, width: 34 * 1030 / 304, height: 34)
    private static let card = CGRect(x: 330, y: 150, width: 56 * 580 / 780, height: 56)

    private static func poses() {
        let rune = LogoGeometry.rune(in: logo)
        check(rune.isLogo, "the rune is the logo's pose")
        check(LogoGeometry.emptyPatch != nil, "the logo's empty card is made from the logo itself")
        let rest = Perches.rest(.waiting, CGRect(x: 300, y: 300, width: 84, height: 113))
        check(same(PerchMoments.hop(rest, PerchMoments.hopLength + 0.01, height: 9), rest, 1e-3),
              "a hop ends at rest")
        check(same(PerchMoments.glance(rest, PerchMoments.glanceLength + 0.01), rest, 1e-3),
              "a glance at the card ends at rest")
        check(same(PerchMoments.rouse(rest, PerchMoments.rouseLength + 0.01), rest, 2e-2),
              "waking ends at rest")
        let asleep = PerchMoments.asleep(rest)
        check(asleep.tuck == 1 && asleep.blink < 0.05 && asleep.look == 1, "asleep: head tucked, eyes shut")
        smooth("falling asleep", length: PerchMoments.dozeLength, step: 2) { PerchMoments.doze(rest, $0) }
        check(same(Takeoff.pose(rest, 0, rise: CGVector(dx: 0, dy: -30), wings: RavenWings.steady), rest, 1e-6),
              "a takeoff starts where the raven stands")
    }

    // ---- flights ---------------------------------------------------------------------------

    private static func flights() {
        let rune = LogoGeometry.rune(in: logo)
        let standing = Perches.rest(.done, card)
        // Home: from the card, and from a landing under way.
        for (name, start) in [("home from the card", HomeFlight.Start(pose: standing, card: card, outcome: .verified)),
                              ("home from the pair", HomeFlight.Start(pose: PairFlight.muninnRest(card: card), mirrored: true,
                                                                      card: card, outcome: .verified)),
                              ("home in flight", HomeFlight.Start(pose: RavenLanding(from: CGPoint(x: 600, y: 480), card: card,
                                                                                     outcome: .verified).pose(0.6),
                                                                  perched: false))] {
            let flight = HomeFlight(start: start)
            check(same(flight.pose(flight.sealEnd, logo: logo), rune), "\(name): ends as the exact rune")
            check(same(flight.pose(flight.length, logo: logo), rune), "\(name): stays the rune")
            check(flight.length >= 1.2 && flight.length <= 2.3, "\(name): lasts 1.2 to 2.3 s")
            if start.perched { check(same(flight.pose(0, logo: logo), start.pose), "\(name): starts where it stood") }
            smooth(name, length: flight.length) { flight.pose($0, logo: logo) }
            var frame = StageFrame()
            flight.frame(flight.length, logo: logo, into: &frame)
            check(frame.emptyLogo == 0 && frame.glow == nil && frame.ghost == nil
                  && (frame.sprites.allSatisfy { $0.opacity < 0.001 }), "\(name): leaves nothing over the logo")
        }
        // The logo comes alive and is the logo again.
        check(same(LogoPlay.pose(0, logo: logo), rune), "the logo's play starts as the rune")
        check(same(LogoPlay.pose(LogoPlay.back, logo: logo), rune), "the logo's play ends as the rune")
        check(!same(LogoPlay.pose(0.4, logo: logo), rune), "the logo's play moves")
        smooth("the logo's play", length: LogoPlay.length, step: 3) { LogoPlay.pose($0, logo: logo) }
        // The guardian lands on the inbox.
        let tile = CGRect(x: 328, y: 220, width: 64, height: 64)
        let guardian = GuardianFlight.landing(tile: tile, window: CGSize(width: 720, height: 820))
        check(same(guardian.pose(GuardianFlight.length), Perches.rest(.inbox, tile)), "the guardian ends standing on the inbox")
        smooth("the guardian", length: GuardianFlight.length) { guardian.pose($0) }
        // The reading flight meets the raven round the card.
        let orbit = OrbitPath.ellipse(frame: CGRect(x: 240, y: 300, width: 246, height: 213), glyph: CGSize(width: 96, height: 129))
        for asleep in [false, true] {
            let from = asleep ? PerchMoments.asleep(Perches.rest(.waiting, CGRect(x: 318, y: 420, width: 84, height: 113)))
                : Perches.rest(.waiting, CGRect(x: 318, y: 420, width: 84, height: 113))
            let flight = ReadingFlight(start: .init(pose: from, asleep: asleep))
            let offset = 0.37
            check(same(flight.pose(flight.length, orbit: orbit, orbitTime: flight.length + offset),
                       OrbitPath.pose(time: flight.length + offset, orbit)),
                  "to the card \(asleep ? "from sleep" : "awake"): meets the raven round the card exactly")
            check(same(flight.pose(0, orbit: orbit, orbitTime: offset), from), "to the card: starts where it stood")
            smooth("to the card \(asleep ? "from sleep" : "awake")", length: flight.length) {
                flight.pose($0, orbit: orbit, orbitTime: $0 + offset)
            }
        }
        // Shy: once round and back where it stood.
        let rest = Perches.rest(.waiting, CGRect(x: 318, y: 420, width: 84, height: 113))
        let shy = ShyFlight(start: .init(pose: rest))
        check(same(shy.pose(shy.length), rest, 1e-6), "shy: lands where it stood")
        smooth("shy", length: shy.length) { shy.pose($0) }
        // The pair: each on its own picture, looking at the other.
        let backup = CGRect(x: 380, y: 500, width: 34, height: 22)
        let working = CGRect(x: 60, y: 500, width: 34, height: 22)
        let pair = PairFlight(from: CGPoint(x: 600, y: 470))
        var end = StageFrame()
        pair.frame(PairFlight.length, card: card, backup: backup, working: working,
                   window: CGSize(width: 720, height: 820), into: &end)
        let m = end.sprites.first { $0.tint == .muninn }, h = end.sprites.first { $0.tint == .huginn }
        check(m.map { same($0.pose, RavenSprite.facing(PairFlight.muninnRest(card: card), mirrored: true).pose) } ?? false,
              "the pair: Muninn ends on the card, facing Huginn")
        check(m?.mirrored == true, "the pair: Muninn faces right")
        check(h.map { same($0.pose, PairFlight.huginnRest(backup: backup)) } ?? false,
              "the pair: Huginn ends on the backup drive, facing Muninn")
        check(end.trails.isEmpty && end.ripples.isEmpty, "the pair: no trail or ring left at the end")
        check(PairFlight.length >= 2.8 && PairFlight.length <= 3.5, "the pair: 2.8 to 3.5 s")
        for tint in [RavenRig.Tint.muninn, .huginn] {
            var last: CGPoint?, worst = 0.0
            var t = 0.0
            while t <= PairFlight.length {
                var f = StageFrame()
                pair.frame(t, card: card, backup: backup, working: working, window: CGSize(width: 720, height: 820), into: &f)
                if let s = f.sprites.first(where: { $0.tint == tint }) {
                    if let last { worst = max(worst, hypot(s.pose.center.x - last.x, s.pose.center.y - last.y)) }
                    last = s.pose.center
                }
                t += 1.0 / 60
            }
            check(worst < 26, "the pair: \(tint == .muninn ? "Muninn" : "Huginn") never jumps (\(String(format: "%.1f", worst)) pt)")
        }
        var lost = StageFrame()
        pair.frame(PairFlight.length, card: card, backup: nil, working: nil, window: CGSize(width: 720, height: 820), into: &lost)
        check(!lost.sprites.contains { $0.tint == .huginn }, "the pair with no room: Huginn goes back into his drive")
        // The landing on the done screen still ends at rest.
        let landing = RavenLanding(from: CGPoint(x: 600, y: 480), card: card, outcome: .verified)
        check(same(landing.pose(landing.length), landing.rest), "the landing ends standing on the card")
    }

    // ---- the feather ------------------------------------------------------------------------

    private static func feathers() {
        let a = FeatherFall(seed: 42, born: 0, origin: CGPoint(x: 300, y: 300), velocity: CGVector(dx: 0, dy: -130))
        let b = FeatherFall(seed: 42, born: 0, origin: CGPoint(x: 300, y: 300), velocity: CGVector(dx: 0, dy: -130))
        let c = FeatherFall(seed: 43, born: 0, origin: CGPoint(x: 300, y: 300), velocity: CGVector(dx: 0, dy: -130))
        let same = stride(from: 0.0, to: a.length, by: 0.1).allSatisfy {
            a.state($0)!.at == b.state($0)!.at && a.state($0)!.angle == b.state($0)!.angle
        }
        check(same, "a feather of the same seed falls the same way")
        check(a.state(1.5)!.at != c.state(1.5)!.at, "another seed falls another way")
        check(a.length >= 2 && a.length <= 3, "a feather falls for 2 to 3 s")
        check(a.size >= 8 && a.size <= 14, "a feather is 8 to 14 points long")
        check(a.state(a.length) == nil, "a feather is gone when it has fallen")
        check(a.state(a.length - 0.01)!.opacity < 0.05, "a feather fades before it goes")
        var falls = 0.0
        for seed in 1...200 {
            let f = FeatherFall(seed: UInt64(seed), born: 0, origin: .zero, velocity: CGVector(dx: 0, dy: -130))
            falls += Double(f.state(f.length * 0.9)!.at.y)
        }
        check(falls / 200 > 20, "feathers fall, slowly (\(Int(falls / 200)) pt in nine tenths of their time)")
        var dice = Dice(seed: 7)
        var hits = 0
        for _ in 0..<100_000 where dice.next() < 0.05 { hits += 1 }
        check(abs(Double(hits) / 100_000 - 0.05) < 0.003, "one takeoff in twenty drops a feather (\(hits) in 100000)")
    }

    // ---- Huginn's rules --------------------------------------------------------------------

    private static let goodSafe = JSONValue.parse("""
        {"safe": true, "copies": 2, "reasons": [], "why": [],
         "counts": {"on_card": 1038, "covered": 633, "not_kept": 405, "quick_look": 0},
         "places": [{"role": "working", "name": "GEKO 1-1", "connected": true, "files": 633, "of": 633},
                    {"role": "backup", "name": "DRAGON 2-1", "connected": true, "files": 633, "of": 633}]}
        """)
    private static let goodRun = JSONValue.parse("""
        {"state": "completed", "done": 633, "failed": 0, "left": 0}
        """)

    private static func huginnRules() {
        check(DuetCheck.eligible(runs: [goodRun, .null], safe: goodSafe), "Huginn: two checked copies, all done")
        func changed(_ json: JSONValue, _ path: [String], _ value: JSONValue) -> JSONValue {
            guard let key = path.first else { return value }
            switch json {
            case .object(var o):
                o[key] = changed(o[key] ?? .null, Array(path.dropFirst()), value)
                return .object(o)
            case .array(var a):
                if let i = Int(key), a.indices.contains(i) { a[i] = changed(a[i], Array(path.dropFirst()), value) }
                return .array(a)
            default:
                return json
            }
        }
        let no: [(String, [JSONValue], JSONValue)] = [
            ("a failed file", [changed(goodRun, ["failed"], .number(1))], goodSafe),
            ("a file left", [changed(goodRun, ["left"], .number(2))], goodSafe),
            ("a run with errors", [changed(goodRun, ["state"], .string("completed_with_errors"))], goodSafe),
            ("a run cut short", [changed(goodRun, ["state"], .string("interrupted"))], goodSafe),
            ("nothing copied", [changed(goodRun, ["done"], .number(0))], goodSafe),
            ("one safe copy", [goodRun], changed(goodSafe, ["copies"], .number(1))),
            ("not safe", [goodRun], changed(goodSafe, ["safe"], .bool(false))),
            ("a reason", [goodRun], changed(goodSafe, ["reasons"], .array([.string("x")]))),
            ("files known by a quick look", [goodRun], changed(goodSafe, ["counts", "quick_look"], .number(3))),
            ("the same drive twice", [goodRun], changed(goodSafe, ["places", "1", "name"], .string("GEKO 1-1"))),
            ("the backup drive away", [goodRun], changed(goodSafe, ["places", "1", "connected"], .bool(false))),
            ("the backup drive short", [goodRun], changed(goodSafe, ["places", "1", "files"], .number(600))),
            ("the import failed before the copy", [changed(goodRun, ["failed"], .number(2)), goodRun], goodSafe),
            ("no answer from the engine", [goodRun], .null),
        ]
        for (name, runs, safe) in no {
            check(!DuetCheck.eligible(runs: runs, safe: safe), "no Huginn with \(name)")
        }
        let store = UserDefaults(suiteName: "muninn-raven-check")!
        store.removePersistentDomain(forName: "muninn-raven-check")
        defer { store.removePersistentDomain(forName: "muninn-raven-check") }
        let ledger = DuetLedger(store: store)
        let now = Date()
        check(ledger.decide(eligible: false, roll: 0, now: now) == nil, "Huginn: never when not eligible")
        check(ledger.decide(eligible: true, roll: 0.99, now: now) == .first, "Huginn: comes the first time, whatever the dice")
        check(ledger.decide(eligible: true, roll: 0.99, now: now) == .first, "Huginn: not counted until he is seen")
        ledger.shown(now: now)
        check(ledger.decide(eligible: true, roll: 0, now: now.addingTimeInterval(7200)) == nil, "Huginn: never twice in a row")
        ledger.passed()
        check(ledger.decide(eligible: true, roll: 0, now: now.addingTimeInterval(600)) == nil, "Huginn: not within the hour")
        check(ledger.decide(eligible: true, roll: 0.01, now: now.addingTimeInterval(7200)) == .again, "Huginn: comes again by chance")
        check(ledger.decide(eligible: true, roll: 0.5, now: now.addingTimeInterval(7200)) == nil, "Huginn: not by most dice")
    }

    // ---- the director ------------------------------------------------------------------------

    private static func places(_ screen: AppModel.Screen) -> RavenPlaces {
        var p = RavenPlaces()
        p.window = CGSize(width: 720, height: 820)
        p.logo = logo
        p.header = CGRect(x: 0, y: 0, width: 720, height: 60)
        switch screen {
        case .done:
            p.done = card
            p.working = CGRect(x: 60, y: 500, width: 34, height: 22)
            p.backup = CGRect(x: 380, y: 500, width: 34, height: 22)
        case .noCard: p.waiting = CGRect(x: 318, y: 320, width: 84, height: 113)
        case .card: p.card = CGRect(x: 343, y: 110, width: 33, height: 44)
        case .reading: p.orbit = CGRect(x: 240, y: 300, width: 246, height: 213); p.orbitGlyph = CGSize(width: 96, height: 129)
        default: break
        }
        return p
    }

    private static func stageRules() {
        let store = UserDefaults(suiteName: "muninn-raven-check")!
        store.removePersistentDomain(forName: "muninn-raven-check")
        defer { store.removePersistentDomain(forName: "muninn-raven-check") }
        func fresh(_ screen: AppModel.Screen) -> RavenStage {
            let s = RavenStage()
            s.filmTime = 10
            s.ledger = DuetLedger(store: store)
            s.dice = Dice(seed: 99)
            s.featherChance = 0
            s.saw(places(screen), screen: screen)
            return s
        }
        // An eject from the done screen: home into the logo, with the card going away.
        var s = fresh(.done)
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: .verified))
        check(s.act?.kind == .home, "an eject from the done screen sends the raven home")
        check(s.act?.home?.start.card == card, "the ejected card goes away")
        s.saw(places(.noCard), screen: .noCard)
        check(s.restMuninn(places(.noCard), screen: .noCard) == nil, "home: no second raven on the waiting card")
        // In the window the layer may see the new screen before the stage hears of the
        // change: the raven leaving is still found where it stood.
        s = fresh(.done)
        s.saw(places(.noCard), screen: .noCard)
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: .verified))
        check(s.act?.kind == .home && s.act?.home?.start.card == card,
              "home, when the window shows the new screen first")
        s = fresh(.noCard)
        s.saw(places(.reading), screen: .reading)
        s.screenChanged(from: .noCard, to: .reading, .init())
        check(s.act?.kind == .reading, "a card in, when the window shows the new screen first")
        // The feather: on a takeoff that may bring one, never from a card with failed files.
        s = fresh(.done)
        s.saw(places(.done), screen: .done, outcome: .verified)
        s.featherChance = 1
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: .verified))
        check(s.feather != nil, "a takeoff may drop a feather")
        s = fresh(.done)
        s.saw(places(.done), screen: .done, outcome: .failed)
        s.featherChance = 1
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true, outcome: .failed))
        check(s.act?.kind == .home && s.feather == nil, "no feather from a card with files that failed")
        // From a screen with no raven: only the logo's light.
        s = fresh(.card)
        var noRoom = places(.card); noRoom.card = nil
        s.saw(noRoom, screen: .card)
        s.screenChanged(from: .card, to: .noCard, .init(ejected: true))
        check(s.act?.kind == .seal, "an eject with no raven on screen: the logo's light only")
        // A card pulled out, or an eject that failed: nothing.
        s = fresh(.done)
        s.screenChanged(from: .done, to: .noCard, .init(ejected: false))
        check(s.act == nil, "a card pulled out plays nothing")
        // Reduce Motion: nothing moves.
        s = fresh(.done)
        s.setReduceMotion(true)
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true))
        check(s.act == nil, "Reduce Motion: no flight home")
        s = fresh(.noCard)
        s.setReduceMotion(true)
        s.inboxCleared(caughtUp: true)
        check(s.act == nil && s.guardianStands, "Reduce Motion: the guardian simply stands")
        // Huginn: the first time, once his drive is seen; the next operation, not.
        s = fresh(.running)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: true, outcome: .verified))
        check(s.act?.kind == .pair, "Huginn comes the first time")
        check(!store.bool(forKey: DuetLedger.firstKey), "Huginn is not counted before he is seen")
        s.saw(places(.done), screen: .done)
        check(store.bool(forKey: DuetLedger.firstKey) && s.pairStands, "Huginn is counted once seen")
        s = fresh(.running)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: true, outcome: .verified))
        check(s.act?.kind == .landing, "never twice in a row: the usual landing")
        // The done screen laid out before the stage hears of the change: settled at once.
        store.removePersistentDomain(forName: "muninn-raven-check")
        s = fresh(.running)
        s.saw(places(.done), screen: .done)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: true, outcome: .verified))
        check(s.act?.kind == .pair && s.pairStands && store.bool(forKey: DuetLedger.firstKey),
              "Huginn, when the window shows the done screen first")
        s = fresh(.running)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: true, outcome: .verified))
        check(s.act?.kind == .landing, "and not twice in a row then either")
        // No room for Huginn: the usual landing, and he is not counted.
        store.removePersistentDomain(forName: "muninn-raven-check")
        s = fresh(.running)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: true, outcome: .verified))
        var cramped = places(.done); cramped.backup = nil
        s.saw(cramped, screen: .done)
        check(s.act?.kind == .landing && !store.bool(forKey: DuetLedger.firstKey), "no room for Huginn: not counted")
        // Not eligible: the landing as before.
        s = fresh(.running)
        s.screenChanged(from: .running, to: .done, .init(spot: CGPoint(x: 600, y: 470), duetEligible: false, outcome: .backupPending))
        check(s.act?.kind == .landing, "an operation not fully safe: the usual landing")
        // The guardian: only on an explicit clear that leaves the inbox caught up.
        s = fresh(.noCard)
        s.inboxCleared(caughtUp: false)
        check(s.act == nil, "no guardian while work remains")
        s.inboxCleared(caughtUp: true)
        check(s.act?.kind == .guardian, "the guardian comes when nothing is left")
        s.screenChanged(from: .noCard, to: .settings, .init())
        s.screenChanged(from: .settings, to: .noCard, .init())
        check(s.act == nil && !s.guardianStands, "back to an inbox already cleared: no guardian")
        // The eject wins over the guardian.
        s = fresh(.done)
        s.screenChanged(from: .done, to: .noCard, .init(ejected: true))
        s.inboxCleared(caughtUp: true)
        check(s.act?.kind == .home, "an eject to a cleared inbox: the flight home wins")
        // A card goes in: the raven flies to it from where it stood.
        s = fresh(.noCard)
        s.screenChanged(from: .noCard, to: .reading, .init())
        check(s.act?.kind == .reading, "a card in: the raven flies to it")
        check(s.hidesOrbitRaven(at: s.now()), "one raven at a time: the orbit's waits for it")
        // Asleep when the card goes in: it wakes on the card being read, then flies.
        s = fresh(.noCard)
        s.film(.doze)
        s.filmTime = 10 + PerchMoments.dozeLength
        s.filmEndMoment(asleep: true)
        s.filmTime = 15
        let sleeper = s.muninnNow(15)
        check(sleeper?.asleep == true && sleeper?.standing == true, "asleep, it still stands")
        s.screenChanged(from: .noCard, to: .reading, .init())
        check(s.act?.kind == .reading && s.act?.reading?.start.asleep == true, "asleep, a card in: it wakes and flies")
        // Play: a click hops, a second flies, the logo plays only when nothing else does.
        s = fresh(.noCard)
        s.ravenTapped()
        check(s.moment?.kind == .hop, "a click: the raven hops")
        s.filmTime = 11
        s.ravenTapped()
        check(s.act?.kind == .shy, "a second click: off it goes and back")
        s.logoTapped()
        check(s.act?.kind == .shy, "no stacking: the logo waits its turn")
        s = fresh(.noCard)
        s.logoTapped()
        check(s.act?.kind == .logo, "a click on the logo: the rune plays")
        s.screenChanged(from: .noCard, to: .settings, .init())
        check(s.act == nil, "a new screen ends any play")
        // Rest: nothing moves, so nothing is drawn again.
        s = fresh(.noCard)
        check(!s.moving, "at rest, nothing is drawn again")
    }
}

/// `PTLMuninn --raven-trial`: the raven in a real window, on the Mac's own clock, as the app
/// draws it. How much of the processor the window takes at rest with a raven standing (it
/// should draw nothing), and how evenly the layer draws while a moment plays. Made-up
/// screens only: nothing is read, copied or ejected.
@MainActor
enum RavenTrial {
    static func run(seconds: Double) async -> Int32 {
        L10n.shared.remember = false
        Pacing.trial = true
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)
        let size = RootView.usual
        let window = NSWindow(contentRect: NSRect(x: 24, y: 60, width: size.width, height: size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "PTL Muninn, raven trial"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.level = .floating
        func secs(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        func cpuNow() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return secs(usage.ru_utime) + secs(usage.ru_stime)
        }
        func show(_ model: AppModel, _ stage: RavenStage) async {
            window.contentView = NSHostingView(rootView: RootView(model: model, fixed: size, stage: stage))
            window.orderFrontRegardless()
            let asked = CACurrentMediaTime()
            while !window.occlusionState.contains(.visible), CACurrentMediaTime() - asked < 3 {
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            stage.setShown(true)
            try? await Task.sleep(nanoseconds: 800_000_000)
        }
        func measure(_ name: String, for span: Double, _ during: () async -> Void = {}) async -> Bool {
            RavenMeter.paints = []
            RavenMeter.recording = true
            let cpu0 = cpuNow(), start = CACurrentMediaTime()
            await during()
            let left = span - (CACurrentMediaTime() - start)
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
            RavenMeter.recording = false
            let took = CACurrentMediaTime() - start
            let cpu = (cpuNow() - cpu0) / took * 100
            let gaps = zip(RavenMeter.paints.dropFirst(), RavenMeter.paints).map { ($0 - $1) * 1000 }.sorted()
            let usual = gaps.isEmpty ? 0 : gaps[gaps.count / 2]
            let late = gaps.filter { $0 > 25 }.count
            print(String(format: "%@: %d pictures of the raven in %.1f s (usually %.1f ms apart, %d gaps over 25 ms), "
                         + "%.2f %% of one processor.", name, RavenMeter.paints.count, took, usual, late, cpu))
            if let first = RavenMeter.paints.first, let last = RavenMeter.paints.last {
                print(String(format: "  drawn from %.2f s to %.2f s", first - start, last - start))
            }
            return true
        }

        let waiting = Snapshots.samples().first { $0.0 == "08-no-card" }!.1
        let done = Snapshots.samples().first { $0.0 == "17-done" }!.1
        let stage = RavenStage()
        stage.dice = Dice(seed: 3)
        stage.featherChance = 0

        await show(waiting, stage)
        _ = await measure("at rest, the raven waiting on the card", for: seconds)
        // The mouse comes near the raven and stays: its head turns, then nothing is drawn.
        if let rest = stage.restMuninn(stage.seen, screen: .noCard) {
            let head = Perches.head(rest.sprite.pose, mirrored: false)
            _ = await measure("the mouse brought near the raven, then left still", for: 3) {
                stage.cursorMoved(CGPoint(x: head.x - 50, y: head.y - 10))
            }
            _ = await measure("the mouse gone", for: 2) { stage.cursorMoved(nil) }
        }
        await show(done, stage)
        _ = await measure("at rest, the raven on the done screen's card", for: seconds)
        // The card ejected (as macOS would say it): the window's own change of screen, with
        // one eject the stage has not seen yet, sends the raven home into the logo.
        _ = await measure("the flight home into the logo", for: 2.6) {
            stage.ejectsSeen = done.ejected - 1
            done.overview = Snapshots.overview(cull: 486)
            done.screen = .noCard
        }
        _ = await measure("at rest after it, the logo still", for: seconds)
        _ = await measure("the logo clicked", for: 1.6) { stage.logoTapped() }
        window.orderOut(nil)
        stage.setShown(false)
        _ = await measure("the window hidden", for: seconds / 2)
        window.close()
        return 0
    }
}
