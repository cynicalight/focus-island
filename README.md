# FocusIsland

<img src="Resources/AppIcon.svg" width="128" alt="FocusIsland 图标">

macOS 刘海（顶部栏）里的“当前在做什么”提醒岛。交互和外形参考 [CodeIsland](https://github.com/wxtsky/CodeIsland)（MIT）。

- **收起时**：刘海两侧显示当前任务和当前应用 / 窗口标题。
- **展开**：默认鼠标悬停在小岛上就展开，移开自动收起；在岛内点一下会让它保持展开（方便输入），点外面或按 Esc 收起。也可以按快捷键（默认 `⌃⌥T`）或点击切换。展开后列出 Apple 提醒事项里未完成的条目，可以勾选完成、新增、把某条设为“当前任务”，上下拖动条目调整顺序（顺序只保存在本机，不会改动“提醒事项”App 里的排序；没拖过的条目按日期、优先级排在后面）。在“今天”或“已计划”范围下新增的提醒会自动设为今天到期，否则会被范围过滤掉。
- **自动识别当前活动**，两种模式：
  - **应用 + 窗口标题**：每秒读取前台应用和聚焦窗口标题（需“辅助功能”权限）。
  - **OCR**：按设定间隔截取前台窗口，用 Vision 识别中英文文字（需“屏幕录制”权限）。文字只留在内存，不写盘。
- 识别结果和提醒标题做关键词匹配（中文按 NLTokenizer 分词，英文按整词），命中的提醒会自动显示为当前任务；手动设定的“当前任务”优先。

## 安装

从 [Releases](https://github.com/cynicalight/focus-island/releases) 下载 `FocusIsland-<版本>.dmg`，打开后把 FocusIsland 拖进“应用程序”。支持 macOS 14+，Apple 芯片和 Intel 都能用。

这个 app 用的是自签名证书，没有经过 Apple 公证，所以第一次打开会被系统拦下，提示“无法验证开发者”。放行方法二选一：

- 打开“系统设置 → 隐私与安全性”，拉到底，点 FocusIsland 旁边的“仍要打开”。
- 或者在终端运行：`xattr -dr com.apple.quarantine /Applications/FocusIsland.app`

放行只需要一次。之后的版本都用同一张证书签名，覆盖安装后，已经授予的“辅助功能”和“屏幕录制”权限都会保留。

首次启动会请求“提醒事项”和“辅助功能”权限；切到 OCR 模式时请求“屏幕录制”。

## 构建运行

需要 macOS 14+、Xcode / Swift 6 工具链。

```bash
./build.sh --run      # 生成通用二进制的 build/FocusIsland.app 并启动
swift test            # 匹配逻辑的单元测试
scripts/release.sh    # 生成 build/FocusIsland-<版本>.dmg
```

`build.sh` 按以下顺序选签名证书：`SIGN_IDENTITY` 环境变量 → 钥匙串里的 `FocusIsland Release` → `Apple Development` → ad-hoc。不用 ad-hoc 是因为 macOS 按签名证书记录权限，证书不变，重新构建后就不用重新授权。

发布用的 `FocusIsland Release` 是一张自签名代码签名证书，私钥只存在维护者的登录钥匙串里。换了证书，所有用户升级后都要重新授予权限，所以 `scripts/release.sh` 找不到这张证书时会直接报错退出。

## 设置

入口：展开小岛后右上角的齿轮、菜单栏图标 →“设置…”，或再次打开 FocusIsland.app（菜单栏图标被刘海挡住时用这个）。

| 项目 | 说明 |
|---|---|
| 展开方式 | 悬停展开（默认）/ 点击展开 |
| 展开快捷键 | 点按钮后按下新组合，需含 ⌃/⌥/⌘，Esc 取消；可恢复默认 |
| 开机自动启动 | `SMAppService` 登录项，注册的是当前这个 .app 的路径 |
| 显示器 | 主屏幕（带菜单栏）或指定显示器；指定的显示器断开时暂用主屏幕 |
| 识别方式 / OCR 间隔 | 应用 + 窗口标题，或 OCR（1/2/5/10/30 秒） |
| 显示的提醒事项 | 范围：全部 / 今天（今天到期和已过期）/ 已计划（设了日期的），与“提醒事项”App 里的智能列表规则一致；再逐个开关普通列表，新建的列表默认显示 |

## 图标

`Resources/AppIcon.svg` 是源文件，改完运行 `scripts/make-icon.sh` 重新生成 `Resources/AppIcon.icns`。

## 代码结构

| 文件 | 作用 |
|---|---|
| `IslandController.swift` | 置顶无边框面板、悬停/点击/快捷键展开收起、点外部或 Esc 收起 |
| `IslandView.swift` | 收起条与展开列表 UI |
| `SettingsWindow.swift` | 设置窗口与快捷键录制 |
| `NotchShape.swift` | 刘海形状、弹簧动画、MorphText（改编自 CodeIsland） |
| `ActivityMonitor.swift` / `ScreenOCR.swift` | 前台应用、窗口标题、OCR |
| `RemindersStore.swift` | EventKit 读取 / 完成 / 新增提醒，保存拖动后的顺序 |
| `HotKey.swift` | Carbon 全局快捷键 |
| `FocusIslandCore/ActivityMatcher.swift` | 活动文本 ↔ 提醒标题匹配 |
| `FocusIslandCore/ManualOrder.swift` | 拖动排序的合并规则 |
