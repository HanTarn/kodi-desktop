// Entry point. The app has no Dock icon and no windows of its own besides the dog.

import AppKit

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let dog = Dog()
    var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the 60 fps timer from being throttled by App Nap.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Animating the desktop dog")
        dog.start()
    }

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
