import Foundation
import CryptoKit

// The serial delegate queue owns the file and the byte counters. Only verified
// files are returned to the preview player or the installer.
final class WallpaperDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let folder: URL
    private let sha: String
    private let path: String
    private let progress: (Int64,Int64,Int64) -> Void
    private let finish: (URL?) -> Void
    private let queue = OperationQueue()
    private var session: URLSession!
    private var file: FileHandle?
    private var backup = false
    private var count: Int64 = 0, total: Int64 = 0, sample: Int64 = 0
    private var last = 0.0
    private let limit: Int64 = 128*1024*1024
    private var url: URL { folder.appendingPathComponent(sha+".mp4") }

    init(folder: URL, path: String, sha: String,
         progress: @escaping (Int64,Int64,Int64)->Void, finish: @escaping (URL?)->Void) {
        self.folder = folder
        self.path = path
        self.sha = sha
        self.progress = progress
        self.finish = finish
        queue.maxConcurrentOperationCount = 1
    }

    func start(configuration: URLSessionConfiguration = .ephemeral) {
        guard sha.range(of:#"^[0-9a-f]{64}\z"#,options:.regularExpression) != nil,
              path.range(of:#"^[a-z0-9-]+/[a-z0-9-]+\.(jpg|mp4)\z"#,options:.regularExpression) != nil else {
            finish(nil); return
        }
        configuration.timeoutIntervalForRequest = 15
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration:configuration,delegate:self,delegateQueue:queue)
        queue.addOperation {
            do {
                try FileManager.default.createDirectory(at:self.folder,withIntermediateDirectories:true)
                let fd = open(self.url.path,O_RDWR | O_CREAT | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC,0o600)
                guard fd >= 0 else { throw URLError(.cannotOpenFile) }
                let file = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
                self.file = file
                var info = stat()
                guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
                      info.st_size <= self.limit else { throw URLError(.cannotOpenFile) }
                self.count = info.st_size
                if self.verified() { self.complete(self.url) }
                else { self.request() }
            } catch { self.complete(nil) }
        }
    }

    private func complete(_ result: URL?) {
        try? file?.close()
        file = nil
        session.finishTasksAndInvalidate()
        finish(result)
    }

    private func verified() -> Bool {
        guard count > 0, let file else { return false }
        do {
            try file.seek(toOffset:0)
            var hash = SHA256()
            while let block = try file.read(upToCount:256*1024), !block.isEmpty { hash.update(data:block) }
            return hash.finalize().map{String(format:"%02x",$0)}.joined() == sha
        } catch { return false }
    }

    private func request() {
        let address = backup
            ? "https://api.github.com/repos/qshanx/wildflower-desktop/contents/themes/"+path+"?ref=main"
            : "https://raw.githubusercontent.com/qshanx/wildflower-desktop/main/themes/"+path
        var req = URLRequest(url:URL(string:address)!)
        req.setValue("identity",forHTTPHeaderField:"Accept-Encoding")
        if backup { req.setValue("application/vnd.github.raw+json",forHTTPHeaderField:"Accept") }
        if count > 0 { req.setValue("bytes=\(count)-",forHTTPHeaderField:"Range") }
        total = 0
        session.dataTask(with:req).resume()
    }

    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping(URLRequest?)->Void) {
        completionHandler(nil)
    }

    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive response:URLResponse,
                    completionHandler:@escaping(URLSession.ResponseDisposition)->Void) {
        guard let http = response as? HTTPURLResponse, let file else { completionHandler(.cancel); return }
        do {
            let length = http.expectedContentLength
            if http.statusCode == 200 {
                guard length <= limit else { throw URLError(.dataLengthExceedsMaximum) }
                try file.truncate(atOffset:0)
                count = 0
                total = max(0,length)
            } else if http.statusCode == 206, count > 0,
                      let range = http.value(forHTTPHeaderField:"Content-Range"),
                      let size = Int64(range.split(separator:"/").last ?? ""),
                      size > count, size <= limit, range == "bytes \(count)-\(size-1)/\(size)",
                      length < 0 || length == size-count {
                total = size
            } else {
                if http.statusCode == 416 || http.statusCode == 206 {
                    try file.truncate(atOffset:0)
                    count = 0
                }
                throw URLError(.badServerResponse)
            }
            try file.seek(toOffset:UInt64(count))
            sample = count
            last = ProcessInfo.processInfo.systemUptime
            progress(count,total,0)
            completionHandler(.allow)
        } catch { completionHandler(.cancel) }
    }

    func urlSession(_ session:URLSession,dataTask:URLSessionDataTask,didReceive data:Data) {
        guard let file, count+Int64(data.count) <= (total>0 ? total:limit) else { dataTask.cancel();return }
        do { try file.write(contentsOf:data) } catch { dataTask.cancel();return }
        count += Int64(data.count)
        let now = ProcessInfo.processInfo.systemUptime
        if now-last >= 0.35 || count == total {
            progress(count,total,Int64(Double(count-sample)/max(0.001,now-last)))
            sample = count
            last = now
        }
    }

    func urlSession(_ session:URLSession,task:URLSessionTask,didCompleteWithError error:Error?) {
        if verified() { complete(url);return }
        // Never append to a complete response whose hash did not match.
        if (total>0 && count>=total) || error == nil {
            try? file?.truncate(atOffset:0)
            count = 0
        }
        if backup { complete(nil);return }
        backup = true
        request()
    }
}
