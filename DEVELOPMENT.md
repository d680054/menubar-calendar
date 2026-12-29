# MenubarCalendar 开发说明

用途和安装见 [README](README.md)。

## 技术栈

- Swift + SwiftUI (macOS 13+)；截图使用 ScreenCaptureKit 与 Vision (macOS 14+)；翻译使用系统 Translation 框架 (macOS 15+)
- AppKit AppDelegate + NSStatusItem + NSPanel（完全控制菜单栏项和弹出面板）
- 自写轻量 RFC 5545 ICS 解析器（无第三方依赖）
- 本地 JSON 缓存（`~/Library/Application Support/MenubarCalendar/`）

## 构建说明

### 前置条件

- macOS 13.0+
- Xcode Command Line Tools（无需完整 Xcode.app）
- Swift 5.9+ 或更高版本

### 快速构建

```bash
./scripts/build-app.sh
```

脚本会：
1. 使用 SDK 26.5 同时编译 arm64 和 x86_64（源码、参数和最低系统版本 13.0 相同，已验证与 Swift 6.4.2 兼容），再用 `lipo` 合并。开发时可用 `BUILD_ARCHS=arm64 ./scripts/build-app.sh` 只编译一种；发布打包始终是通用版本
2. 组装 `.app` bundle（含 Info.plist），并用本地自签名证书签名（找不到时回退到 ad-hoc）
3. 输出到 `.build/MenubarCalendar.app`

### 打包可分发 DMG（GitHub Releases，0 成本）

```bash
./scripts/package-release.sh 1.3.3
```

脚本会构建 app（带 `Resources/AppIcon.icns` 图标与版本号），并生成：

- `dist/MenubarCalendar.dmg`：内含 `MenubarCalendar.app` 和 `Applications` 快捷方式（拖入即安装），固定文件名方便下载页链接到 `/releases/latest/download/MenubarCalendar.dmg`
- `dist/MenubarCalendar.dmg.sha256`

发布到 GitHub Releases 示例：

```bash
gh release create v1.3.3 dist/MenubarCalendar.dmg dist/MenubarCalendar.dmg.sha256 \
  --title "MenubarCalendar v1.3.3" --notes "Release notes..."
```

### GitHub Pages 下载页

页面模板在 `docs/index.html`（中文）与 `docs/en/index.html`（English），共享 `docs/style.css` / `docs/page.js`，含两步安装图示、功能、FAQ 与截图资源 `docs/assets/`；右上角可切换中英文。
在仓库 **Settings → Pages → Build and deployment** 选择 `Deploy from a branch` → 分支 `main`、目录 `/docs` 即可。
页面脚本会自动从 `https://<user>.github.io/<repo>/` 推断仓库地址并生成下载链接；若使用自定义域名或根路径，请修改 `docs/index.html` 中 `<body data-repo="owner/repo">`。

### 重新生成应用图标

```bash
# 样式可选 white（默认，白底圆角）/ card（透明底日历卡片）/ blue（旧版蓝底）
swift scripts/make-icon.swift /tmp/AppIcon.iconset white
iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
```

### 运行应用

```bash
open .build/MenubarCalendar.app
```

应用以 accessory 模式运行（无 Dock 图标），菜单栏会出现日期图标。点击图标打开日历面板。

### 退出后重新启动

应用没有 Dock 图标，退出后需要手动重启：

```bash
# 方法 1：使用 open 命令
open .build/MenubarCalendar.app

# 方法 2：直接运行二进制
.build/MenubarCalendar.app/Contents/MacOS/MenubarCalendar &
```

应用默认开机自动启动（`SMAppService.mainApp`），可在设置 →「启动」关闭。

### 使用 Xcode 构建（可选）

如果你有完整 Xcode，可以创建 Swift Package 或 Xcode 项目：

1. 新建 macOS App 项目（macOS 13+ deployment target）
2. 将 `Sources/CalendarCore/` 和 `Sources/App/` 加入项目
3. 在 Target Settings 中设置 Bundle Identifier（替换 `com.example.menubar-calendar`）
4. 构建并运行

### 签名与测试

`build-app.sh` 默认用钥匙串里的自签名证书 `MenubarCalendar Local Signing` 签名，使授权在重新构建后保留；可用环境变量 `CODESIGN_IDENTITY` 指定其他证书，找不到时回退到 ad-hoc 签名并给出警告。核心逻辑测试：`./scripts/test.sh`（默认测本机架构；装有 Rosetta 的 Apple Silicon Mac 可用 `TEST_ARCH=x86_64 ./scripts/test.sh` 测 Intel 版，但 Rosetta 下系统的精确文字识别不可用，相关检查会失败）。

