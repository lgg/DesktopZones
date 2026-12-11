import AppKit
import Darwin

@main
enum DesktopZonesMain {
    @MainActor
    static func main() {
        if let code = FinderWorker.runIfRequested() { exit(code) }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        // NSApplication.delegate is weak. Keep the owner of the menu,
        // overlays, monitors and single-instance lock alive for the entire
        // run loop, even when optimized ARC shortens local lifetimes.
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
