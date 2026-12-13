import AppKit
import QuartzCore
import SwiftUI

// The raven's director. One `RavenStage` per window decides which moment plays (`RavenActs`
// has their shapes), keeps the rules (one Muninn at a time, the higher moment wins, nothing
// queued for later), and `RavenLayer` draws what it says, over the whole window. Nothing
// here reads a file, a drive or the engine: the screens say where their pictures are
// (`ravenPlace`), the model says what happened (a card ejected, the inbox cleared).

// ---- where the pictures are -------------------------------------------------------------------

/// The pictures of the window a raven flies to or stands on, as each screen lays them out.
struct RavenAnchors {
    var logo: Anchor<CGRect>?
    var header: Anchor<CGRect>?
    var done: Anchor<CGRect>?
    var card: Anchor<CGRect>?
    var waiting: Anchor<CGRect>?
    var inbox: Anchor<CGRect>?
    var working: Anchor<CGRect>?
    var backup: Anchor<CGRect>?
    var orbit: Anchor<CGRect>?
    var orbitGlyph = CGSize.zero
}

enum RavenPlace {
    /// The header's logo, and the header itself.
    case logo, header
    /// The card of the done screen, of a new card's screen, of the screen that waits.
    case done, card, waiting
    /// The inbox's tile, once nothing is left to sort.
    case inbox
    /// The drives' pictures in the safe copies.
    case working, backup
}

struct RavenPlacesKey: PreferenceKey {
    static let defaultValue = RavenAnchors()
    static func reduce(value: inout RavenAnchors, nextValue: () -> RavenAnchors) {
        let next = nextValue()
        value.logo = value.logo ?? next.logo
        value.header = value.header ?? next.header
        value.done = value.done ?? next.done
        value.card = value.card ?? next.card
        value.waiting = value.waiting ?? next.waiting
        value.inbox = value.inbox ?? next.inbox
        value.working = value.working ?? next.working
        value.backup = value.backup ?? next.backup
        if value.orbit == nil {
            value.orbit = next.orbit
            value.orbitGlyph = next.orbitGlyph
        }
    }
}

extension View {
    /// Tells the raven where this picture is. Draws nothing.
    func ravenPlace(_ place: RavenPlace?) -> some View {
        transformAnchorPreference(key: RavenPlacesKey.self, value: .bounds) { value, anchor in
            switch place {
            case .logo: value.logo = anchor
            case .header: value.header = anchor
            case .done: value.done = anchor
            case .card: value.card = anchor
            case .waiting: value.waiting = anchor
            case .inbox: value.inbox = anchor
            case .working: value.working = anchor
            case .backup: value.backup = anchor
            case nil: break
            }
        }
    }

    /// The flight round a card being read: its frame, and how large its picture is.
    func ravenOrbit(glyph: CGSize) -> some View {
        transformAnchorPreference(key: RavenPlacesKey.self, value: .bounds) { value, anchor in
            value.orbit = anchor
            value.orbitGlyph = glyph
        }
    }
}

/// The same places, in the window's points.
struct RavenPlaces: Equatable {
    var window = CGSize.zero
    var logo: CGRect?
    var header: CGRect?
    var done: CGRect?
    var card: CGRect?
    var waiting: CGRect?
    var inbox: CGRect?
    var working: CGRect?
    var backup: CGRect?
    var orbit: CGRect?
    var orbitGlyph = CGSize.zero

    init() {}

    init(_ anchors: RavenAnchors, _ proxy: GeometryProxy) {
        window = proxy.size
        logo = anchors.logo.map { proxy[$0] }
        header = anchors.header.map { proxy[$0] }
        done = anchors.done.map { proxy[$0] }
        card = anchors.card.map { proxy[$0] }
        waiting = anchors.waiting.map { proxy[$0] }
        inbox = anchors.inbox.map { proxy[$0] }
        working = anchors.working.map { proxy[$0] }
        backup = anchors.backup.map { proxy[$0] }
        orbit = anchors.orbit.map { proxy[$0] }
        orbitGlyph = anchors.orbitGlyph
    }

    var ellipse: OrbitPath.Ellipse? { orbit.map { OrbitPath.ellipse(frame: $0, glyph: orbitGlyph) } }

    /// Room over a picture for a raven of `unit` standing on it, under the header.
    func roomAbove(_ rect: CGRect, unit: CGFloat) -> Bool {
        rect.minY - Perches.height(unit) - 4 > (header?.maxY ?? 0)
    }
}

// ---- Huginn's rules ------------------------------------------------------------------------

