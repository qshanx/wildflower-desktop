# 窗外 · Wildflower Desktop

油画风互动桌面。池塘花园是第一个主题：开木篮选种，在草地种花，按电脑本地时间生长，剪花插瓶，夜间萤火虫。

**当前为开发预览，Windows 真实桌面与升级验收尚未完成，不作为稳定版本分发。**

## 下载窗外 Windows 0.1.13 预览版

[普通电脑下载 · Intel / AMD x64](https://github.com/qshanx/wildflower-desktop/releases/download/v0.1.13-preview.1/WildflowerDesktop-win-x64-Setup.exe)　·　[Windows ARM64 下载](https://github.com/qshanx/wildflower-desktop/releases/download/v0.1.13-preview.1/WildflowerDesktop-win-arm64-Setup.exe)

只需下载对应的一个安装包。安装后打开「窗外」，选择壁纸，点击「应用到桌面」。已安装用户不会自动收到预览版。已单独更新过池塘的电脑会保留原主题，可能暂时看不到新版池塘的优化。

[全部版本与校验文件](https://github.com/qshanx/wildflower-desktop/releases)　·　[自动分发与更新步骤](docs/DISTRIBUTION.md)

Windows 版采用轻量原生宿主与系统 WebView2；软件与主题资源独立更新，GitHub Releases 提供下载，个人花园只保存在本机。未来更多主题使用同一安装入口。

## 下载窗外 Mac 0.1.16 自动更新预览版

[下载 Mac 通用安装包（DMG）](https://github.com/qshanx/wildflower-desktop/releases/download/mac-free-0.1.16-204/WildflowerDesktop-mac-free-0.1.16-204.dmg) · macOS 14 及以上，支持 Apple 芯片和 Intel。

打开 DMG，把「窗外」拖进「应用程序」。此预览版仅有临时签名，未经 Apple 公证，系统可能阻止打开。0.1.13 及更早的预览版需先退出旧版并手动安装此版。此版本默认每 6 小时检查并下载预览更新，退出时安装。可在菜单栏的叶子图标中手动检查或关闭自动更新。

从源码构建时，在 Mac 上运行 `bash scripts/build-mac.sh`，生成 `artifacts/macos/窗外.app`，打开即可试玩。脚本也接受输出路径和 Bundle ID，可构建独立测试副本。

- [产品需求与实现状态](docs/PRD.md)
- [架构与更新边界](ARCHITECTURE.md)
- [CPU、内存和流畅度实测](docs/PERFORMANCE.md)
- [交付和实测记录](docs/EXECUTION.md)

参考体验来自用户指定的[互动花园视频](https://xhslink.cn/o/2Iz6cf26aZO)。本项目独立实现，不是原作者发行版。当前尚未接入真实天气。
