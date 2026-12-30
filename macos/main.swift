// Session Terminal: native macOS shell around the local server.
//
// The app starts server.py (bundled in Resources/app) if it is not already
// running, then shows its page in a WKWebView window. Closing the window keeps
// the app and its terminals running; clicking the Dock icon brings it back.
// Quitting asks first if sessions are still running, then stops the server.

import AVFoundation
import Cocoa
import ServiceManagement
import Speech
import WebKit

let port = ProcessInfo.processInfo.environment["SESSION_TERMINAL_PORT"] ?? "47321"
let base = "http://127.0.0.1:\(port)"
let stateDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".session-terminal")

// The design panel's own small browser, for websites that refuse to be shown inside another page.
// It has its own settings and no way to talk to the app: a website in it is just a website.
final class SiteView: NSObject, WKNavigationDelegate, WKUIDelegate {
    let view: WKWebView
    var asked = ""
    var popups: [NSWindow] = []

    override init() {
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
        view.uiDelegate = self
        view.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.6 Safari/605.1.15"
        view.allowsBackForwardNavigationGestures = true
        view.isHidden = true
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { decisionHandler(.cancel); return }
        let own = ["127.0.0.1", "localhost"].contains(url.host ?? "") && String(url.port ?? 80) == port
        let web = ["http", "https", "about", "blob", "data"].contains(scheme)
        decisionHandler(web && !own ? .allow : .cancel)                 // never the app itself, never other kinds of links
    }

    // A page that opens a small window of its own (sign in with Google does) gets a real one. It has to be a
    // real window made from the settings handed in here, or it cannot report back to the page that opened it.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let size = NSSize(width: CGFloat(truncating: windowFeatures.width ?? 520), height: CGFloat(truncating: windowFeatures.height ?? 680))
        let pop = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        pop.customUserAgent = view.customUserAgent
        pop.navigationDelegate = self
        pop.uiDelegate = self
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "Sign in"
        win.isReleasedWhenClosed = false
        win.contentView = pop
        win.center()
        win.makeKeyAndOrderFront(nil)
        popups.append(win)
        return pop
    }

    func webViewDidClose(_ webView: WKWebView) {                      // the page closed its own window, as sign-in does when done
        guard let i = popups.firstIndex(where: { $0.contentView === webView }) else { return }
        popups[i].close()
        popups.remove(at: i)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        guard let window = webView.window else { completionHandler(nil); return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: window) { result in completionHandler(result == .OK ? panel.urls : nil) }
    }
}

