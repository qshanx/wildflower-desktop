# 窗外发布步骤

所有下载和更新都在 qshanx/wildflower-desktop。提交 main 自动测试，不向已安装用户推送。

## 发布 Windows 预览

在 [Windows preview](https://github.com/qshanx/wildflower-desktop/actions/workflows/distribute.yml) 选择 main，输入未用过的三段版本号。也可推送形如 `v0.1.12-preview.1` 的标签。测试通过后自动打包 x64 和 ARM64，在 Releases 发布预览。每次修改程序都使用更高版本号。预览用户在正式源版本超过预览版本时才会收到新版。

## 验收后更新

在 [Desktop update feed](https://github.com/qshanx/wildflower-desktop/actions/workflows/update.yml) 选择 main，首次留空 acceptance，运行后下载 verified-feed 并记录摘要页 SHA256。

- windows 填已发布的预览版本。核对两个架构的安装包、更新包和索引。在隔离环境使用该批文件，分别验证首次安装和从旧版升级，开篮、选种、播种、切换主题、重开核对存档，确认图标、右键和前台窗口正常。
- pond-garden 填高于当前主题的版本和已验证的最低程序版本。用对应 ZIP 验证加载、旧花园保留与失败回退。雨夜和粉暮仍随程序更新。

记录验收结果后，以相同参数再次运行，在 acceptance 填入已验收的摘要。文件变化会终止发布。程序先上传安装包和更新包，再替换对应架构索引。主题先发布 ZIP，再替换 theme.json。发生网络中断时分别核对两个架构的索引，部分更新不会自动回滚。

程序按设置下载并在下次启动安装。主题由宿主切换资源。Mac 正式发布仍走签名、公证和 Sparkle 流程，见 [执行记录](EXECUTION.md)。

## 发布 Mac 预览

在 [Mac preview](https://github.com/qshanx/wildflower-desktop/actions/workflows/mac-preview.yml) 选择 main，输入未使用的三段版本号。推送 Windows 预览标签也会同时触发 Mac 构建。两个平台分别发布，Mac 使用独立的 mac-v 版本标签与校验文件。DMG 包含 Intel 和 Apple 芯片两种架构，临时签名，不改动正式自动更新源。
