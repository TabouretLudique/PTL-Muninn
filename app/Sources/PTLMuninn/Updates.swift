import AppKit
import Sparkle
import SwiftUI

/// Updates (decision 47). Sparkle reads the feed named in the app's Info.plist (`SUFeedURL`,
/// an appcast on the GitHub releases of the repository), finds a newer PTL Muninn, checks its
/// EdDSA signature against `SUPublicEDKey` and its Apple signature against this app's, asks,
/// and installs it. Only an app made by app/package.sh has a feed and a key: a build of
/// app/build.sh checks nothing, and its menu has no "Check for Updates…".
///
/// Whether it checks by itself is kept by Sparkle in this app's defaults, like "Open Muninn
/// when a memory card goes in" is kept by macOS: it belongs to this Mac, not to the settings
/// of the engine.
@MainActor
final class Updates: NSObject, ObservableObject {
    static let shared = Updates()

    /// This app can update itself: it was made with a feed and a key.
    @Published var available = false
    /// "Check for updates automatically".
    @Published var automatic = false
    /// Sparkle is not checking already.
    @Published var canCheck = false
    /// The version people see, as the app was built.
    @Published var version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? ""

    private var controller: SPUStandardUpdaterController?
    private var watch: NSKeyValueObservation?
    private let feed = Feed()

    static var packaged: Bool {
        let info = Bundle.main.infoDictionary ?? [:]
        return !((info["SUFeedURL"] as? String) ?? "").isEmpty
            && !((info["SUPublicEDKey"] as? String) ?? "").isEmpty
    }

    func start() {
        guard Self.packaged, controller == nil else { return }
        let made = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: feed,
                                                userDriverDelegate: nil)
        controller = made
        available = true
        automatic = made.updater.automaticallyChecksForUpdates
        watch = made.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in Updates.shared.canCheck = can }
        }
    }

    func checkNow() { controller?.checkForUpdates(nil) }

    func setAutomatic(_ on: Bool) {
        controller?.updater.automaticallyChecksForUpdates = on
        automatic = on
    }
}

/// What Sparkle asks the app. A trial reads its feed from MUNINN_UPDATE_FEED instead of the
/// one of Info.plist; the signatures are checked all the same, so another feed can offer an
/// update but never install one that was not signed with the key.
private final class Feed: NSObject, SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["MUNINN_UPDATE_FEED"]
    }
}

/// "Check for Updates…" in the menu of the app, after "About PTL Muninn".
struct CheckForUpdatesItem: View {
    @ObservedObject var updates = Updates.shared
    @ObservedObject private var words = L10n.shared

    var body: some View {
        if updates.available {
            Button(t("updates.check_menu")) { updates.checkNow() }
                .disabled(!updates.canCheck)
        }
    }
}

/// Trials without a person at the screen (`PTLMuninn --update-trial check|install`), with
/// MUNINN_UPDATE_FEED pointing at a test feed. Run them on a copy of the app with a bundle
/// identifier of its own: Sparkle keeps what it learns in the defaults of that identifier.
///   check    asks the feed, says what it found (`found <version> <build>`, or `none`).
///   install  downloads, checks the signatures, hands the update to Sparkle's installer and
///            ends; the installer then puts the new version in place of the app, without
///            opening it. A trial waits for the new CFBundleVersion in the app's Info.plist.
/// Exit 0 when the update was found (and installed), 3 when there is none, 1 on an error.
enum UpdateTrial {
    @MainActor
    static func run(_ mode: String) -> Never {
        let trial = Trial(install: mode == "install")
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver,
                                 delegate: trial)
        do {
            try updater.start()
        } catch {
            print("error: \(error.localizedDescription)")
            exit(1)
        }
        if trial.install {
            updater.automaticallyDownloadsUpdates = true
            updater.checkForUpdatesInBackground()
        } else {
            updater.checkForUpdateInformation()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 300) {
            print("error: no answer in five minutes")
            fflush(stdout)
            _exit(1)
        }
        NSApplication.shared.run()
        exit(1)
    }

    private final class Trial: NSObject, SPUUpdaterDelegate {
        let install: Bool
        /// Sparkle's own setting, as it was before the trial changed it.
        private let before = UserDefaults.standard.object(forKey: "SUAutomaticallyUpdate")
        init(install: Bool) { self.install = install }

        /// Leaves Sparkle's setting as it was. On the main thread, before the install starts.
        func restore() {
            UserDefaults.standard.set(before, forKey: "SUAutomaticallyUpdate")
            UserDefaults.standard.synchronize()
        }

        func finish(_ code: Int32) -> Never {
            restore()
            fflush(stdout)
            exit(code)
        }

        func feedURLString(for updater: SPUUpdater) -> String? {
            ProcessInfo.processInfo.environment["MUNINN_UPDATE_FEED"]
        }

        func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
            print("found \(item.displayVersionString) \(item.versionString)")
            fflush(stdout)
            if !install { finish(0) }
        }

        func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
            print("none: \(error.localizedDescription)")
            finish(3)
        }

        func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                     immediateInstallationBlock: @escaping () -> Void) -> Bool {
            restore()
            print("downloaded and checked \(item.displayVersionString), handed to the installer")
            fflush(stdout)
            // Sparkle's installer replaces the app once this one has ended, as when a person
            // quits it. A moment first, for the installer to be told.
            immediateInstallationBlock()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { exit(0) }
            return true
        }

        func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool { false }

        func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
            print("error: \(error.localizedDescription)")
            finish(1)
        }
    }
}
