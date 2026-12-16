# Android 竖屏掌机模式

在标题页「系统设置」或游戏菜单「系统」打开「竖屏掌机模式」。两种模式共用同一 APK，默认仍为横屏；显示选项按设备保存，存档内容及导入/导出格式不变。

竖屏探索用下方左侧的摇杆，右侧是地图和菜单。战斗中同一位置换成 AUTO，指令排列成两列。对话沿用原组件；地图及游戏菜单不挤占操作区。不会点击地图走路或自动寻路。桌面没有这个开关。

## 验证

- `GODOT=/path/to/godot scripts/playtest-suite.sh` 包含方向切换、设置保存/读回、摇杆输入边界与旋转取消、地图、长选项、三对三站位、目标操作与 AUTO。
- 用隔离的 Godot 用户目录（Linux 可设 `XDG_DATA_HOME="$(mktemp -d)"`）并在屏幕环境中运行下列命令，可复现 390×844 的实际截图；先创建截图输出目录。
  `godot --path godot --resolution 390x844 res://tests/portrait_layout_smoke.tscn -- --screenshots=/tmp/portrait-shots`
- Android 真机仍需核对：刘海/挖孔、底部手势区、Android 的旋转限制，以及从横屏切换后恢复应用。桌面模拟不代表系统层旋转和实体触摸已验收。
