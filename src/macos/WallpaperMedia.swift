import WebKit

// Only the library web view can read installed videos and verified previews.
final class WallpaperMedia: NSObject, WKURLSchemeHandler {
    let root: URL
    var videoIDs = Set<String>()
    var previews = Set<String>()

    init(root: URL) { self.root = root }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        do {
            let (response, bytes) = try read(task.request)
            task.didReceive(response)
            task.didReceive(bytes)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }

    // Each request finishes synchronously. There are no callbacks left to cancel.
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    func read(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        guard let url = request.url, let id = url.host else { throw URLError(.badURL) }
        let video = url.path != "/tianchi.jpg"
        let file: URL
        let sha = url.deletingPathExtension().lastPathComponent
        if id == "preview", previews.contains(sha), url.path == "/"+sha+".mp4" {
            file = root.appendingPathComponent(".downloads").appendingPathComponent(sha+".mp4")
        } else if videoIDs.contains(id), url.path == "/tianchi.mp4" || url.path == "/tianchi.jpg" {
            file = root.appendingPathComponent(id).appendingPathComponent(video ? "tianchi.mp4" : "tianchi.jpg")
        } else { throw URLError(.fileDoesNotExist) }
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw URLError(.cannotOpenFile) }
        let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= (video ? 128 : 8)*1024*1024 else {
            throw URLError(.cannotDecodeContentData)
        }

        // WebKit probes the MP4 header and seeks by requesting individual byte ranges.
        let size = Int(info.st_size)
        let range = request.value(forHTTPHeaderField:"Range")
        var first = 0, last = size-1
        var headers = ["Content-Type":video ? "video/mp4" : "image/jpeg",
                       "Accept-Ranges":"bytes","Cache-Control":"no-store"]
        if let range {
            let bounds = range.dropFirst(6).split(separator:"-",omittingEmptySubsequences:false)
            guard range.hasPrefix("bytes="), bounds.count == 2, let start = Int(bounds[0]),
                  start >= 0, start < size, let end = bounds[1].isEmpty ? last : Int(bounds[1]),
                  end >= start else { throw URLError(.badURL) }
            first = start
            last = min(end,last)
            headers["Content-Range"] = "bytes \(first)-\(last)/\(size)"
        }
        let length = last-first+1
        headers["Content-Length"] = String(length)
        try handle.seek(toOffset:UInt64(first))
        guard let bytes = try handle.read(upToCount:length), bytes.count == length,
              let response = HTTPURLResponse(url:url,statusCode:range == nil ? 200 : 206,
                                             httpVersion:"HTTP/1.1",headerFields:headers) else {
            throw URLError(.cannotDecodeContentData)
        }
        return (response,bytes)
    }
}
