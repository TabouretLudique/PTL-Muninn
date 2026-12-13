import AppKit
import SwiftUI

// The raven on its perches: where on a picture's top edge he can stand, the small things he
// does there (a hop along the edge, a look at the logo, a nod), and the flights that start
// or end on a perch (out of the logo after an eject, round the picture from its edge, round
// once over the inbox, from the card being read onto the card's screen). Each is a pure
// function of the time, as in `RavenActs`, so the films draw the window's own pictures.

// ---- one pose turning into another -----------------------------------------------------------

extension RavenPose {
    /// `a` turning into `b`, every value `k` of the way (the heading the short way round).
    static func blend(_ a: RavenPose, _ b: RavenPose, _ k: Double) -> RavenPose {
        if k <= 0 { return a }
        if k >= 1 { return b }
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * k }
        var p = b
        p.travel = m(a.travel, b.travel)
        p.center = Motion.mix(a.center, b.center, k)
        p.size = a.size + (b.size - a.size) * k
        p.heading = Motion.mixAngle(a.heading, b.heading, k)
        p.bank = m(a.bank, b.bank)
        p.sweep = m(a.sweep, b.sweep)
        p.sweepTips = m(a.sweepTips, b.sweepTips)
        p.profile = m(a.profile, b.profile)
        p.fold = m(a.fold, b.fold)
        p.fan = m(a.fan, b.fan)
        p.legs = m(a.legs, b.legs)
        p.perched = m(a.perched, b.perched)
        p.dip = m(a.dip, b.dip)
        p.look = m(a.look, b.look)
        p.tilt = m(a.tilt, b.tilt)
        p.blink = m(a.blink, b.blink)
        p.gaze = m(a.gaze, b.gaze)
        p.glow = m(a.glow, b.glow)
        p.warm = m(a.warm, b.warm)
        p.ripple = m(a.ripple, b.ripple)
        p.dim = m(a.dim, b.dim)
        p.tuck = m(a.tuck, b.tuck)
        p.fluff = m(a.fluff, b.fluff)
        return p
    }
}

extension Perches {
    /// The middle of the feet of `pose` (standing) as the window draws it: drawn mirrored,
    /// the raven's feet are on the other side of its middle.
    static func feetX(_ pose: RavenPose, mirrored: Bool) -> CGFloat {
        pose.center.x + (mirrored ? -1 : 1) * RavenRig.feetMiddle * pose.size
    }

    /// Where the middle of the raven must be for the window to draw its feet at `x`.
    static func centerX(feet x: CGFloat, unit: CGFloat, mirrored: Bool) -> CGFloat {
        x - (mirrored ? -1 : 1) * RavenRig.feetMiddle * unit
    }

    /// Standing at rest with the middle of its feet at `feet`, facing left, or right when
    /// drawn mirrored.
    static func standing(feet: CGPoint, unit: CGFloat, mirrored: Bool, look: Double = 1) -> RavenPose {
        var p = RavenPose.perched(feet: feet, unit: unit, look: look)
        p.center.x = centerX(feet: feet.x, unit: unit, mirrored: mirrored)
        return p
    }

    /// The feet to give a landing (which lands facing left) so the raven drawn mirrored
    /// stands with its feet at `feet`.
    static func landing(feet: CGPoint, unit: CGFloat, mirrored: Bool) -> CGPoint {
        mirrored ? CGPoint(x: feet.x + 2 * RavenRig.feetMiddle * unit, y: feet.y) : feet
    }
}

// ---- where on the picture ----------------------------------------------------------------------

/// What waits on the home screen, as the raven on the inbox sees it.
enum InboxMood: Equatable {
    /// Photos or clips wait in the inbox.
    case photos
    /// Only project folders wait, in their list under the inbox.
    case projects
    /// Nothing waits.
    case clear
}

/// One picture the raven stands on, as the window lays it out: its top edge, and how large
/// the raven is there.
struct Perch: Equatable {
    var kind: PerchKind
    var rect: CGRect
    var unit: CGFloat
    /// The inbox's tile has its check mark in its top corner: the raven keeps clear of it.
    var badge = false

    /// The middle of its feet where it stands when nothing moved it.
    var home: CGPoint { Perches.feet(kind, rect) }