/// When Huginn may come: only on what the engine answered, never on a guess. Two checked
/// copies on two drives, the card safe, every run of the operation complete with nothing
/// failed or left, and files copied by it. Files you chose not to keep do not stop it: the
/// panel still says they are not part of the check, and Huginn never covers it.
enum DuetCheck {
    static func eligible(runs: [JSONValue], safe: JSONValue) -> Bool {
        let runs = runs.filter { !$0.isNull }
        guard !runs.isEmpty,
              runs.allSatisfy({ $0["state"].string == "completed" && $0["failed"].int == 0 && $0["left"].int == 0 }),
              runs.contains(where: { $0["done"].int > 0 })
        else { return false }
        guard safe["safe"].bool, safe["copies"].int == 2, safe["reasons"].array.isEmpty,
              safe["why"].array.isEmpty else { return false }
        let counts = safe["counts"]
        for key in ["quick_look", "unreadable", "unrecognised", "never_imported", "no_working_copy",
                    "no_second_copy", "backup_away"] where counts[key].int > 0 {
            return false
        }
        let places = safe["places"].array
        guard let working = places.first(where: { $0["role"].string == "working" }),
              let backup = places.first(where: { $0["role"].string == "backup" }) else { return false }
        for place in [working, backup] {
            guard place["connected"].bool, place["of"].int > 0, place["files"].int >= place["of"].int else {
                return false
            }
        }
        let a = working["name"].string, b = backup["name"].string
        return !a.isEmpty && !b.isEmpty && a != b
    }
}

/// What this Mac remembers of Huginn, in its own defaults: whether he came once, when he
/// last came, and whether he came the last time it could have been. Nothing else, and
/// nothing leaves the Mac.
struct DuetLedger {
    var store: UserDefaults = .standard
    static let firstKey = "raven.huginn.first"
    static let lastKey = "raven.huginn.last"
    static let previousKey = "raven.huginn.previous"
    /// After the first time, one chance in twelve or so.
    static let chance = 0.08
    /// Never twice within the hour.
    static let rest: TimeInterval = 3600

    enum Choice: Equatable { case first, again }

    /// Whether Huginn comes for this operation. Asked once per operation.
    func decide(eligible: Bool, roll: Double, now: Date) -> Choice? {
        guard eligible else { return nil }
        if !store.bool(forKey: Self.firstKey) { return .first }
        if store.bool(forKey: Self.previousKey) { return nil }
        if let last = store.object(forKey: Self.lastKey) as? Date, now.timeIntervalSince(last) < Self.rest {
            return nil
        }
        return roll < Self.chance ? .again : nil
    }

    /// He came, and was seen.
    func shown(now: Date) {
        store.set(true, forKey: Self.firstKey)
        store.set(now, forKey: Self.lastKey)
        store.set(true, forKey: Self.previousKey)
    }

    /// An operation he could have come for went by without him: the next one may.
    func passed() { store.set(false, forKey: Self.previousKey) }
}

// ---- the stage --------------------------------------------------------------------------------

/// Which raven moment plays now. It changes only when a moment starts or ends: what moves
/// in between is worked out at each picture from the time (`compose`).
@MainActor
final class RavenStage: ObservableObject {
    enum Kind: Equatable {
        /// From the copy's bar to the done screen's card.
        case landing
        /// Huginn and Muninn.
        case pair
        /// An ejected card: back into the logo; or only the logo's light, with no raven to fly.
        case home, seal
        /// The inbox's guardian.
        case guardian
        /// From a perch to the card being read.
        case reading
        /// Clicked twice: once round and back.
        case shy
        /// The logo's raven, clicked.
        case logo
    }

    struct Act {
        let id = UUID()
        var kind: Kind
        /// The screen it plays on: any other screen ends it.
        var screen: AppModel.Screen
        var since: Double
        var length: Double
        var from = CGPoint.zero
        var home: HomeFlight?
        var reading: ReadingFlight?
        var shy: ShyFlight?
        /// Huginn's first time or a later one, until the window shows him.
        var duet: DuetLedger.Choice?

        /// Celebrations and flights come before play.
        var rank: Int { kind == .shy || kind == .logo ? 1 : 2 }
        /// What it draws takes the place of the raven at rest.
        var replacesRest: Bool { kind != .logo && kind != .seal }
    }

    enum MomentKind: Equatable { case hop, glance, doze, rouse }

    struct Moment {
        var kind: MomentKind
        var since: Double
        var length: Double
    }

    @Published private(set) var act: Act?
    @Published private(set) var moment: Moment?
    @Published private(set) var asleep = false
    @Published private(set) var feather: FeatherFall?
    @Published private(set) var curious = false
    /// The head is still turning after the mouse: pictures are drawn only then, not while
    /// the mouse rests near the raven.
    @Published private(set) var following = false
    /// For this visit of the screen: Huginn and Muninn stand on the done screen, the
    /// guardian on the inbox, the raven went home into the logo.
    @Published private(set) var pairStands = false
    @Published private(set) var guardianStands = false
    @Published private(set) var homeVisit = false

    /// The window can be seen and is in front: moments that move may play.
    var shown = true
    /// Reduce Motion: only the still pictures (the raven standing, no flight, no play).
    var reduceMotion = false
    /// For films: the moment drawn, on the stage's clock. Nothing then waits on a timer.
    var filmTime: Double?
    /// For films: where the reading flight's raven is round the card, and the mouse.
    var filmOrbitTime: Double?
    var filmPointer: CGPoint?
    var dice = Dice.any()
    var ledger = DuetLedger()
    /// How often a feather comes loose as the raven takes off.
    var featherChance = 0.05

