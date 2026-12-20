import SwiftUI

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
	private var mainWindow: UIWindow?

	func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		URLCache.shared = URLCache(memoryCapacity: 20_000_000, diskCapacity: 200_000_000)
		// The home used to start from its last feed, saved here. It now loads all of it at once, every time.
		try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "home-feed.json"))

		// Not from the scene delegate: iOS keeps the scene sessions of the installed version, and an update
		// over one that had another delegate would never call this one, leaving a black screen.
		// The scene may have connected already, which is why both cases are here.
		NotificationCenter.default.addObserver(
			forName: UIScene.willConnectNotification,
			object: nil,
			queue: .main
		) { [weak self] notification in
			let scene = notification.object as? UIScene
			MainActor.assumeIsolated { self?.showWindow(in: scene) }
		}
		showWindow(in: application.connectedScenes.first)
		return true
	}

	/// iOS 27 refuses to launch an app that doesn't adopt scenes, whatever does the work of showing the window.
	func application(
		_ application: UIApplication,
		configurationForConnecting session: UISceneSession,
		options: UIScene.ConnectionOptions
	) -> UISceneConfiguration {
		let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
		configuration.delegateClass = SceneDelegate.self
		return configuration
	}

	private func showWindow(in scene: UIScene?) {
		guard mainWindow == nil, let scene = scene as? UIWindowScene else { return }
		let window = UIWindow(windowScene: scene)
		window.rootViewController = PortraitHostingController(rootView: AppRoot())
		window.makeKeyAndVisible()
		mainWindow = window
	}
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {}

/// Only the full-screen video rotates, which AVKit does on its own screen. If the app rotated with it,
/// every list would be laid out again in landscape, underneath, while the video goes in and out of full screen.
/// SwiftUI's own `App` has no way to do this, so the app sets up its window itself.
private final class PortraitHostingController: UIHostingController<AppRoot> {
	override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
		.portrait
	}
}

private struct AppRoot: View {
	@State private var history: HistoryStore
	@State private var player: PlayerModel
	@State private var subscriptions = SubscriptionStore()
	@State private var home = HomeFeedModel()
	@State private var discover = DiscoverModel()
	@State private var router = AppRouter()

	init() {
		let history = HistoryStore()
		_history = State(initialValue: history)
		_player = State(initialValue: PlayerModel(history: history))
	}

	var body: some View {
		RootView()
			.environment(player)
			.environment(history)
			.environment(subscriptions)
			.environment(home)
			.environment(discover)
			.environment(router)
			.tint(Palette.accent)
	}
}