    /// How far along the top edge the middle of its feet may go: the flat part of the edge
    /// only, the feet's own width kept on it. The card: from its rounded corner on the left
    /// to where its corner is cut on the right. The inbox's tile: between its rounded
    /// corners, and short of its check mark.
    var span: ClosedRange<CGFloat> {
        let half = 18 * unit + 0.8
        var lo: CGFloat, hi: CGFloat
        switch kind {
        case .done, .card, .waiting:
            // The card as `CardGlyph` draws it: 780 units high, its edge flat from 272 to 668.
            let s = rect.height / 780
            lo = rect.minX + (272 - 222) * s
            hi = rect.minX + (668 - 222) * s
        case .inbox:
            lo = rect.minX + rect.width * 0.28
            hi = rect.maxX - rect.width * (badge ? 0.36 : 0.28)
        }
        lo += half
        hi -= half
        let x = home.x
        return min(lo, x)...max(hi, x)
    }

    /// Where its feet are, moved `shift` points along the edge (and never off it).
    func feet(_ shift: CGFloat) -> CGPoint {
        let s = span
        return CGPoint(x: min(max(home.x + shift, s.lowerBound), s.upperBound), y: home.y)
    }

    /// `shift` as it can be: on the flat part of the edge.
    func clamped(_ shift: CGFloat) -> CGFloat { feet(shift).x - home.x }

    func rest(shift: CGFloat = 0, mirrored: Bool = false, look: Double = 1) -> RavenPose {
        Perches.standing(feet: feet(shift), unit: unit, mirrored: mirrored, look: look)
    }
}

// ---- small things a raven that stands does --------------------------------------------------

extension PerchMoments {
    /// A hop starts with a surprise and a crouch, and pushes off then.
    static let hopPush = 0.2
    static func hopLength(air: Double) -> Double { hopPush + air + 0.62 }
    /// How long the raven is off its feet in a hop of `distance` points.
    static func hopAir(_ distance: CGFloat, jitter: Double) -> Double {
        min(0.4, max(0.25, 0.25 + 0.13 * Double(min(abs(distance), 12)) / 12 + jitter))
    }

    /// Clicked: surprised (eyes wide), it crouches, pushes off with both feet and hops `dx`
    /// points along the edge, low, lands with a dip of its body and looks at you, a small tilt
    /// of the head and a blink. `rest` is where it stands at the end; it starts `dx` before.
    /// `quiet`: of its own accord, back toward the middle: no surprise, a smaller crouch.
    static func sidehop(_ rest: RavenPose, _ t: Double, dx: CGFloat, air: Double, quiet: Bool = false) -> RavenPose {
        var p = rest
        let land = hopPush + air
        let s = rest.size
        let wide = quiet ? 0 : 0.35 * sin(.pi * Motion.e(t, 0, 0.3))
        p.blink = 1 + wide - 0.92 * sin(.pi * Motion.e(t, land + 0.3, 0.14))
        let crouch = (quiet ? 8 : 13) * Motion.e(t, 0.04, 0.13) * (1 - Motion.e(t, hopPush - 0.03, 0.05))
        let landing = 7 * sin(.pi * Motion.e(t, land - 0.01, 0.2))
        p.dip = rest.dip + crouch + landing
        let a = min(max((t - hopPush) / air, 0), 1)
        let height = min(9, max(4, 72 * s)) * (quiet ? 0.7 : 1)
        let up = height * 4 * a * (1 - a)
        // Along the edge at an even pace once off its feet, as a thrown thing goes.
        let along = 0.75 * a + 0.25 * RavenPose.ease(a)
        p.center.x = rest.center.x - dx * (1 - along)
        p.center.y = rest.center.y + (p.dip - rest.dip) * s - up
        // A little of the wings and the tail, for balance.
        p.fold = 1 - 0.28 * sin(.pi * a)
        p.fan = 0.3 * sin(.pi * a)
        // It looks where it goes, then at you.
        let away = Motion.e(t, 0.05, 0.15) * (1 - Motion.e(t, land + 0.1, 0.3))
        p.look = Motion.mix(rest.look, 0.25, away)
        p.tilt = rest.tilt + 0.12 * sin(.pi * Motion.e(t, land + 0.15, 0.4))
        return p
    }

    /// When a hop turns the raven round, in the air: from `hopPush` for this long.
    static let turnTime = 0.12

    /// "Hide for now" with more left to do: it looks down toward the list, a small nod of
    /// approval, a blink, and it rests again.
    static let nodLength = 0.75
    static func nod(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let down = Motion.e(t, 0, 0.16) * (1 - Motion.e(t, 0.5, 0.22))
        p.look = Motion.mix(rest.look, 0.5, down)
        let bob = sin(.pi * Motion.e(t, 0.16, 0.3))
        p.tilt = rest.tilt - 0.3 * down - 0.18 * bob
        p.dip = rest.dip + 3 * bob
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        p.blink = 1 - 0.9 * sin(.pi * Motion.e(t, 0.44, 0.14))
        return p
    }

