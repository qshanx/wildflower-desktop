import AppKit
import WebKit
#if canImport(Sparkle)
import Sparkle
#endif

final class Meadow: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate {
    let preview = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 690),
                           styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    let desktop = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    let web: WKWebView = {
        if #available(macOS 14, *), ProcessInfo.processInfo.arguments.contains("--update-probe") {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "7AEBA73C-17FC-46E2-8CAC-900337EEB915")!)
            return WKWebView(frame: .zero, configuration: config)
        }
        return WKWebView()
    }()
    var tray: NSStatusItem!
    var desktopItem: NSMenuItem!
    var monitor: Any?
    var painting = false
    var plainClick = false
    var mounted = false
    var lastHover: TimeInterval = 0
    var desktopHover = false
    var lastDrag: TimeInterval = 0
    var checkingReload = false
    var pink = false
#if canImport(Sparkle)
    var updateController: SPUStandardUpdaterController?

    @objc func toggleAutomaticUpdates(_ item: NSMenuItem) {
        guard let updater = updateController?.updater else { return }
        let enabled = !updater.automaticallyChecksForUpdates
        updater.automaticallyChecksForUpdates = enabled
        updater.automaticallyDownloadsUpdates = enabled
        item.state = enabled ? .on : .off
    }
#endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let page = Bundle.main.url(forResource: "flower-meadow", withExtension: "html") else {
            NSApp.terminate(nil)
            return
        }
        let smoke = ProcessInfo.processInfo.arguments.contains("--smoke")
        checkingReload = ProcessInfo.processInfo.arguments.contains("--restore")
        web.configuration.userContentController.addUserScript(WKUserScript(
            source: "window.meadowWebKit = true", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        tray.button?.image = NSImage(systemSymbolName: "leaf", accessibilityDescription: "窗外")
        let menu = NSMenu()
        for (title, selector, shortcut) in [
            ("打开试玩窗口", #selector(showPreview), ""),
            ("应用到桌面", #selector(toggleDesktop), ""),
            ("池塘花园", #selector(selectPond), ""),
            ("粉暮窗台", #selector(selectPink), ""),
            ("预览一天 · 45 秒", #selector(previewDay), ""),
            ("退出窗外", #selector(quit), "q")
        ] {
            let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: shortcut)
            item.target = self
            if selector == #selector(toggleDesktop) { desktopItem = item }
        }
        tray.button?.toolTip = "窗外 · 左键打开种子篮，选种后左键种花"
#if canImport(Sparkle)
        if !smoke && !checkingReload {
            let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            updateController = controller
            if ProcessInfo.processInfo.arguments.contains("--update-probe"), controller.updater.automaticallyChecksForUpdates {
                controller.updater.checkForUpdatesInBackground()
            }
            menu.insertItem(.separator(), at: menu.items.count - 1)
            let check = NSMenuItem(title: "检查程序更新…", action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            check.target = controller
            menu.insertItem(check, at: menu.items.count - 1)
            let automatic = NSMenuItem(title: "自动检查并下载程序更新", action: #selector(toggleAutomaticUpdates(_:)), keyEquivalent: "")
            automatic.target = self
            automatic.state = controller.updater.automaticallyChecksForUpdates ? .on : .off
            menu.insertItem(automatic, at: menu.items.count - 1)
        }
#endif
        tray.menu = menu
        preview.title = "窗外 · 互动壁纸"
        preview.minSize = NSSize(width: 360, height: 280)
        preview.isReleasedWhenClosed = false
        preview.delegate = self
        let applyButton = NSButton(title: "应用到桌面", target: self, action: #selector(toggleDesktop))
        applyButton.bezelStyle = .rounded
        applyButton.sizeToFit()
        let themes = NSPopUpButton(frame: .zero, pullsDown: false)
        themes.addItems(withTitles: ["池塘花园", "粉暮窗台"])
        themes.target = self
        themes.action = #selector(selectFromPreview(_:))
        themes.sizeToFit()
        themePicker = themes
        applyButton.frame.origin.x = themes.frame.width + 6
        let applyControl = NSTitlebarAccessoryViewController()
        applyControl.layoutAttribute = .right
        applyControl.view = NSView(frame: NSRect(origin: .zero, size: NSSize(
            width: applyButton.frame.maxX + 16, height: applyButton.frame.height)))
        applyControl.view.addSubview(themes)
        applyControl.view.addSubview(applyButton)
        preview.addTitlebarAccessoryViewController(applyControl)
        preview.center()
        desktop.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        desktop.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        desktop.ignoresMouseEvents = true
        desktop.hasShadow = false
        desktop.isReleasedWhenClosed = false
        desktop.delegate = self
        if smoke || checkingReload || ProcessInfo.processInfo.arguments.contains("--desktop") || ProcessInfo.processInfo.arguments.contains("--light-check") { web.navigationDelegate = self }
        if ProcessInfo.processInfo.arguments.contains("--update-probe") {
            web.navigationDelegate = self
            host(preview)
        } else {
            showPreview()
        }
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func host(_ window: NSWindow) {
        web.removeFromSuperview()
        web.autoresizingMask = [.width, .height]
        web.frame = window.contentView?.bounds ?? .zero
        window.contentView?.addSubview(web)
    }

    @objc func selectPond() { selectTheme(false) }
    @objc func selectPink() { selectTheme(true) }
    private weak var themePicker: NSPopUpButton?
    @objc func selectFromPreview(_ picker: NSPopUpButton) { selectTheme(picker.indexOfSelectedItem == 1) }

    func selectTheme(_ usePink: Bool) {
        guard usePink != pink,
              let page = Bundle.main.url(forResource: usePink ? "rain-window" : "flower-meadow", withExtension: "html"),
              var location = URLComponents(url: page, resolvingAgainstBaseURL: false) else { return }
        if usePink { location.queryItems = [URLQueryItem(name: "pink", value: "1")] }
        guard let url = location.url else { return }
        showPreview()
        pink = usePink
        themePicker?.selectItem(at: usePink ? 1 : 0)
        web.loadFileURL(url, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    @objc func showPreview() {
        unmount()
        host(preview)
        preview.makeKeyAndOrderFront(nil)
        updateVisibility(preview)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func toggleDesktop() {
        if mounted { showPreview(); return }
        guard let screen = preview.screen ?? NSScreen.main else { return }
        mounted = true
        desktopItem.title = "退出桌面模式"
        preview.orderOut(nil)
        desktop.setFrame(screen.frame, display: true)
        host(desktop)
        action("wallpaper", 1)
        desktop.orderBack(nil)
        updateVisibility(desktop)
        var events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        // Only the garden has tools that react to hovering.
        if !pink { events.insert(.mouseMoved) }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: events) {
            [weak self] event in self?.desktopEvent(event)
        }
    }

    func unmount() {
        guard mounted else { return }
        stopPainting(cancel: true)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        desktop.orderOut(nil)
        mounted = false
        desktopItem.title = "应用到桌面"
        action("wallpaper", 0)
    }

    func stopPainting(cancel: Bool = false) {
        if painting { action(cancel ? "cancel" : "up"); painting = false }
    }

    func action(_ name: String, _ x: CGFloat = 0, _ y: CGFloat = 0) {
        web.evaluateJavaScript("window.meadowDesktop?.('\(name)', \(x), \(y))")
    }

    func desktopEvent(_ event: NSEvent) {
        guard mounted, desktop.occlusionState.contains(.visible) else { return }
        if event.type == .leftMouseUp && !painting { return }
        let tracking = event.type == .mouseMoved
        if tracking {
            guard event.timestamp - lastHover >= 1.0 / 20 else { return }
            lastHover = event.timestamp
        }
        let modifiers = event.modifierFlags.intersection([.option, .control, .command, .shift])
        if event.type == .leftMouseUp && !pink { stopPainting(); return }
        guard modifiers.isEmpty || (!pink && modifiers == .option),
              let point = event.cgEvent?.location else { stopPainting(cancel: true); return }
        if event.type == .leftMouseDragged {
            guard painting, event.timestamp - lastDrag >= 1.0 / 30 else { return }
        }
        // Use the sampled event position; the live cursor can advance while the callback is queued.
        let location = pink ? CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
                            : NSEvent.mouseLocation
        guard desktop.frame.contains(location),
              desktop.screen?.visibleFrame.contains(location) == true,
              exposedDesktop(at: point) else {
            if desktopHover { action("hover", -1, -1); desktopHover = false }
            stopPainting(cancel: true); return
        }
        let x = location.x - desktop.frame.minX, y = desktop.frame.maxY - location.y
        if event.type == .leftMouseUp {
            if painting { action("up", x, y); painting = false }
            return
        }
        if tracking { desktopHover = true; action("hover", x, y); return }
        if event.type == .leftMouseDown {
            painting = true
            plainClick = modifiers.isEmpty
            lastDrag = event.timestamp
            action(pink ? "windowsDown" : (plainClick ? "plainDown" : "down"), x, y)
        } else {
            guard plainClick == modifiers.isEmpty else { stopPainting(); return }
            lastDrag = event.timestamp
            action("drag", x, y)
        }
    }

    func exposedDesktop(at point: CGPoint) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [NSDictionary] else { return false }
        return !windows.contains { window in
            guard let layer = window[kCGWindowLayer] as? Int, layer >= 0,
                  (window[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point) else { return false }
            // Only a display-sized overlay can be the Dock's transparent layer.
            guard layer > 0, NSScreen.screens.contains(where: { $0.frame.size == rect.size }),
                  let owner = window[kCGWindowOwnerPID] as? pid_t else { return true }
            return owner != NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        }
    }

    func updateVisibility(_ window: NSWindow) {
        let visible = window.occlusionState.contains(.visible)
        if !visible {
            stopPainting(cancel: true)
            desktopHover = false
        }
        action("visible", visible ? 1 : 0)
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              window === web.window, window === (mounted ? desktop : preview) else { return }
        updateVisibility(window)
    }

    func windowWillClose(_ notification: Notification) {
        if !mounted { action("visible", 0) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPreview()
        return false
    }

    @objc func previewDay() { action("tour") }

    @objc func quit() { unmount(); NSApp.terminate(nil) }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if ProcessInfo.processInfo.arguments.contains("--update-probe") && !checkingReload && !ProcessInfo.processInfo.arguments.contains("--smoke") {
            web.evaluateJavaScript("data.flowers.length") { value, _ in
                print("Update probe loaded garden: \(value as? Int ?? -1) plants")
                fflush(stdout)
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--desktop") {
            webView.navigationDelegate = nil
            toggleDesktop()
            if ProcessInfo.processInfo.arguments.contains("--tour") { previewDay() }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--light-check") {
            webView.navigationDelegate = nil
            captureLight([6, 10, 14, 18, 22])
            return
        }
        if checkingReload {
            web.evaluateJavaScript("""
                (() => {
                  const s = JSON.parse(localStorage.getItem('pond-garden-v2'));
                  return s.flowers.length >= 2 && s.vase.length === 1 && !s.held && s.lanterns.length === 1 &&
                    s.vase[0].kind === 1 && [2,3].includes(s.vase[0].tile) &&
                    document.querySelector('#vase span').textContent.includes('1') &&
                    document.querySelector('#effects').value === 'still';
                })()
                """) { result, error in
                guard error == nil, result as? Bool == true else {
                    fputs("Reload did not restore garden, vase, and effects\n", stderr); exit(1)
                }
                print("WebKit passed: garden, vase, lantern, and settings restored.")
                // A forced process exit can interrupt WebKit’s asynchronous storage flush.
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { NSApp.terminate(nil) }
            }
            return
        }
        let script = """
        (() => {
          const $ = id => document.getElementById(id), field = $('field');
          const state = () => JSON.parse(localStorage.getItem('pond-garden-v2'));
          const point = (event,x,y) => field.dispatchEvent(new PointerEvent(event,
            {bubbles:true,pointerId:33,pointerType:'mouse',clientX:x*innerWidth,clientY:y*innerHeight,button:0}));
          const click = (x,y) => { point('pointerdown',x,y); point('pointerup',x,y); };
          if (!$('seeds-panel').hidden) throw Error('Basket should start closed');
          $('settings').click();
          $('effects').value='still'; $('effects').dispatchEvent(new Event('change'));
          $('fast').click(); $('settings').click();
          click(.60,.46);
          if (data.flowers.length) throw Error('Water accepted seeds');
          meadowDesktop('wallpaper',1,0);
          meadowDesktop('plainDown',.29*innerWidth,.75*innerHeight);meadowDesktop('up');
          if (data.flowers.length) throw Error('Idle desktop click planted a flower');
          const desktopClick = element => {
            const r=element.getBoundingClientRect();
            meadowDesktop('plainDown',r.x+r.width/2,r.y+r.height/2);meadowDesktop('up');
          };
          desktopClick($('basket'));
          if ($('seeds-panel').hidden) throw Error('Desktop did not open basket');
          desktopClick($('rack').children[1]);
          if (!$('seeds-panel').hidden || $('rack').children[1].getAttribute('aria-pressed')!=='true')
            throw Error('Desktop did not pick seed and close basket');
          meadowDesktop('plainDown',.60*innerWidth,.46*innerHeight);meadowDesktop('up');
          if (data.flowers.length) throw Error('Desktop planting accepted water');
          meadowDesktop('plainDown',.29*innerWidth,.75*innerHeight);
          meadowDesktop('drag',.67*innerWidth,.87*innerHeight);
          meadowDesktop('up');
          if (state().flowers.length<3 || state().flowers.some(f=>f.kind!==1))
            throw Error('Desktop bridge did not sow chosen seeds');
          const count=state().flowers.length;
          desktopClick($('planting-done'));
          meadowDesktop('plainDown',.11*innerWidth,.52*innerHeight);meadowDesktop('up');
          if (state().flowers.length!==count) throw Error('Finished planting mode still sowed');
          meadowDesktop('wallpaper',0,0);
          point('pointerdown',.29,.75); point('pointermove',.67,.87); point('pointerup',.67,.87);
          if (state().flowers.length < 3 || state().flowers[0].kind !== 1) throw Error('Drag did not sow selected seeds');
          const planted=gardenLayout().find(p=>p.f.id===state().flowers[0].id);
          meadowDesktop('wallpaper',1,0);
          desktopClick($('shears'));
          if ($('shears').getAttribute('aria-pressed')!=='true') throw Error('Desktop did not select scissors');
          meadowDesktop('plainDown',planted.x*innerWidth,planted.y*innerHeight);meadowDesktop('up');
          if (state().held || !$('status').textContent.includes('还没开花')) throw Error('Immature plant could be cut');
          return true;
        })()
        """
        web.evaluateJavaScript(script) { [weak self] value, error in
            guard let self, value as? Bool == true, error == nil else {
                fputs("Smoke failed: \(String(describing: error))\n", stderr); exit(1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.3) {
                self.web.evaluateJavaScript("""
                (() => {
                  const state = () => JSON.parse(localStorage.getItem('pond-garden-v2'));
                  const before = state().flowers.length;
                  const beforePaint = [document.querySelector('#field').width,document.querySelector('#field').height];
                  if (beforePaint[0]*beforePaint[1]>1920*1080) throw Error('Canvas too large');
                  const planted=gardenLayout().find(p=>p.f.id===state().flowers[0].id);
                  meadowDesktop('plainDown',planted.x*innerWidth,planted.y*innerHeight);
                  meadowDesktop('up');
                  const stem=state().held;
                  if (state().flowers.length !== before-1 || stem?.id !== planted.f.id || stem?.tile !== planted.tile) throw Error('Cutting failed: '+document.querySelector('#status').textContent+' · '+document.elementFromPoint(planted.x*innerWidth,planted.y*innerHeight)?.id+' · '+stage(planted.f,Date.now()));
                  const b=document.querySelector('#vase').getBoundingClientRect();
                  meadowDesktop('plainDown',b.x+b.width/2,b.y+b.height/2);meadowDesktop('up');
                  if (state().vase[0]?.id !== stem.id || state().vase[0]?.tile !== stem.tile || state().held) throw Error('Vase rejected stem');
                  meadowDesktop('wallpaper',0,0);
                  select(0);
                  const dated=new Date();dated.setHours(22,0,0,0);Date.now=()=>dated.getTime();
                  draw(performance.now());
                  const fly=visibleFlies.find(f=>f.x<innerWidth*.5 && f.y>innerHeight*.5);
                  if(!fly)throw Error('No visible firefly at night');
                  meadowDesktop('down',fly.x,fly.y);meadowDesktop('up');
                  if(carriedFly!==fly.i || state().lanterns.length)throw Error('Firefly capture failed');
                  meadowDesktop('down',.60*innerWidth,.46*innerHeight);meadowDesktop('up');
                  if(carriedFly!==fly.i || state().lanterns.length)throw Error('Lantern was placed in water');
                  const x=.19*innerWidth,y=.72*innerHeight;
                  meadowDesktop('down',x,y);meadowDesktop('up');
                  draw(performance.now());
                  if(carriedFly!==null||state().lanterns.length!==1)
                    throw Error('Lantern did not persist');
                  dated.setHours(14);draw(performance.now());
                  if(visibleFlies.length)throw Error('Daytime fireflies still visible');
                  dated.setHours(22);draw(performance.now());
                  return true;
                })()
                """) { value,error in
                    guard value as? Bool == true, error == nil else {
                        fputs("Smoke failed after growth: \(String(describing: error))\n",stderr); exit(1)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.captureAndReload() }
                }
            }
        }
    }

    func captureLight(_ hours: [Int]) {
        guard let hour = hours.first else { print("Light captures: 06, 10, 14, 18, 22."); exit(0) }
        let js = """
        (() => {
          if (!document.querySelector('#tour')) return false;
          const real = new Date();
          if (sceneHour(real.getTime()) < 0 || Math.floor(sceneHour(real.getTime())) !== real.getHours()) return false;
          if (!window.__wallClock) window.__wallClock = Date.now.bind(Date);
          const fixed = new Date(); fixed.setHours(\(hour), 0, 0, 0);
          Date.now = () => fixed.getTime();
          const a=fireflyState(fireflies[0],0), b=fireflyState(fireflies[0],1);
          if (a.x===b.x || a.y===b.y || a.blink===b.blink || reflectedStars.length<15) return false;
          requestDraw();
          return Math.floor(sceneHour(Date.now())) === \(hour) &&
            botanical.naturalWidth === 512 && wild.length >= 300 && field.width * field.height <= 1920 * 1080;
        })()
        """
        web.evaluateJavaScript(js) { result, error in
            guard error == nil, result as? Bool == true else {
                fputs("Light check failed: \(String(describing: error))\n", stderr); exit(1)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                let config = WKSnapshotConfiguration()
                config.snapshotWidth = 740
                self.web.takeSnapshot(with: config) { image, error in
                    guard let tiff = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                          let png = bitmap.representation(using: .png, properties: [:]), error == nil,
                          let destination = ProcessInfo.processInfo.environment["MEADOW_CAPTURE_DIR"] else { exit(1) }
                    do {
                        try png.write(to: URL(fileURLWithPath: destination).appendingPathComponent("pond-\(hour).png"))
                        self.captureLight(Array(hours.dropFirst()))
                    } catch { fputs("\(error)\n", stderr); exit(1) }
                }
            }
        }
    }

    func captureAndReload() {
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 1100
        web.takeSnapshot(with: config) { image, error in
            guard let tiff = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                  let png = bitmap.representation(using: .png, properties: [:]), error == nil,
                  let destination = ProcessInfo.processInfo.environment["MEADOW_CAPTURE"] else { exit(1) }
            do {
                try png.write(to: URL(fileURLWithPath: destination))
                self.checkingReload = true
                self.web.reload()
            } catch { fputs("\(error)\n",stderr); exit(1) }
        }
    }
}

let app = NSApplication.shared
let delegate = Meadow()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
