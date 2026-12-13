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
    /// What waits on the home screen, and whether the inbox's tile has its check mark.
    var inboxMood = InboxMood.clear
    var inboxBadge = false
    /// The card's screen says nothing on the card is new.
    var cardKnown = false
}

enum RavenPlace {
    /// The header's logo, and the header itself.
    case logo, header
    /// The card of the done screen, of a new card's screen, of the screen that waits.
    case done, card, waiting
    /// The inbox's tile on the home screen (`ravenInbox` says what waits there too).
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
        if value.card == nil {
            value.card = next.card
            value.cardKnown = next.cardKnown
        }
        value.waiting = value.waiting ?? next.waiting
        if value.inbox == nil {
            value.inbox = next.inbox
            value.inboxMood = next.inboxMood
            value.inboxBadge = next.inboxBadge
        }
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

    /// The inbox's tile, and what waits on the home screen: the raven stands on it and looks
    /// at what waits. `badge`: the tile has its check mark, which the raven keeps clear of.
    func ravenInbox(_ mood: InboxMood, badge: Bool) -> some View {
        transformAnchorPreference(key: RavenPlacesKey.self, value: .bounds) { value, anchor in
            value.inbox = anchor
            value.inboxMood = mood
            value.inboxBadge = badge
        }
    }

