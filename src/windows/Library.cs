using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;
using System.Security.Cryptography;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace WildflowerDesktop;

internal sealed partial class ManagerForm
{
    private const string StoreOrigin = "https://library.wildflower.local";
    private readonly WebView2 store = new() { Dock = DockStyle.Fill };
    private static readonly string StorePath = Path.Combine(AppContext.BaseDirectory, "library");
    private static readonly string PluginRoot = Path.Combine(DesktopHost.DataDirectory, "Wallpapers");
    private static readonly HttpClient Media = new(new HttpClientHandler { AllowAutoRedirect = false })
        { MaxResponseContentBufferSize = 128 * 1024 * 1024 };
    private readonly Dictionary<string, JsonElement> plugins = new();
    private readonly HashSet<string> favorites = new();
    private readonly Dictionary<string, double> speeds = new();
    private JsonElement[] catalog = [];
    private string? currentPlugin;
    private WallpaperTheme activePluginKind;
    private bool libraryReady, downloading;
    private static string PluginDirectory(string id) => Path.Combine(PluginRoot, id);
    private static bool SafeId(string id) => Regex.IsMatch(id, @"\A[a-z][a-z0-9-]{0,39}\z")
        && !Regex.IsMatch(id, @"\A(con|prn|nul|aux|lpt[0-9]|com[0-9])\z");
    private static WallpaperTheme Kind(string? name) => name switch
    {
        "pond" => WallpaperTheme.Pond, "rain" => WallpaperTheme.Rain,
        "pink" => WallpaperTheme.PinkRain, "video" => WallpaperTheme.Tianchi,
        _ => throw new InvalidDataException("不支持此壁纸类型")
    };
    private string ActiveId => host?.IsDesktop != true ? "" : currentPlugin ?? (activeTheme switch
    {
        WallpaperTheme.Pond => "pond", WallpaperTheme.Rain => "rain", WallpaperTheme.PinkRain => "pink", _ => "tianchi"
    });
    private void LoadLibraryFiles()
    {
        try
        {
            catalog = JsonSerializer.Deserialize<JsonElement[]>(File.ReadAllText(Path.Combine(StorePath, "catalog.json"))) ?? [];
            Directory.CreateDirectory(PluginRoot);
            foreach (var dir in Directory.GetDirectories(PluginRoot))
            {
                var id = Path.GetFileName(dir);
                if (!SafeId(id)) continue;
                try
                {
                    var item = JsonSerializer.Deserialize<JsonElement>(File.ReadAllText(Path.Combine(dir,"plugin.json")));
                    if (item.GetProperty("id").GetString() == id && item.GetProperty("version").GetInt32() > 0)
                        plugins[id] = item;
                }
                catch { /* Incomplete local downloads are not installed. */ }
            }
            var path = Path.Combine(PluginRoot,"preferences.json");
            if (!File.Exists(path)) return;
            var saved = JsonSerializer.Deserialize<JsonElement>(File.ReadAllText(path));
            favorites.UnionWith(saved.GetProperty("favorites").Deserialize<string[]>() ?? []);
            foreach (var pair in saved.GetProperty("speeds").EnumerateObject())
                if (pair.Value.GetDouble() is >= .5 and <= 1.5) speeds[pair.Name] = pair.Value.GetDouble();
        }
        catch { status.Text = "未能读取部分壁纸库设置。"; }
    }
    private async Task OpenStoreAsync()
    {
        if (catalog.Length == 0 || emptyHost) return;
        try
        {
            store.CreationProperties = new CoreWebView2CreationProperties
            {
                UserDataFolder = Path.Combine(DesktopHost.DataDirectory,"LibraryWebView")
            };
            Controls.Add(store);
            store.BringToFront();
            await store.EnsureCoreWebView2Async();
            var core = store.CoreWebView2;
            core.Settings.AreHostObjectsAllowed = false;
            core.Settings.AreDevToolsEnabled = diagnostics;
            core.Settings.AreDefaultContextMenusEnabled = false;
            core.SetVirtualHostNameToFolderMapping("library.wildflower.local", StorePath, CoreWebView2HostResourceAccessKind.DenyCors);
            core.SetVirtualHostNameToFolderMapping("media.wildflower.local", PluginRoot, CoreWebView2HostResourceAccessKind.Allow);
            core.SetVirtualHostNameToFolderMapping("builtin.wildflower.local", Path.Combine(AppContext.BaseDirectory,"themes","tianchi"), CoreWebView2HostResourceAccessKind.Allow);
            core.NavigationCompleted += (_, e) =>
            {
                if (!e.IsSuccess) { pages.Visible = true; store.Hide(); status.Text = "商店载入失败，仍可使用本地壁纸库。"; }
            };
            core.NavigationStarting += (_, e) => e.Cancel = e.Uri != StoreOrigin + "/index.html";
            core.NewWindowRequested += (_, e) => e.Handled = true;
            core.PermissionRequested += (_, e) => e.State = CoreWebView2PermissionState.Deny;
            core.WebMessageReceived += async (_, e) =>
            {
                if (e.Source != StoreOrigin + "/index.html") return;
                try { await LibraryActionAsync(JsonSerializer.Deserialize<JsonElement>(e.WebMessageAsJson)); }
                catch (Exception ex) { SendState("操作失败，请重试。" + ex.Message); }
            };
            core.Navigate(StoreOrigin + "/index.html");
        }
        catch { Controls.Remove(store); store.Dispose(); status.Text = "壁纸商店未能打开，已恢复本地壁纸库。"; }
    }
    private void SendState(string? message = null)
    {
        if (!libraryReady || IsDisposed || store.IsDisposed || downloading) return;
        string[] bundled = ["pond","rain","pink","tianchi"];
        var versions = bundled.ToDictionary(id=>id, _=>1);
        foreach (var (id,t) in plugins) versions[id] = t.GetProperty("version").GetInt32();
        var state = new {
            version = typeof(ManagerForm).Assembly.GetName().Version?.ToString(3), catalog,
            local = plugins.Values, installed = versions, @base = bundled,
            favorites, speeds, active = ActiveId, updater = true, auto = automatic.Checked,
            pending = programReady || themeReady, update = updateStatus.Text, message = message ?? status.Text
        };
        _ = store.CoreWebView2.ExecuteScriptAsync("libraryState(" + JsonSerializer.Serialize(state) + ")");
    }
    private async Task LibraryActionAsync(JsonElement request)
    {
        var action = request.GetProperty("action").GetString();
        var t = request.GetProperty("item");
        var id = t.TryGetProperty("id",out var prop) ? prop.GetString() ?? "" : "";
        if (downloading) return;
        switch (action)
        {
            case "ready": libraryReady = true; pages.Visible = false; break;
            case "stop": await RunAsync(StopThemeAsync); break;
            case "auto": automatic.Checked = request.GetProperty("value").GetBoolean(); break;
            case "check": await CheckUpdatesAsync(false); break;
            case "install": await RunAsync(themeReady ? InstallThemeAsync : InstallUpdatesAsync); break;
            case "apply" when SafeId(id):
                var local = plugins.TryGetValue(id,out var entry);
                if (!local) entry = catalog.First(x=>x.GetProperty("id").GetString()==id);
                await RunAsync(()=>ShowThemeAsync(Kind(entry.GetProperty("kind").GetString()),local ? id : null));
                break;
            case "download" when SafeId(id) && id!="pond":
                downloading = true;
                try { await DownloadPluginAsync(id,t); }
                finally { downloading = false; }
                if (ActiveId == id) await RunAsync(()=>ShowThemeAsync(Kind(t.GetProperty("kind").GetString()),id));
                else status.Text = "已下载，可以应用到桌面。";
                break;
            case "remove" when SafeId(id) && plugins.ContainsKey(id) && id!=ActiveId:
                Directory.Delete(PluginDirectory(id),true);
                plugins.Remove(id);
                status.Text = "已移除下载，存档已保留。";
                break;
            case "favorite" or "speed" when SafeId(id):
                if (action == "favorite") { if (!favorites.Add(id)) favorites.Remove(id); }
                else
                {
                    var rate = request.GetProperty("value").GetDouble();
                    if (rate is < .5 or > 1.5) return;
                    speeds[id] = rate;
                    if (id == ActiveId && activeTheme == WallpaperTheme.Tianchi && host != null) await host.SetPlaybackAsync(rate);
                }
                var path = Path.Combine(PluginRoot,"preferences.json");
                File.WriteAllText(path+".tmp",JsonSerializer.Serialize(new {favorites,speeds}));
                File.Move(path+".tmp",path,true);
                break;
        }
        SendState();
    }
    private async Task DownloadPluginAsync(string id, JsonElement item)
    {
        var kind = Kind(item.GetProperty("kind").GetString());
        var path = item.GetProperty("path").GetString()!;
        if (kind == WallpaperTheme.Pond || !Regex.IsMatch(path,@"\A[a-z0-9-]+/[a-z0-9-]+\.(jpg|mp4)\z") ||
            item.GetProperty("version").GetInt32() <= (plugins.TryGetValue(id,out var old) ? old.GetProperty("version").GetInt32() : 0))
            throw new InvalidDataException("无效的壁纸版本");
        await store.CoreWebView2.ExecuteScriptAsync("libraryProgress('正在下载壁纸资源…')");
        using var response = await Media.GetAsync("https://raw.githubusercontent.com/qshanx/wildflower-desktop/main/themes/"+path, HttpCompletionOption.ResponseHeadersRead);
        response.EnsureSuccessStatusCode();
        using var input = await response.Content.ReadAsStreamAsync();
        using var output = new MemoryStream();
        var buffer = new byte[65536];
        var next = 0;
        int count;
        while ((count = await input.ReadAsync(buffer)) != 0)
        {
            if (output.Length + count > Media.MaxResponseContentBufferSize) throw new InvalidDataException("资源过大");
            output.Write(buffer,0,count);
            if (response.Content.Headers.ContentLength is long size && size > 0 && output.Length * 100 / size >= next)
            {
                var percent = output.Length * 100 / size;
                next = (int)percent + 5;
                await store.CoreWebView2.ExecuteScriptAsync($"libraryProgress('正在下载 · {percent}%')");
            }
        }
        var bytes = output.ToArray();
        if (Convert.ToHexStringLower(SHA256.HashData(bytes)) != item.GetProperty("sha").GetString())
            throw new InvalidDataException("文件校验失败，已保留原版");
        var video = kind == WallpaperTheme.Tianchi;
        var folder = Path.Combine(AppContext.BaseDirectory,"themes",video ? "tianchi":"rain-window");
        var file = video ? "tianchi.html":"rain-window.html";
        var dest = PluginDirectory(id);
        var stage = PluginDirectory("."+Guid.NewGuid());
        var backup = stage+".previous";
        Directory.CreateDirectory(stage);
        try
        {
            File.Copy(Path.Combine(folder,file),Path.Combine(stage,file));
            var cover = Path.Combine(StorePath,id+"-cover.jpg");
            if (video && File.Exists(cover)) File.Copy(cover,Path.Combine(stage,"tianchi.jpg"));
            await File.WriteAllBytesAsync(Path.Combine(stage,video ? "tianchi.mp4":kind == WallpaperTheme.PinkRain ? "pink-window.jpg":"window.jpg"),bytes);
            File.WriteAllText(Path.Combine(stage,"plugin.json"),item.GetRawText());
            using (var check = new DesktopHost(false,false,false))
            {
                await check.LoadThemeAsync(stage,kind);
                check.Close();
            }
            if (Directory.Exists(dest)) Directory.Move(dest,backup);
            try
            {
                // The WebView2 media process can briefly retain the file after its window closes.
                for (var attempt = 0; ; attempt++)
                {
                    try { Directory.Move(stage,dest); break; }
                    catch (IOException ex) when (video && attempt < 5 &&
                        ex.HResult is unchecked((int)0x80070005) or unchecked((int)0x80070020))
                    {
                        await Task.Delay(80 << attempt);
                    }
                }
            }
            catch { if (Directory.Exists(backup)) Directory.Move(backup,dest); throw; }
            plugins[id] = item;
            if (Directory.Exists(backup)) Directory.Delete(backup,true);
        }
        finally { if (Directory.Exists(stage)) Directory.Delete(stage,true); }
    }
}