    /// What the layer saw last, and on which screen.
    private(set) var seen = RavenPlaces()
    private(set) var screen: AppModel.Screen = .noCard
    private(set) var outcome: DoneOutcome = .backupPending
    /// The screen the layer saw before the one it sees now. In the window the layer may
    /// see the new screen before the stage is told of the change: the raven leaving is
    /// found on this one then.
    private var left: (screen: AppModel.Screen, places: RavenPlaces, outcome: DoneOutcome)?
    /// The flight round the card being read keeps its own clock: told here, so the raven
    /// flying to it meets it exactly.
    var orbitClock: FilmClock?
    /// The last eject the stage answered.
    var ejectsSeen = 0

    private var ends: Task<Void, Never>?
    private var momentEnds: Task<Void, Never>?
    private var featherEnds: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var lastActivity = CACurrentMediaTime()
    private var sleepDelay: Double?
    private var nextGlance: Double?
    private var glances = 0
    private var lastTap: Double?
    private var cursor: CGPoint?
    private var curiousSince = 0.0
    private var lastMove = 0.0
    private var quiet: Task<Void, Never>?
    private var tiltAt: Double?
    private var follow = Follower()

    init() {}

    func now() -> Double { filmTime ?? CACurrentMediaTime() }

    /// Anything moving: the layer draws sixty pictures a second only then.
    var moving: Bool { act != nil || moment != nil || feather != nil || following }

    private var inFilm: Bool { filmTime != nil }
    /// Moments that move may start.
    private var canMove: Bool { !reduceMotion && (inFilm || shown) }

    // ---- what happened ----------------------------------------------------------------------

    /// What a change of screen brings with it.
    struct Change {
        /// The card was ejected, and macOS said so.
        var ejected = false
        /// Where the copy's raven was, for the flight to the done screen.
        var spot: CGPoint?
        /// The operation that just ended may bring Huginn (`DuetCheck`).
        var duetEligible = false
        var outcome: DoneOutcome = .backupPending
    }

    /// A new screen: whatever played ends, and the moment the change itself brings starts.
    func screenChanged(from before: AppModel.Screen, to now: AppModel.Screen, _ change: Change) {
        let t = self.now()
        // What the raven was doing on the screen it leaves, before anything is forgotten:
        // as the layer still sees it, or as it saw it last if it already sees the new one.
        let seesNew = before != screen && left?.screen == before
        let old = seesNew ? left! : (screen: screen, places: seen, outcome: outcome)
        left = nil
        let leaving = before == old.screen ? muninnNow(t, old.places, screen: old.screen, outcome: old.outcome) : nil
        let leftHuginn = pairStands && before == .done ? old.places.backup.map { huginnRest($0) } : nil
        let leftCard = before == .done ? old.places.done : before == .card ? old.places.card : nil
        let leftOutcome = old.outcome
        newVisit()
        screen = now
        outcome = change.outcome
        guard canMove else {
            if change.ejected { homeVisit = true }
            arm()
            return
        }
        if before == .running, now == .done, let from = change.spot {
            var choice: DuetLedger.Choice?
            if change.duetEligible {
                choice = ledger.decide(eligible: true, roll: dice.next(), now: Date())
                if choice == nil { ledger.passed() }
            }
            if let choice {
                start(Act(kind: .pair, screen: now, since: t, length: PairFlight.length, from: from, duet: choice))
                // The done screen already laid out: whether Huginn has room is known now.
                if seesNew { settleDuet() }
            } else {
                start(Act(kind: .landing, screen: now, since: t, length: landingLength(change.outcome), from: from))
            }
        } else if now == .noCard, change.ejected {
            homeVisit = true
            if let leaving {
                var start = HomeFlight.Start(pose: leaving.pose, mirrored: leaving.mirrored,
                                             perched: leaving.standing)
                if let card = leftCard {
                    start.card = card
                    start.outcome = before == .done ? leftOutcome : nil
                }
                start.huginn = leftHuginn
                let flight = HomeFlight(start: start)
                var act = Act(kind: .home, screen: now, since: t, length: flight.length)
                act.home = flight
                self.start(act)
                // No feather when files could not be copied: nothing light-hearted then.
                if start.perched, start.outcome != .failed {
                    maybeFeather(born: t + 0.42, at: leaving.pose.center, rise: -34)
                }
            } else {
                start(Act(kind: .seal, screen: now, since: t, length: SealGlow.length))
            }
        } else if now == .reading, before == .noCard, let leaving, leaving.standing {
            let flight = ReadingFlight(start: .init(pose: leaving.pose, mirrored: leaving.mirrored,
                                                    asleep: leaving.asleep))
            var act = Act(kind: .reading, screen: now, since: t, length: flight.length)
            act.reading = flight
            start(act)
            maybeFeather(born: t + flight.wakeEnd + 0.42, at: leaving.pose.center, rise: -32)
        }
        arm()
    }

    /// "Clear the rest" or "Hide for now" left nothing to sort: the guardian comes.
    func inboxCleared(caughtUp: Bool) {
        guard screen == .noCard, caughtUp else { return }
        if let act, act.rank >= 2 { return }
        guardianStands = true
        moment = nil
        asleep = false
        guard canMove else { return }
        start(Act(kind: .guardian, screen: screen, since: now(), length: GuardianFlight.length))
    }

    /// The window shows, or no longer: what moves stops, and nothing waits to play later.
    func setShown(_ seen: Bool) {
        guard seen != shown, !inFilm else { return }
        shown = seen
        if !seen {
            cancelAct()
            moment = nil
            feather = nil
            curious = false
            following = false
            quiet?.cancel()
            cursor = nil
        }
        arm()
    }

