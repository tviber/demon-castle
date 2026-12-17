# 发布与导出

[下载 GitHub Release](https://github.com/tviber/demon-castle/releases)。新版桌面包采用 `.tar.xz`，在空目录中执行 `tar -xf 文件名.tar.xz`（旧版 Windows 可用 7-Zip 依次解开 xz 和 tar 两层）。Windows x86_64 版请完整解压，保持同名 EXE 和 PCK 在一起。macOS 通用版仅有临时签名，未经开发者 ID 签名及公证，Gatekeeper 可能阻止启动。Android 仅提供 arm64 Release APK，使用[固定签名](android-signing.md)，可从 v0.0.6 固定签名版或 v0.0.7 覆盖升级。临时签名包须先导出存档并确认备份可用，再卸载迁移。

## 本地导出精简 macOS ZIP

如果在 Godot 编辑器直接导出的 ZIP 约 80 MB，用[本地精简 macOS 导出脚本](BUILD_MACOS_SLIM.md)构建当前代码，默认支持 Intel 与 Apple Silicon，可显式选择更小的 Apple Silicon 单架构版。此流程不修改全局模板，也不发版。

## 发版

1. 在 `godot/project.godot` 设置 `config/version="X.Y.Z"`。导出预设留空的版本字符串会继承它。Android 另有递增的整数 `version/code`，新版本也要递增。添加 `docs/releases/vX.Y.Z.md` 作为发布说明。不要为改版本而改应用名、包名或存档目录。
2. 提交并合并到 `main`。从待发布的提交推送匹配的标签，例如 `git tag v0.0.3 && git push origin v0.0.3`；也可在 Actions → Test and release → Run workflow 选择 `main`，填写 `v0.0.3`，由工作流创建标签。也可在 `main` 提交标题中明确写 `Publish vX.Y.Z`（必须和项目版本完全一致），由工作流测试、打包并发布。
3. 在 Release 下载对应平台的安装包及 `SHA256SUMS.macos`、`SHA256SUMS.windows` 或 `SHA256SUMS.android`。例如把 macOS 安装包与清单放在同一目录，运行 `shasum -a 256 -c SHA256SUMS.macos`；Linux 可用 `sha256sum -c SHA256SUMS.android` 校验 APK。如果旧版仅提供 `SHA256SUMS`，下载它列出的所有文件，再用该文件名替换命令里的清单名。已发布的资产不覆盖；标签指向其他提交时发布失败。

PR 和普通 main 推送只跑内容、场景、人工试玩入口自检、按键回放和三套预设的导出数据检查。发版额外构建三个平台，检查 APK 签名并计算摘要。只有发布任务有仓库写权限。Android 构建另需配置长期签名密钥和证书指纹。自动检查不等于真人通关或真机测试；长流程模拟、人工巡图及验收边界见[试玩说明](PLAYTEST.md)。

## Linux 本地复现

需要 Bash、Python 3.10+、Godot 4.7.2 稳定版（可用 `GODOT` 指定路径）。完整打包另需同版本导出模板、GNU tar、xz、unzip、OpenSSL、JDK 17 和 Android SDK（Platform-Tools、Build-Tools 36.0.0）；设置 `JAVA_HOME`、`ANDROID_HOME` 并确认 Godot 编辑器的 Android 导出路径有效。

```sh
scripts/ci.sh             # 常规检查
scripts/ci.sh --release   # 从头执行检查并打包，不上传
```

本地使用已安装的模板；若为官方版本，包体会大于精简版。可直接执行 `scripts/package-release.sh windows|macos|android` 重跑单一平台打包（不含独立回归）。输出到 `dist/<标签>/`。同版本目录已存在时不会覆盖。

## 包体检查

正式打包在已导入工程的临时副本上运行，编辑器缓存和素材原件不变。地图已改成共享图块与房间布局；部分 WebP 仍可能被重复编码。`scripts/pack_webp.gd` 保留原始 WebP 数据，在同一版本的 GST2 v1 单层纹理头内替换载荷，用 Godot 解码前后逐像素比对；引擎升级或导入格式变化时需重新核验。仅标题插图尝试质量 95 的有损压缩，RGB PSNR 低于 40 dB 或尺寸变化时不采用。角色、立绘、动画与音频不转码。

构建后从桌面 PCK 启动至标题画面，并检查已签名 APK 中的实际导入资源和 WebP 原始字节。精简版另设体积门槛：Windows 31,945,162、macOS 38,481,090、Android 36,000,000 字节。Android 超过减半目标 32,146,476 字节会记录提示。

## 精简引擎与预演

正式发布与 `Slim engine preview` 复用同一套平台构建和验证。平台构建与 Linux 回归并行；Windows 只等本平台完整包作原生启动，macOS 在一台 runner 完成构建、签名、打包和原生启动。正式发布按平台核对当前提交和 SHA256 后，各自追加至同一版本，不等其他平台。手动运行预演或推送到 `dot/slim-template-preview`、`dot/v*-release-prep`、`dot/parallel-ci-arm-preview` 只打包验证；预演通过后将同一提交的三个包收集成一个 `slim-preview` 构件，不创建 Release。需要从源码构建时使用经校验的 Godot 4.7.2 源码；Windows 用 LLVM-MinGW，Android 用 NDK 29.0.14206865，macOS 用 Xcode 编译两个架构再合并。比较包体时，解开 Actions 外层 ZIP 后比较 APK 和 tar.xz，不比较外包装或单独 EXE。

- [编译参数](../scripts/build-slim-engine.sh)依据 [Godot 体积优化指南](https://docs.godotengine.org/en/latest/engine_details/development/compiling/optimizing_for_size.html)。项目只用 GLES3、2D 节点和脚本格子判定，因此停用 3D、物理、导航、XR、Vulkan 等，保留完整 GUI、GDScript、FreeType/CFF、高级文本排版、SVG、WebP、Ogg/Vorbis。保留 CJK 断行与字重，不用简化文本后端。体积优化编译不保证提速。
- [装配脚本](../scripts/stage-slim-engine.py)只将运行时放入独立的同版官方模板，随后由 Godot 正常导出、签名和校验。Android 保留配套的 C++ 运行库；macOS 应用采用 Godot 内置临时签名，不等于开发者 ID 签名或公证。所有游戏素材仍离线随包分发。
- 精简版不含 AccessKit 屏幕阅读器、ANGLE 后备渲染和 Windows WinRT 扩展。需要这些功能时可用官方模板本地构建。CI 在 Windows x64 与 macOS 上分别无界面启动最终桌面包，另查 macOS 双架构、应用签名、应用标识和版本，以及 Android 包名、版本和运行库字节。真机验收仍需在目标设备上验证中文排版与字重、半透明特效、房间切换、战斗、音乐和存读档。新增引擎模块依赖后应同步复核白名单。

## CI 耗时与缓存

- [候选运行 49563630063](https://github.com/tviber/demon-castle/actions/runs/49563630063) 中，Windows、Android 编译各约 10、6 分钟；macOS 双架构编译按顺序各约 8 分钟，编译 runner 晚约 5 分钟开始。之后串行验证和打包用 5 分钟，Windows 原生启动仍需等待它；macOS 的第二次 runner 分配等待超过 17 分钟后取消。[较早运行](https://github.com/tviber/demon-castle/actions/runs/49556961146) 双架构共约 13 分钟。排队会随时段变化，这些不是新架构的速度保证。
- [Intel 冷预演](https://github.com/tviber/demon-castle/actions/runs/49591400886) 两切片分别编译 16:16 和 13:19，约 33 分钟后通过签名与 x86_64 原生启动。该次编译比前述 Apple Silicon 样本慢，但仍只分配一次 Mac runner；单次数据不代表所有 runner 都有相同耗时。
- [v0.0.4](https://github.com/tviber/demon-castle/actions/runs/49811396440)（48b29b19）从触发到发布 25:19，Mac 排队 5:06、运行 19:33，其中编译引擎 16:28。日常发版和预演由 `scripts/pinned_runtime.py` 校验该次公开归档及引擎成员的两层 SHA256，只复用双架构 Mach-O、Windows 外置 PCK 的 EXE、Android arm64 两个库。旧 PCK、资源、签名材料和配置不进入模板。每次按当前 SHA 导出并重新验证，Windows 检查 PE 版本、Mac 重新签名及原生启动。
- [不发布预演 49845262271](https://github.com/tviber/demon-castle/actions/runs/49845262271) 从触发到预演收集完成用时 8:31；macOS 作业运行 2:15，其中不再编译引擎，另有约 6 分钟排队。双架构签名及原生启动通过。该运行没有 GitHub Release 上传，不能读作正式发布耗时。
- 归档下载失败、源码/工具版本或构建脚本变化时走精确缓存或源码编译。摘要不符则立即失败。更换基线前先让新配方完成源码构建和正式验证，再从该发布独立核对归档和运行库 SHA256，更新脚本中的固定值。工具链镜像更新本身不再要求重新编译已验证的发行二进制。
- 源码构建时保持单台 macOS runner 内两个架构逐个编译，避免超出标准 runner 的处理器和内存预算或再排队。编译、官方 Godot 导出和最终已打包应用检查复用这一台机器，不跳过原生检验。Mac 启动测试验证最终下载档内的通用二进制、临时签名、版本与资源；不等于真机游玩或公证。
- 隔离预演可选择 `xcode-27` Apple Silicon，或用 [GitHub 标准 `macos-15-intel` runner](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)验证 Intel 的 x86_64 原生启动；同一最终应用仍要检查 x86_64 与 arm64 两个切片及签名。正式发布和分支预演默认用 Apple Silicon `macos-26`，不会用 Intel 结果替代 arm64 实际启动；手动预演可以明确选择 runner。原生启动前从队列取消的作业不能证明任何架构通过。
- 仅可信 main 的推送可写运行时缓存，main 手动发版可读；PR、预演分支和标签均不用该缓存。精确键涵盖源码摘要、编译/工作流脚本、目标、runner 镜像、Python/SCons 和平台工具链；无模糊键。缓存只有运行时与校验和，包、存档、签名私钥不入缓存。即便命中，也重新导出、重新检查包并启动。
- [macOS 26 单平台演练](https://github.com/tviber/demon-castle/actions/runs/49850851853) 耗时 2:38（含排队），签名和原生启动均通过。另一次 `macos-15` 因 GitHub 未分配 runner 而取消，因此改用 `macos-26` 作为默认；两者仍可互相补跑。
- 比较耗时分别记录排队、冷/暖编译、打包验证与总时长；不能把少等一台 runner、缓存命中和编译提速混为一项。

### 独立平台发布与补跑

- 普通 PR 不发布；分支预演仍只生成 Actions 构件。正式发布在完整游戏回归通过后，Windows、Android、macOS 各自出包、验证并追加到同一版本 Release。Windows 还须通过原生启动，macOS 仍检查双架构、签名及原生启动。
- 每个平台发布自己的 `SHA256SUMS.<平台>`。无需等其他平台，不生成依赖全部平台的总清单。已上传资产不覆盖；重复上传只有字节一致才判为成功。发布标签必须解析到本次构建 SHA。
- 平台失败时，可重跑失败的 job（保留原 SHA）；若 main 仍是同一发布提交，也可手动运行「Test and release」，只选对应平台。macOS 默认 `macos-26`，Apple Silicon 排队长或 runner 镜像故障可手动选 `macos-15` 或 `xcode-27`，不重新打包其他平台；不保证 GitHub 队列时延。平台构件保留 14 天。
- 若仓库或组织启用了 Immutable Releases，已发布版本不能追加资产。此流程不会关闭该设置或覆盖文件；需要立即公开已完成平台与版本发布后不可追加这两个要求无法同时满足。
- 重新打包后字节可能不同。上传先放校验和再放包；若上传一半失败，请在原运行中选该平台发布 job 重跑，保留同批构件和同一 SHA，不能靠重新打包来覆盖。若原构件已过期又不能重现完全相同的字节，应更换版本，不动旧资产。
- 只有上传作业进入同版本队列（GitHub Actions `queue: max`），打包和验证仍并行。首个平台先创建带构建 SHA 标记的草稿，校验和与包均成功后才公开；初次上传失败时，重跑原发布 job 可以续传，不会遗留空的公开版本。