    /// The card over the title of a card's screen, when it is drawn large enough for a raven
    /// (`shown`); `known`: nothing on the card is new, the raven knows it.
    func ravenCard(_ shown: Bool, known: Bool) -> some View {
        transformAnchorPreference(key: RavenPlacesKey.self, value: .bounds) { value, anchor in
            guard shown else { return }
            value.card = anchor
            value.cardKnown = known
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
    var inboxMood = InboxMood.clear
    var inboxBadge = false
    var cardKnown = false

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
        inboxMood = anchors.inboxMood
        inboxBadge = anchors.inboxBadge
        cardKnown = anchors.cardKnown
    }

    var ellipse: OrbitPath.Ellipse? { orbit.map { OrbitPath.ellipse(frame: $0, glyph: orbitGlyph) } }

    /// Room over a picture for a raven of `unit` standing on it, under the header.
    func roomAbove(_ rect: CGRect, unit: CGFloat) -> Bool {
        rect.minY - Perches.height(unit) - 4 > (header?.maxY ?? 0)
    }

    /// The largest raven, up to `unit`, with room over `rect`; none under `least`.
    func unitAbove(_ rect: CGRect, unit: CGFloat, least: CGFloat) -> CGFloat? {
        let room = (rect.minY - 4 - (header?.maxY ?? 0)) / Perches.height(1)
        let fits = min(unit, room)
        return fits >= least ? fits : nil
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
///
/// One Muninn at a time: he is in the logo (his home), on one perch of the screen (the
/// card, the card that waits, the inbox, the done screen's card), or flying between them.
/// The higher moment wins and the lower one ends, nothing is queued for later: a card, an
/// eject, a change of screen first; then what ends a piece of work (a landing, the guardian);
/// then what you started (a hop, the flight round the picture, the logo); last what the
/// raven does by itself (a glance, a doze).
@MainActor
final class RavenStage: ObservableObject {
    enum Kind: Equatable {
        /// From the copy's bar to the done screen's card.
        case landing
        /// Huginn and Muninn.
        case pair
        /// An ejected card: back into the logo; or only the logo's light, with no raven to fly.
        case home, seal
        /// Out of the logo, where it rested after an eject, to the screen's perch.
        case emerge
        /// Nothing left to do on the home screen, by your own hand: once round over the inbox.
        case guardian
        /// From a perch, the logo or the air to the card being read.
        case reading
        /// From the flight round the card being read onto the card's screen.
        case settle
        /// From the edge of its perch, round the picture, to its other side.
        case edge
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
        var departure: LogoDeparture?
        /// The raven as it was when this began (the edge, the guardian, the card's screen):
        /// which way it faced, and whether it stood.
        var start: RavenPose?
        var startMirrored = false
        var startStanding = true
        /// The edge flight: which edge (-1 the left, 1 the right), how long it looks over it.
        var edge: CGFloat = 0
        var peek = 0.36
        /// Huginn's first time or a later one, until the window shows him.
        var duet: DuetLedger.Choice?

        /// What ends a piece of work comes before play.
        var rank: Int { kind == .edge || kind == .logo ? 1 : 2 }
        /// What it draws takes the place of the raven at rest.
        var replacesRest: Bool { kind != .logo && kind != .seal }
    }

    enum MomentKind: Equatable {
        /// Clicked: up and down where it stands (a perch with no room along it), or along
        /// its edge.
        case hop, sidehop
        /// By itself: a look at the card, at a card it knows, into the inbox, toward the
        /// projects' list, a tilt of the head.
        case glance, recognize, peer, list, muse
        /// "Hide for now" with more to do; the logo clicked while it stands elsewhere.
        case nod, regard
        case doze, rouse
    }

    struct Moment {
        var kind: MomentKind
        var since: Double
        var length: Double
        /// A hop along the edge: how far, how long in the air, which way it faced before
        /// (when it turns round); `quiet`: back toward the middle by itself.
        var dx: CGFloat = 0
        var air = 0.0
        var turnFrom: Bool?
        var quiet = false
        /// The pose it was in when this cut another moment short.
        var from: RavenPose?

        /// Started by you: nothing the raven does by itself replaces it.
        var yours: Bool {
            switch kind {
            case .hop, .nod, .regard, .rouse: return true
            case .sidehop: return !quiet
            default: return false
            }
        }
        /// When a hop's feet are down again: a click then is a new hop.
        var landed: Double { kind == .sidehop ? PerchMoments.hopPush + air + 0.2 : length }
    }

    /// Where on its perch the raven stands on this visit, which way it faces, and the hops
    /// it made: the way they went, how many in a row, when the last one landed.
    struct Spot: Equatable {
        var kind: PerchKind?
        var shift: CGFloat = 0
        var mirrored = false
        var way: CGFloat = 0
        var streak = 0
        var landed = 0.0
    }

    @Published private(set) var act: Act?
    @Published private(set) var moment: Moment?
    @Published private(set) var asleep = false
    @Published private(set) var feather: FeatherFall?
    @Published private(set) var curious = false
    /// The head is still turning after the mouse: pictures are drawn only then, not while
    /// the mouse rests near the raven.
    @Published private(set) var following = false
    /// For this visit of the screen: Huginn and Muninn stand on the done screen.
    @Published private(set) var pairStands = false
    /// After an eject the raven rests in the logo: no raven stands on a perch meanwhile.
    @Published private(set) var inLogo = false
    @Published private(set) var spot = Spot()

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

    /// How long the raven rests in the logo after an eject, from when the flight home ends;
    /// and after a change of screen meanwhile.
    static let logoRest = 2.85
    static let logoRestAgain = 1.0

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
    private var returnAt: Double?
    private var departureDue: Double?
    private var logoWait = RavenStage.logoRest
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
        let leftPerch = before == old.screen && !inLogo ? perch(old.places, screen: old.screen) : nil
        let leftHuginn = pairStands && before == .done ? old.places.backup.map { huginnRest($0) } : nil
        let leftCard = before == .done ? old.places.done : before == .card ? old.places.card : nil
        let leftOutcome = old.outcome
        // The raven flying round the card being read, as it is now.
        let orbiting = before == .reading ? old.places.ellipse.flatMap { e in
            orbitNow(t).map { OrbitPath.pose(time: $0, e) } } : nil
        let wasInLogo = inLogo
        newVisit()
        screen = now
        outcome = change.outcome
        guard canMove else {
            // Nothing flies: the raven simply stands where the screen has a place for it.
            inLogo = false
            departureDue = nil
            arm()
            return
        }
        if before == .running, now == .done, let from = change.spot {
            inLogo = false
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
            // Home into the logo; it comes out again a little later (`arm`).
            inLogo = true
            departureDue = nil
            logoWait = Self.logoRest
            if let leaving, !leaving.pose.isLogo {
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
        } else if now == .reading, let leaving, !leaving.pose.isLogo, before == .noCard || wasInLogo {
            inLogo = false
            var from = ReadingFlight.Start(pose: leaving.pose, mirrored: leaving.mirrored, asleep: leaving.asleep)
            if !leaving.standing {
                from.from = .flying
            } else if let perch = leftPerch, perch.kind == .inbox {
                // Off the inbox: it leaves from there, and the tile goes from under it.
                from.relocate = false
                from.ghost = StageGhost(rect: perch.rect, picture: .inbox(full: old.places.inboxMood == .photos,
                                                                          badge: perch.badge),
                                        opacity: 1, scale: 1)
            }
            startReading(from, at: t)
        } else if now == .reading, wasInLogo {
            inLogo = false
            startReading(ReadingFlight.Start(pose: RavenPose(), from: .logo), at: t)
        } else if before == .reading, now == .card, let orbiting {
            // Off the flight round the card, onto the card of its screen (home instead if the
            // screen has no room for him: `saw`).
            var act = Act(kind: .settle, screen: now, since: t, length: OrbitLanding.length)
            act.start = orbiting
            start(act)
            if seesNew, perch(seen, screen: now) == nil, seen.logo != nil { goHome(from: orbiting, since: t) }
        } else if before == .reading, let orbiting {
            // The card read, and a question or a message instead of its screen, or the card
            // pulled out: from the flight round the card, home into the logo. No light: that
            // is for an eject.
            goHome(from: orbiting, since: t)
        } else if wasInLogo {
            // Still at home in the logo: out a moment after the new screen is there.
            logoWait = Self.logoRestAgain
            departureDue = nil
        }
        arm()
    }

    /// From the air home into the logo, with no light; he comes out again once the screen
    /// has a perch for him.
    private func goHome(from pose: RavenPose, since t: Double) {
        inLogo = true
        departureDue = nil
        logoWait = Self.logoRest
        let flight = HomeFlight(start: .init(pose: pose, perched: false, glow: false))
        var act = Act(kind: .home, screen: screen, since: t, length: flight.length)
        act.home = flight
        start(act)
    }

    private func startReading(_ from: ReadingFlight.Start, at t: Double) {
        let flight = ReadingFlight(start: from)
        var act = Act(kind: .reading, screen: screen, since: t, length: flight.length)
        act.reading = flight
        start(act)
        if from.from == .perched {
            maybeFeather(born: t + flight.wakeEnd + 0.42, at: from.pose.center, rise: -32)
        }
    }

    /// "Clear the rest" or "Hide for now" answered. `finished`: nothing waits any more on
    /// the home screen, in the inbox, its clips or a project: the guardian comes. Otherwise,
    /// after "Hide for now" (`hid`), a nod.
    func inboxCleared(finished: Bool, hid: Bool) {
        guard screen == .noCard else { return }
        expire()
        let t = now()
        lastActivity = t
        if finished {
            if let act, act.rank >= 2, act.kind != .guardian { return }
            guard canMove else { return }
            if inLogo {
                startDeparture(celebrate: true)
                return
            }
            guard let rest = restMuninn(seen, screen: screen), rest.kind == .inbox,
                  let now = muninnNow(t) else { return }
            asleep = false
            spot = Spot(kind: .inbox)
            var act = Act(kind: .guardian, screen: screen, since: t, length: 0)
            act.start = now.pose
            act.startMirrored = now.mirrored
            act.startStanding = now.standing
            act.length = PerchLoop(start: now.pose, startMirrored: now.mirrored, standing: now.standing,
                                   feet: .zero, unit: rest.sprite.pose.size).length
            start(act)
            if now.standing { maybeFeather(born: t + 0.42, at: now.pose.center, rise: -30) }
        } else if hid {
            guard canMove, act == nil, restMuninn(seen, screen: screen) != nil else { return }
            if asleep {
                rouse()
                return
            }
            // Never queued: a nod already playing, or a hop, is left alone.
            if let moment, moment.yours { return }
            startMoment(.nod, PerchMoments.nodLength)
        }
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
            departureDue = nil
            logoWait = Self.logoRestAgain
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
            // No rest in the logo: the raven simply stands on the screen's perch.
            inLogo = false
            departureDue = nil
        }
        arm()
    }

    /// The layer laid the window out again: a raven may now have somewhere to stand.
    func saw(_ places: RavenPlaces, screen now: AppModel.Screen, outcome: DoneOutcome? = nil) {
        let before = seen
        let perchBefore = perch(before, screen: screen)?.kind
        if now != screen { left = (screen, seen, self.outcome) }
        seen = places
        let changed = now != screen
        screen = now
        if let outcome { self.outcome = outcome }
        settleDuet()
        let perchNow = perch(places, screen: now)?.kind
        // Coming down onto the card's screen, and the screen, laid out, has no room for him
        // (a small window): home into the logo instead.
        if let act, act.kind == .settle, act.screen == now, perchNow == nil, places.logo != nil, let from = act.start {
            goHome(from: from, since: act.since)
        }
        // A new picture to stand on: the long wait before sleep starts from now.
        if perchNow != perchBefore { lastActivity = self.now() }
        if !changed, perchNow != perchBefore {
            // Another picture to stand on (the inbox for the card that waits): from its
            // own place, and whatever it was doing on the other one ends.
            spot = Spot()
            if moment != nil {
                momentEnds?.cancel()
                moment = nil
            }
            asleep = false
            glances = 0
            nextGlance = nil
            sleepDelay = nil
            returnAt = nil
            arm()
        } else if (before.waiting == nil) != (places.waiting == nil) || (before.card == nil) != (places.card == nil)
                    || (before.inbox == nil) != (places.inbox == nil) || before.cardKnown != places.cardKnown {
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
              let rest = restMuninn(seen, screen: screen) else {
            leaveCursor()
            return
        }
        let head = Perches.head(rest.sprite.pose, mirrored: rest.sprite.mirrored)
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

    /// A click on the raven that stands, at `point`: surprised, it hops along its edge, away
    /// from the click; clicked again, it hops on the same way, a little farther each time,
    /// to the edge; clicked at the edge, it looks down over it and flies round its picture
    /// to the other side. Asleep, it wakes. A click while it is in the air does nothing.
    func ravenTapped(at point: CGPoint? = nil) {
        expire()
        guard canMove, act == nil, !pairStands else { return }
        let t = now()
        lastActivity = t
        if asleep {
            rouse()
            return
        }
        if let m = moment, m.yours, t - m.since < m.landed { return }
        guard let rest = restMuninn(seen, screen: screen), let perch = rest.perch else { return }
        let here = spot.kind == perch.kind ? spot : Spot(kind: perch.kind)
        let x = perch.feet(here.shift).x
        let span = perch.span
        let width = span.upperBound - span.lowerBound
        let base = min(12, max(4, width * 0.2))
        func room(_ way: CGFloat) -> CGFloat { way < 0 ? x - span.lowerBound : span.upperBound - x }
        let edgeAt = max(1.5, 0.3 * base)
        // The way: as the hops before went, if they were just now; or away from the click.
        var way = here.way
        var streak = here.streak
        if way == 0 || t - here.landed > 3.5 {
            streak = 0
            let body = Perches.body(rest.sprite.pose, mirrored: rest.sprite.mirrored)
            way = point.map { $0.x > body.midX ? -1 : 1 } ?? (dice.next() < 0.5 ? -1 : 1)
            // Nowhere to go that way: the other way, while there is room there.
            if room(way) < edgeAt, room(-way) >= edgeAt { way = -way }
        }
        if room(way) < edgeAt {
            if room(-way) < edgeAt {
                // A perch with no room along it: up and down where it stands.
                lastTapHop(rest)
                return
            }
            startEdge(rest, perch: perch, way: way)
            return
        }
        let far = base * min(1 + 0.3 * CGFloat(streak), 1.8) * CGFloat(dice.uniform(0.88, 1.12))
        let dx = way * min(far, room(way))
        let air = PerchMoments.hopAir(dx, jitter: dice.uniform(-0.03, 0.03))
        let mirrored = way > 0
        let from = moment.map { momentPose(rest.sprite.pose, $0, t - $0.since, mirrored: rest.sprite.mirrored) }
        spot = Spot(kind: perch.kind, shift: perch.clamped(here.shift + dx), mirrored: mirrored, way: way,
                    streak: streak + 1, landed: t + PerchMoments.hopPush + air)
        returnAt = nil
        var m = Moment(kind: .sidehop, since: t, length: PerchMoments.hopLength(air: air), dx: dx, air: air)
        m.turnFrom = here.mirrored != mirrored ? here.mirrored : nil
        m.from = from
        startMoment(m)
    }

    /// Up and down where it stands: a perch too narrow to hop along.
    private func lastTapHop(_ rest: Rest) {
        startMoment(Moment(kind: .hop, since: now(), length: PerchMoments.hopLength))
    }

    /// At the edge: it looks over it, takes off, flies round its picture and lands on its
    /// other side, facing the middle.
    private func startEdge(_ rest: Rest, perch: Perch, way: CGFloat) {
        let t = now()
        let span = perch.span
        let width = span.upperBound - span.lowerBound
        // The other side: a quarter of the way in from its end, give or take.
        let k = CGFloat(dice.uniform(0.18, 0.32))
        let to = way > 0 ? span.lowerBound + width * k : span.upperBound - width * k
        let landMirrored = way > 0
        var act = Act(kind: .edge, screen: screen, since: t, length: 0)
        act.start = rest.sprite.pose
        act.startMirrored = rest.sprite.mirrored
        act.edge = way
        act.peek = 0.15 + dice.uniform(0.15, 0.25)
        act.length = EdgeFlight(start: rest.sprite.pose, startMirrored: rest.sprite.mirrored, feet: .zero,
                                landMirrored: landMirrored, edge: way, peek: act.peek).length
        spot = Spot(kind: perch.kind, shift: perch.clamped(to - perch.home.x), mirrored: landMirrored)
        returnAt = nil
        start(act)
        maybeFeather(born: t + act.peek + 0.42, at: rest.sprite.pose.center, rise: -24)
    }

    /// Back toward the middle of its perch, by itself, a while after the last hop.
    private func hopHome(_ rest: Rest) {
        guard let perch = rest.perch, spot.kind == perch.kind else { return }
        let t = now()
        let dx = max(-14, min(14, -spot.shift))
        let air = PerchMoments.hopAir(dx, jitter: 0)
        let mirrored = dx > 0
        let before = spot.mirrored
        spot = Spot(kind: perch.kind, shift: perch.clamped(spot.shift + dx), mirrored: mirrored,
                    landed: t + PerchMoments.hopPush + air)
        var m = Moment(kind: .sidehop, since: t, length: PerchMoments.hopLength(air: air), dx: dx, air: air)
        m.turnFrom = before != mirrored ? before : nil
        m.quiet = true
        startMoment(m)
    }

    private func rouse() {
        asleep = false
        sleepDelay = nil
        startMoment(.rouse, PerchMoments.rouseLength)
    }

    /// A click on the logo. Resting in it after an eject: the raven comes out now, to the
    /// screen's perch. Standing elsewhere: it looks toward the logo a moment, and no other
    /// raven comes. Otherwise, when no raven flies on the screen: the logo's raven comes
    /// alive a moment, then is the logo again.
    func logoTapped() {
        expire()
        guard canMove, act == nil, seen.logo != nil else { return }
        lastActivity = now()
        if inLogo, perch(seen, screen: screen) != nil {
            startDeparture()
            return
        }
        if !inLogo, restMuninn(seen, screen: screen) != nil {
            if asleep { return }
            if let moment, moment.yours { return }
            startMoment(.regard, PerchMoments.regardLength)
            return
        }
        // A raven flies on these screens already: the logo stays the logo.
        if [.running, .comparing, .reading].contains(screen) || moment != nil { return }
        start(Act(kind: .logo, screen: screen, since: now(), length: LogoPlay.length))
    }

    // ---- the moments --------------------------------------------------------------------

    private func landingLength(_ outcome: DoneOutcome) -> Double {
        (outcome.celebrates ? 1.3 : 1.0) + 1.15
    }

    /// Out of the logo, to the screen's perch: after the rest that follows an eject, at a
    /// click on the logo, or (`celebrate`) when your own action just left nothing to do.
    private func startDeparture(celebrate: Bool = false) {
        guard inLogo, let perch = perch(seen, screen: screen) else { return }
        inLogo = false
        departureDue = nil
        spot = Spot(kind: perch.kind)
        let departure = LogoDeparture(feet: perch.home, unit: perch.unit,
                                      after: LogoDeparture.after(perch.kind, mood: seen.inboxMood),
                                      celebrate: celebrate)
        var act = Act(kind: .emerge, screen: screen, since: now(), length: departure.length)
        act.departure = departure
        start(act)
    }

    private func start(_ act: Act) {
        ends?.cancel()
        moment = nil
        momentEnds?.cancel()
        timer?.cancel()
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
        startMoment(Moment(kind: kind, since: now(), length: length))
    }

    private func startMoment(_ m: Moment) {
        momentEnds?.cancel()
        timer?.cancel()
        moment = m
        guard !inFilm else { return }
        momentEnds = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(m.length * 1_000_000_000))
            guard let self, !Task.isCancelled, self.moment?.since == m.since else { return }
            self.moment = nil
            if m.kind == .doze { self.asleep = true }
            self.arm()
        }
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

    /// A new screen: nothing of the last one goes on. Where it rests (the logo) stays.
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
        spot = Spot()
        glances = 0
        nextGlance = nil
        sleepDelay = nil
        returnAt = nil
        lastActivity = now()
    }

    // ---- one-shot wake-ups: out of the logo, a glance, a doze, back to the middle ------------

    /// What the raven does next by itself.
    enum Wake: Equatable {
        /// Out of the logo, to the screen's perch.
        case depart
        /// A look at the card, into the inbox, toward the projects; a tilt of the head.
        case glance
        case doze
        /// Back toward the middle of its perch.
        case back
    }

    /// The next thing the raven does by itself, and when; nothing while something plays.
    func nextWake() -> (at: Double, what: Wake)? {
        expire()
        guard canMove, act == nil, moment == nil else { return nil }
        let t = now()
        if inLogo {
            // Out of the logo once the screen has a perch, a while after the flight home.
            guard perch(seen, screen: screen) != nil else { return nil }
            if departureDue == nil { departureDue = t + logoWait }
            return (departureDue!, .depart)
        }
        guard !pairStands, let rest = restMuninn(seen, screen: screen) else { return nil }
        var next: (at: Double, what: Wake)?
        func sooner(_ at: Double, _ what: Wake) {
            if next == nil || at < next!.at { next = (at, what) }
        }
        let kind = rest.kind
        if kind == .waiting || kind == .inbox, !asleep {
            if sleepDelay == nil { sleepDelay = kind == .waiting ? dice.uniform(60, 90) : dice.uniform(100, 160) }
            sooner(lastActivity + sleepDelay!, .doze)
        }
        if kind == .card || kind == .inbox, glances < 3, !asleep {
            if nextGlance == nil {
                let first = glances == 0
                nextGlance = t + (kind == .card ? (first && seen.cardKnown ? dice.uniform(1.2, 2.4)
                                                   : first ? dice.uniform(25, 45) : dice.uniform(40, 70))
                                                : first ? dice.uniform(20, 40) : dice.uniform(45, 90))
            }
            sooner(nextGlance!, .glance)
        }
        if spot.kind == kind, abs(spot.shift) > 1, !asleep {
            if returnAt == nil { returnAt = max(t, spot.landed) + dice.uniform(25, 40) }
            sooner(returnAt!, .back)
        }
        return next
    }

    /// One wake-up for the next thing, cancelled and set again whenever something changes.
    /// Nothing ticks in between.
    private func arm() {
        timer?.cancel()
        timer = nil
        guard !inFilm, let next = nextWake() else { return }
        let wait = next.at - now()
        timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(wait, 0.05) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.wake()
        }
    }

    private func wake() {
        let t = now()
        guard let next = nextWake() else { return }
        guard t >= next.at - 0.05 else { return arm() }
        switch next.what {
        case .depart:
            startDeparture()
        case .doze:
            startMoment(.doze, PerchMoments.dozeLength)
        case .back:
            returnAt = nil
            if let rest = restMuninn(seen, screen: screen) { hopHome(rest) }
        case .glance:
            guard let rest = restMuninn(seen, screen: screen) else { return arm() }
            glances += 1
            nextGlance = nil
            if rest.kind == .card {
                if seen.cardKnown, glances == 1 {
                    startMoment(.recognize, PerchMoments.recognizeLength)
                } else {
                    startMoment(.glance, PerchMoments.glanceLength)
                }
            } else {
                switch seen.inboxMood {
                case .photos: startMoment(.peer, PerchMoments.peerLength)
                case .projects: startMoment(.list, PerchMoments.listLength)
                case .clear: startMoment(.muse, PerchMoments.museLength)
                }
            }
        }
    }

    /// In films nothing waits on a timer: what is over is cleared when something new comes.
    private func expire() {
        guard inFilm else { return }
        let t = now()
        if let act, t - act.since >= act.length {
            self.act = nil
            lastActivity = act.since + act.length
        }
        if let m = moment, t - m.since >= m.length {
            moment = nil
            if m.kind == .doze { asleep = true }
        }
    }

    // ---- what the window shows ------------------------------------------------------------

    struct Rest {
        var sprite: RavenSprite
        var kind: PerchKind
        /// The picture it stands on (not for the pair, who stay where they landed).
        var perch: Perch?
    }

    /// The picture a raven stands on, on this screen, when it has room to.
    func perch(_ p: RavenPlaces, screen: AppModel.Screen) -> Perch? {
        switch screen {
        case .done:
            guard let card = p.done else { return nil }
            return Perch(kind: .done, rect: card, unit: Perches.unit(.done, card))
        case .noCard:
            if let tile = p.inbox {
                guard let unit = p.unitAbove(tile, unit: Perches.inboxUnit, least: 0.05) else { return nil }
                return Perch(kind: .inbox, rect: tile, unit: unit, badge: p.inboxBadge)
            }
            if let card = p.waiting, p.roomAbove(card, unit: Perches.waitingUnit) {
                return Perch(kind: .waiting, rect: card, unit: Perches.waitingUnit)
            }
            return nil
        case .card:
            guard let card = p.card, p.roomAbove(card, unit: Perches.cardUnit) else { return nil }
            return Perch(kind: .card, rect: card, unit: Perches.cardUnit)
        default:
            return nil
        }
    }

    /// The raven standing on this screen, as it stands at rest, if one does.
    func restMuninn(_ p: RavenPlaces, screen: AppModel.Screen) -> Rest? {
        if inLogo { return nil }
        if screen == .done, pairStands, let card = p.done {
            return Rest(sprite: .facing(PairFlight.muninnRest(card: card), mirrored: true), kind: .done)
        }
        guard let perch = perch(p, screen: screen) else { return nil }
        let at = spot.kind == perch.kind ? spot : Spot()
        return Rest(sprite: .facing(perch.rest(shift: at.shift, mirrored: at.mirrored), mirrored: at.mirrored),
                    kind: perch.kind, perch: perch)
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
        // A raven turning round is taken as it will stand.
        let mirrored = sprite.squash < 0 ? !sprite.mirrored : sprite.mirrored
        var pose = p
        if sprite.squash < 0 { pose.center.x = Perches.centerX(feet: sprite.pivot, unit: p.size, mirrored: mirrored) }
        return Seen(pose: pose, mirrored: mirrored, standing: p.profile > 0.9 && p.fold > 0.9 && p.perched > 0.9,
                    asleep: asleep)
    }

    /// Whether the raven flying round the card being read is drawn here, still on its way.
    func hidesOrbitRaven(at t: Double) -> Bool {
        guard let act, act.kind == .reading else { return false }
        return t - act.since < act.length
    }

    /// Where the flight round the card being read is on its own clock.
    private func orbitNow(_ t: Double) -> Double? {
        if let film = filmOrbitTime { return film }
        return orbitClock?.time(at: t)
    }

    private func orbitTime(_ t: Double, act: Act) -> Double {
        orbitNow(t) ?? (t - act.since)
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
        case .emerge:
            guard let logo = p.logo, var flight = act.departure, let perch = perch(p, screen: screen) else {
                return false
            }
            flight.feet = perch.home
            flight.unit = perch.unit
            frame.emptyLogo = flight.emptyLogo(at)
            frame.sprites.append(.facing(flight.pose(at, logo: logo), mirrored: false))
        case .guardian:
            guard let start = act.start, let perch = perch(p, screen: screen), perch.kind == .inbox else { return false }
            let loop = PerchLoop(start: start, startMirrored: act.startMirrored, standing: act.startStanding,
                                 feet: perch.home, unit: perch.unit)
            frame.sprites.append(loop.sprite(at))
        case .reading:
            guard let orbit = p.ellipse, let ring = p.orbit, let started = act.reading else { return false }
            let glyph = p.orbitGlyph
            let flight = started.perched(on: CGRect(x: ring.midX - glyph.width / 2, y: ring.midY - glyph.height / 2,
                                                    width: glyph.width, height: glyph.height))
            let pose = flight.pose(at, orbit: orbit, orbitTime: orbitTime(t, act: act), logo: p.logo)
            flight.frame(at, into: &frame)
            frame.sprites.append(.facing(pose, mirrored: flight.start.mirrored && at < flight.takeoffEnd
                                            && flight.start.from == .perched))
        case .settle:
            guard let from = act.start, let perch = perch(p, screen: screen) else { return false }
            frame.sprites.append(.facing(OrbitLanding(from: from).pose(at, feet: perch.home, unit: perch.unit),
                                         mirrored: false))
        case .edge:
            guard let start = act.start, let rest = restMuninn(p, screen: screen) else { return false }
            let flight = EdgeFlight(start: start, startMirrored: act.startMirrored,
                                    feet: CGPoint(x: Perches.feetX(rest.sprite.pose, mirrored: rest.sprite.mirrored),
                                                  y: rest.perch?.home.y ?? start.center.y),
                                    landMirrored: rest.sprite.mirrored, edge: act.edge, peek: act.peek)
            frame.sprites.append(flight.sprite(at))
        case .logo:
            guard let logo = p.logo else { return false }
            LogoPlay.frame(at, logo: logo, into: &frame)
        }
        return true
    }