    func setReduceMotion(_ on: Bool) {
        guard on != reduceMotion else { return }
        reduceMotion = on
        if on {
            cancelAct()
            moment = nil
            feather = nil
            curious = false
            following = false
            quiet?.cancel()
            asleep = false
        }
        arm()
    }

    /// The layer laid the window out again: a raven may now have somewhere to stand.
    func saw(_ places: RavenPlaces, screen now: AppModel.Screen, outcome: DoneOutcome? = nil) {
        let before = seen
        if now != screen { left = (screen, seen, self.outcome) }
        seen = places
        screen = now
        if let outcome { self.outcome = outcome }
        settleDuet()
        if (before.waiting == nil) != (places.waiting == nil) || (before.card == nil) != (places.card == nil) {
            arm()
        }
    }

    /// Huginn needs his drive and room over the card: or the usual landing plays, and he
    /// is not counted as having come. Settled once the done screen is laid out.
    private func settleDuet() {
        guard var act, act.kind == .pair, act.duet != nil, act.screen == screen, let card = seen.done else { return }
        if seen.backup != nil, seen.roomAbove(card, unit: 0.14) {
            ledger.shown(now: Date())
            act.duet = nil
            self.act = act
            pairStands = true
        } else {
            act = Act(kind: .landing, screen: act.screen, since: act.since, length: landingLength(outcome),
                      from: act.from)
            start(act)
        }
    }

    // ---- what you do ----------------------------------------------------------------------

    /// The mouse moved over the window (only over it: nothing is watched elsewhere).
    func cursorMoved(_ point: CGPoint?) {
        let t = now()
        lastActivity = t
        guard canMove, !inFilm else { return }
        guard let point, act == nil || act?.replacesRest == false, !asleep, !pairStands,
              let rest = restMuninn(seen, screen: screen), !rest.sprite.mirrored else {
            leaveCursor()
            return
        }
        let head = Perches.head(rest.sprite.pose, mirrored: false)
        if hypot(point.x - head.x, point.y - head.y) <= 90 {
            cursor = point
            if !curious {
                curious = true
                curiousSince = t
                tiltAt = dice.next() < 0.6 ? t + dice.uniform(0.9, 1.6) : nil
            }
            moved(t)
        } else {
            leaveCursor()
        }
    }