## 项目结构

```
menubar-calendar/
├── Sources/
│   ├── CalendarCore/          # 核心逻辑（解析器、缓存、管理器）
│   │   ├── ICSParser.swift    # RFC 5545 ICS 解析器
│   │   ├── CalendarSource.swift # 日历源注册表
│   │   ├── EventStore.swift   # JSON 本地缓存
│   │   ├── AppSettings.swift  # UserDefaults 设置持久化
│   │   ├── DayNotesStore.swift # 每日任务/备注持久化
│   │   └── CalendarManager.swift # ObservableObject 管理器
│   ├── ScreenshotCore/        # 截图的可测试逻辑（选区、标注、成品、命名、钉图、文字识别、翻译规则）
│   ├── Screenshot/            # 截图界面（覆盖层、工具栏、输出、钉图与文字窗口）
│   └── App/                   # SwiftUI UI 层
│       ├── MenubarCalendarApp.swift # @main 入口 + AppDelegate
│       ├── PopoverContentView.swift # 月视图日历 + 侧边栏
│       ├── SettingsView.swift       # 设置窗口
│       └── LocalizationHelper.swift # 本地化辅助函数
├── Resources/
│   ├── Localizable.strings    # 中文字符串（可扩展为多语言）
│   ├── AppIcon.icns           # 应用图标（由 scripts/make-icon.swift 生成）
│   └── SchoolHolidays/        # 内置的各州学校假期 ICS（由脚本生成）
├── Tests/                     # 截图、分享、翻译与应用窗口的测试（./scripts/test.sh）
├── scripts/
│   ├── test.sh                # 运行测试
│   ├── build-app.sh           # 无 Xcode 构建脚本
│   ├── make-icon.swift        # 生成 AppIcon.iconset / .icns
│   ├── package-release.sh     # 打包可分发 DMG + SHA256
│   └── school_holidays/       # 抓取、生成、验证学校假期数据（Python 3）
├── docs/
│   ├── index.html             # GitHub Pages 下载/安装引导单页模板
│   ├── en/index.html          # English 下载页
│   └── assets/                # 下载页图标与截图
├── DEVELOPMENT.md
└── README.md
```

## 截图功能细节（macOS 14+）

日历本身支持 macOS 13；截图功能需要 macOS 14 或更高版本，在 macOS 13 上菜单里没有截图项。图片、文字识别和翻译都在本机处理，应用不上传任何图片、识别结果或译文。只有第一次使用截图时才请求「屏幕录制」权限，用来读取屏幕画面；打开「完成后显示通知」时，第一次发通知前才请求通知权限。

按快捷键（默认 ⌃⌘A）或右键菜单栏图标 →「截图」。首次使用需在「系统设置 → 隐私与安全性 → 录屏与系统录音」中授权，之后重启应用。

**定时截图**（用于一按快捷键就消失的菜单、悬停效果）：右键菜单栏图标 →「定时截图」选 3、5 或 10 秒；也可在设置 →「截图」里另设一个快捷键（默认不设）和它的延时（默认 5 秒，不能与截图快捷键相同）。指针所在显示器顶部出现倒计时（不挡鼠标、不抢焦点，不会被截进去），到零时先冻结所有显示器再出现选区界面。倒计时期间再按截图或定时截图快捷键，或在菜单里选「取消定时截图」即可取消；Esc 不会被占用，以免关掉要截的菜单。睡眠、锁屏、退出应用也会取消。

**开始**：截图界面出现时整个屏幕（含菜单栏和程序坞）先均匀变暗；鼠标移动或按下后，才高亮指针下的窗口。

**选区**：拖动框选，或点击窗口单独截取该窗口（可带阴影与透明圆角），Shift+点击可选多个窗口。选区可用 8 个控制点缩放、拖动移动、方向键微调；尺寸标签上的锁可锁定比例；放大镜显示时按 C 复制颜色值。

**标注**：矩形、椭圆、直线、箭头、画笔、马赛克、实心遮盖、文字、序号、高亮；8 种颜色与粗细可调（高亮另有 6 种荧光色，见下），画好的标注可再次选中修改，可撤销重做。

