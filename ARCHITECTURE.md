# 当前结构与实施约定

Windows ARM64 已在虚拟机验证真实桌面播种和程序自动升级；其余验收以 `docs/EXECUTION.md` 为准。共享花园来自已运行的 Mac Canvas 原型。首版独立安装，不要求用户另装 Lively。

## 模块与状态

- `themes/pond-garden/` 负责画面和种植规则。入口 `flower-meadow.html`，`meadowDesktop(action,x,y)` 是兼容输入接口。
- `src/windows/` 使用 .NET 10 WinForms + Evergreen WebView2。`DesktopHost` 隔离 Explorer/WorkerW、桌面输入与遮挡。管理窗口负责预览、应用、停用与更新设置。
- `ThemeStore` 管理版本化资源、包校验与激活目录；`ProgramUpdates` 通过 Velopack 管理软件包。两者更新源固定到公共 GitHub Releases `update-feed`，无客户端密钥。
- 花园状态仍由页面 `pond-garden-v2` localStorage 权威保存，Windows 使用固定 `https://pond.wildflower.local/` origin 与 `%LocalAppData%/WildflowerDesktopData/WebView2` 数据目录。安装目录、主题包目录与用户数据分开；不因更换资源路径而更换 origin，不清空数据。
- Mac 使用 Swift / AppKit + WKWebView，共享同一份主题。程序更新接入 Sparkle，正式签名和升级仍待验收；独立主题更新尚未接入。

## 采用的边界

候选 A 是自有薄宿主，候选 B 是 Lively 集成。选择 A，以便独立安装和更新；借鉴公开接口知识，避免复制 GPL 实现。WorkerW 为 Windows 桌面内部机制，必须实测 Windows 11 不同桌面结构，失败时明确提示，不能用置顶全屏窗口冒充。

`ThemeStore` 入口为 `string ActiveDirectory`、`Task<bool> StageUpdateAsync()`、`ActivateStaged()`、`Rollback()`。切换先确认存档，再关闭旧宿主、用新实例加载候选资源，首帧确认后提交；失败时回退资源并新建宿主恢复旧主题。

`ProgramUpdates` 入口为 `Task<string?> DownloadAsync()`、`void ApplyAndRestart()`，后台检查下载，安全时点应用，保留手动检查与自动更新开关。按架构独立 `win-x64` / `win-arm64` channel，包校验由 Velopack负责。

主题清单 `theme.json`：`schema=1,id=pond-garden,version,minHostVersion,saveSchema=2,url,size,sha256`。HTTPS 地址仅允许本仓库发布资产；按字节数与 SHA256 校验，解压拒绝路径越界、链接和超限内容。版本目录 staging 完成后原子激活；至少保留上一版本。

程序固定源 `https://github.com/qshanx/wildflower-desktop/releases/download/update-feed/`；theme.json 独立发布，可不更改程序版本。GitHub 负责文件分发，不保存用户花园。更新源不可用时继续原版本。

## 第二个主题如何接入

保留 Windows 的 C# 和 Mac 的 Swift，把操作系统的窗口、鼠标和暂停判定留在各自宿主。互动主题继续共享 JavaScript / Canvas。第二个互动主题接入时才抽取目录清单：稳定 ID、名称、封面、类型、入口、最低宿主版本和存档版本。每次只常驻当前主题；先确认旧主题存档，再切换并校验新主题首帧。保留池塘现有 origin 和存档键，新主题使用独立的存储作用域。验收路径是池塘种花、切到第二主题、退出重开、切回池塘并核对原花朵。

视频只有在需求出现时再接原生播放器；WebGL 也先用同一主题做性能对照。参考 [Lively 的暂停设计](https://github.com/lively-community/lively/wiki/Performance)、[AuraFlow 的媒体与 WebKit 分层](https://github.com/mkanami/AuraFlow#architecture) 和 [Muro 的独立主题目录](https://github.com/MrRockySL/Muro#new-wallpapers-arrive-on-their-own)。首批只加载自有主题，不让第三方主题直接调用系统能力。

## 验证

逻辑测试与 Windows CI 仅证明相应代码路径。真正桌面输入、遮挡停刷和内存以 Windows VM 安装版记录为准。内存包含宿主及其 WebView2 整组进程；ARM64 VM 和原生 x64 的结论不混用。发布前必须明确未验项，未通过版本不得进入稳定更新源。

## 0.1.17 插件式壁纸库候选

[壁纸库与资源发布](docs/WALLPAPERS.md)说明范围和入口。library/ 为两端共享界面。src/macos/Library.swift 和 src/windows/Library.cs 负责各自的宿主消息、媒体下载校验和窗口状态。壁纸页面没有管理窗口的原生权限。旧版预览、程序更新和专用池塘更新的限制见上文。
