import AppKit

@MainActor
private func runBregdaApp() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}

runBregdaApp()