**高亮**（9）：荧光笔。只给拖出的矩形上色，其余画面不变。颜色为黄（默认）、绿、蓝、粉、橙、紫，与其他工具分开记忆，没有粗细。浅色内容上按正片叠底（白色变成该颜色，黑色仍是黑色）；深色内容上正片叠底看不出来，改为把每个通道提亮到该颜色的深色调。每个高亮按它下面图像的亮度中位数整体决定一次（不足 24pt 的方向连同周围一起看），移动或缩放后重新决定；明暗混合的区域随多数一方：按浅色处理时深色部分保持深色，按深色处理时浅色部分基本不变。叠放顺序在原图和马赛克之上、实心遮盖和其他标注之下；重叠时后画的覆盖先画的，同色重叠不会变深。最细可到 2pt（宽至少 3pt）；按住 Shift 沿用上一个高亮的高度。文字识别和翻译读取的是没有上色的图像。

**实心遮盖**（0）：用来彻底挡住密码、卡号等。完全不透明的直角矩形，边缘向外扩到整像素，颜色默认黑色（与其他工具分开记忆），没有粗细。它盖在原图、马赛克和高亮之上，与其他标注按绘制顺序叠放。复制、保存、钉图、预览、文字识别等所有输出里都不含被盖住的内容。马赛克只是模糊处理，需要保密时请用实心遮盖。

工具栏按钮、图钉和比例锁在指针停留约 0.3 秒后显示名称和快捷键（应用自己绘制，不会被截进图里）。

**完成**：

- 复制或保存：jpg/png、窗口阴影、选区边距、透明背景和保存位置可设置；文件名固定为 `Screenshot_日期_时间`（如 `Screenshot_2026-12-28_21-47-06.jpg`），重名时加 `-2`，不会覆盖已有文件；完成后可播放声音、震动反馈和发送通知。
- 分享（工具栏按钮，无快捷键）：系统的分享菜单（`NSSharingServicePicker`）。分享的文件与「保存」写出的完全相同，放在应用的临时文件夹（与预览共用，超过一天的在下次启动时删除），不进保存文件夹，也不进剪贴板。菜单打开时截图界面不接收按键和鼠标，覆盖层暂时降到菜单层级以下；取消菜单回到原状，选定服务后结束截图。分享失败时询问是否保存。
- 钉图（T，或选区右上角的图钉）：图片按原位置、原大小浮在其他窗口之上，出现在所有桌面和全屏应用上。拖动移动，滚轮或双指缩放（25%–400%），双击、Esc（钉图获得焦点时）或 ⌘W 关闭，⌘C 复制、⌘S 保存，右键菜单可复制、保存、缩放、关闭或全部关闭。菜单栏图标右键菜单里也有「关闭所有钉图」。退出应用后钉图不保留。
- 文字识别（O）：用系统 Vision 在本机识别简体中文、繁体中文和英文，不联网。识别结果显示在一个可编辑的窗口里，点「复制」才写入剪贴板。打过马赛克或实心遮盖的内容不会被识别出来。
- 翻译（L，或文字识别窗口里的「翻译」按钮，长图也可以）：需要 macOS 15 或更高版本。窗口顶部选「译成英文」或「译成中文」，下面是原文和译文，两边都能选中，各有「复制」按钮，点了才写入剪贴板。打开窗口即自动翻译：主要是中文时译成英文，否则译成简体中文；点另一个方向立即重译，手动选的方向只对当前内容有效。改动原文后约 0.8 秒自动重新翻译（输入法组字时不会触发）。识别时折断的行会按位置合并成段落，聊天消息、列表项和标题分开；链接、数字、代码和已经是目标语言的部分尽量保持原样。打过马赛克或实心遮盖的内容不会进入翻译。
  - 使用 Apple 的系统翻译（Translation 框架），只在本机处理，不使用任何在线翻译服务。Apple 说明它可能收集应用标识和原文、译文的语言种类等使用与性能数据，但不包括内容。
  - 语言没装时窗口里会说明，点「下载语言…」后由系统询问是否下载。
  - Intel Mac：框架包含 Intel 版本，但 Apple 没有说明是否支持，应用在运行时检查，不支持时会直接告诉你；其他功能不受影响。