    /// The pose of a moment, `mt` seconds in, from the raven at rest.
    private func momentPose(_ base: RavenPose, _ m: Moment, _ mt: Double, mirrored: Bool) -> RavenPose {
        switch m.kind {
        case .hop: return PerchMoments.hop(base, mt, height: min(12, max(6, 110 * base.size)))
        case .sidehop: return PerchMoments.sidehop(base, mt, dx: m.dx, air: m.air, quiet: m.quiet)
        case .glance: return PerchMoments.glance(base, mt)
        case .recognize: return PerchMoments.recognize(base, mt)
        case .peer: return PerchMoments.peer(base, mt)
        case .list: return PerchMoments.list(base, mt)
        case .muse: return PerchMoments.muse(base, mt)
        case .nod: return PerchMoments.nod(base, mt)
        case .regard:
            // Toward the logo, up and to the left: in profile if it faces that way, or a
            // look up over its shoulder.
            var p = base
            let k = PerchMoments.regard(mt)
            p.look = Motion.mix(base.look, mirrored ? 0.8 : 0.12, k)
            p.tilt = base.tilt + (mirrored ? 0.2 : 0.3) * k
            p.blink = 1 - 0.92 * sin(.pi * Motion.e(mt, 0.95, 0.15))
            return p
        case .doze: return PerchMoments.doze(base, mt)
        case .rouse: return PerchMoments.rouse(base, mt)
        }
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
            pose = momentPose(base, m, mt, mirrored: sprite.mirrored)
            if let from = m.from { pose = RavenPose.blend(from, pose, Motion.e(mt, 0, 0.14)) }
        }
        if curious, !asleep, moment == nil {
            let head = Perches.head(base, mirrored: sprite.mirrored)
            var target = Follower.State()
            if let cursor {
                // Facing right, what is ahead of it is on the other side.
                let dx = (cursor.x - head.x) * (sprite.mirrored ? -1 : 1), dy = cursor.y - head.y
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
        // A hop that turns it round: in the air it turns, drawn narrower and then the other
        // way, round the middle of its feet.
        if let m = moment, m.kind == .sidehop, let old = m.turnFrom, old != sprite.mirrored {
            let k = (t - m.since - PerchMoments.hopPush) / PerchMoments.turnTime
            if k < 1 {
                let feet = Perches.feetX(pose, mirrored: sprite.mirrored)
                var turned = pose
                turned.center.x = Perches.centerX(feet: feet, unit: pose.size, mirrored: old)
                sprite = .facing(turned, mirrored: old)
                sprite.squash = cos(.pi * min(max(k, 0), 1))
                sprite.pivot = feet
            }
        }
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
        case .home: a.length = home?.length ?? 2; inLogo = true
        case .seal: a.length = SealGlow.length; inLogo = true
        case .reading: a.length = reading?.length ?? 1; inLogo = false
        case .logo: a.length = LogoPlay.length
        case .landing, .emerge, .guardian, .settle, .edge: break
        }
        act = a
    }

