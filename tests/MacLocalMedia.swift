import AppKit
import WebKit

// Exercise the restored library UI offline with a video absent from both catalogs.
@main
struct MacLocalMedia {
    @MainActor static func main() throws {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let resources = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let fm = FileManager.default
        let root = URL(fileURLWithPath:fm.currentDirectoryPath,isDirectory:true).appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("offline-test")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let source = URL(fileURLWithPath:"themes/tianchi",isDirectory:true)
        for name in ["tianchi.jpg","tianchi.mp4"] {
            try fm.copyItem(at:source.appendingPathComponent(name),to:folder.appendingPathComponent(name))
        }
        let media = WallpaperMedia(root:root)
        let url = URL(string:"wallpaper-media://offline-test/tianchi.mp4")!
        var request = URLRequest(url:url)
        precondition((try? media.read(request)) == nil)
        media.videoIDs = ["offline-test"]
        request.setValue("bytes=0-1",forHTTPHeaderField:"Range")
        let (response,bytes) = try media.read(request)
        precondition(response.statusCode == 206 && bytes.count == 2)
        request.setValue("bytes=20-3",forHTTPHeaderField:"Range")
        precondition((try? media.read(request)) == nil)
        precondition((try? media.read(URLRequest(url:url.deletingLastPathComponent().appendingPathComponent("plugin.json")))) == nil)
        let cover = folder.appendingPathComponent("tianchi.jpg")
        try fm.moveItem(at:cover,to:root.appendingPathComponent("other.jpg"))
        try fm.createSymbolicLink(at:cover,withDestinationURL:root.appendingPathComponent("other.jpg"))
        let image = URLRequest(url:URL(string:"wallpaper-media://offline-test/tianchi.jpg")!)
        precondition((try? media.read(image)) == nil)
        try fm.removeItem(at:cover)
        try fm.moveItem(at:root.appendingPathComponent("other.jpg"),to:cover)

        let plugin = #"{"id":"offline-test","kind":"video","name":"Offline","description":"","version":1,"path":"offline-test/test.mp4"}"#
        try Data(plugin.utf8).write(to:folder.appendingPathComponent("plugin.json"))
        let app = Meadow()
        let library = Library(app,resources:resources,root:root)
        let web = library.view
        let offline = WKUserScript(source:"window.fetch=async()=>{throw Error('offline')}",
                                   injectionTime:.atDocumentStart,forMainFrameOnly:true)
        web.configuration.userContentController.addUserScript(offline)
        library.show()
        var passed = false
        let timer = Timer.scheduledTimer(withTimeInterval:0.25,repeats:true) { _ in
            web.evaluateJavaScript("""
            (()=>{
              const cover=document.querySelector('article[data-id="offline-test"] .cover')
              if(!cover)return false
              if(!document.querySelector('#viewer').open){cover.scrollIntoView();cover.click();return false}
              const v=document.querySelector('#screen video'), img=cover.querySelector('img')
              return img?.naturalWidth>0 && v?.videoWidth>0 && v.currentTime>0.25 &&
                v.src==='wallpaper-media://offline-test/tianchi.mp4' && v.poster===img.src
            })()
            """) { value,_ in
                if value as? Bool == true { passed = true }
            }
        }
        let deadline = Date().addingTimeInterval(25)
        while !passed && Date() < deadline { RunLoop.current.run(until:Date().addingTimeInterval(0.1)) }
        timer.invalidate()
        precondition(passed,"Offline cover or video playback failed")
        media.videoIDs = []
        precondition((try? media.read(image)) == nil)
        print("Offline WebKit cover and playback passed")
    }
}
