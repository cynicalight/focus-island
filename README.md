# FocusIsland

macOS 刘海（顶部栏）里的“当前在做什么”提醒岛。交互和外形参考 [CodeIsland](https://github.com/wxtsky/CodeIsland)（MIT）。

- **收起时**：刘海两侧显示当前任务和当前应用 / 窗口标题。
- **快捷键展开**（默认 `⌃⌥T`）：列出 Apple 提醒事项里所有未完成的条目，可以勾选完成、新增、把某条设为“当前任务”。
- **自动识别当前活动**，两种模式（在菜单栏图标里切换）：
  - **应用 + 窗口标题**：每秒读取前台应用和聚焦窗口标题（需“辅助功能”权限）。
  - **OCR（每秒）**：额外截取前台窗口，用 Vision 识别中英文文字（需“屏幕录制”权限）。文字只留在内存，不写盘。
- 识别结果和提醒标题做关键词匹配（中文按 NLTokenizer 分词，英文按整词），命中的提醒会自动显示为当前任务；手动设定的“当前任务”优先。

## 构建运行

需要 macOS 14+、Xcode / Swift 6 工具链。

```bash
./build.sh --run      # 生成 build/FocusIsland.app 并启动
swift test            # 匹配逻辑的单元测试
```

首次启动会请求“提醒事项”和“辅助功能”权限；切到 OCR 模式时请求“屏幕录制”。`build.sh` 会优先用钥匙串里的
`Apple Development` 证书签名，这样重新构建后不用重新授权；也可以 `SIGN_IDENTITY="…" ./build.sh` 指定，找不到时退回 ad-hoc 签名。

## 菜单栏图标

展开/收起 · 识别模式 · 设置快捷键（按下新组合，需含 ⌃/⌥/⌘） · 刷新提醒事项 · 打开“提醒事项” · 退出。

## 代码结构

| 文件 | 作用 |
|---|---|
| `IslandController.swift` | 置顶无边框面板、展开/收起、点外部或 Esc 收起 |
| `IslandView.swift` | 收起条与展开列表 UI |
| `NotchShape.swift` | 刘海形状、弹簧动画、MorphText（改编自 CodeIsland） |
| `ActivityMonitor.swift` / `ScreenOCR.swift` | 前台应用、窗口标题、OCR |
| `RemindersStore.swift` | EventKit 读取 / 完成 / 新增提醒 |
| `HotKey.swift` | Carbon 全局快捷键与录制窗口 |
| `FocusIslandCore/ActivityMatcher.swift` | 活动文本 ↔ 提醒标题匹配 |
