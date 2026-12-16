# 恶魔城：血之召唤 HD

基于 Java ME《恶魔城 RPG·血之召唤》的非商业同人重制，使用 Godot 4.7.2。本项目与原权利方无关；原作设定、音乐、地图及角色版权归原权利方所有。

**下载**：[GitHub Releases](https://github.com/tviber/demon-castle/releases)

## 运行

```sh
godot --headless --path godot --import
godot --path godot
```

也可用 Godot 编辑器打开 `godot/project.godot`。WASD 或方向键移动；朝相邻人物、物件或门走一格交互；空格或回车确认，M 或 Esc 打开菜单。触屏可用虚拟摇杆。

跨设备迁移：在标题页「系统设置 → 导出存档」复制已保存的进度。将完整文本传到另一台设备，在标题页「系统设置 → 导入存档」粘贴并导入，再选「继续游戏」。若已有进度，需确认覆盖。

## 试玩与验收

```sh
scripts/playtest-human.sh
scripts/playtest-suite.sh
scripts/playtest-agent.sh --report /tmp/demon-castle-playtest.json
```

人工试玩用独立存档，F7 选房、F8 留证，默认不遇游荡怪。自动回放在固定起点后使用正式输入，不用跳房通过门锁或剧情。详见[试玩说明](docs/PLAYTEST.md)、[原作对照](docs/PORTAL_FIDELITY.md)及 [Godot 开发资料](godot/README.md)。

本仓库从 [`tviber/mygames@ae72d67`](https://github.com/tviber/mygames/commit/ae72d670269e9517108a2c539af38113f493f157) 独立出来。保留运行资源、原作事件索引和数据校验工具；不需要原仓库即可构建和运行。
