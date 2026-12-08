// Session Terminal: native macOS shell around the local server.
//
// The app starts server.py (bundled in Resources/app) if it is not already
// running, then shows its page in a WKWebView window. Closing the window keeps
// the app and its terminals running; clicking the Dock icon brings it back.
// Quitting asks first if sessions are still running, then stops the server.

import Cocoa
import WebKit

let port = ProcessInfo.processInfo.environment["SESSION_TERMINAL_PORT"] ?? "47321"
let base = "http://127.0.0.1:\(port)"
let stateDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".session-terminal")

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var webView: WKWebView!
    var startedServer = false

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        buildWindow()
        DispatchQueue.global().async {
            let ok = self.ensureServer()
            DispatchQueue.main.async { ok ? self.loadPage() : self.showError() }
        }
    }

    // MARK: server

    func get(_ path: String, timeout: TimeInterval = 1) -> Data? {
        guard let url = URL(string: base + path) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if let token = try? String(contentsOf: stateDir.appendingPathComponent("token"), encoding: .utf8) {
            request.setValue(token.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-Token")
        }
        var result: Data?
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200 { result = data }
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + timeout + 0.5)
        return result
    }

    func findPython() -> String? {
        let candidates = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            let probe = Process()
            probe.executableURL = URL(fileURLWithPath: path)
            probe.arguments = ["-c", "import sys; sys.exit(sys.version_info < (3, 9))"]
            probe.standardOutput = FileHandle.nullDevice
            probe.standardError = FileHandle.nullDevice
            if (try? probe.run()) != nil {
                probe.waitUntilExit()
                if probe.terminationStatus == 0 { return path }
            }
        }
        return nil
    }

    func ensureServer() -> Bool {
        if get("/health") != nil { return true }
        guard let python = findPython(),
              let script = Bundle.main.resourceURL?.appendingPathComponent("app/server.py") else { return false }
        try? FileManager.default.createDirectory(at: stateDir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let logURL = stateDir.appendingPathComponent("server.log")
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let log = try? FileHandle(forWritingTo: logURL)
        log?.seekToEndOfFile()

        var env = ProcessInfo.processInfo.environment
        if let pw = getpwuid(getuid()), let shell = pw.pointee.pw_shell {
            env["SHELL"] = String(cString: shell)  // apps opened from Finder may not have it
        }
        env["SESSION_TERMINAL_PORT"] = port

        let server = Process()
        server.executableURL = URL(fileURLWithPath: python)
        server.arguments = [script.path]
        server.environment = env
        server.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        server.standardOutput = log
        server.standardError = log
        do { try server.run() } catch { return false }
        startedServer = true
        for _ in 0..<60 {
            if get("/health") != nil { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    func stopServer() {
        let pidFile = stateDir.appendingPathComponent("server-\(port).pid")
        if let text = try? String(contentsOf: pidFile, encoding: .utf8),
           let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            kill(pid, SIGTERM)
        }
    }

    func runningSessions() -> Int {
        guard let data = get("/api/terms"),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let terms = obj["terms"] as? [[String: Any]] else { return 0 }
        return terms.filter { ($0["alive"] as? Bool) == true }.count
    }

    // The page reports how many chats are finished and waiting: show it on the Dock icon.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "badge", let body = message.body as? [String: Any] else { return }
        let count = body["count"] as? Int ?? 0
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        if (body["more"] as? Bool) == true && !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    // MARK: window

    func buildWindow() {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        // Tells the page it runs in the app: blended title bar and see-through chrome.
        config.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.classList.add('native')",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "badge")
        webView = WKWebView(frame: .zero, configuration: config)
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = "Session Terminal"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)

        // The page draws over a blurred view of whatever is behind the window.
        let container = NSView(frame: NSRect(origin: .zero, size: NSSize(width: 1320, height: 840)))
        let glass = NSVisualEffectView(frame: container.bounds)
        glass.material = .sidebar
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.autoresizingMask = [.width, .height]
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        container.addSubview(webView)
        window.contentView = container
        window.minSize = NSSize(width: 640, height: 400)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("SessionTerminalMain")
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func loadPage() {
        let token = (try? String(contentsOf: stateDir.appendingPathComponent("token"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let url = URL(string: "\(base)/#t=\(token)") { webView.load(URLRequest(url: url)) }
        // For testing: SESSION_TERMINAL_SNAPSHOT=/path.png saves what the page shows after a few seconds.
        if let path = ProcessInfo.processInfo.environment["SESSION_TERMINAL_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                self.webView.evaluateJavaScript("document.documentElement.className + ' | items=' + document.querySelectorAll('.item').length + ' | ' + location.pathname") { value, error in
                    print("page:", value ?? "nil", error?.localizedDescription ?? "")
                    print("frames:", self.webView.frame, self.window.contentView?.frame ?? .zero, self.webView.isHidden)
                    fflush(stdout)
                }
                self.webView.takeSnapshot(with: nil) { image, _ in
                    guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { return }
                    try? png.write(to: URL(fileURLWithPath: path))
                }
            }
        }
    }

    func showError() {
        let alert = NSAlert()
        alert.messageText = "Session Terminal could not start"
        alert.informativeText = "It needs Python 3.9 or newer. Install it with \"xcode-select --install\" or \"brew install python\", then open the app again. Details: ~/.session-terminal/server.log"
        alert.runModal()
        NSApp.terminate(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)  // keep running, like Docker; the Dock icon brings it back
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(nil)
        return true
    }

    @objc func showWindow(_ sender: Any?) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func reload(_ sender: Any?) { loadPage() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let running = runningSessions()
        if running > 0 {
            let alert = NSAlert()
            alert.messageText = running == 1 ? "1 session is still running" : "\(running) sessions are still running"
            alert.informativeText = "Quitting ends them. Your chats stay saved, and you can reopen them from the sidebar."
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn { return .terminateCancel }
        }
        stopServer()
        return .terminateNow
    }

    // Links open in the default browser, not inside the app.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { NSWorkspace.shared.open(url) }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let url = action.request.url, url.host != "127.0.0.1", url.scheme?.hasPrefix("http") == true {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: menu

    func buildMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let app = NSMenu()
        app.addItem(withTitle: "About Session Terminal", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Session Terminal", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Session Terminal", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Reload", action: #selector(reload(_:)), keyEquivalent: "r")
        let fs = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        viewItem.submenu = view
        main.addItem(viewItem)

        let windowItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        // Cmd+W belongs to the page: it closes the current tab, like in Chrome.
        let closeWindow = win.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        closeWindow.keyEquivalentModifierMask = [.command, .shift]
        win.addItem(.separator())
        win.addItem(withTitle: "Session Terminal", action: #selector(showWindow(_:)), keyEquivalent: "0")
        windowItem.submenu = win
        main.addItem(windowItem)
        NSApp.windowsMenu = win

        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
