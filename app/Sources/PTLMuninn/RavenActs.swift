import AppKit
import SwiftUI

// The raven's moments beyond the copy: each is a pure function of the seconds since it
// started and of where things are in the window, so the window and the films draw the
// same pictures. `RavenStage` decides which one plays; `RavenLayer` draws it.

// ---- small tools ------------------------------------------------------------------------------

enum Motion {
    /// 0 before `start`, 1 after `start + span`, smooth between.
    static func e(_ t: Double, _ start: Double, _ span: Double) -> Double {
        RavenPose.ease((t - start) / span)
    }

    static func mix(_ a: CGPoint, _ b: CGPoint, _ k: Double) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }

    static func mix(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }

    /// From angle `a` to angle `b` the short way round.
    static func mixAngle(_ a: Double, _ b: Double, _ k: Double) -> Double {
        a + atan2(sin(b - a), cos(b - a)) * k
    }

    static func bezier(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ u: Double) -> CGPoint {
        let v = 1 - u
        return CGPoint(x: v * v * v * p0.x + 3 * v * v * u * p1.x + 3 * v * u * u * p2.x + u * u * u * p3.x,
                       y: v * v * v * p0.y + 3 * v * v * u * p1.y + 3 * v * u * u * p2.y + u * u * u * p3.y)
    }

    /// Which way a raven flying along `v` points its head: 0 up, clockwise.
    static func heading(_ v: CGVector) -> Double { atan2(v.dx, -v.dy) }

    static func along(_ heading: Double, _ length: Double) -> CGVector {
        CGVector(dx: sin(heading) * length, dy: -cos(heading) * length)
    }

    static func unit(_ v: CGVector) -> CGVector {
        let n = max(hypot(v.dx, v.dy), 0.0001)
        return CGVector(dx: v.dx / n, dy: v.dy / n)
    }

    static func offset(_ p: CGPoint, _ v: CGVector, _ k: Double = 1) -> CGPoint {
        CGPoint(x: p.x + v.dx * k, y: p.y + v.dy * k)
    }

    /// A raven flying a path: its middle at `point(t)`, its head along the way, leaning into
    /// the turns as fast as the way turns.
    static func flown(_ point: (Double) -> CGPoint, at t: Double, lean: Double = 1) -> (center: CGPoint, heading: Double, bank: Double) {
        let h = 1.0 / 120
        let a = point(t - h), b = point(t), c = point(t + h)
        let before = heading(CGVector(dx: b.x - a.x, dy: b.y - a.y))
        let after = heading(CGVector(dx: c.x - b.x, dy: c.y - b.y))
        let turn = atan2(sin(after - before), cos(after - before))
        let fast = hypot(c.x - a.x, c.y - a.y) > 0.01
        return (b, fast ? heading(CGVector(dx: c.x - a.x, dy: c.y - a.y)) : 0,
                min(max(turn * 6 * lean, -0.18), 0.18))
    }
}

/// What one picture of the stage holds, beyond the ravens themselves.
struct StageFrame {
    var sprites: [RavenSprite] = []
    /// Faint short trails behind a raven, newest point last, and its colours.
    var trails: [(points: [CGPoint], tint: RavenRig.Tint)] = []
    var trailStrength = 0.0
    /// A ring that spreads once from a drive's picture, 0 to 1.
    var ripples: [(center: CGPoint, progress: Double)] = []
    /// The card the raven stood on, going away once the card is ejected.
    var ghost: (card: CGRect, outcome: DoneOutcome?, opacity: Double, scale: Double)?
    /// The logo's card without its raven, over the header's logo (0 none, 1 all of it).
    var emptyLogo = 0.0
    /// A golden light going once round the logo's card, 0 to 1.
    var glow: Double?
}

// ---- the header's logo --------------------------------------------------------------------------

/// The header's logo, `logo-white.png` (1030 by 304 pixels), measured: its tile is the app's
/// icon, 1024 units square, at 0.251 pixels a unit from (19, 28). The raven and the card of
/// the icon are the ones `RavenRig` and `CardGlyph` draw, in the same units.
enum LogoGeometry {
    static let pixelsHigh: CGFloat = 304
    static let perUnit: CGFloat = 0.251
    static let origin = CGPoint(x: 19, y: 28)
    /// The part of the picture an empty card is painted over, in its pixels: the raven and
    /// some room round it, inside the card's line.
    static let patch = CGRect(x: 88, y: 118, width: 120, height: 126)

    static func scale(_ logo: CGRect) -> CGFloat { logo.height / pixelsHigh }

    /// A point of the icon (in its units) in the window's points.
    static func point(_ x: CGFloat, _ y: CGFloat, in logo: CGRect) -> CGPoint {
        let s = scale(logo)
        return CGPoint(x: logo.minX + (origin.x + x * perUnit) * s, y: logo.minY + (origin.y + y * perUnit) * s)
    }

    /// The rune, exactly as the logo draws it.
    static func rune(in logo: CGRect) -> RavenPose {
        var pose = RavenPose()
        pose.center = point(512, 610, in: logo)
        pose.size = perUnit * scale(logo)
        return pose
    }

