# Windows 与 Mac 同步更新

合并到 main 后，涉及 `src/`、`themes/`、`assets/`、`library/` 或 Mac 构建脚本的变更会触发 Paired desktop release。只改文档不发版。合并前检查目录资源版本和摘要，确认 main 对应的在线壁纸可以公开。壁纸在线目录仍以 main 为准，独立于程序更新源。

1. 读取 Windows x64、ARM64 和 Mac 预览源。Windows 两个版本必须相同。取两端较高的版本，补丁号加一，Mac 内部构建号单独递增。
2. 按同一个提交构建 Windows 两种架构和 Mac 通用包。Windows 测试使用上次发布标签的代码，仅在临时机换成本地差分下载地址，停止提供完整包，测自动安装、重开、存档和再次播种。Mac 用 Sparkle 生成并实际还原差分，比较文件、校验签名、从旧版 WebKit 测试存档恢复花园和花瓶。这不是 Finder 首装或 Apple 公证测试。
3. 本机登录后用户级 LaunchAgent 每三分钟检查一次，仅处理最近一个通过双端验收的 main 构建。离线期间旧版本继续使用，多次合并取最新构建的累计内容。签名工具固定在本机，私钥不导出。只下载 Mac 制品和基准清单，核对 GitHub 制品摘要，签名后仅将两个签名和运行编号交给 Publish verified desktop updates。
4. 发布任务用已嵌入客户端的公钥验签，核对更新基准未变，按测试过的提交创建不可变版本资源，再切换 Windows 和 Mac 索引。两条 GitHub 更新源无法原子切换，失败会尝试回传上版索引与稳定安装包。若出现 Rollback needs attention，先核对两个通道，暂停新发布并从上次标签恢复。更新包保留用于新装、缺少可用基准或差分失败的回退。升级在应用重启或退出时生效。

## 维护

在签名 Mac 上使用已有的 wildflower-desktop 钥匙串账户和具备此仓库 Actions 读写权限的 gh 登录。执行 `bash scripts/release/install-signer.sh /path/to/Sparkle-2.11.0.tar.xz`。安装脚本会校验发布工具摘要和公钥。后台任务为 `local.wildflower.release-signer`，日志在 `~/Library/Application Support/WildflowerRelease/`。更新签名脚本后需在本机重新安装以固定可信版本，后台任务不自动执行仓库下载的代码。可用 `launchctl bootout "gui/$(id -u)/local.wildflower.release-signer"` 暂停。

在 Actions 查看两条工作流。构建失败不会推送，修复后合并或手动在 main 运行 Paired desktop release。制品过期时需重新构建。发布任务最多自动尝试三次，同一版本与已存在的其他提交冲突时停止，先核对发布记录。不要并行使用旧的手动发版入口。Mac 仍为免费预览通道，首次安装可能触发系统安全提示。
