# 窗外发布步骤

所有下载和更新都在 qshanx/wildflower-desktop。日常发布使用[双端增量流程](PAIRED-RELEASE.md)。应用和壁纸资源合入 main 后，双端自动构建、测试，通过后由签名 Mac 完成签名，再自动推送。

以下为独立主题分发及历史手动发布步骤。手动发布不会同步两个平台，不能与自动流程并行运行。

## 发布 Windows 预览

在 [Windows preview](https://github.com/qshanx/wildflower-desktop/actions/workflows/distribute.yml) 选择 main，输入未用过的三段版本号。也可推送形如 `v0.1.12-preview.1` 的标签。测试通过后自动打包 x64 和 ARM64，在 Releases 发布预览。每次修改程序都使用更高版本号。预览用户在正式源版本超过预览版本时才会收到新版。

## 验收后更新

在 [Desktop update feed](https://github.com/qshanx/wildflower-desktop/actions/workflows/update.yml) 选择 main，首次留空 acceptance，运行后下载 verified-feed 并记录摘要页 SHA256。

- windows 填已发布的预览版本。核对两个架构的安装包、更新包和索引。在隔离环境使用该批文件，分别验证首次安装和从旧版升级，开篮、选种、播种、切换主题、重开核对存档，确认图标、右键和前台窗口正常。
- pond-garden 填高于当前主题的版本和已验证的最低程序版本。用对应 ZIP 验证加载、旧花园保留与失败回退。雨夜和粉暮仍随程序更新。

记录验收结果后，以相同参数再次运行，在 acceptance 填入已验收的摘要。文件变化会终止发布。程序先上传安装包和更新包，再替换对应架构索引。主题先发布 ZIP，再替换 theme.json。发生网络中断时分别核对两个架构的索引，部分更新不会自动回滚。

程序按设置下载并在下次启动安装。主题由宿主切换资源。Mac 正式发布仍走签名、公证和 Sparkle 流程，见 [执行记录](EXECUTION.md)。

## 发布不带更新器的 Mac 预览

在 [Mac preview](https://github.com/qshanx/wildflower-desktop/actions/workflows/mac-preview.yml) 选择 main，输入未使用的三段版本号。推送 Windows 预览标签也会同时触发 Mac 构建。两个平台分别发布，Mac 使用独立的 mac-v 版本标签与校验文件。DMG 包含 Intel 和 Apple 芯片两种架构，临时签名，不改动正式自动更新源。

## Mac 免费自动更新通道

公开下载请使用 mac-free 系列。独立的 mac-preview-feed 只服务该通道。普通 mac-v 预览不带更新器。开发者签名和公证版继续保留独立的 update-feed。

在持有 wildflower-desktop Sparkle 项目密钥的 Mac 上，从干净的已推送提交构建。用官方 Sparkle 2.11.0 压缩包解压到 artifacts/sparkle-2.11.0 或设置 WILDFLOWER_SPARKLE_DIR。密钥留在本机钥匙串，切勿提交。版本号与构建号均须递增。

1. 运行 `bash scripts/mac-free.sh 0.1.17 205` 生成双架构 DMG、更新 ZIP、签名清单与校验文件。示例版本仅用于说明。
2. 本机验证后在同一提交运行 `bash scripts/mac-free.sh 0.1.17 205 --publish`。脚本校验更新签名，发布预览，回下载核对文件，再更新远端清单。旧脚本只更新全量清单，不刷新固定安装链接。日常发布请使用双端增量流程。
3. 旧版检查并下载更新，退出后核对原路径版本与花园。自动检查默认间隔 6 小时。首次安装受 macOS 安全策略约束，临时签名不能代替 Apple 公证。

2026-12-18 在 Apple 芯片 Mac 上用 curl 下载公开 DMG，校验、挂载并复制到隔离应用目录。0.1.15（203）运行 WebKit 播种与重开测试。通过 --update-probe 立即触发 Sparkle 后台检查，实际下载 0.1.16（204）并验证 EdDSA，正常退出后原路径升级至 204。重新启动核对花瓶、灯笼和设置，27 株测试花所在存档哈希不变，主程序与独立下载的 204 安装包一致。未覆盖浏览器隔离标记下首次放行、等待完整定时间隔或 Intel 真机。