    /// On the inbox with photos or clips in it: it looks down into the tray under its feet,
    /// a moment, and back at you with a blink.
    static let peerLength = 1.5
    static func peer(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let down = Motion.e(t, 0, 0.32) * (1 - Motion.e(t, 1.0, 0.35))
        p.look = Motion.mix(rest.look, 0.22, down)
        p.tilt = rest.tilt - 0.55 * down + 0.1 * sin(.pi * Motion.e(t, 0.45, 0.35)) * down
        p.dip = rest.dip + 4 * down
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(t, 1.2, 0.14))
        return p
    }

    /// Only projects wait: it looks toward their list, below the inbox, and back.
    static let listLength = 1.6
    static func list(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let toward = Motion.e(t, 0, 0.35) * (1 - Motion.e(t, 1.05, 0.4))
        p.look = Motion.mix(rest.look, 0.62, toward)
        p.tilt = rest.tilt - 0.36 * toward
        p.dip = rest.dip + 2.5 * toward
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(t, 1.25, 0.14))
        return p
    }

    /// Nothing waits: now and then a tilt of the head and a blink.
    static let museLength = 1.1
    static func muse(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        p.tilt = rest.tilt + 0.18 * sin(.pi * Motion.e(t, 0, 0.6))
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(t, 0.55, 0.15))
        return p
    }

    /// A card it knows: it looks down at it, a small nod as if it knew it, then back at you
    /// with a blink.
    static let recognizeLength = 1.7
    static func recognize(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let down = Motion.e(t, 0, 0.3) * (1 - Motion.e(t, 1.1, 0.35))
        p.look = Motion.mix(rest.look, 0.3, down)
        p.tilt = rest.tilt - 0.45 * down - 0.14 * sin(.pi * Motion.e(t, 0.55, 0.3))
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(t, 1.3, 0.15))
        return p
    }

    /// The logo clicked while the raven stands elsewhere: it looks toward it a moment.
    static let regardLength = 1.25
    /// How much of the turn toward the logo there is at `t`.
    static func regard(_ t: Double) -> Double {
        Motion.e(t, 0, 0.25) * (1 - Motion.e(t, 0.85, 0.35))
    }

    /// At the edge, before it flies: it looks down over it, leaning a little.
    static func peek(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let k = Motion.e(t, 0, 0.16)
        p.look = Motion.mix(rest.look, 0.08, k)
        p.tilt = rest.tilt - 0.5 * k
        p.dip = rest.dip + 4 * k
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        return p
    }
}

// ---- from the edge, round the picture, to its other side -------------------------------------

/// Clicked again and again, the raven hopped to the edge of its perch: it looks down over
/// the edge, waits a moment, crouches and takes off, flies out past the edge and down in
/// front of the picture, across and up its other side, and lands there facing the middle,
/// folds its wings, looks at you and tilts its head.
struct EdgeFlight {
    var start: RavenPose
    var startMirrored: Bool
    /// The middle of its feet once it stands again, and which way it faces then.
    var feet: CGPoint
    var landMirrored: Bool
    /// The edge it goes over: -1 the left, 1 the right.
    var edge: CGFloat
    /// How long it looks over the edge first.
    var peek = 0.36

    static let loopTime = 0.95, arrive = 0.62
    var loopStart: Double { peek + Takeoff.length }
    var landingStart: Double { loopStart + Self.loopTime }
    var length: Double { landingStart + Self.arrive + 1.15 }

    private func wings(_ t: Double) -> Double { RavenWings.steady(t + 0.4) }
    private var peeked: RavenPose { PerchMoments.peek(start, peek) }
    /// It drops off the edge, outward.
    private var rise: CGVector { CGVector(dx: edge * 12, dy: 6) }

    /// Beyond where it lands, on the far side, a little above: the loop ends there.
    private var loopEnd: CGPoint {
        let unit = start.size
        return CGPoint(x: feet.x - edge * 34, y: feet.y - RavenRig.feetDepth * unit + 2)
    }

    private func loop(_ off: CGPoint, _ time: Double) -> CGPoint {
        let u = min(max((time - loopStart) / Self.loopTime, 0), 1)
        let drop = max(22, 420 * start.size)
        let end = loopEnd
        let p1 = CGPoint(x: off.x + edge * 26, y: off.y + drop)
        let p2 = CGPoint(x: end.x - edge * 22, y: end.y + drop * 1.05)
        return Motion.bezier(off, p1, p2, end, 0.8 * u + 0.2 * RavenPose.ease(u))
    }

