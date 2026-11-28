import Foundation
import UIKit

/// App-wide orientation control (the SwiftUI equivalent of Android's
/// orientation attribute on the player activity): the player locks the
/// whole window to landscape while it is on screen.
final class OrientationManager {
    static let shared = OrientationManager()

    /// What the AppDelegate reports as supported. `.all` keeps the rest of
    /// the app free (iPad rotates normally); the player narrows it.
    private(set) var mask: UIInterfaceOrientationMask = .all

    private var retryTask: Task<Void, Never>?

    func setLandscape(_ landscape: Bool) {
        // Called from the player's onAppear/onDisappear (main thread); every
        // UIKit call below must stay on the main thread.
        mask = landscape ? .landscape : .all
        requestGeometry(landscape: landscape)
        // The scene is not always active the moment onAppear runs; one
        // delayed retry makes the first rotation land reliably.
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.requestGeometry(landscape: landscape)
        }
    }

    private func requestGeometry(landscape: Bool) {
        let orientation: UIInterfaceOrientationMask = landscape ? .landscape : .all
        if #available(iOS 16.0, *) {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            for scene in scenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
            }
        } else {
            UIDevice.current.setValue(
                landscape ? UIInterfaceOrientation.landscapeRight.rawValue : UIInterfaceOrientation.portrait.rawValue,
                forKey: "orientation"
            )
            UINavigationController.attemptRotationToDeviceOrientation()
        }
        let windows = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
        windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
    }
}