- 滚动截图（S，试验中）：选好区域后按 S（或工具栏按钮），画面恢复实时，用触控板或滚轮在下面的应用里慢慢向下滚动，旁边的小条显示预览和高度。应用按前后画面的重叠部分拼接；聊天页面、代码编辑器这类带固定顶栏、底栏或侧栏的界面也可以截取，顶栏和底栏各保留一份。回车或「完成」结束（会多等约 0.5 秒收尾），Esc 或「取消」放弃（期间这两个键不会传给其他应用）。提示跟不上时请往回滚一点，或者只框选会滚动的部分重新截取。已有标注时不可用。
  - 结束后在同一显示器上出现结果面板：缩略图（可滚动）、像素尺寸，以及复制、保存、分享、预览、识别文字、丢弃。只有点「复制」才会改动剪贴板；复制和保存成功后面板关闭，分享、预览和识别文字后面板保留。「丢弃」直接关闭；按 Esc 或关闭窗口时，如果还没复制、保存、分享成功或打开过，会先询问。面板有焦点时可用 ⌘C、⌘S、P、O、Esc；关闭后焦点回到原来的应用。
  - 面板开着时可以照常截图；开始新的滚动截图会按同样的规则询问后替换它。退出应用即丢弃。
  - 长图的文字分块识别，窗口里显示进度，关闭窗口即取消；应用更新后第一次识别可能要等半分钟左右。
  - PNG 超过 200 MB 时不复制到剪贴板，请改用保存；某种格式生成失败时可改存另一种。长图不能钉图、标注或加边距和阴影。
  - 只支持向下滚动，向上滚动不会补充内容。
  - 带图案或图片的背景无法拼接。
  - 滚出画面后才加载完的图片会留下灰色占位；在顶部只出现一瞬间的图片可能留下灰条；没有预留位置的图片在画面顶部附近加载时，拼接会暂停。
  - 固定的侧栏、代码缩略图等会在新增的部分里重复出现，可见的滚动条滑块也可能在右侧边缘重复。
  - 视频、动画、完全相同的重复行和超过一屏的空白无法可靠拼接。
  - 长度达到上限（65500 像素高或共 1 亿像素）时自动停止，并在结果面板里说明。长图占用内存较多（上限时约 400–600 MB），关闭面板后释放。
- 用预览打开（P）：按与保存相同的格式和文件名写入应用的临时文件夹，再用「预览」打开；超过一天的临时文件在下次启动时删除。

钉图、文字识别、翻译和预览完成后只播放声音和震动，不发通知。

**快捷键**（截图界面中）：

