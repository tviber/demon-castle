# 发布与导出

[下载 GitHub Release](https://github.com/tviber/demon-castle/releases)。新版桌面包采用 `.tar.xz`，在空目录中执行 `tar -xf 文件名.tar.xz`（旧版 Windows 可用 7-Zip 依次解开 xz 和 tar 两层）。Windows x86_64 版请完整解压，保持同名 EXE 和 PCK 在一起。macOS 通用版仅有临时签名，未经开发者 ID 签名及公证，Gatekeeper 可能阻止启动。Android 仅提供 arm64 Release APK，CI 每次生成临时签名，不能覆盖旧签名版本；卸载会清除应用数据。

## 本地导出精简 macOS ZIP

如果在 Godot 编辑器直接导出的 ZIP 约 80 MB，用[本地精简 macOS 导出脚本](BUILD_MACOS_SLIM.md)构建当前代码，默认支持 Intel 与 Apple Silicon，可显式选择更小的 Apple Silicon 单架构版。此流程不修改全局模板，也不发版。

## 发版

1. 在 `godot/project.godot` 设置 `config/version="X.Y.Z"`。导出预设留空的版本字符串会继承它。Android 另有递增的整数 `version/code`，新版本也要递增。添加 `docs/releases/vX.Y.Z.md` 作为发布说明。不要为改版本而改应用名、包名或存档目录。
2. 提交并合并到 `main`。从待发布的提交推送匹配的标签，例如 `git tag v0.0.3 && git push origin v0.0.3`；也可在 Actions → Test and release → Run workflow 选择 `main`，填写 `v0.0.3`，由工作流创建标签。也可在 `main` 提交标题中明确写 `Publish vX.Y.Z`（必须和项目版本完全一致），由工作流测试、打包并发布。
3. 检查 Release 的三个安装包及 `SHA256SUMS`。下载到同一目录后执行 `sha256sum -c SHA256SUMS`（macOS 用 `shasum -a 256 -c SHA256SUMS`）。已发布的版本不覆盖；标签指向其他提交时发布失败。

PR 和普通 main 推送只跑内容、场景、人工试玩入口自检、按键回放和三套预设的导出数据检查。发版额外构建三个平台，检查 APK 签名并计算摘要。只有发布任务有仓库写权限，无需设置发布密钥。自动检查不等于真人通关或真机测试；长流程模拟、人工巡图及验收边界见[试玩说明](PLAYTEST.md)。

## Linux 本地复现

需要 Bash、Python 3.10+、Godot 4.7.2 稳定版（可用 `GODOT` 指定路径）。完整打包另需同版本导出模板、GNU tar、xz、unzip、OpenSSL、JDK 17 和 Android SDK（Platform-Tools、Build-Tools 36.0.0）；设置 `JAVA_HOME`、`ANDROID_HOME` 并确认 Godot 编辑器的 Android 导出路径有效。

```sh
scripts/ci.sh             # 常规检查
scripts/ci.sh --release   # 从头执行检查并打包，不上传
```

本地使用已安装的模板；若为官方版本，包体会大于精简版。输出到 `dist/<标签>/`。同版本目录已存在时不会覆盖。

## 包体检查

正式打包在已导入工程的临时副本上运行，编辑器缓存和素材原件不变。地图已改成共享图块与房间布局；部分 WebP 仍可能被重复编码。`scripts/pack_webp.gd` 保留原始 WebP 数据，在同一版本的 GST2 v1 单层纹理头内替换载荷，用 Godot 解码前后逐像素比对；引擎升级或导入格式变化时需重新核验。仅标题插图尝试质量 95 的有损压缩，RGB PSNR 低于 40 dB 或尺寸变化时不采用。角色、立绘、动画与音频不转码。

构建后从桌面 PCK 启动至标题画面，并检查已签名 APK 中的实际导入资源和 WebP 原始字节。精简版另设体积门槛：Windows 31,945,162、macOS 38,481,090、Android 36,000,000 字节。Android 超过减半目标 32,146,476 字节会记录提示。

## 精简引擎与预演

正式发布调用 `Slim engine preview`，只发布同一次运行通过验证的 `slim-preview` 构件。手动运行该预演工作流或推送到 `dot/slim-template-preview`、`dot/v*-release-prep` 只做构建和验证，不会发版。三个编译任务使用同一份经过校验的 Godot 4.7.2 源码，Windows 使用 LLVM-MinGW，Android 使用 NDK 29.0.14206865，macOS 由 Xcode 编译 Intel 和 Apple Silicon 后合并。下载 `slim-preview` 后比较解开外层 Actions ZIP 后的 APK、两个 tar.xz 与上一版同名平台产物；不要比较 Actions 外包装或单独 EXE 的大小。

- [编译参数](../scripts/build-slim-engine.sh)依据 [Godot 体积优化指南](https://docs.godotengine.org/en/latest/engine_details/development/compiling/optimizing_for_size.html)。项目只用 GLES3、2D 节点和脚本格子判定，因此停用 3D、物理、导航、XR、Vulkan 等，保留完整 GUI、GDScript、FreeType/CFF、高级文本排版、SVG、WebP、Ogg/Vorbis。保留 CJK 断行与字重，不用简化文本后端。体积优化编译不保证提速。
- [装配脚本](../scripts/stage-slim-engine.py)只将运行时放入独立的同版官方模板，随后由 Godot 正常导出、签名和校验。Android 保留配套的 C++ 运行库；macOS 应用采用 Godot 内置临时签名，不等于开发者 ID 签名或公证。所有游戏素材仍离线随包分发。
- 精简版不含 AccessKit 屏幕阅读器、ANGLE 后备渲染和 Windows WinRT 扩展。需要这些功能时可用官方模板本地构建。CI 在 Windows x64 与 macOS 上分别无界面启动最终桌面包，另查 macOS 双架构和应用签名、Android 包名与版本和运行库字节。真机验收仍需在目标设备上验证中文排版与字重、半透明特效、房间切换、战斗、音乐和存读档。新增引擎模块依赖后应同步复核白名单。
