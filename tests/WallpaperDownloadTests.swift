import Foundation
import CryptoKit

// Exercise URLSession's actual file handling, including a fresh instance after
// interruption. Only the HTTP responses are simulated.
private final class DownloadSource: URLProtocol {
    static let video = Data("original wallpaper".utf8)
    static var calls = 0
    static var mode = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.calls += 1
        let range = request.value(forHTTPHeaderField:"Range")
        let full = Self.video
        var data = full
        var status = 200
        var headers: [String:String] = [:]
        switch Self.mode {
        case "resume":
            precondition(range == "bytes=5-")
            if Self.calls == 1 {
                client!.urlProtocol(self,didFailWithError:URLError(.timedOut))
                return
            }
            precondition(request.url?.host == "api.github.com")
            status = 206
            data = full.dropFirst(5)
            headers["Content-Range"] = "bytes 5-\(full.count-1)/\(full.count)"
        case "offset":
            if Self.calls == 1 {
                status = 206
                data = full.dropFirst(3)
                headers["Content-Range"] = "bytes 3-\(full.count-1)/\(full.count)"
            } else { precondition(range == nil) }
        case "full": precondition(range == "bytes=5-")
        case "corrupt": data = Data("corrupt".utf8)
        default: preconditionFailure()
        }
        headers["Content-Length"] = String(data.count)
        let response = HTTPURLResponse(url:request.url!,statusCode:status,httpVersion:"HTTP/1.1",headerFields:headers)!
        client!.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:data)
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main
struct WallpaperDownloadTests {
    static func main() async throws {
        let root = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let video = DownloadSource.video
        let sha = SHA256.hash(data:video).map{String(format:"%02x",$0)}.joined()
        let file = root.appendingPathComponent(sha+".mp4")
        func get() async -> URL? {
            await withCheckedContinuation { continuation in
                let config = URLSessionConfiguration.ephemeral
                config.protocolClasses = [DownloadSource.self]
                WallpaperDownload(folder:root,path:"test/sample.mp4",sha:sha,progress:{_,_,_ in},
                    finish:{continuation.resume(returning:$0)}).start(configuration:config)
            }
        }
        for mode in ["resume","offset","full","corrupt"] {
            DownloadSource.calls = 0
            DownloadSource.mode = mode
            try video.prefix(5).write(to:file)
            let result = await get()
            let body = try Data(contentsOf:file)
            if mode == "corrupt" {
                precondition(result == nil && body.isEmpty)
            } else {
                precondition(result == file && body == video)
                let hits = DownloadSource.calls
                precondition(hits == (mode == "full" ? 1:2))
                let cached = await get()
                precondition(cached == file && DownloadSource.calls == hits)
            }
            print("PASS",mode)
        }
    }
}
