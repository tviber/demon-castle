# 发布与导出

[下载 GitHub Release](https://github.com/tviber/demon-castle/releases)。Windows x86_64 版请完整解压，保持同名 EXE 和 PCK 在一起。macOS 通用版未签名、未公证。Android 仅提供 arm64 调试 APK，使用临时密钥签名，不能保证覆盖安装；卸载会清除应用数据。

## 发版

1. 在 `godot/project.godot` 设置 `config/version="X.Y.Z"`。导出预设留空的版本字符串会继承它。Android 另有递增的整数 `version/code`，新版本也要递增。不要为改版本而改应用名、包名或存档目录。
2. 提交并合并到 `main`。从待发布的提交推送匹配的标签，例如 `git tag v0.0.1 && git push origin v0.0.1`；也可在 Actions → Test and release → Run workflow 选择 `main`，填写 `v0.0.1`，由工作流创建标签。首发另允许版本为 `0.0.1` 时，以标题恰为 `Publish v0.0.1` 的 main 提交触发。
3. 检查 Release 的三个安装包及 `SHA256SUMS`。下载到同一目录后执行 `sha256sum -c SHA256SUMS`（macOS 用 `shasum -a 256 -c SHA256SUMS`）。已发布的版本不覆盖；标签指向其他提交时发布失败。

PR 和普通 main 推送只跑内容、场景、人工试玩入口自检、按键回放和三套预设的导出数据检查。发版额外构建三个平台，检查 APK 签名并计算摘要。只有发布任务有仓库写权限，无需设置发布密钥。自动检查不等于真人通关或真机测试；长流程模拟、人工巡图及验收边界见[试玩说明](PLAYTEST.md)。

## Linux 本地复现

需要 Bash、Python 3.10+、Godot 4.7.2 稳定版（可用 `GODOT` 指定路径）。完整打包另需同版本导出模板、zip/unzip、JDK 17 和 Android SDK（Platform-Tools、Build-Tools 36.0.0）；设置 `JAVA_HOME`、`ANDROID_HOME` 并确认 Godot 编辑器的 Android 导出路径有效。

```sh
scripts/ci.sh             # 常规检查
scripts/ci.sh --release   # 从头执行检查并打包，不上传
```

输出到 `dist/<标签>/`。同版本目录已存在时不会覆盖。