    /// The head turns for a second after the mouse last moved (or the tilt), then the
    /// pictures stop until it moves again: one wake-up, pushed back while the mouse moves.
    private func moved(_ t: Double) {
        lastMove = t
        guard !following else { return }
        following = true
        quiet = Task { [weak self] in
            while let self, !Task.isCancelled {
                let due = max(self.lastMove + 1.0, (self.tiltAt ?? 0) + 0.85)
                let left = due - self.now()
                if left <= 0.01 {
                    self.following = false
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000))
            }
        }
    }

    private func leaveCursor() {
        guard cursor != nil else { return }
        cursor = nil
        let at = now()
        moved(at)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let self, self.cursor == nil, self.curious, self.now() - at >= 0.85 else { return }
            self.curious = false
            self.follow = Follower()
            self.following = false
            self.quiet?.cancel()
        }
    }

    /// A click on the raven that stands: surprised, it hops; clicked again soon after, it
    /// takes off, goes once round and comes back. Asleep, it wakes.
    func ravenTapped() {
        guard canMove, act == nil else { return }
        let t = now()
        lastActivity = t
        if asleep {
            asleep = false
            sleepDelay = nil
            startMoment(.rouse, PerchMoments.rouseLength)
            arm()
            return
        }
        if let last = lastTap, t - last < 2.6, moment?.kind != .doze {
            lastTap = nil
            moment = nil
            startShy()
        } else {
            lastTap = t
            startMoment(.hop, PerchMoments.hopLength)
        }
    }

    /// A click on the logo's raven: it comes alive a moment, then is the logo again.
    func logoTapped() {
        guard canMove, act == nil, moment == nil, seen.logo != nil else { return }
        lastActivity = now()
        start(Act(kind: .logo, screen: screen, since: now(), length: LogoPlay.length))
    }

    // ---- the moments --------------------------------------------------------------------

    private func landingLength(_ outcome: DoneOutcome) -> Double {
        (outcome.celebrates ? 1.3 : 1.0) + 1.15
    }

    private func start(_ act: Act) {
        ends?.cancel()
        moment = nil
        momentEnds?.cancel()
        curious = false
        following = false
        quiet?.cancel()
        cursor = nil
        self.act = act
        if act.kind == .pair { pairStands = false }
        guard !inFilm else { return }
        let id = act.id, left = act.length - (now() - act.since)
        ends = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(left + 0.06, 0) * 1_000_000_000))
            guard let self, !Task.isCancelled, self.act?.id == id else { return }
            self.act = nil
            self.lastActivity = self.now()
            self.arm()
        }
    }

    private func cancelAct() {
        ends?.cancel()
        act = nil
    }

    private func startMoment(_ kind: MomentKind, _ length: Double) {
        momentEnds?.cancel()
        let m = Moment(kind: kind, since: now(), length: length)
        moment = m
        guard !inFilm else { return }
        momentEnds = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(length * 1_000_000_000))
            guard let self, !Task.isCancelled, self.moment?.since == m.since else { return }
            self.moment = nil
            if kind == .doze { self.asleep = true }
            self.arm()
        }
    }

    private func startShy() {
        guard let rest = restMuninn(seen, screen: screen) else { return }
        let flight = ShyFlight(start: .init(pose: rest.sprite.pose, mirrored: rest.sprite.mirrored))
        var act = Act(kind: .shy, screen: screen, since: now(), length: flight.length)
        act.shy = flight
        start(act)
        maybeFeather(born: act.since + 0.42, at: rest.sprite.pose.center, rise: -28)
    }

    /// Now and then a feather comes loose as the raven takes off.
    private func maybeFeather(born: Double, at center: CGPoint, rise: CGFloat) {
        guard feather == nil || inFilm, dice.next() < featherChance else { return }
        dropFeather(born: born, at: CGPoint(x: center.x + 4, y: center.y + rise * 0.45),
                    velocity: CGVector(dx: 0, dy: Double(rise) * 4))
    }

    func dropFeather(born: Double, at point: CGPoint, velocity: CGVector, seed: UInt64? = nil) {
        let fall = FeatherFall(seed: seed ?? dice.nextBits(), born: born, origin: point, velocity: velocity)
        feather = fall
        featherEnds?.cancel()
        guard !inFilm else { return }
        let left = born + fall.length - now()
        featherEnds = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(left + 0.05, 0) * 1_000_000_000))
            guard let self, !Task.isCancelled, self.feather?.seed == fall.seed else { return }
            self.feather = nil
        }
    }

    private func newVisit() {
        cancelAct()
        momentEnds?.cancel()
        moment = nil
        asleep = false
        curious = false
        following = false
        quiet?.cancel()
        cursor = nil
        pairStands = false
        guardianStands = false
        homeVisit = false
        glances = 0
        nextGlance = nil
        sleepDelay = nil
        lastTap = nil
        lastActivity = now()
    }

    // ---- one-shot wake-ups: falling asleep, a glance at the card ------------------------------

    /// The next thing the raven at rest does by itself, if any: one wake-up, cancelled and
    /// set again whenever something changes. Nothing ticks in between.
    private func arm() {
        timer?.cancel()
        timer = nil
        guard !inFilm, canMove, act == nil, moment == nil, let rest = restMuninn(seen, screen: screen) else {
            return
        }
        let t = now()
        var due: Double?
        if rest.kind == .waiting, !asleep {
            if sleepDelay == nil { sleepDelay = dice.uniform(60, 90) }
            due = lastActivity + sleepDelay!
        }
        if rest.kind == .card, glances < 3 {
            if nextGlance == nil { nextGlance = t + (glances == 0 ? dice.uniform(25, 45) : dice.uniform(40, 70)) }
            due = min(due ?? .infinity, nextGlance!)
        }
        guard let due else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(due - t, 0.05) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.wake()
        }
    }

    private func wake() {
        let t = now()
        guard canMove, act == nil, moment == nil, let rest = restMuninn(seen, screen: screen) else { return arm() }
        if rest.kind == .waiting, !asleep, let delay = sleepDelay, t - lastActivity >= delay - 0.05 {
            startMoment(.doze, PerchMoments.dozeLength)
            return
        }
        if rest.kind == .card, let next = nextGlance, t >= next - 0.05, glances < 3 {
            glances += 1
            nextGlance = nil
            startMoment(.glance, PerchMoments.glanceLength)
            return
        }
        arm()
    }

    // ---- what the window shows ------------------------------------------------------------

    struct Rest {
        var sprite: RavenSprite
        var kind: PerchKind
    }

    /// The raven standing on this screen, as it stands at rest, if one does.
    func restMuninn(_ p: RavenPlaces, screen: AppModel.Screen) -> Rest? {
        switch screen {
        case .done:
            guard let card = p.done else { return nil }
            if pairStands { return Rest(sprite: .facing(PairFlight.muninnRest(card: card), mirrored: true), kind: .done) }
            return Rest(sprite: .facing(Perches.rest(.done, card), mirrored: false), kind: .done)
        case .noCard:
            if guardianStands, let tile = p.inbox {
                return Rest(sprite: .facing(Perches.rest(.inbox, tile), mirrored: false), kind: .inbox)
            }
            if !guardianStands, !homeVisit, let card = p.waiting,
               p.roomAbove(card, unit: Perches.waitingUnit) {
                return Rest(sprite: .facing(Perches.rest(.waiting, card), mirrored: false), kind: .waiting)
            }
            return nil
        case .card:
            guard let card = p.card, p.roomAbove(card, unit: Perches.cardUnit) else { return nil }
            return Rest(sprite: .facing(Perches.rest(.card, card), mirrored: false), kind: .card)
        default:
            return nil
        }
    }

    private func huginnRest(_ backup: CGRect) -> RavenSprite {
        .facing(PairFlight.huginnRest(backup: backup), mirrored: false, tint: .huginn)
    }

    /// The raven as it is at `t`: where, which way, standing or flying, asleep.
    struct Seen {
        var pose: RavenPose
        var mirrored: Bool
        var standing: Bool
        var asleep: Bool
    }

    func muninnNow(_ t: Double) -> Seen? { muninnNow(t, seen, screen: screen, outcome: outcome) }

    private func muninnNow(_ t: Double, _ p: RavenPlaces, screen: AppModel.Screen, outcome: DoneOutcome) -> Seen? {
        let frame = compose(t, p, screen: screen, outcome: outcome)
        guard let sprite = frame.sprites.last(where: { $0.tint == .muninn && $0.opacity > 0.5 }) else { return nil }
        let p = sprite.pose
        return Seen(pose: p, mirrored: sprite.mirrored, standing: p.profile > 0.9 && p.fold > 0.9 && p.perched > 0.9,
                    asleep: asleep)
    }

    /// Whether the raven flying round the card being read is drawn here, still on its way.
    func hidesOrbitRaven(at t: Double) -> Bool {
        guard let act, act.kind == .reading else { return false }
        return t - act.since < act.length
    }

    private func orbitTime(_ t: Double, act: Act) -> Double {
        if let film = filmOrbitTime { return film }
        if let clock = orbitClock { return clock.time(at: t) }
        return t - act.since
    }

    /// Everything the stage draws at `t`.
    func compose(_ t: Double, _ p: RavenPlaces, screen: AppModel.Screen, outcome: DoneOutcome) -> StageFrame {
        var frame = StageFrame()
        var rest = true
        if let act, act.screen == screen {
            let at = t - act.since
            if at < act.length + (act.kind == .reading ? 0.05 : 0), draw(act, at, t, p, outcome, into: &frame) {
                rest = !act.replacesRest
            }
        }
        if rest {
            var behind: [RavenSprite] = []
            if pairStands, screen == .done, let backup = p.backup { behind.append(huginnRest(backup)) }
            if let r = restMuninn(p, screen: screen) { behind.append(livened(r, t)) }
            frame.sprites = behind + frame.sprites
        }
        return frame
    }

    private func draw(_ act: Act, _ at: Double, _ t: Double, _ p: RavenPlaces, _ outcome: DoneOutcome,
                      into frame: inout StageFrame) -> Bool {
        switch act.kind {
        case .landing:
            guard let card = p.done else { return false }
            let flight = RavenLanding(from: act.from, card: card, outcome: outcome)
            frame.sprites.append(.facing(flight.pose(at), mirrored: false))
        case .pair:
            guard let card = p.done, act.duet == nil else {
                // Not shown yet: the window has not said where Huginn's drive is.
                return p.done == nil
            }
            PairFlight(from: act.from).frame(at, card: card, backup: p.backup, working: p.working,
                                             window: p.window, into: &frame)
        case .home:
            guard let logo = p.logo, let flight = act.home else { return false }
            flight.frame(at, logo: logo, into: &frame)
        case .seal:
            SealGlow.frame(at, into: &frame)
        case .guardian:
            guard let tile = p.inbox else { return false }
            frame.sprites.append(.facing(GuardianFlight.landing(tile: tile, window: p.window).pose(at), mirrored: false))
        case .reading:
            guard let orbit = p.ellipse, let ring = p.orbit, let started = act.reading else { return false }
            let glyph = p.orbitGlyph
            let flight = started.perched(on: CGRect(x: ring.midX - glyph.width / 2, y: ring.midY - glyph.height / 2,
                                                    width: glyph.width, height: glyph.height))
            let pose = flight.pose(at, orbit: orbit, orbitTime: orbitTime(t, act: act))
            frame.sprites.append(.facing(pose, mirrored: flight.start.mirrored && at < flight.takeoffEnd))
        case .shy:
            guard let flight = act.shy else { return false }
            frame.sprites.append(flight.sprite(at))
        case .logo:
            guard let logo = p.logo else { return false }
            LogoPlay.frame(at, logo: logo, into: &frame)
        }
        return true
    }

    /// The raven at rest, with what it is doing now: asleep, a hop, a glance, looking at
    /// the mouse.
    private func livened(_ rest: Rest, _ t: Double) -> RavenSprite {
        var sprite = rest.sprite
        let base = sprite.pose
        var pose = base
        if asleep { pose = PerchMoments.asleep(base) }
        if let m = moment {
            let mt = t - m.since
            switch m.kind {
            case .hop: pose = PerchMoments.hop(base, mt, height: min(12, max(6, 110 * base.size)))
            case .glance: pose = PerchMoments.glance(base, mt)
            case .doze: pose = PerchMoments.doze(base, mt)
            case .rouse: pose = PerchMoments.rouse(base, mt)
            }
        }
        if curious, !asleep, !sprite.mirrored, moment == nil {
            let head = Perches.head(base, mirrored: false)
            var target = Follower.State()
            if let cursor {
                let dx = cursor.x - head.x, dy = cursor.y - head.y
                if dx < -6 { target.look = -0.62 * min(1, (-dx - 6) / 64) }
                if dx > 6 {
                    target.gaze = -min(1, (dx - 6) / 50)
                    target.tilt = 0.12 * min(1, (dx - 6) / 50)
                }
                if dy < -18 { target.tilt -= 0.08 * min(1, (-dy - 18) / 40) }
            }
            let now = follow.advance(to: target, at: t)
            pose.look = min(max(base.look + now.look, 0), 1)
            pose.gaze = now.gaze
            pose.tilt = base.tilt + now.tilt
            if let at = tiltAt { pose.tilt += 0.2 * sin(.pi * Motion.e(t, at, 0.8)) }
        }
        sprite.pose = pose
        return sprite
    }

    /// Where a click takes the raven at rest: its body and head only.
    func tapTarget(_ p: RavenPlaces, screen: AppModel.Screen) -> CGRect? {
        guard canMove, !inFilm, act == nil || act?.replacesRest == false, !pairStands,
              let rest = restMuninn(p, screen: screen) else { return nil }
        return Perches.body(rest.sprite.pose, mirrored: rest.sprite.mirrored)
    }

    // ---- for films and checks ---------------------------------------------------------------

    /// The flight from the copy's bar to the done screen's card, `time` seconds in.
    func filmLanding(from: CGPoint, at time: Double) {
        filmTime = time
        screen = .done
        act = Act(kind: .landing, screen: .done, since: 0, length: .infinity, from: from)
    }

    /// Any moment, by hand, from `since` on the film's clock.
    func filmAct(_ kind: Kind, since: Double, from: CGPoint = .zero, home: HomeFlight? = nil,
                 reading: ReadingFlight? = nil) {
        var a = Act(kind: kind, screen: screen, since: since, length: .infinity, from: from)
        a.home = home
        a.reading = reading
        switch kind {
        case .pair: a.length = PairFlight.length; pairStands = true
        case .home: a.length = home?.length ?? 2
        case .seal: a.length = SealGlow.length
        case .guardian: a.length = GuardianFlight.length; guardianStands = true
        case .reading: a.length = reading?.length ?? 1
        case .logo: a.length = LogoPlay.length
        case .landing, .shy: break
        }
        if kind == .home || kind == .seal { homeVisit = true }
        act = a
    }

    func filmClear() {
        act = nil
        moment = nil
        feather = nil
    }

    /// Starts a moment by hand, at the film's time.
    func film(_ kind: MomentKind) {
        let length: Double = switch kind {
        case .hop: PerchMoments.hopLength
        case .glance: PerchMoments.glanceLength
        case .doze: PerchMoments.dozeLength
        case .rouse: PerchMoments.rouseLength
        }
        if kind == .rouse { asleep = false }
        moment = Moment(kind: kind, since: now(), length: length)
    }

    func filmEndMoment(asleep: Bool = false) {
        moment = nil
        self.asleep = asleep
    }

    func filmCursor(_ point: CGPoint?) {
        cursor = point
        if point != nil, !curious { curious = true; curiousSince = now(); tiltAt = now() + 1.2 }
        if point == nil { curious = point != nil || follow.moving }
    }

    func filmShy() { startShy() }
    func filmSeen(_ places: RavenPlaces, screen: AppModel.Screen, outcome: DoneOutcome) {
        seen = places
        self.screen = screen
        self.outcome = outcome
    }
    func filmPairStands() { pairStands = true }
}