    /// Out of the logo, by hand, from `since`.
    func filmDeparture(since: Double, celebrate: Bool = false) {
        guard let perch = perch(seen, screen: screen) else { return }
        inLogo = false
        spot = Spot(kind: perch.kind)
        let departure = LogoDeparture(feet: perch.home, unit: perch.unit,
                                      after: LogoDeparture.after(perch.kind, mood: seen.inboxMood),
                                      celebrate: celebrate)
        var a = Act(kind: .emerge, screen: screen, since: since, length: departure.length)
        a.departure = departure
        act = a
    }

    /// The raven resting in the logo, or not.
    func filmInLogo(_ on: Bool) { inLogo = on }

    /// From the flight round the card onto the card's screen, by hand.
    func filmSettle(since: Double, from: RavenPose) {
        var a = Act(kind: .settle, screen: screen, since: since, length: OrbitLanding.length)
        a.start = from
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
        case .sidehop: PerchMoments.hopLength(air: 0.3)
        case .glance: PerchMoments.glanceLength
        case .recognize: PerchMoments.recognizeLength
        case .peer: PerchMoments.peerLength
        case .list: PerchMoments.listLength
        case .muse: PerchMoments.museLength
        case .nod: PerchMoments.nodLength
        case .regard: PerchMoments.regardLength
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

    /// A click on the raven, as the window would send it, at the film's time: the moment or
    /// the flight it starts plays on the film's clock.
    func filmTap(at point: CGPoint?) {
        let wasFilm = filmTime
        ravenTapped(at: point)
        filmTime = wasFilm
    }

    func filmLogoTap() { logoTapped() }

    /// What the raven would do by itself now, done at the film's time if it is due.
    func filmWake() { wake() }

    func filmCleared(finished: Bool, hid: Bool) { inboxCleared(finished: finished, hid: hid) }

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
                            switch ghost.picture {
                            case .done(let outcome): DoneCard(outcome: outcome, height: ghost.rect.height)
                            case .card: CardGlyph(color: Theme.amber)
                            case .inbox(let full, let badge):
                                IconTile(symbol: full ? "tray.full" : "tray", size: ghost.rect.width,
                                         badge: badge ? "checkmark" : nil)
                            }
                        }
                        .frame(width: ghost.rect.width, height: ghost.rect.height)
                        .scaleEffect(ghost.scale)
                        .opacity(ghost.opacity)
                        .position(x: ghost.rect.midX, y: ghost.rect.midY)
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
                    .onTapGesture(coordinateSpace: .named(RootView.space)) { stage.ravenTapped(at: $0) }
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
