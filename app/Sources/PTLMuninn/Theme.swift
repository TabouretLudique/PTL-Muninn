import SwiftUI

/// The PTL dark palette.
enum Theme {
    static let background = Color(hex: 0x061A22)
    static let panel = Color(hex: 0x0A2530)
    static let panelRaised = Color(hex: 0x12323D)
    static let border = Color(hex: 0x27505A)
    static let borderStrong = Color(hex: 0x3C6B75)
    static let amber = Color(hex: 0xF1B26A)
    static let amberInk = Color(hex: 0x091E26)
    static let teal = Color(hex: 0x94BBBF)
    static let muted = Color(hex: 0xB4C8CB)
    static let green = Color(hex: 0x6CCB8E)
    static let text = Color(hex: 0xF2F7F7)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

/// The one loud button of a screen.
struct PrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Theme.amberInk)
            .padding(.horizontal, 22).padding(.vertical, 11)
            .frame(minWidth: 120)
            .background(Theme.amber.opacity(configuration.isPressed ? 0.7 : 1),
                        in: RoundedRectangle(cornerRadius: 10))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

struct QuietButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 22).padding(.vertical, 11)
            .frame(minWidth: 120)
            .background(configuration.isPressed ? Theme.border : Theme.panelRaised,
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.borderStrong, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A small button inside a box, next to the line it acts on.
struct SmallButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 11).padding(.vertical, 5.5)
            .background(configuration.isPressed ? Theme.border : Theme.panelRaised,
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.borderStrong, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

/// A big choice with a title and one line under it. `lit` keeps it bright after the
/// click, while the engine answers: the click was heard.
struct ChoiceButton: ButtonStyle {
    var strong = false
    var lit = false
    var padding: CGFloat = 18
    /// Two answers side by side fill the row they share, so both are the same height.
    var fill = false
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || lit
        configuration.label
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: fill ? .top : .leading)
            .padding(padding)
            .background(down ? Theme.border : strong ? Theme.panelRaised : Theme.panel,
                        in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14)
                .stroke(strong || down ? Theme.amber : Theme.border, lineWidth: strong || down ? 1.5 : 1))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

struct Panel<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
    }
}

enum Words {
    static func bytes(_ n: Double) -> String {
        Int64(n).formatted(.byteCount(style: .file, spellsOutZero: false)
            .locale(L10n.shared.locale))
    }

    /// A drive that is a plain folder is known by the folder's name, not its whole path.
    /// The name is never cut at the end of a line: "GEKO 1-1" stays in one piece.
    static func driveName(_ name: String) -> String {
        whole(name.contains("/") ? URL(fileURLWithPath: name).lastPathComponent : name)
    }

    static func whole(_ name: String) -> String {
        name.replacingOccurrences(of: " ", with: "\u{00A0}")
            .replacingOccurrences(of: "-", with: "\u{2011}")
    }

    /// The engine's sentences start with a name or a number and may lack the full stop.
    static func sentence(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let first = t.first else { return "" }
        let body = first.uppercased() + t.dropFirst()
        return ".!?".contains(body.last!) ? body : body + "."
    }

    private static func date(_ iso: String, _ format: String) -> Date? {
        let parser = DateFormatter()
        parser.dateFormat = format
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(identifier: "UTC")
        return parser.date(from: iso)
    }

    private static func written(_ date: Date, _ template: String) -> String {
        let out = DateFormatter()
        out.locale = L10n.shared.locale
        out.timeZone = TimeZone(identifier: "UTC")
        out.setLocalizedDateFormatFromTemplate(template)
        return out.string(from: date)
    }

    /// "2026-12-04" as "4 Dec 2026", in the way of the chosen language.
    static func day(_ iso: String) -> String {
        date(String(iso.prefix(10)), "yyyy-MM-dd").map { written($0, "dMMMyyyy") } ?? iso
    }

    /// A moment the engine noted ("2026-12-09T00:45:39+00:00") as "8 Dec 2026, 14:45":
    /// the day and the time on this computer's clock, in the way of the chosen language.
    static func moment(_ iso: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return iso }
        let out = DateFormatter()
        out.locale = L10n.shared.locale
        out.setLocalizedDateFormatFromTemplate("dMMMyyyyjmm")
        return out.string(from: date)
    }

    /// A moment the engine noted, said short and from today: "Today at 14:20",
    /// "Yesterday at 9:05", "4 Dec 2026 at 18:20", in the way of the chosen language.
    static func recent(_ iso: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return iso }
        let out = DateFormatter()
        out.locale = L10n.shared.locale
        out.dateStyle = .medium
        out.timeStyle = .short
        out.doesRelativeDateFormatting = true
        return out.string(from: date)
    }

    /// A moment the engine noted, as a day on this computer's calendar: nil when it is
    /// today, else "4 Dec" (with the year when it is another year).
    static func pastDay(_ iso: String) -> String? {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return iso.isEmpty ? nil : iso }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return nil }
        let out = DateFormatter()
        out.locale = L10n.shared.locale
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
        out.setLocalizedDateFormatFromTemplate(sameYear ? "dMMM" : "dMMMyyyy")
        return out.string(from: date)
    }

    /// "2025-12" as "December 2025".
    static func month(_ iso: String) -> String {
        date(iso, "yyyy-MM").map { written($0, "MMMMyyyy") } ?? iso
    }

    /// A day of a month ("2026-12", 9) as the chosen language writes it alone: "9", "9日".
    static func dayOfMonth(_ day: Int, in month: String) -> String {
        date(month + String(format: "-%02d", day), "yyyy-MM-dd").map { written($0, "d") } ?? "\(day)"
    }

    /// Does the chosen language write the day before the month ("9 December")?
    static var dayFirst: Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "dMMMM", options: 0,
                                              locale: L10n.shared.locale) ?? "d MMMM"
        guard let d = format.firstIndex(of: "d"), let m = format.firstIndex(of: "M") else { return true }
        return d < m
    }

    /// One day, or "4 Dec 2026 to 9 Dec 2026".
    static func days(_ from: String, _ to: String) -> String {
        from == to || to.isEmpty ? day(from) : t("dates.from_to", ["from": day(from), "to": day(to)])
    }
}

enum Assets {
    /// A file shipped with the app: in the bundle, or in app/Resources when run from the checkout.
    static func url(_ name: String) -> URL? {
        let fm = FileManager.default
        if let res = Bundle.main.resourceURL?.appendingPathComponent(name), fm.fileExists(atPath: res.path) {
            return res
        }
        guard var dir = Bundle.main.executableURL?.deletingLastPathComponent() else { return nil }
        for _ in 0..<8 {
            let candidate = dir.appendingPathComponent("Resources").appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    static let logo: NSImage? = url("logo-white.png").flatMap { NSImage(contentsOf: $0) }
}