/// The head turning toward the mouse, a little late, as a spring settles.
struct Follower {
    struct State {
        var look = 0.0, gaze = 0.0, tilt = 0.0
    }

    private var value = State()
    private var last: Double?

    var moving: Bool { abs(value.look) + abs(value.gaze) + abs(value.tilt) > 0.002 }

    mutating func advance(to target: State, at t: Double) -> State {
        // After a pause (no picture drawn while the head was still), one picture's step.
        let gap = t - (last ?? t)
        let dt = gap > 0.1 ? 1.0 / 60 : max(gap, 0)
        last = t
        let k = 1 - exp(-dt * 7)
        value.look += (target.look - value.look) * k
        value.gaze += (target.gaze - value.gaze) * k
        value.tilt += (target.tilt - value.tilt) * k
        return value
    }
}

extension FilmClock {
    /// The time shown at `now`, on the Mac's monotonic clock.
    func time(at now: CFTimeInterval) -> Double { shown + (since.map { now - $0 } ?? 0) }
}

private struct RavenStageKey: EnvironmentKey {
    static let defaultValue: RavenStage? = nil
}

extension EnvironmentValues {
    /// The window's raven director, for the pictures that tell it things (the logo, the
    /// flight round a card being read).
    var ravenStage: RavenStage? {
        get { self[RavenStageKey.self] }
        set { self[RavenStageKey.self] = newValue }
    }
}

