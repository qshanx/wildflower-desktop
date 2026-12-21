from pathlib import Path
import subprocess,os,sys,shutil,uuid
qa=Path('artifacts/qa')
app=qa/'Probe.app'
revision=sys.argv[1]
if not app.exists():
    subprocess.run(['ditto','--norsrc','--noextattr',str(qa/'Winter.app'),str(app)],check=True)
plist=app/'Contents/Info.plist'
subprocess.run(['plutil','-replace','CFBundleIdentifier','-string','local.wildflower.winter.verify2255',str(plist)],check=True)
sw=Path('src/macos/Library.swift').read_text().replace('wildflower-desktop/main/themes/','wildflower-desktop/'+revision+'/themes/')
sw=sw[:sw.index('    private let root =')]+'''    private let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TC_TEST"]!,isDirectory:true)
'''+sw[sw.index('    private let fm ='):]
sw=sw.replace('        switch action {','''        switch action {
        case "qa":
            let value = body["value"] as! String
            print(value); fflush(stdout)
            if value.hasPrefix("FAIL") {exit(2)}
            if value == "INSTALLED tianchi-winter" {
                guard let bytes = try? Data(contentsOf:root.appendingPathComponent("tianchi-winter/tianchi.jpg")),
                    bytes == (try? Data(contentsOf:resources.appendingPathComponent("tianchi-winter-cover.jpg"))) else {exit(5)}
                print("Matching winter poster")
            }
            if value.hasPrefix("ACTIVE") {
                print("DESKTOP mounted", app.mounted, active, app.web.url?.deletingLastPathComponent().lastPathComponent ?? "nil")
                let desktopWeb = app.web
                for delay in [0.7, 3.4, 6.8] {
                    DispatchQueue.main.asyncAfter(deadline:.now()+delay) {
                        if desktopWeb !== self.app.web { return }
                        if delay == 3.4 { self.app.updateVisibility(self.app.desktop) }
                        let js = """
                        (()=>{
                          const d=window.meadowDiagnostics?.(), v=document.querySelector('video');
                          if(!v)return ['garden',d?.ready,d?.flowerCount].join(' ');
                          const c=document.createElement('canvas').getContext('2d');
                          let red='private';
                          try{c.drawImage(v,100,600,1,1,0,0,1,1);red=c.getImageData(0,0,1,1).data[0]}catch{}
                          return ['movie',v.currentTime.toFixed(2),d.frameCount,d.paused,v.videoWidth,v.videoHeight,document.hidden,typeof visible==="undefined"?"unknown":visible,matchMedia("(prefers-reduced-motion: reduce)").matches,red].join(' ')
                        })()
                        """
                        desktopWeb.evaluateJavaScript(js){ x,_ in print("SAMPLE",self.active,self.app.mounted,self.app.desktop.occlusionState.contains(.visible),x ?? "nil");fflush(stdout) }
                    }
                }
            }
            if value == "PASS" { NSApp.terminate(nil) }
            return''')
sw=sw.replace('self.window.orderOut(nil); self.view.evaluateJavaScript','self.window.orderOut(nil); DispatchQueue.main.asyncAfter(deadline:.now()+1.5){ self.show() }; self.view.evaluateJavaScript')
sw=sw.replace('width:1080,height:730','width:804,height:557')
sw=sw.replace('next.removeFromSuperview()', 'if value as? Bool != true {print("FAILED validation",id);fflush(stdout)};next.removeFromSuperview()')
sw=sw.replace('            let stage = self.root', '''            if let error {print("network", (error as NSError).code)}
            print("response",id,(response as? HTTPURLResponse)?.statusCode ?? -1);fflush(stdout)
            let stage = self.root''')
(qa/'Library.swift').write_text(sw)
js=Path('library/app.js').read_text().replace('wildflower-desktop/main/','wildflower-desktop/'+revision+'/')+'\n'+(qa/'exercise.js').read_text()
(app/'Contents/Resources/app.js').write_text(js)
subprocess.run(['xcrun','swiftc','-swift-version','5','-O','-module-cache-path',os.environ['TMPDIR']+'/meadow-swift-cache','-framework','AppKit','-framework','WebKit','src/macos/Meadow.swift',str(qa/'Library.swift'),'-o',str(app/'Contents/MacOS/Meadow')],check=True)
subprocess.run(['codesign','--force','--sign','-',str(app)],check=True)
subprocess.run(['codesign','--verify','--deep','--strict',str(app)],check=True)