    /// The icon's tile, the part a click wakes.
    static func tile(in logo: CGRect) -> CGRect {
        let a = point(0, 0, in: logo), b = point(1024, 1024, in: logo)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    static func patchRect(in logo: CGRect) -> CGRect {
        let s = scale(logo)
        return CGRect(x: logo.minX + patch.minX * s, y: logo.minY + patch.minY * s,
                      width: patch.width * s, height: patch.height * s)
    }

    /// The card's line, as `CardGlyph` draws it, and how wide it is.
    static func outline(in logo: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { point(x, y, in: logo) }
        var p = Path()
        p.move(to: at(272, 122))
        p.addLine(to: at(668, 122))
        p.addLine(to: at(802, 256))
        p.addLine(to: at(802, 852))
        p.addQuadCurve(to: at(752, 902), control: at(802, 902))
        p.addLine(to: at(272, 902))
        p.addQuadCurve(to: at(222, 852), control: at(222, 902))
        p.addLine(to: at(222, 172))
        p.addQuadCurve(to: at(272, 122), control: at(222, 122))
        p.closeSubpath()
        return p
    }

    static func lineWidth(in logo: CGRect) -> CGFloat { 22 * perUnit * scale(logo) }

    /// The empty card: the picture's pixels round the raven, with the raven painted out by
    /// smoothing across from the four edges of `patch`. Made once, from the logo itself.
    static let emptyPatch: CGImage? = {
        guard let logo = Assets.logo,
              let image = logo.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = image.width, h = image.height
        guard h > 0, abs(Double(h) - Double(pixelsHigh)) < 1,
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let x0 = Int(patch.minX), y0 = Int(patch.minY), pw = Int(patch.width), ph = Int(patch.height)
        func pixel(_ x: Int, _ y: Int, _ c: Int) -> Double { Double(data[(y * w + x) * 4 + c]) }
        var out = [UInt8](repeating: 255, count: pw * ph * 4)
        for y in 0..<ph {
            for x in 0..<pw {
                let u = Double(x + 1) / Double(pw + 1), v = Double(y + 1) / Double(ph + 1)
                let px = x0 + x, py = y0 + y
                for c in 0..<3 {
                    let top = pixel(px, y0 - 1, c), bottom = pixel(px, y0 + ph, c)
                    let left = pixel(x0 - 1, py, c), right = pixel(x0 + pw, py, c)
                    let tl = pixel(x0 - 1, y0 - 1, c), tr = pixel(x0 + pw, y0 - 1, c)
                    let bl = pixel(x0 - 1, y0 + ph, c), br = pixel(x0 + pw, y0 + ph, c)
                    let value = (1 - v) * top + v * bottom + (1 - u) * left + u * right
                        - ((1 - u) * (1 - v) * tl + u * (1 - v) * tr + (1 - u) * v * bl + u * v * br)
                    out[(y * pw + x) * 4 + c] = UInt8(min(max(value.rounded(), 0), 255))
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pw * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()
}

// ---- where a raven stands --------------------------------------------------------------------

/// The pictures a raven can stand on.
enum PerchKind: Equatable {
    /// The card of the done screen.
    case done
    /// The card over the title of a new card's screen.
    case card
    /// The grey card of the screen that waits for one.
    case waiting
    /// The inbox's tile, once nothing is left to sort.
    case inbox
}

enum Perches {
    /// Points to a unit of the drawing, by picture: smaller on a busy screen.
    static let cardUnit: CGFloat = 0.058
    static let waitingUnit: CGFloat = 0.08
    static let inboxUnit: CGFloat = 0.075
    static let huginnUnit: CGFloat = 0.062

    /// How tall a standing raven is above its feet, in points.
    static func height(_ unit: CGFloat) -> CGFloat { 335 * unit }

    static func unit(_ kind: PerchKind, _ rect: CGRect) -> CGFloat {
        switch kind {
        case .done: return RavenLanding.unit(on: rect)
        case .card: return cardUnit
        case .waiting: return waitingUnit
        case .inbox: return inboxUnit
        }
    }

    static func feet(_ kind: PerchKind, _ rect: CGRect) -> CGPoint {
        switch kind {
        case .done, .card, .waiting: return RavenLanding.feet(on: rect)
        case .inbox: return CGPoint(x: rect.minX + rect.width * 0.36, y: rect.minY - 0.5)
        }
    }

    /// Huginn on the backup drive's picture: on its top edge, left of its badge.
    static func huginnFeet(_ drive: CGRect) -> CGPoint {
        CGPoint(x: drive.minX + drive.width * 0.22, y: drive.minY + 0.3)
    }

    /// Standing at rest, looking at you (or `look` of the way).
    static func rest(_ kind: PerchKind, _ rect: CGRect, look: Double = 1) -> RavenPose {
        .perched(feet: feet(kind, rect), unit: unit(kind, rect), look: look)
    }

    /// Where its head is, roughly: what it looks at is measured from there.
    static func head(_ rest: RavenPose, mirrored: Bool) -> CGPoint {
        CGPoint(x: rest.center.x + (mirrored ? 1 : -1) * 70 * rest.size, y: rest.center.y - 125 * rest.size)
    }

    /// The part of the window a click on the raven takes: its body and head, nothing round it.
    static func body(_ rest: RavenPose, mirrored: Bool) -> CGRect {
        let u = rest.size
        let x = rest.center.x + (mirrored ? -150 : -180) * u
        return CGRect(x: x, y: rest.center.y - 185 * u, width: 330 * u, height: 300 * u)
    }
}

// ---- leaving a perch ----------------------------------------------------------------------------

/// Leaving a perch, `t` seconds in: it looks up the way it will go, crouches and opens its
/// wings a little (to 0.25 s); pushes off, its feet come up, a strong beat lifts it, and it
/// turns from the side to above as it rises by `rise` (to 0.55 s), faster and faster, its
/// head along the way.
enum Takeoff {
    static let length = 0.55

    static func pose(_ rest: RavenPose, _ t: Double, rise: CGVector, wings: (Double) -> Double) -> RavenPose {
        func e(_ s: Double, _ d: Double) -> Double { Motion.e(t, s, d) }
        var p = rest
        let unit = rest.size
        p.look = rest.look * (1 - e(0, 0.2))
        p.tilt = rest.tilt * (1 - e(0, 0.15)) - 0.2 * e(0.05, 0.15) * (1 - e(0.3, 0.15))
        p.blink = 1
        p.tuck = 0
        p.fluff = rest.fluff * (1 - e(0, 0.2))
        p.gaze = 0
        // Down on its legs, then the push: the body above where it stood, the feet still on.
        p.dip = rest.dip + (14 - rest.dip) * e(0.06, 0.18) - 26 * e(0.25, 0.1)
        p.perched = 1 - e(0.33, 0.08)
        p.legs = 1 - e(0.36, 0.19)
        p.fold = 1 - 0.3 * e(0.1, 0.15) - 0.7 * e(0.25, 0.12)
        p.profile = 1 - e(0.32, 0.23)
        let open = e(0.25, 0.12)
        p.sweep = wings(t) * open
        p.sweepTips = wings(t - RavenWings.lag) * open
        p.fan = 0.4 * sin(.pi * e(0.25, 0.3))
        p.heading = Motion.heading(rise) * e(0.3, 0.25)
        let k = min(max((t - 0.3) / 0.25, 0), 1)
        let up = k * k
        p.center = CGPoint(x: rest.center.x + rise.dx * up, y: rest.center.y + (p.dip - rest.dip) * unit + rise.dy * up)
        p.size = unit * (1 + 0.08 * up)
        return p
    }

    /// How fast it goes at the end of the takeoff, in points a second.
    static func speed(_ rise: CGVector) -> Double { 2 * hypot(rise.dx, rise.dy) / 0.25 }
}

// ---- home: back into the logo (an ejected card) ----------------------------------------------

/// The card was ejected: the raven goes back into the logo. From the card it stood on, it
/// looks up at the logo, crouches, opens its wings (to 0.25 s), takes off as the card goes
/// away (to 0.55 s), flies home in a curve, beating then gliding, smaller and smaller (to
/// 1.42 s), comes upright with its wings up into the exact pose of the rune (1.62 s), and a
/// golden light goes once round the logo's card before the logo itself takes over. Already
/// in flight (ejected while it landed), it goes straight home.
struct HomeFlight {
    struct Start {
        /// The raven as it was, as the window saw it.
        var pose: RavenPose
        var mirrored = false
        /// Standing on its card, or already in flight.
        var perched = true
        /// The card it stood on, and what became of it: drawn going away.
        var card: CGRect?
        var outcome: DoneOutcome?
        /// Huginn, on the backup drive: he settles back into it.
        var huginn: RavenSprite?
    }

    var start: Start

    var takeoffEnd: Double { start.perched ? Takeoff.length : 0 }
    var flightEnd: Double { takeoffEnd + 0.87 }
    /// From then on, the exact rune.
    var sealEnd: Double { flightEnd + 0.2 }
    var length: Double { sealEnd + 0.55 }

    private var rise: CGVector { CGVector(dx: 0, dy: -34) }

    /// Where the wings are: `RavenWings`, a few beats then a glide.
    private func wings(_ t: Double) -> Double { RavenWings.sweep(t + 2.0) }

    func pose(_ t: Double, logo: CGRect) -> RavenPose {
        let rune = LogoGeometry.rune(in: logo)
        if t >= sealEnd { return rune }
        let rest = start.pose
        let launch: CGPoint, direction: CGVector, size0: CGFloat
        if start.perched {
            let toward = CGVector(dx: min(max((rune.center.x - rest.center.x) * 0.08, -14), 14), dy: rise.dy)
            if t < takeoffEnd {
                return Takeoff.pose(rest, t, rise: toward, wings: wings)
            }
            let off = Takeoff.pose(rest, takeoffEnd, rise: toward, wings: wings)
            launch = off.center
            direction = Motion.unit(toward)
            size0 = off.size
        } else {
            launch = rest.center
            direction = Motion.along(rest.heading, 1)
            size0 = rest.size
        }
        let span = flightEnd - takeoffEnd
        let f = min(max((t - takeoffEnd) / span, 0), 1.2)
        func u(_ f: Double) -> Double { let c = min(f, 1); return 1 - pow(1 - c, 2) }
        let p1 = Motion.offset(launch, direction, 70)
        let p2 = CGPoint(x: rune.center.x + 70, y: rune.center.y + 48)
        func at(_ time: Double) -> CGPoint {
            Motion.bezier(launch, p1, p2, rune.center, u((time - takeoffEnd) / span))
        }
        let way = Motion.flown(at, at: t)
        var p = RavenPose()
        let upright = Motion.e(t, flightEnd - 0.28, 0.42)
        p.heading = way.heading * (1 - upright)
        p.bank = way.bank * (1 - upright)
        let settle = Motion.e(t, flightEnd - 0.2, 0.36)
        p.sweep = wings(t) * (1 - settle)
        p.sweepTips = wings(t - RavenWings.lag) * (1 - settle)
        let k = u(f)
        p.size = (size0 + (rune.size - size0) * k) * (1 + 0.12 * sin(.pi * k))
        let bob = -1.2 * RavenWings.lift(t + 2.0) * (1 - settle)
        p.center = CGPoint(x: way.center.x, y: way.center.y + bob)
        if !start.perched {
            // From a landing under way: what it was doing gives way to the flight.
            let gone = Motion.e(t, 0, 0.25)
            p.profile = rest.profile * (1 - gone)
            p.legs = rest.legs * (1 - gone)
            p.fold = rest.fold * (1 - gone)
            p.fan = rest.fan * (1 - gone)
            p.look = rest.look * (1 - gone)
            let beat = Motion.e(t, 0, 0.15)
            p.sweep = Motion.mix(rest.sweep, p.sweep, beat)
            p.sweepTips = Motion.mix(rest.sweepTips, p.sweepTips, beat)
            p.heading = Motion.mixAngle(rest.heading, p.heading, Motion.e(t, 0, 0.12))
        }
        return p
    }

    func frame(_ t: Double, logo: CGRect, into frame: inout StageFrame) {
        if let card = start.card {
            let away = Motion.e(t, 0.2, 0.45)
            if away < 1 { frame.ghost = (card, start.outcome, 1 - away, 1 - 0.12 * away) }
        }
        if var huginn = start.huginn {
            let k = Motion.e(t, 0.05, 0.35)
            if k < 1 {
                huginn.pose.center.y += 6 * k
                huginn.pose.size *= 1 - 0.55 * k
                huginn.opacity = 1 - k
                frame.sprites.append(huginn)
            }
        }
        frame.emptyLogo = 1 - Motion.e(t, sealEnd, 0.15)
        let pose = self.pose(t, logo: logo)
        let shown = 1 - Motion.e(t, sealEnd + 0.18, 0.25)
        // Facing right on its card, it stays so as it takes off: seen from above, the raven
        // is the same either way, so it is drawn as it came until it is nearly home.
        frame.sprites.append(.facing(pose, mirrored: start.mirrored && t < flightEnd - 0.3, opacity: shown))
        let g = (t - (sealEnd - 0.12)) / 0.5
        if g > 0, g < 1 { frame.glow = g }
    }
}

/// An ejected card with no raven on screen: the logo's card glows once.
enum SealGlow {
    static let length = 0.65
    static func frame(_ t: Double, into frame: inout StageFrame) {
        let g = t / 0.55
        if g > 0, g < 1 { frame.glow = g }
    }
}

// ---- the inbox's guardian ---------------------------------------------------------------------

/// Nothing is left to sort, by your own hand: the raven flies in from the right, once round
/// a small circle over the inbox's tile, and lands on its top edge, folds its wings, looks at
/// you, tilts its head, blinks, and stays.
enum GuardianFlight {
    static func landing(tile: CGRect, window: CGSize) -> RavenLanding {
        RavenLanding(from: CGPoint(x: window.width + 26, y: max(tile.minY - 110, 24)),
                     feet: Perches.feet(.inbox, tile), unit: Perches.inboxUnit,
                     mood: RavenLanding.Mood(dip: 16, tilt: 0.26, circle: 24, nod: 1), arrive: 0.95,
                     startUnit: 0.095, launch: CGVector(dx: -90, dy: 6), approach: CGVector(dx: 96, dy: -84))
    }

    static let length = 0.95 + 1.15
}

// ---- Huginn and Muninn ----------------------------------------------------------------------

/// Two checked copies on two drives: Muninn comes from the copy's bar while Huginn, honey
/// gold, rises out of the backup drive's picture. They fly a figure of eight over the card,
/// a quarter of a turn apart, so they cross the middle one after the other, the nearer one
/// larger and in front; their wings beat each at its own pace. Then Muninn lands on the card
/// facing right, Huginn on his drive facing left: they look at each other, tilt their heads
/// together, blink one after the other, and a ring goes once round each drive. With no room
/// on the drive, Huginn goes back into it and Muninn lands alone.
struct PairFlight {
    var from: CGPoint

    static let enter = 0.6, lap = 1.5, arrive = 0.7, after = 0.7
    static var lapEnd: Double { enter + lap }
    static var landed: Double { lapEnd + arrive }
    static var length: Double { landed + after }
    /// How far the pair turns their heads toward each other once they stand.
    static let regard = 0.32

    private struct Eight {
        var center: CGPoint
        var a: Double, h: Double
        func at(_ theta: Double) -> CGPoint {
            CGPoint(x: center.x + a * sin(theta), y: center.y - h * sin(2 * theta))
        }
        func tangent(_ theta: Double) -> CGVector {
            CGVector(dx: a * cos(theta), dy: -2 * h * cos(2 * theta))
        }
    }

    private func eight(card: CGRect, window: CGSize) -> Eight {
        Eight(center: CGPoint(x: card.midX, y: card.minY - 16),
              a: min(95, max(window.width / 2 - 60, 40)), h: 16)
    }

    private static var turnRate: Double { 2.5 * .pi / lap }
    private static func theta(_ t: Double) -> Double { .pi / 2 + turnRate * (t - enter) }

    /// Points to a unit of each in flight, and nearer to you on one side of the eight.
    private static let flyingUnit: CGFloat = 0.075

    private func muninnPoint(_ t: Double, _ e8: Eight) -> CGPoint {
        if t >= Self.enter { return e8.at(Self.theta(t)) }
        let tip = e8.at(.pi / 2)
        let f = max(t, 0) / Self.enter
        let u = 0.5 * RavenPose.ease(f) + 0.5 * f
        return Motion.bezier(from, CGPoint(x: from.x + 10, y: from.y - 90),
                             CGPoint(x: tip.x, y: tip.y - 60), tip, u)
    }

    private func huginnPoint(_ t: Double, _ e8: Eight, home: CGPoint) -> CGPoint {
        if t >= Self.enter { return e8.at(Self.theta(t) - .pi / 2) }
        let f = max(t, 0) / Self.enter
        let u = 0.5 * RavenPose.ease(f) + 0.5 * f
        let into = Motion.unit(e8.tangent(0))
        return Motion.bezier(home, CGPoint(x: home.x, y: home.y - 70),
                             Motion.offset(e8.center, into, -55), e8.center, u)
    }

    func frame(_ t: Double, card: CGRect, backup: CGRect?, working: CGRect?, window: CGSize,
               into frame: inout StageFrame) {
        let e8 = eight(card: card, window: window)
        let home = backup.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: card.maxX + 120, y: card.maxY + 140)
        let muninn = muninnSprite(t, e8: e8, card: card)
        let huginn = huginnSprite(t, e8: e8, home: home, backup: backup)

        // Faint short trails while they fly the eight.
        if Self.trailStrength(t) > 0.01 {
            func trail(_ point: (Double) -> CGPoint) -> [CGPoint] {
                (0...10).reversed().map { point(t - Double($0) * 0.018) }
            }
            frame.trails.append((trail { muninnPoint($0, e8) }, .muninn))
            frame.trails.append((trail { huginnPoint($0, e8, home: home) }, .huginn))
            frame.trailStrength = Self.trailStrength(t)
        }
        // Once both stand: a ring round each drive.
        let ring = (t - Self.landed + 0.05) / 0.6
        if ring > 0, ring < 1, backup != nil {
            if let working { frame.ripples.append((CGPoint(x: working.midX, y: working.midY), ring)) }
            if let backup { frame.ripples.append((CGPoint(x: backup.midX, y: backup.midY), ring)) }
        }
        // The nearer one in front.
        if let huginn {
            let muninnNear = t < Self.enter || t >= Self.lapEnd || sin(Self.theta(t)) > sin(Self.theta(t) - .pi / 2)
            frame.sprites += muninnNear ? [huginn, muninn] : [muninn, huginn]
        } else {
            frame.sprites.append(muninn)
        }
    }

    /// The trails' strength at `t`, for the drawing.
    static func trailStrength(_ t: Double) -> Double {
        Motion.e(t, 0.35, 0.2) * (1 - Motion.e(t, lapEnd - 0.05, 0.2))
    }

    /// Muninn standing on the card at the end, facing right.
    static func muninnRest(card: CGRect) -> RavenPose {
        Perches.rest(.done, card, look: regard)
    }

    static func huginnRest(backup: CGRect) -> RavenPose {
        .perched(feet: Perches.huginnFeet(backup), unit: Perches.huginnUnit, look: regard)
    }

    private func muninnSprite(_ t: Double, e8: Eight, card: CGRect) -> RavenSprite {
        if t < Self.lapEnd {
            let way = Motion.flown({ muninnPoint($0, e8) }, at: t)
            var p = RavenPose.flying(way.center, unit: Self.flyingUnit, heading: way.heading, time: 0,
                                     bank: way.bank)
            p.sweep = RavenWings.steady(t + 0.4)
            p.sweepTips = RavenWings.steady(t + 0.4 - RavenWings.lag)
            let depth = t >= Self.enter ? sin(Self.theta(t)) : 0
            p.size = Self.flyingUnit * (1 + 0.1 * depth)
            if t < Self.enter {
                // From the bar's raven to the eight.
                let k = RavenPose.ease(t / Self.enter)
                p.size = RavenLanding.barUnit + (Self.flyingUnit - RavenLanding.barUnit) * k
            }
            p.center.y -= 1.0 * RavenWings.lift(t)
            return .facing(p, mirrored: false)
        }
        let tangent = Motion.unit(e8.tangent(Self.theta(Self.lapEnd)))
        let landing = RavenLanding(from: e8.at(Self.theta(Self.lapEnd)),
                                   feet: Perches.feet(.done, card), unit: Perches.unit(.done, card),
                                   mood: RavenLanding.Mood(dip: 20, tilt: 0, circle: 0, nod: 0),
                                   arrive: Self.arrive, startUnit: Self.flyingUnit,
                                   launch: CGVector(dx: tangent.dx * 55, dy: tangent.dy * 55),
                                   approach: CGVector(dx: -95, dy: -55), wingTime: Self.lapEnd + 0.4)
        var p = landing.pose(t - Self.lapEnd)
        settle(&p, t - Self.landed, blinkAt: 0.42)
        return .facing(p, mirrored: true)
    }

    private func huginnSprite(_ t: Double, e8: Eight, home: CGPoint, backup: CGRect?) -> RavenSprite? {
        let pace = 1.12, offset = 1.3
        if t < Self.lapEnd {
            let way = Motion.flown({ huginnPoint($0, e8, home: home) }, at: t, lean: 0.75)
            var p = RavenPose.flying(way.center, unit: Self.flyingUnit, heading: way.heading, time: 0,
                                     bank: way.bank)
            p.sweep = RavenWings.steady(t * pace + offset)
            p.sweepTips = RavenWings.steady(t * pace + offset - RavenWings.lag)
            let depth = t >= Self.enter ? sin(Self.theta(t) - .pi / 2) : -0.4
            p.size = Self.flyingUnit * 0.94 * (1 + 0.1 * depth)
            // Out of the drive: small and faint at first.
            let out = Motion.e(t, 0, 0.35)
            p.size *= 0.35 + 0.65 * out
            p.center.y -= 1.0 * RavenWings.lift(t * pace + offset)
            return .facing(p, mirrored: false, tint: .huginn, opacity: out)
        }
        let tip = e8.at(Self.theta(Self.lapEnd) - .pi / 2)
        guard let backup else {
            // No room: back into his drive.
            let k = Motion.e(t, Self.lapEnd, 0.6)
            guard k < 1 else { return nil }
            let at = Motion.bezier(tip, CGPoint(x: tip.x, y: tip.y + 40),
                                   CGPoint(x: home.x, y: home.y - 50), home, k)
            var p = RavenPose.flying(at, unit: Self.flyingUnit * (1 - 0.65 * k), heading: .pi * 0.9,
                                     time: t * pace + offset)
            p.sweep = RavenWings.steady(t * pace + offset)
            return .facing(p, mirrored: false, tint: .huginn, opacity: 1 - Motion.e(t, Self.lapEnd + 0.35, 0.25))
        }
        let landing = RavenLanding(from: tip, feet: Perches.huginnFeet(backup), unit: Perches.huginnUnit,
                                   mood: RavenLanding.Mood(dip: 16, tilt: 0, circle: 0, nod: 0),
                                   arrive: Self.arrive, startUnit: Self.flyingUnit * 0.94,
                                   launch: CGVector(dx: 0, dy: 50), approach: CGVector(dx: 95, dy: -60),
                                   wingTime: Self.lapEnd * pace + offset)
        var p = landing.pose(t - Self.lapEnd)
        settle(&p, t - Self.landed, blinkAt: 0.56, lookAt: 0.12)
        return .facing(p, mirrored: false, tint: .huginn)
    }

    /// Once both stand: the heads turn toward each other, tilt together, the eyes blink one
    /// after the other.
    private func settle(_ p: inout RavenPose, _ tl: Double, blinkAt: Double, lookAt: Double = 0.05) {
        guard tl >= 0 else { return }
        p.look = Self.regard * Motion.e(tl, lookAt, 0.22)
        p.tilt = 0.2 * (Motion.e(tl, 0.3, 0.14) - Motion.e(tl, 0.5, 0.16))
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(tl, blinkAt, 0.14))
    }
}

// ---- to the card that was put in ----------------------------------------------------------------

/// The flight round the card being read, as `RavenOrbit` flies it, in the window's points:
/// the stage flies there from a perch and hands over to it.
enum OrbitPath {
    static let period = 3.4
    static let unit: CGFloat = 50.0 / 560

    struct Ellipse {
        var center: CGPoint
        var rx: Double
        var ry: Double
    }

    /// The ellipse of an orbit whose frame is `frame` and whose picture is `glyph` large.
    static func ellipse(frame: CGRect, glyph: CGSize) -> Ellipse {
        Ellipse(center: CGPoint(x: frame.midX, y: frame.midY), rx: glyph.width / 2 + 52, ry: glyph.height / 2 + 22)
    }

    /// Where the raven is `p` of the way round: faster on the way down (the right side),
    /// slower on the way up (the left), as a bird that trades height for speed.
    static func place(_ p: Double, _ e: Ellipse) -> CGPoint {
        let a = p * 2 * .pi
        let angle = a + 0.16 * sin(a) - .pi / 2         // starts over the top, goes clockwise
        return CGPoint(x: e.center.x + e.rx * cos(angle), y: e.center.y + e.ry * sin(angle))
    }

    static func pose(_ p: Double, time: Double?, _ e: Ellipse) -> RavenPose {
        let spot = place(p, e)
        let ahead = place(p + 0.004, e)
        let back = place(p - 0.004, e)
        let heading = atan2(ahead.x - back.x, -(ahead.y - back.y))
        // How sharply the way bends here: most at both ends of the ellipse.
        let bend = pow(cos(p * 2 * .pi), 2)
        let unit: CGFloat = 50.0 / 560
        guard let time else {
            var still = RavenPose.flying(spot, unit: unit, heading: heading, time: 0)
            still.sweep = 0.9
            still.sweepTips = 0.9
            return still
        }
        let lifted = CGPoint(x: spot.x, y: spot.y - 1.0 * RavenWings.lift(time))
        return .flying(lifted, unit: unit, heading: heading, time: time,
                       bank: 0.15 * bend + 0.4 * RavenWings.roll(time) * (1 - bend))
    }

    /// `time` seconds into the orbit's own flight.
    static func pose(time: Double, _ e: Ellipse) -> RavenPose {
        var p = (time / period).truncatingRemainder(dividingBy: 1)
        if p < 0 { p += 1 }
        return pose(p, time: time, e)
    }
}

/// A card goes in while the raven rests on the screen that waits for one: asleep, it wakes,
/// lifts its head and stretches its wings first; then it takes off and flies to the card
/// being read, and becomes the raven that flies round it (`RavenOrbit` waits for it). The
/// card is read from the first moment: only the picture waits.
struct ReadingFlight {
    struct Start {
        var pose: RavenPose
        var mirrored = false
        var asleep = false
    }

    var start: Start

    var wakeEnd: Double { start.asleep ? 0.75 : 0 }
    var takeoffEnd: Double { wakeEnd + Takeoff.length }
    var length: Double { takeoffEnd + 0.75 }

    private func wings(_ t: Double) -> Double { RavenWings.steady(t + 0.4) }

    /// The screen that waits is gone the moment the card goes in: the raven stands, as it
    /// stood, on the top edge of the card being read, and wakes and leaves from there.
    func perched(on card: CGRect) -> ReadingFlight {
        var flight = self
        let p = start.pose
        let feet = CGPoint(x: p.center.x + RavenRig.feetMiddle * p.size,
                           y: p.center.y + (RavenRig.feetDepth - p.dip) * p.size)
        let to = RavenLanding.feet(on: card)
        flight.start.pose.center.x += to.x - feet.x
        flight.start.pose.center.y += to.y - feet.y
        return flight
    }

    private var awake: RavenPose {
        var p = start.pose
        p.tuck = 0
        p.fluff = 0
        p.blink = 1
        if start.asleep {
            p.look = max(p.look, 0.6)
            p.center.y -= p.dip * p.size
            p.dip = 0
        }
        return p
    }

    /// `orbitTime`: where the flight round the card is on its own clock, now.
    func pose(_ t: Double, orbit: OrbitPath.Ellipse, orbitTime: Double) -> RavenPose {
        if t < wakeEnd {
            var p = start.pose
            p.tuck = start.pose.tuck * (1 - Motion.e(t, 0, 0.3))
            p.fluff = start.pose.fluff * (1 - Motion.e(t, 0, 0.3))
            p.blink = Motion.mix(start.pose.blink, 1, Motion.e(t, 0.15, 0.15))
            p.look = Motion.mix(start.pose.look, max(start.pose.look, 0.6), Motion.e(t, 0, 0.3))
            p.tilt = -0.12 * sin(.pi * Motion.e(t, 0.2, 0.3))
            // The stretch: tall on its legs, the wings up and back down.
            let stretch = sin(.pi * Motion.e(t, 0.35, 0.4))
            p.fold = 1 - 0.55 * stretch
            p.dip = start.pose.dip * (1 - Motion.e(t, 0, 0.35)) - 8 * stretch
            p.center.y = start.pose.center.y + (p.dip - start.pose.dip) * p.size
            return p
        }
        // Where the raven round the card will be when this flight ends: it meets it there.
        let end = OrbitPath.pose(time: orbitTime + length - t, orbit)
        let rise = CGVector(dx: (end.center.x - start.pose.center.x) * 0.08, dy: -32)
        if t < takeoffEnd {
            return Takeoff.pose(awake, t - wakeEnd, rise: rise, wings: { wings($0 + wakeEnd) })
        }
        let off = Takeoff.pose(awake, Takeoff.length, rise: rise, wings: { wings($0 + wakeEnd) })
        let span = length - takeoffEnd
        let p1 = Motion.offset(off.center, Motion.unit(rise), 60)
        let arriving = Motion.along(end.heading, 1)
        let p2 = Motion.offset(end.center, arriving, -70)
        func at(_ time: Double) -> CGPoint {
            let f = min(max((time - takeoffEnd) / span, 0), 1)
            return Motion.bezier(off.center, p1, p2, end.center, 0.24 * RavenPose.ease(f) + 0.76 * f)
        }
        let way = Motion.flown(at, at: t)
        let f = min(max((t - takeoffEnd) / span, 0), 1)
        var p = RavenPose.flying(way.center, unit: off.size + (OrbitPath.unit - off.size) * f,
                                 heading: way.heading, time: 0, bank: way.bank)
        p.sweep = wings(t)
        p.sweepTips = wings(t - RavenWings.lag)
        // The last moment: onto the orbit's own raven, exactly.
        let onto = OrbitPath.pose(time: orbitTime, orbit)
        let k = Motion.e(t, length - 0.35, 0.35)
        p.center = Motion.mix(p.center, onto.center, k)
        p.size = p.size + (onto.size - p.size) * k
        p.heading = Motion.mixAngle(p.heading, onto.heading, k)
        p.bank = Motion.mix(p.bank, onto.bank, k)
        p.sweep = Motion.mix(p.sweep, onto.sweep, k)
        p.sweepTips = Motion.mix(p.sweepTips, onto.sweepTips, k)
        return p
    }
}

// ---- shy ------------------------------------------------------------------------------------

/// Clicked twice: the raven takes off, flies once round a small, flat circle seen in
/// perspective, down in front of its picture and back (larger on the near side, never
/// higher than it took off, so the words above stay clear), lands where it stood, then
/// tilts its head at you.
struct ShyFlight {
    struct Start {
        var pose: RavenPose
        var mirrored = false
    }

    var start: Start

    static let loopTime = 0.85, arrive = 0.6
    var loopStart: Double { Takeoff.length }
    var landingStart: Double { loopStart + Self.loopTime }
    var length: Double { landingStart + Self.arrive + 1.15 }

    private func wings(_ t: Double) -> Double { RavenWings.steady(t + 0.4) }
    /// It drops off its perch a little, so its wings stay clear of the words above.
    private var rise: CGVector { CGVector(dx: 0, dy: 8) }
    private var radius: Double { max(26, 380 * start.pose.size) }

    private var rest: RavenPose { start.pose }

    func pose(_ t: Double) -> RavenPose {
        if t < loopStart { return Takeoff.pose(rest, t, rise: rise, wings: wings) }
        let off = Takeoff.pose(rest, Takeoff.length, rise: rise, wings: wings)
        // From where it took off, the circle's highest and farthest point: to the left,
        // down in front of its picture, and back up. Never higher than the takeoff.
        let rx = radius * 1.2, ry = radius * 0.46
        let middle = CGPoint(x: off.center.x, y: off.center.y + ry)
        func phi(_ time: Double) -> Double {
            -.pi / 2 - 2 * .pi * min(max((time - loopStart) / Self.loopTime, 0), 1)
        }
        func at(_ time: Double) -> CGPoint {
            let a = phi(time)
            return CGPoint(x: middle.x + rx * cos(a), y: middle.y + ry * sin(a))
        }
        if t < landingStart {
            let way = Motion.flown(at, at: t)
            let unit = off.size * (1 + 0.05 * (sin(phi(t)) + 1))
            var p = RavenPose.flying(way.center, unit: unit, heading: way.heading, time: 0, bank: way.bank)
            p.sweep = wings(t)
            p.sweepTips = wings(t - RavenWings.lag)
            return p
        }
        let landing = RavenLanding(from: at(landingStart), feet: CGPoint(
                                       x: start.pose.center.x + RavenRig.feetMiddle * start.pose.size,
                                       y: start.pose.center.y + RavenRig.feetDepth * start.pose.size),
                                   unit: start.pose.size, mood: RavenLanding.Mood(dip: 12, tilt: 0.28, circle: 0, nod: 1),
                                   arrive: Self.arrive, startUnit: off.size, launch: CGVector(dx: 0, dy: -8),
                                   approach: CGVector(dx: start.mirrored ? -40 : 40, dy: -10),
                                   wingTime: landingStart + 0.4)
        return landing.pose(t - landingStart)
    }

    /// Facing as it stood all the way: from above, it is the same either way.
    func sprite(_ t: Double) -> RavenSprite { .facing(pose(t), mirrored: start.mirrored) }
}

// ---- the logo comes alive ----------------------------------------------------------------------

/// A click on the logo's raven: the rune opens its wings, beats them twice and lifts a
/// little out of its card, nearer to you, then settles back into the exact rune, and the
/// card glows once.
enum LogoPlay {
    static let length = 1.15
    static let back = 0.9

    static func pose(_ t: Double, logo: CGRect) -> RavenPose {
        let rune = LogoGeometry.rune(in: logo)
        if t <= 0 || t >= back { return rune }
        var p = rune
        let open = Motion.e(t, 0, 0.18)
        let beat = 0.35 + 0.6 * pow(sin(12.57 * (t - 0.18) + 0.615), 2)
        let flap = t < 0.18 ? 0.55 * open : beat
        let home = Motion.e(t, 0.62, 0.28)
        p.sweep = flap * (1 - home)
        p.sweepTips = (t < 0.18 ? 0.55 * Motion.e(t - RavenWings.lag, 0, 0.18)
            : 0.35 + 0.6 * pow(sin(12.57 * (t - 0.18 - RavenWings.lag) + 0.615), 2)) * (1 - home)
        let out = sin(.pi * Motion.e(t, 0.1, 0.75))
        p.size = rune.size * (1 + 0.3 * out)
        p.center.y = rune.center.y - 5 * out
        p.bank = 0.04 * sin(.pi * Motion.e(t, 0.2, 0.5)) * (1 - home)
        if p.sweep < 0.0005 && p.sweepTips < 0.0005 && abs(p.size - rune.size) < 0.0001 { return rune }
        return p
    }

    static func frame(_ t: Double, logo: CGRect, into frame: inout StageFrame) {
        frame.emptyLogo = Motion.e(t, 0, 0.06) * (1 - Motion.e(t, back, 0.1))
        frame.sprites.append(.facing(pose(t, logo: logo), mirrored: false,
                                     opacity: 1 - Motion.e(t, back + 0.1, 0.15)))
        let g = (t - 0.85) / 0.3
        if g > 0, g < 1 { frame.glow = g }
    }
}

// ---- moments of a raven that stands -----------------------------------------------------------

/// What a standing raven does now and then, `t` seconds in, from `rest`.
enum PerchMoments {
    /// The first click: surprised (eyes wide), it crouches, hops up and lands, then looks at
    /// you.
    static let hopLength = 1.15
    static func hop(_ rest: RavenPose, _ t: Double, height: CGFloat) -> RavenPose {
        var p = rest
        p.blink = 1 + 0.35 * sin(.pi * Motion.e(t, 0, 0.3))
        let crouch = 14 * Motion.e(t, 0.05, 0.15) * (1 - Motion.e(t, 0.2, 0.06))
        let land = 6 * sin(.pi * Motion.e(t, 0.5, 0.14))
        p.dip = rest.dip + crouch + land
        let air = min(max((t - 0.22) / 0.28, 0), 1)
        let up = height * 4 * air * (1 - air)
        p.center.y = rest.center.y + p.dip * rest.size - up
        p.legs = 1
        p.fold = 1 - 0.25 * sin(.pi * air)
        p.look = Motion.mix(rest.look, 0.35, Motion.e(t, 0.6, 0.15)) * (1 - Motion.e(t, 0.85, 0.2))
            + rest.look * Motion.e(t, 0.85, 0.2)
        p.tilt = rest.tilt + 0.12 * sin(.pi * Motion.e(t, 0.62, 0.4))
        return p
    }

    /// Waiting on a new card's screen: it looks down at the card, tilts its head, blinks, and
    /// rests again.
    static let glanceLength = 1.4
    static func glance(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let down = Motion.e(t, 0, 0.3) * (1 - Motion.e(t, 0.95, 0.3))
        p.look = Motion.mix(rest.look, 0.3, down)
        p.tilt = rest.tilt - 0.45 * down * (1 - Motion.e(t, 0.75, 0.2)) + 0.22 * sin(.pi * Motion.e(t, 0.75, 0.35))
        p.blink = 1 - 0.92 * sin(.pi * Motion.e(t, 1.12, 0.15))
        return p
    }

    /// Nothing happened for a while: it looks round, blinks slowly, fluffs its feathers, and
    /// tucks its head into its wing. `asleep` is where it ends, and stays.
    static let dozeLength = 3.9
    static func doze(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = rest
        let round = Motion.e(t, 0, 0.35) * (1 - Motion.e(t, 0.7, 0.35))
        p.look = Motion.mix(rest.look, 0.25, round)
        p.blink = 1 - 0.9 * sin(.pi * Motion.e(t, 1.15, 0.45))
        p.fluff = 0.9 * sin(.pi * Motion.e(t, 1.5, 0.45)) + 0.4 * Motion.e(t, 1.75, 0.2)
        let tuck = Motion.e(t, 2.1, 1.0)
        p.look = Motion.mix(p.look, 1, Motion.e(t, 1.9, 0.3))
        p.tuck = tuck
        p.blink = Motion.mix(p.blink, 0, Motion.e(t, 2.3, 0.45))
        p.dip = rest.dip + 6 * Motion.e(t, 2.4, 0.8)
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        return p
    }

    static func asleep(_ rest: RavenPose) -> RavenPose { doze(rest, dozeLength) }

    /// Woken by a click: the head comes out, the eyes open.
    static let rouseLength = 0.6
    static func rouse(_ rest: RavenPose, _ t: Double) -> RavenPose {
        var p = asleep(rest)
        let k = Motion.e(t, 0, 0.4)
        p.tuck *= 1 - k
        p.fluff *= 1 - k
        p.blink = Motion.mix(0, 1, Motion.e(t, 0.1, 0.2)) + 0.25 * sin(.pi * Motion.e(t, 0.1, 0.3))
        p.dip = Motion.mix(p.dip, rest.dip, k)
        p.center.y = rest.center.y + (p.dip - rest.dip) * rest.size
        p.look = 1
        return p
    }
}

// ---- the golden feather -----------------------------------------------------------------------

/// Now and then a feather comes loose as the raven takes off: 8 to 14 points long, a curved
/// shaft that narrows to its tip, two or three cuts in its vane, amber with a lighter edge.
/// It keeps a little of the raven's speed, slows at once, falls slowly, sways and turns,
/// sometimes seen edge on, and fades. Its fall is worked out once, from its seed, so the
/// same seed falls the same way.
struct FeatherFall {
    let seed: UInt64
    /// When it comes loose, on the stage's clock.
    let born: Double
    let length: Double
    let size: CGFloat
    private let bend: Double
    private let cuts: [Double]
    private let steps: [(at: CGPoint, angle: Double, face: Double)]
    private static let step = 1.0 / 120

    init(seed: UInt64, born: Double, origin: CGPoint, velocity: CGVector) {
        self.seed = seed
        self.born = born
        var dice = Dice(seed: seed)
        size = CGFloat(dice.uniform(9.5, 12.5))
        bend = dice.uniform(-1, 1)
        cuts = dice.next() < 0.5 ? [dice.uniform(0.3, 0.42), dice.uniform(0.58, 0.7)]
            : [dice.uniform(0.25, 0.35), dice.uniform(0.47, 0.55), dice.uniform(0.66, 0.74)]
        length = dice.uniform(2.3, 2.9)
        let swing = dice.uniform(5.2, 7.0), swing2 = swing * dice.uniform(1.6, 2.1)
        let push = dice.uniform(170, 230), push2 = dice.uniform(40, 70)
        let phase = dice.uniform(0, 2 * .pi), phase2 = dice.uniform(0, 2 * .pi), phase3 = dice.uniform(0, 2 * .pi)
        let drift = dice.uniform(-0.6, 0.6)
        let flip = dice.uniform(1.2, 2.4), flipPhase = dice.uniform(0, 2 * .pi)
        let gravity = dice.uniform(110, 130), drag = dice.uniform(2.4, 2.8)
        let tilt0 = dice.uniform(-0.5, 0.5)
        var x = Double(origin.x), y = Double(origin.y)
        var vx = Double(velocity.dx) * 0.15 + dice.uniform(-12, 12)
        var vy = Double(velocity.dy) * 0.15 + dice.uniform(-18, -6)
        var out: [(CGPoint, Double, Double)] = []
        var t = 0.0
        while t <= length + Self.step {
            let sway = sin(swing * t + phase)
            let strength = 0.6 + 0.4 * sin(0.9 * t + phase3)
            let ax = push * sway * strength + push2 * sin(swing2 * t + phase2) - drag * vx
            let ay = gravity - drag * vy * (1 + 0.6 * abs(sway))
            vx += ax * Self.step
            vy += ay * Self.step
            x += vx * Self.step
            y += vy * Self.step
            let angle = tilt0 + 0.55 * sin(swing * t + phase - 0.6) + drift * t
            let face = 0.18 + 0.82 * abs(cos(flipPhase + flip * t + 0.5 * sin(0.7 * t)))
            out.append((CGPoint(x: x, y: y), angle, face))
            t += Self.step
        }
        steps = out
    }

    /// Where it is `t` seconds after it came loose, and how much of it shows; nil once gone.
    func state(_ t: Double) -> (at: CGPoint, angle: Double, face: Double, opacity: Double)? {
        guard t >= 0, t < length, !steps.isEmpty else { return nil }
        let i = min(Int(t / Self.step), steps.count - 1)
        let s = steps[i]
        let opacity = (1 - Motion.e(t, length - 0.7, 0.7)) * Motion.e(t, 0, 0.05)
        return (s.at, s.angle, s.face, opacity)
    }

    func draw(_ t: Double, in context: GraphicsContext) {
        guard let s = state(t), s.opacity > 0.01 else { return }
        var c = context
        c.opacity = s.opacity
        c.translateBy(x: s.at.x, y: s.at.y)
        c.rotate(by: .radians(s.angle))
        c.scaleBy(x: s.face, y: 1)
        let (vane, edge, shaft) = shape()
        c.fill(vane, with: .color(Theme.amber))
        c.stroke(edge, with: .color(Color(hex: 0xFFE2B0).opacity(0.85)), lineWidth: 0.55)
        c.stroke(shaft, with: .color(RavenRig.accentColor), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
    }

    /// The feather, its quill at the bottom and its tip at the top, round (0, 0).
    private func shape() -> (vane: Path, edge: Path, shaft: Path) {
        let l = Double(size), w = l * 0.2
        func spine(_ s: Double) -> CGPoint {
            // s from 0 (quill) to 1 (tip): a slight curve.
            CGPoint(x: bend * l * 0.1 * (1 - pow(2 * s - 1, 2)), y: l / 2 - s * l)
        }
        func width(_ s: Double, _ side: Double) -> Double {
            let base = w * sin(.pi * pow(min(max((s - 0.12) / 0.88, 0), 1), 0.75)) * (1 - 0.25 * s)
            // The cuts: the vane's edge goes in, at an angle, at a few places.
            var k = 1.0
            for (i, cut) in cuts.enumerated() where (i % 2 == 0) == (side > 0) || cuts.count == 2 {
                let d = (s - cut) / 0.05
                if d > -1, d < 1 { k = min(k, 0.45 + 0.55 * (d < 0 ? -d : d)) }
            }
            return base * k * (side > 0 ? 1 : 0.72)
        }
        let samples = stride(from: 0.12, through: 1.0, by: 0.04).map { $0 }
        var right: [CGPoint] = [], left: [CGPoint] = []
        for s in samples {
            let p = spine(s)
            right.append(CGPoint(x: p.x + width(s, 1), y: p.y))
            left.append(CGPoint(x: p.x - width(s, -1), y: p.y))
        }
        var vane = Path()
        vane.move(to: spine(0.12))
        right.forEach { vane.addLine(to: $0) }
        vane.addLine(to: spine(1))
        left.reversed().forEach { vane.addLine(to: $0) }
        vane.closeSubpath()
        var edge = Path()
        edge.move(to: right[0])
        right.dropFirst().forEach { edge.addLine(to: $0) }
        var shaft = Path()
        shaft.move(to: spine(0))
        for s in stride(from: 0.05, through: 0.97, by: 0.04) { shaft.addLine(to: spine(s)) }
        return (vane, edge, shaft)
    }
}

/// Numbers drawn by chance, the same ones again for the same seed (SplitMix64).
struct Dice {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// A seed of its own, different each time: for the app.
    static func any() -> Dice { Dice(seed: UInt64.random(in: 1...UInt64.max)) }

    mutating func nextBits() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Between 0 and 1.
    mutating func next() -> Double { Double(nextBits() >> 11) / Double(1 << 53) }

    mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}