    func pose(_ t: Double) -> RavenPose {
        if t < peek { return PerchMoments.peek(start, t) }
        let since = t - peek
        let wingsHere: (Double) -> Double = { wings($0) }
        if since < Takeoff.length { return Takeoff.pose(peeked, since, rise: rise, wings: wingsHere) }
        let off = Takeoff.pose(peeked, Takeoff.length, rise: rise, wings: wingsHere)
        if t < landingStart {
            let way = Motion.flown({ loop(off.center, $0) }, at: t)
            let u = min(max((t - loopStart) / Self.loopTime, 0), 1)
            var p = RavenPose.flying(way.center, unit: off.size * (1 + 0.07 * sin(.pi * u)), heading: way.heading,
                                     time: 0, bank: way.bank)
            p.sweep = wings(since)
            p.sweepTips = wings(since - RavenWings.lag)
            return p
        }
        let end = loopEnd
        let before = loop(off.center, landingStart - 0.01)
        let tangent = Motion.unit(CGVector(dx: end.x - before.x, dy: end.y - before.y))
        let landing = RavenLanding(from: end, feet: Perches.landing(feet: feet, unit: start.size, mirrored: landMirrored),
                                   unit: start.size, mood: RavenLanding.Mood(dip: 12, tilt: 0.28, circle: 0, nod: 1),
                                   arrive: Self.arrive, startUnit: off.size,
                                   launch: CGVector(dx: tangent.dx * 24, dy: tangent.dy * 24),
                                   approach: CGVector(dx: -edge * 40, dy: -10),
                                   wingTime: landingStart - peek + 0.4)
        return landing.pose(t - landingStart)
    }

    /// Facing as it stood until it is seen from above, then as it will land.
    func sprite(_ t: Double) -> RavenSprite {
        .facing(pose(t), mirrored: t < loopStart + 0.2 ? startMirrored : landMirrored)
    }
}

// ---- once round over the inbox, from where it stands ----------------------------------------------

/// Your own action left nothing to do on the home screen, and the raven already stands on
/// the inbox: it crouches, pushes off, flies up and once round a small circle over the
/// inbox, comes back down on it, folds its wings, turns its head to you, tilts it and blinks.
/// Already in the air (it was flying round its picture), it goes round from where it is.
struct PerchLoop {
    var start: RavenPose
    var startMirrored: Bool
    var standing = true
    /// Where it lands: the inbox's own spot.
    var feet: CGPoint
    var unit: CGFloat

    static let arrive = 1.45
    var lift: Double { standing ? Takeoff.length : 0 }
    var length: Double { lift + Self.arrive + 1.15 }

    private func wings(_ t: Double) -> Double { RavenWings.steady(t + 0.4) }
    private var rise: CGVector { CGVector(dx: 0, dy: -28) }
    /// Asleep or not, it takes off awake.
    private var awake: RavenPose {
        var p = start
        p.tuck = 0
        p.fluff = 0
        p.blink = 1
        return p
    }

    func pose(_ t: Double) -> RavenPose {
        if standing, t < Takeoff.length {
            return RavenPose.blend(start, Takeoff.pose(awake, t, rise: rise, wings: wings), Motion.e(t, 0, 0.15))
        }
        let off = standing ? Takeoff.pose(awake, Takeoff.length, rise: rise, wings: wings) : start
        let launch = standing ? CGVector(dx: 0, dy: -46) : Motion.along(start.heading, 46)
        let landing = RavenLanding(from: off.center, feet: feet, unit: unit,
                                   mood: RavenLanding.Mood(dip: 16, tilt: 0.26, circle: 20, nod: 1),
                                   arrive: Self.arrive, startUnit: off.size,
                                   launch: launch, approach: CGVector(dx: 62, dy: -36),
                                   wingTime: lift + 0.4)
        let p = landing.pose(t - lift)
        return standing ? p : RavenPose.blend(start, p, Motion.e(t, 0, 0.2))
    }

    func sprite(_ t: Double) -> RavenSprite {
        .facing(pose(t), mirrored: startMirrored && t < lift + 0.15)
    }
}

// ---- out of the logo, to the next perch ---------------------------------------------------------

/// After an eject the raven rests in the logo a while; then the rune comes alive, opens its
/// wings, and the raven comes out of the logo, flies a curve to the screen's perch (the
/// inbox, or the card that waits), brakes, lands, folds its wings and settles. Then, on an
/// inbox, a look at what waits there. Quiet: a return to a perch, not a celebration, unless
/// your own action just left nothing to do (`celebrate`: one circle on the way).
struct LogoDeparture {
    enum After: Equatable { case none, peer, list }

