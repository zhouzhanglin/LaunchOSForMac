![截图](./screenshot.jpg)

# LaunchOS

把熟悉的启动台带回 Mac —— 一个可自定义的应用启动器，支持网格分页与纵向滚动两种浏览方式、拼音搜索、文件夹整理与全局快捷键。

A customizable Mac application launcher that brings back the familiar Launchpad experience, with paged grid and vertical scrolling views, pinyin search, folders, and global hotkeys.

---

## 目录 / Contents

- [功能特性 / Features](#功能特性--features)
- [安装 / Installation](#安装--installation)
- [快速开始 / Quick Start](#快速开始--quick-start)
- [使用指南 / Usage](#使用指南--usage)
- [设置 / Settings](#设置--settings)
- [常见问题 / FAQ](#常见问题--faq)
- [技术要求 / Requirements](#技术要求--requirements)

---

## 功能特性 / Features

| 中文 | English |
|---|---|
| 两种浏览模式：横向分页、纵向滚动 | Two browse modes: horizontal paging and vertical scrolling |
| 支持中文全拼、拼音首字母、英文名与别名的即时搜索 | Instant search by full pinyin, pinyin initials, English name, or alias |
| 拖拽整理排序，叠放图标创建文件夹 | Drag to rearrange; stack icons to create folders |
| 固定 F4 全局启动键与触发角 | Fixed F4 global hotkey and hot corners |
| 隐藏应用、重命名显示名称、移到废纸篓 | Hide apps, rename display names, move apps to Trash |
| 菜单栏、Dock 右键菜单、右键上下文菜单多入口 | Menu bar, Dock context menu, and right-click context menus |
| 中英文界面，随时切换 | Chinese and English UI, switchable at any time |
| 自动扫描 `/Applications`、`~/Applications`、`/System/Applications` 及自定义目录 | Auto-scans `/Applications`, `~/Applications`, `/System/Applications`, and custom folders |

---

## 安装 / Installation

### 中文

1. 从 `dist/` 目录下载 `LaunchOS-1.0.dmg`（或 `LaunchOS-1.0.zip`）。
2. 双击 DMG 并将 `LaunchOS.app` 拖入「应用程序」文件夹；若使用 ZIP，解压后同样拖入。
3. 首次打开时，如 macOS 提示「无法验证开发者」，右键点击应用选择「打开」，或在「系统设置 → 隐私与安全性」中允许。
4. 应用默认随登录不驻留；需要时常驻时，可在「设置」中保持菜单栏图标开启。

### English

1. Download `LaunchOS-1.0.dmg` (or `LaunchOS-1.0.zip`) from the `dist/` folder.
2. Open the DMG and drag `LaunchOS.app` into your Applications folder (or unzip the ZIP and do the same).
3. On first launch, if macOS says the app "can't be verified," right-click the app and choose **Open**, or allow it in **System Settings → Privacy & Security**.
4. The app does not run at login by default. Keep the menu bar icon enabled in Settings for quick access.

---

## 快速开始 / Quick Start

### 中文

- 按 **F4**，或点击菜单栏的启动台图标，即可唤起启动台。
- 输入应用名称（中英文或拼音）快速定位，按 `Esc` 退出搜索。
- 点击图标启动应用；拖动图标可调整顺序或叠放成文件夹。
- 右键点击图标或空白处，可进行重命名、隐藏、排序等操作。

### English

- Press **F4** or click the Launchpad icon in the menu bar to open Launchpad.
- Type an app name (Chinese, English, or pinyin) to find it quickly; press `Esc` to exit search.
- Click an icon to launch the app; drag icons to rearrange or stack them into a folder.
- Right-click an app or empty space for options such as rename, hide, and sorting.

---

## 使用指南 / Usage

### 唤起与退出 / Opening and Closing

| 中文 | English |
|---|---|
| 按 F4 唤起（需先在 macOS 中将 F4 设为标准功能键） | Press F4 to open (enable standard function keys in macOS first) |
| 菜单栏图标点击 | Click the menu bar icon |
| Dock 图标右键菜单 → 打开启动台 | Dock icon right-click menu → Open Launchpad |
| 触发角：鼠标移到选定屏幕角落（需在设置中开启） | Hot corner: move the pointer to the chosen screen corner (enable in Settings) |
| 按 `Esc` 或再次按快捷键关闭 | Press `Esc` or the hotkey again to close |

### 浏览与翻页 / Browsing and Paging

- **中文**：横向分页模式下，左右拖动或滚轮翻页；纵向滚动模式下上下滚动。可在「设置 → 布局」中反转滚动方向、调整每页行列数与图标间距。
- **English**: In paged mode, drag or scroll left/right to flip pages; in scrolling mode, scroll up/down. In **Settings → Layout** you can reverse the scroll direction and adjust columns, rows, and icon spacing.

### 搜索 / Search

- **中文**：支持中文全拼、拼音首字母、英文名、Bundle ID 与自定义别名，输入即筛选，结果按匹配度排序。
- **English**: Search matches full pinyin, pinyin initials, English names, bundle IDs, and custom aliases. Results are ranked by relevance as you type.

### 整理应用 / Organizing Apps

- **中文**：
  - 拖拽图标改变顺序（手动排序模式下）。
  - 把一个图标拖到另一个图标上创建文件夹；点击文件夹展开，可重命名、移出或解散。
  - 右键菜单可隐藏应用、重命名、在 Finder 中显示或移到废纸篓。
  - 被隐藏的应用可在「设置 → 应用管理」的「已隐藏」筛选中恢复。
- **English**:
  - Drag icons to reorder (in Manual sort mode).
  - Drop one icon onto another to create a folder; click a folder to expand, then rename, remove apps, or dissolve it.
  - Use the context menu to hide, rename, reveal in Finder, or move an app to Trash.
  - Hidden apps can be restored from the **Hidden** filter in **Settings → App Management**.

---

## 设置 / Settings

通过菜单栏「设置…」、Dock 右键菜单或 `⌘,` 打开设置窗口。

Open Settings from the menu bar, the Dock context menu, or `⌘,`.

| 面板 / Pane | 中文说明 | English description |
|---|---|---|
| 通用 / General | 界面语言（跟随系统 / 简体中文 / English）、记住上次页面、显示位置、自定义应用扫描目录 | Interface language (System / 简体中文 / English), remember last page, display on screen, custom app directories |
| 外观 / Appearance | 主题（跟随系统 / 浅色 / 深色）、壁纸模糊强度、是否显示应用与文件夹名称 | Theme (System / Light / Dark), wallpaper blur, show app and folder names |
| 布局 / Layout | 每页行列数、图标大小与间距、浏览模式、排序方式、反转翻页方向 | Columns and rows per page, icon size and spacing, browse and sort modes, reverse paging |
| 快捷键 / Shortcuts | F4 启动键开关、标准功能键提示、触发角设置与状态 | F4 hotkey toggle, standard function key guidance, hot corner settings and status |
| 应用管理 / App Management | 搜索筛选应用、重命名、隐藏/恢复、移到废纸篓、重新扫描 | Search and filter apps, rename, hide/unhide, move to Trash, rescan |

> **语言 / Language**：在「通用 → 界面语言」中切换，立即生效。语言选项中的「简体中文」与「English」始终以各自语言显示，不受当前界面语言影响。
>
> Switch the UI language in **General → Interface Language**; changes take effect immediately. The option names "简体中文" and "English" always appear in their own language regardless of the current UI language.

---

## 常见问题 / FAQ

**中文**

- **新安装的应用图标显示为禁止符号或通用图标？** 应用正在复制时系统会返回错误图标。LaunchOS 会等应用完整且稳定后再取图标，通常几秒内自动恢复正确；无需重启。
- **F4 无效？** 先到「系统设置 → 键盘 → 键盘快捷键 → 功能键」勾选「将 F1、F2 等键用作标准功能键」，再注销并重新登录。若仍显示冲突，请查看「设置 → 快捷键」中的「热键注册」状态。
- **找不到某个应用？** 确认它位于扫描目录中；可在「通用 → 应用来源」添加自定义目录并重新扫描。
- **误删了应用？** 应用只是移到废纸篓，可随时从废纸篓恢复。

**English**

- **A newly installed app shows a generic or prohibited icon?** The system returns a wrong icon while the app is still being copied. LaunchOS waits until the bundle is complete and stable before requesting the icon; it usually corrects itself within a few seconds with no restart needed.
- **F4 doesn't work?** In **System Settings → Keyboard → Keyboard Shortcuts → Function Keys**, enable **Use F1, F2, etc. as standard function keys**, then log out and back in. If it still shows a conflict, check **Hotkey Registration** in **Settings → Shortcuts**.
- **Can't find an app?** Make sure it is in a scanned directory. Add a custom folder under **General → App Sources** and rescan.
- **Deleted an app by accident?** Apps are only moved to Trash and can be restored from there at any time.

---

## 技术要求 / Requirements

- **中文**：macOS 27.0 或更高版本；Apple Silicon 与 Intel Mac 均支持。应用无需辅助功能权限即可使用全局快捷键与触发角。
- **English**: macOS 27.0 or later; supports both Apple Silicon and Intel Macs. No accessibility permission is required for global hotkeys or hot corners.

---

## 构建 / Building

```bash
xcodebuild -project LaunchOS.xcodeproj -scheme LaunchOS \
  -configuration Release -derivedDataPath build build
```

构建产物位于 `build/Build/Products/Release/`，发布包位于 `dist/`。

The build output is in `build/Build/Products/Release/`; release packages are in `dist/`.