/// The window's page. A file dropped on it from Finder is passed on as its location, not as a copy.
final class DropWebView: WKWebView {
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = urls.map { $0.path }.filter { $0.hasPrefix("/") }
        guard !paths.isEmpty, let data = try? JSONSerialization.data(withJSONObject: paths),
              let json = String(data: data, encoding: .utf8) else { return super.performDragOperation(sender) }
        evaluateJavaScript("window.stDropPaths && window.stDropPaths(\(json))", completionHandler: nil)
        window?.makeFirstResponder(self)
        return true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var webView: WKWebView!
    var startedServer = false
    var designButton: NSButton!
    var site: SiteView?
    var lastDown: NSEvent?
    // Voice: the Mac's own speech recognition turns what you say into text for the chat in front.
    let audio = AVAudioEngine()
    var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    var speechTask: SFSpeechRecognitionTask?
    var voiceDone = ""
    var voiceLive = ""
    var voiceRound = 0
    var voiceRestarts: [Date] = []
    var voiceRecognizer: SFSpeechRecognizer?
    var listening = false
    var voicePending = false
    var voiceLanguage: String {
        get { UserDefaults.standard.string(forKey: "voiceLanguage") ?? "en-US" }
        set { UserDefaults.standard.set(newValue, forKey: "voiceLanguage") }
    }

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
    // A "choose a file" button on the page opens the normal Mac file picker.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: window) { result in completionHandler(result == .OK ? panel.urls : nil) }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }      // only the app's own page, never a page shown inside it
        guard let body = message.body as? [String: Any] else { return }
        if message.name == "win" {               // the page asks to move the window: pressed on an empty part of its top
            guard (body["drag"] as? Bool) == true, let event = lastDown, !window.styleMask.contains(.fullScreen) else { return }
            if (body["twice"] as? Bool) == true { window.performZoom(nil); return }
            if NSEvent.pressedMouseButtons & 1 == 1 { window.performDrag(with: event) }      // only while the button is still down
            return
        }
        if message.name == "site" {              // the design panel asks for its own browser, at this place, with this address
            if (body["hide"] as? Bool) == true { site?.view.isHidden = true; return }
            guard let address = body["url"] as? String, let url = URL(string: address), ["http", "https"].contains(url.scheme ?? ""),
                  let x = body["x"] as? Double, let y = body["y"] as? Double,
                  let w = body["w"] as? Double, let h = body["h"] as? Double else { return }
            if site == nil { site = SiteView(); webView.addSubview(site!.view) }
            guard let site = site else { return }
            let z = Double(webView.pageZoom)
            site.view.frame = NSRect(x: x * z, y: webView.isFlipped ? y * z : Double(webView.bounds.height) - (y + h) * z, width: w * z, height: h * z)
            // "Full" asks for the desktop version: a panel narrower than that shows the page laid out at that width, smaller
            let want = body["vw"] as? Double ?? 0
            site.view.pageZoom = want > 0 && w * z < want ? CGFloat(max(0.25, w * z / want)) : 1
            if site.asked != address || (body["reload"] as? Bool) == true { site.asked = address; site.view.load(URLRequest(url: url)) }
            site.view.isHidden = false
            return
        }
        if message.name == "attach" {            // the paperclip: pick files in Finder, their locations go into the chat
            if let stuck = window.attachedSheet {     // an earlier picker that never went away would hold every new one back
                if stuck is NSOpenPanel, stuck.isVisible { stuck.makeKeyAndOrderFront(nil); return }
                window.endSheet(stuck)
            }
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.prompt = "Add to chat"
            panel.beginSheetModal(for: window) { [weak self] result in
                guard result == .OK, let self = self else { return }
                let paths = panel.urls.map { $0.path }
                guard let data = try? JSONSerialization.data(withJSONObject: paths), let json = String(data: data, encoding: .utf8) else { return }
                self.webView.evaluateJavaScript("window.stDropPaths && window.stDropPaths(\(json))", completionHandler: nil)
                self.window.makeFirstResponder(self.webView)
            }
            return
        }
        if message.name == "voice" {
            if let code = body["language"] as? String, !code.isEmpty { voiceLanguage = code }   // chosen on the page
            if (body["cancel"] as? Bool) == true { stopVoice(cancel: true) } else if (body["stop"] as? Bool) == true { stopVoice(cancel: false) } else if (body["flush"] as? Bool) == true { flushVoice() } else if (body["toggle"] as? Bool) == true { toggleVoice() }
            return
        }
        if message.name == "login" {             // open the app when you log in, so schedules keep running
            var reply: [String: Any] = ["can": false, "on": false]
            if #available(macOS 13.0, *) {
                let service = SMAppService.mainApp
                if let set = (message.body as? [String: Any])?["set"] as? Bool {
                    do { if set { try service.register() } else { try service.unregister() } }
                    catch { reply["error"] = error.localizedDescription }
                }
                reply["can"] = true
                reply["on"] = service.status == .enabled
            }
            if let data = try? JSONSerialization.data(withJSONObject: reply), let json = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.stLogin && window.stLogin(\(json))", completionHandler: nil)
            }
            return
        }
        if message.name == "theme" {             // the page chose light or dark: the window frame follows
            window.appearance = NSAppearance(named: (body["light"] as? Bool) == true ? .aqua : .darkAqua)
            return
        }
        if message.name == "design" {
            let open = body["open"] as? Bool ?? false
            designButton.state = open ? .on : .off
            // an orange dot when the chat in front has something to show
            designButton.title = (body["has"] as? Bool) == true ? "Design ●" : "Design"
            return
        }
        guard message.name == "badge" else { return }
        let count = body["count"] as? Int ?? 0
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        if (body["more"] as? Bool) == true && !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
    }

    @objc func toggleDesign() {
        webView.evaluateJavaScript("window.stToggleDesign && window.stToggleDesign()", completionHandler: nil)
    }

    // MARK: voice

    func voiceJS(_ state: String, _ text: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: ["state": state, "text": text]),
              let json = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.stVoice && window.stVoice(\(json))", completionHandler: nil)
    }

    @objc func toggleVoice() {
        if listening { stopVoice(cancel: false); return }
        if voicePending { return }                       // still finishing the last one
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized else {
                    self.voiceJS("error", "Speech recognition is switched off for Session Terminal. Turn it on in System Settings, Privacy & Security, Speech Recognition.")
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    DispatchQueue.main.async {
                        guard ok else {
                            self.voiceJS("error", "The microphone is switched off for Session Terminal. Turn it on in System Settings, Privacy & Security, Microphone.")
                            return
                        }
                        self.beginVoice()
                    }
                }
            }
        }
    }

    // What was said so far: the stretches that are finished, plus the one being spoken.
    var voiceFull: String { [voiceDone, voiceLive].filter { !$0.isEmpty }.joined(separator: " ") }

    // Notes for finding problems. Lengths only, never the words themselves.
    func vlog(_ line: String) {
        let url = stateDir.appendingPathComponent("voice.log")
        let text = "\(ISO8601DateFormatter().string(from: Date())) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(text.data(using: .utf8)!); handle.closeFile()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    func beginVoice() {
        guard !listening else { return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: voiceLanguage)), recognizer.isAvailable else {
            voiceJS("error", "Speech recognition is not available for this language right now.")
            return
        }
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            voiceJS("error", "No microphone found.")
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.speechRequest?.append(buffer)
        }
        audio.prepare()
        do { try audio.start() } catch {
            input.removeTap(onBus: 0)
            voiceJS("error", "Could not start the microphone.")
            return
        }
        voiceDone = ""
        voiceLive = ""
        voiceRestarts = []
        voiceRecognizer = recognizer
        listening = true
        voicePending = true
        vlog("start \(voiceLanguage) onDevice=\(recognizer.supportsOnDeviceRecognition)")
        voiceJS("listening", "")
        startStretch()
    }

    // One stretch of speech. The recognizer ends a stretch when you pause; the next
    // one starts by itself, so you can stop to think and carry on talking.
    func startStretch() {
        guard let recognizer = voiceRecognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }   // stays on this Mac
        if #available(macOS 13.0, *) { request.addsPunctuation = true }
        voiceRound += 1
        let round = voiceRound
        speechRequest = request
        speechTask = recognizer.recognitionTask(with: request) { result, error in
            DispatchQueue.main.async {
                guard round == self.voiceRound, self.voicePending else { return }
                if let result = result {
                    self.takeVoice(result.bestTranscription.formattedString)
                    if result.isFinal { self.vlog("final"); self.stretchEnded() }
                } else if let error = error {
                    self.vlog("error \((error as NSError).domain) \((error as NSError).code)")
                    self.stretchEnded()
                }
            }
        }
    }

    func takeVoice(_ raw: String) {
        let new = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return }                 // the last result is sometimes empty: keep what we have
        let old = voiceLive
        if !old.isEmpty {
            // After a pause the recognizer starts its text again from nothing. Keep the earlier part.
            let first = { (s: String) in s.lowercased().split(separator: " ").first.map(String.init) ?? "" }
            let restarted = old.count >= 8 ? new.count * 2 < old.count
                : (first(new) != first(old) && new.split(separator: " ").count <= 1)
            if restarted { voiceDone = voiceFull }
        }
        voiceLive = new
        if listening { voiceJS("listening", voiceFull) }
    }

    // You paused: hand over what was said so far so it is typed into the chat, and keep listening.
    func flushVoice() {
        guard listening else { return }
        let text = voiceFull
        guard !text.isEmpty else { return }
        voiceDone = ""
        voiceLive = ""
        vlog("chunk chars=\(text.count)")
        speechRequest?.endAudio()
        speechTask?.cancel()
        startStretch()                                    // new round: late results of the old one are ignored
        voiceJS("chunk", text)
    }

    func stretchEnded() {
        voiceDone = voiceFull
        voiceLive = ""
        guard listening else { finishVoice(); return }
        let now = Date()
        voiceRestarts = voiceRestarts.filter { now.timeIntervalSince($0) < 3 } + [now]
        if voiceRestarts.count > 6 {                      // it keeps failing straight away
            vlog("gave up")
            let had = !voiceDone.isEmpty
            stopVoice(cancel: false)
            if !had { voiceJS("error", "Speech recognition stopped by itself. Try again, or right-click the microphone and check the language.") }
            return
        }
        startStretch()
    }

    func stopVoice(cancel: Bool) {
        guard listening else { return }
        listening = false
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        speechRequest?.endAudio()
        if cancel {
            voiceDone = ""
            voiceLive = ""
            speechTask?.cancel()
            finishVoice()
            return
        }
        voiceJS("finishing", voiceFull)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.finishVoice() }   // if the last words never arrive
    }

    func finishVoice() {
        guard voicePending else { return }
        voicePending = false
        voiceRound += 1                                   // late results are ignored from here
        if listening {
            listening = false
            audio.stop()
            audio.inputNode.removeTap(onBus: 0)
        }
        let text = voiceFull
        vlog("done chars=\(text.count)")
        speechTask = nil
        speechRequest = nil
        voiceRecognizer = nil
        voiceDone = ""
        voiceLive = ""
        voiceJS("done", text)
    }

    // MARK: window

    func buildWindow() {
        let config = WKWebViewConfiguration()
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.mediaTypesRequiringUserActionForPlayback = []      // the finished chime may play without a click first
        // Tells the page it runs in the app: blended title bar and see-through chrome.
        config.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.classList.add('native')",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "badge")
        config.userContentController.add(self, name: "design")
        config.userContentController.add(self, name: "theme")
        config.userContentController.add(self, name: "site")
        config.userContentController.add(self, name: "win")
        config.userContentController.add(self, name: "login")
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in self?.lastDown = event; return event }
        config.userContentController.add(self, name: "voice")
        config.userContentController.add(self, name: "attach")
        webView = DropWebView(frame: .zero, configuration: config)
        let savedZoom = Double(ProcessInfo.processInfo.environment["SESSION_TERMINAL_ZOOM"] ?? "") ?? UserDefaults.standard.double(forKey: "pageZoom")
        if savedZoom >= 0.7 && savedZoom <= 2.0 { webView.pageZoom = CGFloat(savedZoom) }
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

        // "Design" sits in the title bar, top right: it shows or hides the design next to the chat.
        designButton = NSButton(title: "Design", target: self, action: #selector(toggleDesign))
        designButton.setButtonType(.pushOnPushOff)
        designButton.bezelStyle = .recessed
        designButton.controlSize = .small
        designButton.image = NSImage(systemSymbolName: "sidebar.right", accessibilityDescription: nil)
        designButton.imagePosition = .imageLeading
        designButton.toolTip = "Show or hide the design next to the chat (⌘⇧D)"
        designButton.title = "Design ●"          // sized for its widest label
        designButton.sizeToFit()
        designButton.title = "Design"
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: designButton.frame.width + 10, height: 28))
        designButton.frame.origin = NSPoint(x: 0, y: (28 - designButton.frame.height) / 2)
        holder.addSubview(designButton)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = holder
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)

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
            if let js = ProcessInfo.processInfo.environment["SESSION_TERMINAL_TEST_JS"] {      // for testing: run this on the page first
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.webView.evaluateJavaScript(js, completionHandler: nil) }
            }
            // For testing: SESSION_TERMINAL_TEST_SCROLL="0.75,0.5" scrolls down at that spot of the window (fractions from the top left).
            if let spot = ProcessInfo.processInfo.environment["SESSION_TERMINAL_TEST_SCROLL"]?.split(separator: ",").compactMap({ Double($0) }), spot.count == 2 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) {
                    // an event without a window reports its screen position as its place in the window, so aim there
                    let size = self.webView.bounds.size, screenH = NSScreen.screens.first?.frame.height ?? 0
                    let inWindow = self.webView.convert(NSPoint(x: size.width * spot[0], y: self.webView.isFlipped ? size.height * spot[1] : size.height * (1 - spot[1])), to: nil)
                    let trackpad = ProcessInfo.processInfo.environment["SESSION_TERMINAL_TEST_TRACKPAD"] != nil    // two-finger scroll has phases
                    for i in 0..<6 {
                        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: i == 5 && trackpad ? 0 : -150, wheel2: 0, wheel3: 0) else { continue }
                        if trackpad {
                            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                            e.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : i == 5 ? 4 : 2)
                        }
                        e.location = CGPoint(x: inWindow.x, y: screenH - inWindow.y)
                        if let event = NSEvent(cgEvent: e) { self.webView.scrollWheel(with: event) }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (Double(ProcessInfo.processInfo.environment["SESSION_TERMINAL_SNAPSHOT_AFTER"] ?? "") ?? 6)) {
                self.webView.evaluateJavaScript("document.documentElement.className + ' | theme=' + (document.documentElement.dataset.theme || 'dark') + ' | items=' + document.querySelectorAll('.item').length + ' | ' + location.pathname") { value, error in
                    print("page:", value ?? "nil", error?.localizedDescription ?? "")
                    print("window appearance:", self.window.appearance?.name.rawValue ?? "none")
                    // the whole window as it is drawn, with the panel's own browser in place
                    if let whole = self.window.contentView, let rep = whole.bitmapImageRepForCachingDisplay(in: whole.bounds) {
                        whole.cacheDisplay(in: whole.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-window.png")))
                    }
                    if let site = self.site {
                        print("site view:", site.view.isHidden ? "hidden" : "shown", site.view.frame, site.view.url?.host ?? "no address", "|", site.view.title ?? "")
                        site.view.takeSnapshot(with: nil) { image, _ in
                            guard let tiff = image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                                  let png = rep.representation(using: .png, properties: [:]) else { return }
                            try? png.write(to: URL(fileURLWithPath: path.replacingOccurrences(of: ".png", with: "-site.png")))
                        }
                    }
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

    // Zoom: makes everything in the window bigger or smaller, and is remembered.
    static let zoomSteps: [CGFloat] = [0.7, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0]
    func setZoom(_ value: CGFloat) {
        let zoom = min(2.0, max(0.7, value))
        UserDefaults.standard.set(Double(zoom), forKey: "pageZoom")
        webView.pageZoom = zoom
        // the terminal works out again how many rows and columns fit
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            self.webView.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        }
    }
    @objc func zoomIn(_ sender: Any?) { setZoom(AppDelegate.zoomSteps.first { $0 > webView.pageZoom + 0.001 } ?? 2.0) }
    @objc func zoomOut(_ sender: Any?) { setZoom(AppDelegate.zoomSteps.last { $0 < webView.pageZoom - 0.001 } ?? 0.7) }
    @objc func zoomReset(_ sender: Any?) { setZoom(1.0) }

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
        // The design panel shows local sites, previews and Figma inside a frame: those load in place.
        if action.targetFrame?.isMainFrame == false { decisionHandler(.allow); return }
        // Only this app's own page may fill the window. Anything else opens in the browser.
        if let url = action.request.url, url.scheme?.hasPrefix("http") == true,
           !(url.host == "127.0.0.1" && String(url.port ?? 80) == port) {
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
        view.addItem(.separator())
        view.addItem(withTitle: "Actual Size", action: #selector(zoomReset(_:)), keyEquivalent: "0")
        view.addItem(withTitle: "Zoom In", action: #selector(zoomIn(_:)), keyEquivalent: "+")
        let zoomInToo = view.addItem(withTitle: "Zoom In", action: #selector(zoomIn(_:)), keyEquivalent: "=")   // Cmd and = , without Shift
        zoomInToo.isHidden = true
        zoomInToo.allowsKeyEquivalentWhenHidden = true
        view.addItem(withTitle: "Zoom Out", action: #selector(zoomOut(_:)), keyEquivalent: "-")
        view.addItem(.separator())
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
        win.addItem(withTitle: "Session Terminal", action: #selector(showWindow(_:)), keyEquivalent: "")   // Cmd+0 is Actual Size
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