| 按键 | 作用 |
|---|---|
| Esc | 退出当前工具或文字编辑；再按取消截图 |
| 回车 / 空格 | 复制 |
| ⌘S | 保存 |
| T / O / P | 钉图 / 文字识别 / 用预览打开 |
| L | 翻译 |
| S | 滚动截图 |
| 1–9 | 矩形、椭圆、直线、箭头、画笔、马赛克、文字、序号、高亮 |
| 0 | 实心遮盖 |
| ` | 选择工具 |
| ⌘Z / ⇧⌘Z | 撤销 / 重做 |
| Delete | 删除选中的标注 |
| 方向键（⇧ 为 10pt） | 微调选区或选中的标注 |
| Shift（绘制时） | 正方形、正圆、固定角度 |
| F / R | 整屏 / 恢复上次区域 |
| C | 复制放大镜下的颜色值 |
| Option（完成时） | 临时切换边距或窗口阴影 |

快捷键在设置 →「截图」中修改或清除。默认的 ⌃⌘A 在一些聊天、截图类应用里也是截图键，如有冲突请在这里换一个。

日历里日期的悬停提示按行左对齐。设置窗口挂上 SwiftUI 视图后要显式 `setContentSize`：否则窗口宽度为零，macOS 15 上什么也看不到。

## 本地数据

- 日历缓存与滚动截图记录：`~/Library/Application Support/MenubarCalendar/`
- 设置与每日备注（`calendar.dayNotes`）：应用的偏好设置（`com.example.menubar-calendar`）
- ICS RRULE 展开上限 500 次出现（防止无限循环）

## 学校假期数据（simplecalendar.com.au）

设置 →「公共假期与学校假期」里新增「澳大利亚学校假期」开关，州/领地与公共假期共用同一个
选择器（默认跟随设置里选中的州）。数据是随 app 打包的离线 ICS（`Resources/SchoolHolidays/
<state>.ics`），不依赖网络；打开开关或启动 app 时直接从 bundle 读取。

- **假期定义**：每个假期从学期结束的次日开始，到下一学期开学前一天结束（包含周末与
  pupil-free / staff development days），与 simplecalendar.com.au 展示的一致。NSW 使用
  Eastern Division 日期（Western Division 第一学期晚一周开学）。官方「School holidays」
  表格通常只列纯假期日，不含 dev days，所以本数据的天数会比官方表略长，但能完整标出学生
  不上学的日期。
- **覆盖范围**：8 个州/领地，2025 年 12 月 – 2028 年 12 月（含两端暑假），每州 13 个假期。
  例外：塔州（TAS）官方尚未公布 2028 年学期日期，且 2027 年底暑假结束日仍为 TBC，
  因此 TAS 目前只有 8 个假期（到 2027 年 10 月 Spring）。
- **署名与许可**：数据来自 [simplecalendar.com.au](https://www.simplecalendar.com.au/school-term-dates/)，
  依据各州教育部公布信息整理；按其条款（允许个人与商业再利用）使用，需署名且不得暗示
  官方背书。生成 ICS 的 `X-WR-CALDESC` / `DESCRIPTION` 与设置页均已包含来源说明；
  上架 App Store 时必须保留。

### 每年更新数据

新学年日期公布后（通常在上一学年期间）在仓库根目录执行：

```bash
cd scripts/school_holidays
# 1. 抓取 8 州 2026–2028 页面（串行、请求间隔 ≥1 秒；默认年份可在脚本里调整）
python3 scrape.py
# 2. 由 data.json 重新生成 Resources/SchoolHolidays/*.ics（确定性输出，UID 稳定）
python3 generate_ics.py
# 3. 校验数据与 ICS（锚点、无重叠、DTEND 排他语义）
python3 verify.py
# 4. 重新打包 app（会把 ICS 复制进 Contents/Resources/SchoolHolidays/）
../../scripts/build-app.sh
```

脚本缺失/待定数据会明确报在 `data.json` 的 `gaps` / `pending` 字段与终端输出里，不会静默跳过。
如网站改版，`scrape.py` 的 `parse_timeline` 需要同步调整（它解析页面里服务器渲染的
「Terms and holidays」时间线；注意内嵌的 flight payload 里 `schoolBreaks` 缺 Spring 假期，
不能只用它）。

## App Store 发布前检查清单

### 必须完成

- [ ] **替换 Bundle Identifier**：在 `scripts/build-app.sh` 中修改 `BUNDLE_ID`（当前为 `com.example.menubar-calendar`）
- [ ] **开发者签名**：使用 Apple Developer 证书签名并公证（目前是本地自签名证书，未公证）
- [ ] **App Sandbox 启用**：在 Xcode Target Settings → App Sandbox 勾选（网络客户端权限已需要）
- [ ] **隐私政策 URL**：提供隐私政策页面链接
- [ ] **保留学校假期数据署名**：设置页与 ICS 中 simplecalendar.com.au 的来源说明（商业再利用条款要求）
- [ ] **应用图标**：确认 1024x1024 App Icon（现有 `Resources/AppIcon.icns`）
- [ ] **截图**：准备 macOS App Store 所需截图（至少 1 张，建议 3-5 张）
- [ ] **应用描述**：撰写中英文应用描述、关键词、分类

### 推荐完成

- [ ] **单元测试**：为 ICSParser 和 EventStore 编写测试用例
- [ ] **错误处理优化**：网络失败时的用户提示（当前静默记录到日志）
- [ ] **首次启动引导**：可选的 onboarding 流程介绍功能

### Pro 功能预留点

以下位置已为未来付费功能预留入口，MVP 未实现支付逻辑：

1. `CalendarSource.requiresPro` 字段 — 标记需要 Pro 权限的源
2. `AppSettings.proUnlocked` setter — 当前为空操作，后续接入 StoreKit
3. SettingsView 中的"解锁专业版"按钮 — 显示"即将推出"提示

## 故障排除

### 构建失败："SDK not found"

确保已安装 Command Line Tools：
```bash
xcode-select --install
```

如果 SDK 路径不同，编辑 `scripts/build-app.sh` 中的 `SDK_PATH`。

### 应用无法启动

检查 macOS 版本是否 >= 13.0：
```bash
sw_vers -productVersion
```

查看崩溃日志：
```bash
log show --predicate 'process == "MenubarCalendar"' --last 5m
```

### 日历数据不显示

1. 检查网络连接（所有 ICS 源需要 HTTPS）
2. 打开"设置"窗口，点击刷新按钮手动触发下载
3. 查看缓存文件是否存在：`~/Library/Application Support/MenubarCalendar/calendar-cache.json`

## 贡献

欢迎提交 Issue 和 Pull Request。本项目为 MVP 演示，生产使用请自行评估代码质量。
