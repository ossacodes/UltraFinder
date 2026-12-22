import Foundation
import Sparkle

/// Owns the Sparkle updater for the app's lifetime.
///
/// Updates are delivered from GitHub Releases: `SUFeedURL` in the bundle's
/// Info.plist points at `releases/latest/download/appcast.xml`, and each
/// appcast enclosure is the versioned release asset zip signed with the
/// EdDSA key whose public half is `SUPublicEDKey`. See `Scripts/make_release.sh`
/// and `.github/workflows/release.yml`.
@MainActor
final class UpdaterController: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = UpdaterController()

    @Published private(set) var canCheckForUpdates = false

    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?

    /// The feed URL configured in the bundle, if any.
    var feedURLString: String? {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
    }

    var isAvailable: Bool { controller != nil }

    var automaticallyChecksForUpdates: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    var currentVersionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    /// Creates the standard updater controller once. The scheduled check only
    /// starts when running from a real .app bundle with a feed configured and
    /// not from a self-test / screenshot launch, so automated runs never pop
    /// an update window or touch the network unexpectedly. Pass `force: true`
    /// from the gated update end-to-end test to start regardless.
    func startIfNeeded(force: Bool = false) {
        guard controller == nil else { return }

        let args = CommandLine.arguments
        let testing = args.contains("--selftest") || args.contains("--ui-selftest")
            || args.contains(where: { $0.hasPrefix("--screenshot=") })
        let inAppBundle = Bundle.main.bundleURL.pathExtension == "app"
        let hasFeed = feedURLString != nil
            || ProcessInfo.processInfo.environment["UF_UPDATE_FEED_URL"] != nil
        let shouldStart = force || (inAppBundle && hasFeed && !testing)

        let standard = SPUStandardUpdaterController(
            startingUpdater: shouldStart,
            updaterDelegate: self,
            userDriverDelegate: nil
        )
        controller = standard
        canCheckForUpdates = standard.updater.canCheckForUpdates
        observation = standard.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] updater, _ in
            Task { @MainActor in self?.canCheckForUpdates = updater.canCheckForUpdates }
        }
    }

    func checkForUpdates(userInitiated: Bool = true) {
        startIfNeeded()
        guard let controller, controller.updater.canCheckForUpdates || userInitiated else { return }
        controller.checkForUpdates(nil)
    }

    // MARK: - SPUUpdaterDelegate

    /// Test-only feed override. Production builds leave `UF_UPDATE_FEED_URL`
    /// unset and Sparkle uses `SUFeedURL` from Info.plist.
    func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment["UF_UPDATE_FEED_URL"]
    }
}