    /// Where it lands after an eject, by what the screen shows.
    static func after(_ kind: PerchKind, mood: InboxMood) -> After {
        guard kind == .inbox else { return .none }
        switch mood {
        case .photos: return .peer
        case .projects: return .list
        case .clear: return .none
        }
    }

    var feet: CGPoint
    var unit: CGFloat
    var after: After = .none
    var celebrate = false

    /// The rune comes alive, the wings unfold.
    static let wake = 0.4
    static let arrive = 1.1
    var arrive: Double { celebrate ? 1.45 : Self.arrive }
    var landed: Double { Self.wake + arrive + 1.15 }
    var length: Double {
        switch after {
        case .none: return landed
        case .peer: return landed + 0.25 + PerchMoments.peerLength
        case .list: return landed + 0.25 + PerchMoments.listLength
        }
    }

    /// The rune coming alive, `t` seconds in: the wings open a little, it grows and lifts.
    static func opening(_ rune: RavenPose, _ t: Double) -> RavenPose {
        var p = rune
        let k = Motion.e(t, 0.05, 0.3)
        if k <= 0 { return rune }
        p.sweep = 0.55 * k
        p.sweepTips = 0.55 * Motion.e(t - RavenWings.lag, 0.05, 0.3)
        p.size = rune.size * (1 + 0.15 * k)
        p.center.y = rune.center.y - 3 * k
        return p
    }

    private var mood: RavenLanding.Mood {
        celebrate ? RavenLanding.Mood(dip: 16, tilt: 0.26, circle: 22, nod: 1)
            : RavenLanding.Mood(dip: 14, tilt: 0.2, circle: 0, nod: 1)
    }

    func pose(_ t: Double, logo: CGRect) -> RavenPose {
        let rune = LogoGeometry.rune(in: logo)
        if t < Self.wake { return Self.opening(rune, t) }
        let opened = Self.opening(rune, Self.wake)
        let landing = RavenLanding(from: opened.center, feet: feet, unit: unit, mood: mood, arrive: arrive,
                                   startUnit: opened.size, launch: CGVector(dx: 42, dy: 26),
                                   approach: CGVector(dx: 66, dy: -58), wingTime: 0.2)
        let flying = landing.pose(t - Self.wake)
        if t < landed {
            return RavenPose.blend(opened, flying, Motion.e(t, Self.wake, 0.2))
        }
        let rest = landing.rest
        switch after {
        case .none: return rest
        case .peer: return PerchMoments.peer(rest, t - landed - 0.25)
        case .list: return PerchMoments.list(rest, t - landed - 0.25)
        }
    }

    /// How much the logo shows its empty card: from the moment the rune comes alive until
    /// the raven stands on its perch; then the logo is the mark it always is.
    func emptyLogo(_ t: Double) -> Double {
        Motion.e(t, 0, 0.06) * (1 - Motion.e(t, Self.wake + arrive + 0.1, 0.35))
    }
}

// ---- from the card being read onto the card's screen ------------------------------------------

/// The card is read: the raven flying round it goes on along its way a moment, then curves
/// down onto the card of the card's screen, lands, folds its wings and looks at you.
struct OrbitLanding {
    /// The raven round the card, as it was when the card's screen came.
    var from: RavenPose

    static let arrive = 0.95
    static var length: Double { arrive + 1.15 }
    /// How fast the raven round the card goes, in points a second.
    static let speed = 150.0

    func pose(_ t: Double, feet: CGPoint, unit: CGFloat) -> RavenPose {
        var went = from
        went.center = Motion.offset(from.center, Motion.along(from.heading, Self.speed * min(t, 0.2)))
        let landing = RavenLanding(from: from.center, feet: feet, unit: unit,
                                   mood: RavenLanding.Mood(dip: 14, tilt: 0.2, circle: 0, nod: 1),
                                   arrive: Self.arrive, startUnit: from.size,
                                   launch: Motion.along(from.heading, 44), approach: CGVector(dx: 60, dy: -50))
        return RavenPose.blend(went, landing.pose(t), Motion.e(t, 0, 0.2))
    }
}

// ---- what a raven leaves behind -----------------------------------------------------------------

/// The picture the raven stood on, going away as it leaves: an ejected card, the inbox's
/// tile once a card goes in.
struct StageGhost {
    enum Picture: Equatable {
        case card
        case done(DoneOutcome)
        case inbox(full: Bool, badge: Bool)
    }

    var rect: CGRect
    var picture: Picture
    var opacity: Double
    var scale: Double
}
