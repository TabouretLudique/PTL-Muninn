import AppKit
import SwiftUI

/// "Report a problem" (decision 58): opens the form of a new issue on GitHub
/// (.github/ISSUE_TEMPLATE/bug_report.yml) with what Muninn knows already filled in: its
/// version, macOS, the Mac, and on the failure screen what went wrong, with its technical
/// details. The app sends nothing: the browser shows the form, and the person reads it, adds
/// to it, and posts it, or not.
@MainActor
enum Report {
    static let form = "https://github.com/commandantp/PTL-Muninn/issues/new"
    static let template = "bug_report.yml"
    /// The characters of the message that are kept: a web address must stay short enough.
    static let limit = 1_500

    /// What went wrong, as the failure screen shows it.
    typealias Failure = (sentence: String, code: String, message: String, details: JSONValue)

    /// The fields of the form, by their ids in bug_report.yml.
    static func fields(failure: Failure?) -> [String: String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var fields = [
            "version": "\(short) (build \(build))",
            "macos": "macOS " + ProcessInfo.processInfo.operatingSystemVersionString,
            "mac": "\(sysctl("hw.model") ?? "Mac"), \(appleSilicon ? "arm64" : "x86_64")",
        ]
        if let failure { fields["message"] = message(failure) }
        return fields
    }

    /// The sentence on screen, then "Technical details" as the fold shows them. Too long, the
    /// first lines of the technical details give way: the end of what Python wrote says most.
    static func message(_ failure: Failure) -> String {
        let technical = Failures.technical(code: failure.code, message: failure.message, details: failure.details)
        let head = failure.sentence + "\n\n" + t("failure.ui.details") + ":\n"
        let extra = Failures.extra(code: failure.code, details: failure.details)
        let whole = head + technical
        guard whole.count > limit else { return whole }
        let first = String(technical.dropLast(extra.count)).trimmingCharacters(in: .newlines)
        let room = limit - head.count - first.count - 2
        guard !extra.isEmpty, room > 40 else { return String(whole.prefix(limit - 1)) + "…" }
        return head + first + "\n…" + extra.suffix(room)
    }

    /// The address of the form, every value encoded: only letters, digits and -._~ stay as
    /// they are (a "+" would be read as a space, an "é" is not allowed in an address).
    static func url(fields: [String: String]) -> URL {
        let kept = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func encoded(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: kept) ?? "" }
        let query = ["template=" + template] + ["version", "macos", "mac", "message"].compactMap { name in
            fields[name].map { name + "=" + encoded($0) }
        }
        return URL(string: form + "?" + query.joined(separator: "&"))!
    }

    static func open(failure: Failure? = nil) {
        NSWorkspace.shared.open(url(fields: fields(failure: failure)))
    }

    /// An Apple Silicon Mac, even when this copy runs as Intel code.
    private static var appleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
}

/// "Report a Problem…" in the Help menu: the form, with nothing about a failure.
struct ReportProblemItem: View {
    @ObservedObject private var words = L10n.shared

    var body: some View {
        Button(t("report.menu")) { Report.open() }
    }
}