// ---- the layer ----------------------------------------------------------------------------------

/// What the stage says, over the whole window. Drawn again sixty times a second only while
/// something moves; at rest it is one still picture. It takes no click, but on the raven
/// that stands.
struct RavenLayer: View {
    @ObservedObject var stage: RavenStage
    var places: RavenPlaces
    var screen: AppModel.Screen
    var outcome: DoneOutcome

    var body: some View {
        ZStack(alignment: .topLeading) {
            TimelineView(.animation(minimumInterval: Pacing.interval, paused: !stage.moving)) { _ in
                let t = stage.now()
                let frame = stage.compose(t, places, screen: screen, outcome: outcome)
                ZStack(alignment: .topLeading) {
                    if let ghost = frame.ghost {
                        Group {
                            if let outcome = ghost.outcome {
                                DoneCard(outcome: outcome, height: ghost.card.height)
                            } else {
                                CardGlyph(color: Theme.amber)
                            }
                        }
                        .frame(width: ghost.card.width, height: ghost.card.height)
                        .scaleEffect(ghost.scale)
                        .opacity(ghost.opacity)
                        .position(x: ghost.card.midX, y: ghost.card.midY)
                    }
                    Canvas { context, _ in
                        RavenMeter.mark()
                        Self.paint(frame, logo: places.logo, feather: stage.feather, at: t, in: context)
                        if let pointer = stage.filmPointer { Self.pointer(pointer, in: context) }
                    }
                }
            }
            .allowsHitTesting(false)
            if let target = stage.tapTarget(places, screen: screen) {
                Color.clear
                    .contentShape(Ellipse())
                    .frame(width: target.width, height: target.height)
                    .position(x: target.midX, y: target.midY)
                    .onTapGesture { stage.ravenTapped() }
            }
        }
        .frame(width: places.window.width, height: places.window.height, alignment: .topLeading)
        .onAppear { stage.saw(places, screen: screen, outcome: outcome) }
        .onChange(of: places) { _, now in stage.saw(now, screen: screen, outcome: outcome) }
        .onChange(of: outcome) { _, now in stage.saw(places, screen: screen, outcome: now) }
        .accessibilityHidden(true)
    }

