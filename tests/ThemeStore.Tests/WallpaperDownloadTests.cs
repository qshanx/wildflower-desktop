using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using WildflowerDesktop;

internal static class WallpaperDownloadTests
{
    private sealed class Responses(Func<HttpRequestMessage,int,HttpResponseMessage> serve) : HttpMessageHandler
    {
        internal int Calls;
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage req, CancellationToken token)
        {
            await Task.Yield();
            return serve(req, Interlocked.Increment(ref Calls));
        }
    }

    internal static async Task Run()
    {
        var root = Directory.CreateTempSubdirectory();
        try
        {
            var bytes = "original wallpaper"u8.ToArray();
            var sha = Convert.ToHexStringLower(SHA256.HashData(bytes));
            var folder = root.CreateSubdirectory(".downloads");
            var file = Path.Combine(folder.FullName,sha+".mp4");
            const string path = "test/sample.mp4";
            static void Expect(bool ok) { if (!ok) throw new Exception("Unexpected wallpaper transfer"); }
            static HttpResponseMessage Partial(byte[] body, int start) {
                var content = new ByteArrayContent(body[start..]);
                content.Headers.ContentRange = new ContentRangeHeaderValue(start,body.Length-1,body.Length);
                return new(HttpStatusCode.PartialContent) { Content = content };
            }

            await File.WriteAllBytesAsync(file,bytes[..5]);
            var server = new Responses((req,call)=>{
                Expect(req.Headers.Range?.ToString()=="bytes=5-");
                if (call==1) return new(HttpStatusCode.ServiceUnavailable);
                Expect(req.RequestUri!.Host=="api.github.com");
                return Partial(bytes,5);
            });
            using var client = new HttpClient(server);
            var downloads = new WallpaperDownload(root.FullName,client);
            var progress = new List<long>();
            Task<string> Get() => downloads.GetAsync(path,sha,(n,_,_)=>progress.Add(n));
            var both = await Task.WhenAll(Get(),Get());
            Expect(both.All(f=>f==file) && server.Calls==2 && progress.First()==5 && progress.Last()==bytes.Length);
            Expect(await Get()==file && server.Calls==2 && File.ReadAllBytes(file).SequenceEqual(bytes));

            await File.WriteAllBytesAsync(file,bytes[..3]);
            using var wrongRange = new HttpClient(new Responses((req,call)=>{
                if (call==1) return Partial(bytes,2);
                Expect(req.Headers.Range==null);
                return new(HttpStatusCode.OK) { Content=new ByteArrayContent(bytes) };
            }));
            await new WallpaperDownload(root.FullName,wrongRange).GetAsync(path,sha,(_,_,_)=>{});
            Expect(File.ReadAllBytes(file).SequenceEqual(bytes));
            await File.WriteAllBytesAsync(file,bytes[..3]);
            using var full = new HttpClient(new Responses((_,_)=>new(HttpStatusCode.OK) { Content=new ByteArrayContent(bytes) }));
            await new WallpaperDownload(root.FullName,full).GetAsync(path,sha,(_,_,_)=>{});
            Expect(File.ReadAllBytes(file).SequenceEqual(bytes));
            File.Delete(file);
            using var damaged = new HttpClient(new Responses((_,_)=>new(HttpStatusCode.OK) { Content=new StringContent("broken") }));
            try {
                await new WallpaperDownload(root.FullName,damaged).GetAsync(path,sha,(_,_,_)=>{});
                throw new Exception("corrupt wallpaper accepted");
            } catch (InvalidDataException) { Expect(new FileInfo(file).Length==0); }
        }
        finally { root.Delete(true); }
    }
}
