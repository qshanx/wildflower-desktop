import AppKit
import WebKit
import CryptoKit
#if canImport(Sparkle)
import Sparkle
#endif

private typealias Item = [String: Any]

final class Library: NSObject, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    unowned let app: Meadow
    private let window = NSWindow(contentRect: NSRect(x:0,y:0,width:1080,height:730),
        styleMask:[.titled,.closable,.resizable,.miniaturizable], backing:.buffered,defer:false)
    private lazy var media = WallpaperMedia(root:root)
    private(set) lazy var view: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(media,forURLScheme:"wallpaper-media")
        return WKWebView(frame:.zero,configuration:configuration)
    }()
    private let resources: URL
    private let root: URL
    private let fm = FileManager.default
    private let prefs = UserDefaults.standard
    private var catalog: [Item] = []
    private var installed: [String:Item] = [:]
    private var active = ""
    private var busy = false
    private var pending: [String:[(URL?)->Void]] = [:]
    private var favorites: [String] { get { prefs.stringArray(forKey:"favorites") ?? [] } set { prefs.set(newValue,forKey:"favorites") } }
    private var speeds: [String:Double] { get { prefs.dictionary(forKey:"speeds") as? [String:Double] ?? [:] } set { prefs.set(newValue,forKey:"speeds") } }

    convenience init(_ app: Meadow) {
        let support = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let root = support.appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("Wallpapers")
        self.init(app,resources:Bundle.main.resourceURL!,root:root)
    }

    init(_ app: Meadow, resources: URL, root: URL) {
        self.app = app
        self.resources = resources
        self.root = root
        super.init()
        window.title = "窗外 · 壁纸库"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width:520,height:430)
        window.center()
        window.delegate = self
        window.contentView = view
        view.navigationDelegate = self
        view.configuration.userContentController.add(self,name:"library")
        if let data = try? Data(contentsOf:resources.appendingPathComponent("catalog.json")),
           let items = try? JSONSerialization.jsonObject(with:data) as? [Item] { catalog = items }
        for folder in (try? fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)) ?? [] {
            if let data = try? Data(contentsOf:folder.appendingPathComponent("plugin.json")),
               let item = try? JSONSerialization.jsonObject(with:data) as? Item,
               let id = item["id"] as? String, valid(id), folder.lastPathComponent == id { installed[id] = item }
        }
        view.loadFileURL(resources.appendingPathComponent("index.html"),allowingReadAccessTo:resources)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.isFileURL, url.deletingLastPathComponent().path == resources.path,
              action.targetFrame?.isMainFrame == false || url.lastPathComponent == "index.html" else {
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        state()
    }
    func windowWillClose(_ notification: Notification) {
        view.evaluateJavaScript("document.querySelector('#viewer').close();stopHover()")
    }
    private func valid(_ id:String) -> Bool { id.range(of:"^[a-z][a-z0-9-]{0,39}$",options:.regularExpression) != nil }
    func state(_ message:String = "") {
        media.videoIDs = Set(installed.filter { $0.value["kind"] as? String == "video" }.keys)
        let base = ["pond","pink","rain"]
        var versions = Dictionary(uniqueKeysWithValues:base.map{($0,1)})
        for (id,item) in installed { versions[id] = item["version"] as? Int }
        var data:Item = ["version":Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "开发版",
            "sharedDownloads":true,"catalog":catalog,"local":Array(installed.values),"base":base,"installed":versions,"active":active,
            "favorites":favorites,"speeds":speeds,"message":message,"updater":false,"auto":false]
#if canImport(Sparkle)
        if let updater = app.updateController?.updater {
            data["updater"] = true
            data["availableVersion"] = app.availableVersion
            data["auto"] = updater.automaticallyChecksForUpdates
            data["update"] = "自动检查间隔 6 小时，下载后退出时安装。"
        }
#endif
        if let bytes = try? JSONSerialization.data(withJSONObject:data) {
            view.evaluateJavaScript("window.libraryState?.("+String(decoding:bytes,as:UTF8.self)+")")
        }
    }
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === view, let body = message.body as? Item,
              let action = body["action"] as? String, let item = body["item"] as? Item else { return }
        let id = item["id"] as? String ?? ""
        if busy { return }
        switch action {
        case "ready": break
        case "stop": stop(); return
        case "favorite" where valid(id):
            favorites = favorites.contains(id) ? favorites.filter{$0 != id} : favorites + [id]
        case "speed" where valid(id):
            if let value = body["value"] as? Double, (0.5...1.5).contains(value) {
                speeds[id] = value
                if id == active { app.web.evaluateJavaScript("document.querySelector('video').playbackRate=\(value)") }
            }
        case "apply" where valid(id): apply(id); return
        case "remove" where valid(id) && active != id && installed[id] != nil:
            do { try fm.removeItem(at:root.appendingPathComponent(id)); installed[id] = nil }
            catch { state("移除失败，请重试"); return }
        case "preview", "download": download(id,item,preview:action == "preview"); return
#if canImport(Sparkle)
        case "check": app.updateController?.checkForUpdates(nil)
        case "auto":
            let enabled = body["value"] as? Bool == true
            app.updateController?.updater.automaticallyChecksForUpdates = enabled
            app.updateController?.updater.automaticallyDownloadsUpdates = enabled
            app.tray.menu?.item(withTitle:"自动检查并下载程序更新")?.state = enabled ? .on : .off
#endif
        default: state("当前操作不可用"); return
        }
        state()
    }

    private func download(_ id:String,_ item:Item,preview:Bool) {
        guard valid(id), id != "pond", let kind = item["kind"] as? String,
              ["rain","pink","video"].contains(kind), !preview || kind == "video",
              let path = item["path"] as? String, let sha = item["sha"] as? String,
              sha.range(of:#"^[a-f0-9]{64}\z"#,options:.regularExpression) != nil,
              let version = item["version"] as? Int, version > (installed[id]?["version"] as? Int ?? 0) else {
            state("插件信息不完整"); return
        }
        if !preview { busy = true }
        let done: (URL?)->Void = { [weak self] file in
            guard let self else { return }
            if preview {
                if file != nil { self.media.previews.insert(sha) }
                self.view.evaluateJavaScript("wallpaperPreview('\(sha)',\(file != nil))")
                return
            }
            guard let file else {
                self.busy = false
                self.state("下载中断或校验失败，请重试。可用进度已保留。")
                return
            }
            let stage = self.root.appendingPathComponent("."+UUID().uuidString)
            do {
                try self.fm.createDirectory(at:stage,withIntermediateDirectories:true)
                let entry = kind == "video" ? "tianchi.html" : "rain-window.html"
                let media = kind == "video" ? "tianchi.mp4" : kind == "pink" ? "pink-window.jpg" : "window.jpg"
                try self.fm.copyItem(at:self.resources.appendingPathComponent(entry),to:stage.appendingPathComponent(entry))
                try self.fm.copyItem(at:file,to:stage.appendingPathComponent(media))
                if kind == "video" {
                    let cover = self.resources.appendingPathComponent(id+"-cover.jpg")
                    if self.fm.fileExists(atPath:cover.path) {
                        try self.fm.copyItem(at:cover,to:stage.appendingPathComponent("tianchi.jpg"))
                    }
                }
                try JSONSerialization.data(withJSONObject:item).write(to:stage.appendingPathComponent("plugin.json"))
                self.validateAndCommit(id,item,stage)
            } catch {
                try? self.fm.removeItem(at:stage)
                self.busy = false
                self.state("无法保存壁纸，请检查磁盘空间")
            }
        }
        if pending[sha] != nil {
            pending[sha]?.append(done)
            return
        }
        pending[sha] = [done]
        let folder = root.appendingPathComponent(".downloads")
        let transfer = WallpaperDownload(folder:folder,path:path,sha:sha,progress:{ [weak self] bytes,total,speed in
            DispatchQueue.main.async {
                self?.view.evaluateJavaScript("wallpaperProgress('\(sha)',\(bytes),\(total),\(speed))")
            }
        },finish:{ [weak self] file in
            DispatchQueue.main.async {
                let handlers = self?.pending.removeValue(forKey:sha) ?? []
                for handler in handlers { handler(file) }
            }
        })
        transfer.start()
    }
    func flush(_ done:@escaping(Bool)->Void) {
        guard app.mounted && app.theme == .pond else { done(true);return }
        app.web.evaluateJavaScript("window.meadowDesktop('flush')") { value,_ in done(value as? Bool == true) }
    }
    func stop() {
        if busy { return }
        busy = true
        flush { ok in
            self.busy = false
            guard ok else { self.state("花园保存失败，未切换"); return }
            self.app.unmount()
            self.app.web.removeFromSuperview()
            self.app.web.loadHTMLString("",baseURL:nil)
            self.active = ""
            self.state("已恢复系统壁纸")
        }
    }
    private func validateAndCommit(_ id:String,_ item:Item,_ stage:URL) {
        validate(id,item,stage) { ok,_ in
            defer { try? self.fm.removeItem(at:stage) }
            guard ok else { self.state("预览加载失败，已保留原版本"); return }
            let dest = self.root.appendingPathComponent(id)
            do {
                if self.fm.fileExists(atPath:dest.path) { _ = try self.fm.replaceItemAt(dest,withItemAt:stage) }
                else { try self.fm.moveItem(at:stage,to:dest) }
                self.installed[id] = item
                if let sha = item["sha"] as? String {
                    self.media.previews.remove(sha)
                    try? self.fm.removeItem(at:self.root.appendingPathComponent(".downloads/"+sha+".mp4"))
                }
                if self.active == id { self.apply(id) } else { self.state("壁纸已下载，可以应用到桌面") }
            } catch { self.state("无法保存壁纸，请检查磁盘空间") }
        }
    }
    private func apply(_ id:String) {
        guard let item = installed[id] ?? catalog.first(where:{$0["id"] as? String == id && ["pond","pink","rain"].contains(id)}) else { state("请先下载壁纸");return }
        busy = true
        flush { ok in
            self.busy = false
            guard ok else { self.state("原花园保存失败，未切换");return }
            self.validate(id,item,self.installed[id] == nil ? self.resources:self.root.appendingPathComponent(id)) { ready,next in
                guard ready else { self.state("加载失败，仍使用原壁纸"); return }
                let kind = item["kind"] as? String
                self.app.unmount()
                self.app.web.removeFromSuperview()
                self.app.web = next
                self.app.theme = kind == "video" ? .tianchi : kind == "pink" ? .pink : kind == "rain" ? .rain : .pond
                self.app.toggleDesktop()
                self.active = self.app.mounted ? id : ""
                self.state()
                if self.app.mounted { self.window.orderOut(nil); self.view.evaluateJavaScript("stopHover()") }
            }
        }
    }
    private func validate(_ id:String,_ item:Item,_ folder:URL,_ done:@escaping(Bool,WKWebView)->Void) {
        let next = Meadow.wallpaperView(frame: NSRect(x:0,y:0,width:640,height:400))
        let kind = item["kind"] as? String
        let file = kind == "video" ? "tianchi.html" : kind == "pond" ? "flower-meadow.html" : "rain-window.html"
        var parts = URLComponents(url:folder.appendingPathComponent(file),resolvingAgainstBaseURL:true)!
        if kind == "pink" { parts.query = "pink=1" }
        busy = true
        view.addSubview(next,positioned:.below,relativeTo:nil)
        next.alphaValue = 0.01
        next.loadFileURL(parts.url!,allowingReadAccessTo:folder)
        func poll(_ tries:Int) {
            next.evaluateJavaScript("window.meadowDiagnostics?.().ready === true") { value,_ in
                if value as? Bool == true || tries == 0 {
                    next.removeFromSuperview()
                    next.alphaValue = 1
                    self.busy = false
                    if kind == "video" { next.evaluateJavaScript("document.querySelector('video').playbackRate=\(self.speeds[id] ?? 1)") }
                    done(value as? Bool == true,next)
                } else { DispatchQueue.main.asyncAfter(deadline:.now()+0.1) { poll(tries-1) } }
            }
        }
        poll(100)
    }
}