    static func paint(_ frame: StageFrame, logo: CGRect?, feather: FeatherFall?, at t: Double,
                      in context: GraphicsContext) {
        if let logo {
            if frame.emptyLogo > 0.001, let patch = LogoGeometry.emptyPatch {
                var c = context
                c.opacity = frame.emptyLogo
                c.draw(Image(decorative: patch, scale: 1).interpolation(.high),
                       in: LogoGeometry.patchRect(in: logo))
            }
            if let g = frame.glow { glow(g, logo: logo, in: context) }
        }
        for ripple in frame.ripples {
            let r = 10 + 22 * ripple.progress
            var c = context
            c.opacity = 0.55 * (1 - ripple.progress)
            c.stroke(Path(ellipseIn: CGRect(x: ripple.center.x - r, y: ripple.center.y - r * 0.7,
                                            width: 2 * r, height: 1.4 * r)),
                     with: .color(Theme.green), lineWidth: 1.2)
        }
        for trail in frame.trails where trail.points.count > 1 {
            for i in 1..<trail.points.count {
                var line = Path()
                line.move(to: trail.points[i - 1])
                line.addLine(to: trail.points[i])
                var c = context
                c.opacity = 0.22 * frame.trailStrength * Double(i) / Double(trail.points.count)
                c.stroke(line, with: .color(trail.tint.bodyColor),
                         style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
        }
        for sprite in frame.sprites { sprite.draw(in: context) }
        feather?.draw(t - (feather?.born ?? 0), in: context)
    }

    /// Films only: where the mouse is, drawn as the Mac draws it.
    private static func pointer(_ p: CGPoint, in context: GraphicsContext) {
        var arrow = Path()
        let shape: [(CGFloat, CGFloat)] = [(0, 0), (0, 16), (4, 12.5), (7, 19), (9.5, 18), (6.6, 11.6), (11.5, 11.5)]
        arrow.move(to: CGPoint(x: p.x + shape[0].0, y: p.y + shape[0].1))
        for (x, y) in shape.dropFirst() { arrow.addLine(to: CGPoint(x: p.x + x, y: p.y + y)) }
        arrow.closeSubpath()
        context.fill(arrow, with: .color(.black))
        context.stroke(arrow, with: .color(.white), lineWidth: 1.2)
    }

    /// A golden light going once round the logo's card, then gone into it.
    private static func glow(_ g: Double, logo: CGRect, in context: GraphicsContext) {
        let outline = LogoGeometry.outline(in: logo)
        let width = LogoGeometry.lineWidth(in: logo)
        let head = g * 1.15, tail = max(head - 0.35, 0)
        let fade = sin(.pi * min(max(g, 0), 1))
        var c = context
        c.opacity = fade
        if tail < 1 {
            let piece = outline.trimmedPath(from: tail, to: min(head, 1))
            var soft = c
            soft.addFilter(.blur(radius: width * 1.6))
            soft.stroke(piece, with: .color(Color(hex: 0xFFC97A)), style: StrokeStyle(lineWidth: width * 2.2, lineCap: .round))
            c.stroke(piece, with: .color(Color(hex: 0xFFE3B3)), style: StrokeStyle(lineWidth: width * 0.9, lineCap: .round))
        }
        // As it ends, the whole card is lit a moment, then not.
        let whole = Motion.e(g, 0.65, 0.2) * (1 - Motion.e(g, 0.85, 0.15))
        if whole > 0.01 {
            var w = context
            w.opacity = 0.55 * whole
            w.addFilter(.blur(radius: width))
            w.stroke(outline, with: .color(Color(hex: 0xFFC97A)), lineWidth: width * 1.4)
        }
    }
}

/// For `--raven-trial` only: when the raven's layer drew a picture.
enum RavenMeter {
    static var recording = false
    static var paints: [CFTimeInterval] = []
    static func mark() { if recording { paints.append(CACurrentMediaTime()) } }
}
