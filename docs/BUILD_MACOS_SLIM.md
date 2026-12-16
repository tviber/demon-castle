# 本地导出精简 macOS 游戏

在仓库目录运行，默认输出同名的 `dist/macos/BloodSummonHD.zip`，同时支持 Apple Silicon 和 Intel：

```bash
GODOT="/Applications/Godot.app/Contents/MacOS/Godot" bash scripts/export-macos-slim.sh
```

只装到自己的 M 系列 Mac，可以显式去掉 Intel 运行时：

```bash
GODOT="/Applications/Godot.app/Contents/MacOS/Godot" bash scripts/export-macos-slim.sh --apple-silicon
```

默认输出 `dist/macos/BloodSummonHD-arm64.zip`。这个包不能在 Intel Mac 上运行，不代替正式发布用的通用包。两个命令都可在参数末尾传 `仓库路径 输出路径.zip`。

**第一次准备**：使用 [Godot 4.7.2 正式版](https://github.com/godotengine/godot/releases/tag/4.7.2-stable)，在编辑器的「管理导出模板」里安装 4.7.2 的官方模板。系统需要 Python 3.9+、Apple Command Line Tools（`xcode-select --install`）、curl 和 unzip。玩游戏的那台 Mac 不需要安装 Godot。

脚本从 [v0.0.3 正式发布](https://github.com/tviber/demon-castle/releases/tag/v0.0.3) 下载并按固定 SHA-256 校验精简运行时，只替换官方 macOS 模板中的 release 可执行文件。然后用**当前 checkout**重新导出游戏资源，不复制旧版 PCK，不改全局模板、源码、现有存档或 GitHub Release，也不需要重编 Godot。模板或缓存文件可指定：

```bash
STOCK_MACOS_TEMPLATE=/path/to/macos.zip \
SLIM_MACOS_RELEASE=/path/to/BloodSummonHD-v0.0.3-macos-universal.tar.xz \
GODOT="/Applications/Godot.app/Contents/MacOS/Godot" \
bash scripts/export-macos-slim.sh
```

在 Mac 上，导出脚本会检查架构、用 Apple `codesign` 验证签名、运行打包后的游戏直到标题画面，再写出 ZIP。仍是临时自签名（ad-hoc），**没有 Developer ID 和 Apple 公证**，并不保证通过其他设备的 Gatekeeper。要向他人公开分发，应走 Developer ID 签名与 notarization。最低版本声明仍为 Intel macOS 10.13 和 Apple Silicon macOS 11，不等同相应旧系统实机验证。

如果以后升级引擎版本或引入精简模板裁掉的模块，不能继续沿用旧二进制：用 `scripts/build-slim-engine.sh macos /绝对/输出目录` 从对应官方源码重建模板并走现有 CI 原生验收。日常本地导出无需这一步。

## 实测示例

本次高清候选使用相同 Godot 4.7.2 和游戏内容，按十进制 MB 报告：

| 运行时 | 下载 ZIP | 解包 .app 文件合计 | 引擎可执行文件 |
| --- | ---: | ---: | ---: |
| 官方模板，通用 | 80.2 MB | 193.3 MB | 171.0 MB |
| 精简模板，通用 | 40.4 MB | 75.1 MB | 52.7 MB |
| 精简模板，仅 Apple Silicon | 29.3 MB | 47.8 MB | 25.4 MB |

两份通用包的 PCK 完全相同（约 21.8 MB）。云端验证了架构、Mach-O 签名数据和包括 PCK 在内的签名资源，未运行新版 macOS 游戏。上方脚本在 Mac 上会做原生验签与启动；这不等于跨机器公证验收。ZIP 指标会随编译机、归档工具及提交微调。
