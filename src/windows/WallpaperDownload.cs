using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace WildflowerDesktop;

// Called from the store UI. A preview and an install of the same content
// await one transfer. A partial file is never an installed theme.
internal sealed class WallpaperDownload(string root, HttpClient client)
{
    private const long Limit = 128 * 1024 * 1024;
    private readonly Dictionary<string,Task<string>> pending = new();
    private static readonly TimeSpan Idle = TimeSpan.FromSeconds(15);

    internal async Task<string> GetAsync(string path, string hash, Action<long,long,long> progress)
    {
        if (!Regex.IsMatch(hash, @"\A[a-f0-9]{64}\z") ||
            !Regex.IsMatch(path, @"\A[a-z0-9-]+/[a-z0-9-]+\.(jpg|mp4)\z"))
            throw new InvalidDataException("无效的壁纸信息");
        if (pending.TryGetValue(hash, out var running)) return await running;
        var job = FetchAsync(path, hash, progress);
        pending.Add(hash,job);
        try { return await job; }
        finally { pending.Remove(hash); }
    }

    private async Task<string> FetchAsync(string path, string hash, Action<long,long,long> progress)
    {
        var folder = Directory.CreateDirectory(Path.Combine(root, ".downloads"));
        var file = Path.Combine(folder.FullName, hash + ".mp4");
        if (folder.Attributes.HasFlag(FileAttributes.ReparsePoint) ||
            File.Exists(file) && File.GetAttributes(file).HasFlag(FileAttributes.ReparsePoint))
            throw new InvalidDataException("缓存目录无效");
        await using var output = new FileStream(file,FileMode.OpenOrCreate,FileAccess.ReadWrite,FileShare.Read,
                                               65536,FileOptions.Asynchronous);
        if (output.Length > Limit) throw new InvalidDataException("资源过大");
        async Task<bool> Verified()
        {
            if (output.Length == 0) return false;
            output.Position = 0;
            return Convert.ToHexStringLower(await SHA256.HashDataAsync(output)) == hash;
        }
        if (await Verified()) return file;
        foreach (var backup in new[] { false, true })
        {
            try
            {
                await ReceiveAsync(output,path,backup,progress);
                if (await Verified()) return file;
                output.SetLength(0);
            }
            catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or IOException)
            {
                if (await Verified()) return file;
            }
        }
        throw new InvalidDataException("下载中断或校验失败，请重试。可用进度已保留。");
    }

    private async Task ReceiveAsync(FileStream output,string path,bool backup,Action<long,long,long> progress)
    {
        var url = backup ? "https://api.github.com/repos/qshanx/wildflower-desktop/contents/themes/"+path+"?ref=main"
                         : "https://raw.githubusercontent.com/qshanx/wildflower-desktop/main/themes/"+path;
        using var request = new HttpRequestMessage(HttpMethod.Get,url);
        request.Headers.UserAgent.ParseAdd("WildflowerDesktop/1.0");
        request.Headers.AcceptEncoding.ParseAdd("identity");
        if (backup) request.Headers.Accept.ParseAdd("application/vnd.github.raw+json");
        if (output.Length > 0) request.Headers.Range = new RangeHeaderValue(output.Length,null);
        using var timer = new CancellationTokenSource(Idle);
        using var response = await client.SendAsync(request,HttpCompletionOption.ResponseHeadersRead,timer.Token);
        var length = response.Content.Headers.ContentLength;
        long total;
        if (response.StatusCode == HttpStatusCode.OK)
        {
            total = length ?? 0;
            if (total > Limit) throw new HttpRequestException("资源过大");
            output.SetLength(0);
        }
        else if (response.StatusCode == HttpStatusCode.PartialContent && output.Length > 0 &&
                 response.Content.Headers.ContentRange is {Unit:"bytes", Length:long size} range &&
                 size > output.Length && size <= Limit && range.From == output.Length &&
                 range.To == size-1 && (length == null || length == size-output.Length))
        {
            total = size;
        }
        else
        {
            if (response.StatusCode is HttpStatusCode.RequestedRangeNotSatisfiable or HttpStatusCode.PartialContent)
                output.SetLength(0);
            throw new HttpRequestException("下载响应无效");
        }
        output.Position = output.Length;
        await using var input = await response.Content.ReadAsStreamAsync(timer.Token);
        var buffer = new byte[65536];
        var watch = Stopwatch.StartNew();
        var sample = output.Position;
        progress(sample,total,0);
        while (true)
        {
            timer.CancelAfter(Idle);
            int n = await input.ReadAsync(buffer,timer.Token);
            if (n == 0) break;
            if (output.Position+n > (total>0 ? total : Limit)) throw new HttpRequestException("资源过大");
            await output.WriteAsync(buffer.AsMemory(0,n));
            var elapsed = watch.Elapsed.TotalSeconds;
            if (elapsed < 0.35 && output.Position != total) continue;
            progress(output.Position,total,(long)((output.Position-sample)/Math.Max(elapsed,0.001)));
            sample = output.Position;
            watch.Restart();
        }
        if (total > 0 && output.Position < total) throw new EndOfStreamException();
    }
}
