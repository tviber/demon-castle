# 内容索引与校验

原作提取结果统一保存在 `reference/scene-events.json`，包含地图号、场景态、事件命令和原始坐标。正常运行或构建不需要原作 JAR。需要重新提取时，用 `scripts/extract_scene_events.py` 读取本地的 `original/`（不提交）。

当前运行库有 67 个房间，66 个可在几何图上从入口遍历；一个原作历史房间本来就没有入口。不要将不同场景态重复计算成物理房间。装备、敌人、遭遇及服务的现行数量以数据与校验结果为准：

```sh
python3 scripts/validate_game_content.py --strict
python3 scripts/validate_original_portals.py
scripts/playtest-suite.sh
```

静态校验能验证引用、门路径和生成数据的一致性，不能证明每个场景与原作逐像素相同或完整自然通关。门和房间的已知差异见[原作对照](../../docs/PORTAL_FIDELITY.md)。
