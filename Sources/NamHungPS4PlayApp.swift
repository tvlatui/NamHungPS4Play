import SwiftUI
import UIKit

final class AppOrientationDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .portrait

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        Self.orientationLock
    }

    private static func notifyViewControllers(_ vc: UIViewController?) {
        guard let vc = vc else { return }
        vc.setNeedsUpdateOfSupportedInterfaceOrientations()
        notifyViewControllers(vc.presentedViewController)
        for child in vc.children {
            notifyViewControllers(child)
        }
    }

    nonisolated static func lockLandscape() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                orientationLock = .landscape
                applyLandscape()
            }
        } else {
            Task { @MainActor in
                orientationLock = .landscape
                applyLandscape()
            }
        }
    }

    nonisolated static func unlockToPortrait() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                orientationLock = .portrait
                applyPortrait()
            }
        } else {
            Task { @MainActor in
                orientationLock = .portrait
                applyPortrait()
            }
        }
    }

    @MainActor
    private static func applyLandscape() {
        orientationLock = .landscape
        let apply: @MainActor () -> Void = {
            guard orientationLock == .landscape else { return }
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                for w in scene.windows {
                    notifyViewControllers(w.rootViewController)
                }
                let target: UIInterfaceOrientationMask = (scene.effectiveGeometry.interfaceOrientation == .landscapeLeft) ? .landscapeLeft : .landscapeRight
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
        apply()
        for delay in [0.10, 0.30] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                Task { @MainActor in apply() }
            }
        }
    }

    @MainActor
    private static func applyPortrait() {
        orientationLock = .portrait
        let apply: @MainActor () -> Void = {
            guard orientationLock == .portrait else { return }
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                for w in scene.windows {
                    notifyViewControllers(w.rootViewController)
                }
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
            UIViewController.attemptRotationToDeviceOrientation()
        }
        apply()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Task { @MainActor in apply() }
        }
    }
}

final class LandscapeStreamHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var shouldAutorotate: Bool { true }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        overrideUserInterfaceStyle = .dark
        isModalInPresentation = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        AppOrientationDelegate.lockLandscape()
        setNeedsUpdateOfSupportedInterfaceOrientations()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }
}

@MainActor
final class StreamPresentationCoordinator {
    static let shared = StreamPresentationCoordinator()
    private weak var presentedStreamVC: UIViewController?
    private var pendingRetry: Bool = false
    private var wantsStreamPresented: Bool = false

    private func findKeyRootViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let keyWin = scene.windows.first(where: { $0.isKeyWindow }), let root = keyWin.rootViewController {
                return root
            }
            if let firstWin = scene.windows.first, let root = firstWin.rootViewController {
                return root
            }
        }
        return nil
    }

    func present(session: RemotePlaySession) {
        guard session.isStreaming else { return }
        wantsStreamPresented = true
        if let existing = presentedStreamVC, !existing.isBeingDismissed, existing.presentingViewController != nil {
            AppOrientationDelegate.lockLandscape()
            return
        }
        guard let root = findKeyRootViewController() else {
            if !pendingRetry {
                pendingRetry = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                    guard let self else { return }
                    self.pendingRetry = false
                    self.present(session: session)
                }
            }
            return
        }

        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed {
            if next is LandscapeStreamHostingController<StreamView> {
                presentedStreamVC = next
                AppOrientationDelegate.lockLandscape()
                return
            }
            top = next
        }

        AppOrientationDelegate.lockLandscape()
        let streamVC = LandscapeStreamHostingController(rootView: StreamView(session: session))
        streamVC.modalPresentationStyle = .fullScreen
        presentedStreamVC = streamVC
        top.present(streamVC, animated: false) {
            AppOrientationDelegate.lockLandscape()
        }
    }

    func dismiss() {
        wantsStreamPresented = false
        // Allow both landscape & portrait during modal teardown so UIKit never sees an empty orientation mask
        AppOrientationDelegate.orientationLock = .allButUpsideDown

        var targetVC: UIViewController? = presentedStreamVC
        presentedStreamVC = nil

        if targetVC == nil, let root = findKeyRootViewController() {
            var cur: UIViewController? = root.presentedViewController
            while let vc = cur {
                if vc is LandscapeStreamHostingController<StreamView> {
                    targetVC = vc
                    break
                }
                cur = vc.presentedViewController
            }
        }

        guard let vc = targetVC, !vc.isBeingDismissed else {
            AppOrientationDelegate.unlockToPortrait()
            return
        }

        let presenter = vc.presentingViewController
        (presenter ?? vc).dismiss(animated: false) { [weak self] in
            guard let self, !self.wantsStreamPresented else { return }
            AppOrientationDelegate.unlockToPortrait()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, !self.wantsStreamPresented, self.presentedStreamVC == nil else { return }
            AppOrientationDelegate.unlockToPortrait()
        }
    }
}

@main
struct NamHungPS4PlayApp: App {
    @UIApplicationDelegateAdaptor(AppOrientationDelegate.self) private var appDelegate
    @StateObject private var store = HubStore()
    @StateObject private var remotePlay = RemotePlaySession()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(remotePlay)
                .preferredColorScheme(.dark)
                .onAppear {
                    store.start()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active && !remotePlay.isStreaming {
                        store.resume()
                    } else if phase == .background {
                        store.pause()
                    }
                }
        }
    }
}
