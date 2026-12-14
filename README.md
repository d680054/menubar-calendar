# MenubarCalendar — macOS 菜单栏日历应用

一个轻量级 macOS 菜单栏日历应用，显示中国节气、中国法定节假日（含调休）和澳大利亚各州公共假期。支持自定义 ICS 订阅源，所有数据本地缓存，离线可用。

## 功能特性

- **菜单栏图标**：显示当前日期或今日节气/假期名称
- **月视图日历**：带导航按钮（上月/下月/回到今天），节假日和节气用彩色圆点标记
- **三个预设日历源**：中国节气、中国法定节假日、澳大利亚公共假期（默认 NSW，可切换州）
- **自定义 ICS 订阅**：添加任意 HTTPS ICS URL
- **侧边栏开关**：快速切换各源的显示/隐藏
- **自动刷新**：后台定时下载 ICS（每小时/每天/每周可选）
- **本地缓存**：JSON 持久化，离线可查看已加载数据
- **设置面板**：澳大利亚州选择、刷新频率、菜单栏显示模式

## 技术栈

- Swift + SwiftUI (macOS 13+)
- AppKit AppDelegate + NSStatusItem + NSPopover（完全控制菜单栏项）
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
1. 使用 SDK 26.5 编译所有 Swift 源码（已验证与 Swift 6.4.2 兼容）
2. 组装 `.app` bundle（含 Info.plist、ad-hoc 签名）
3. 输出到 `.build/MenubarCalendar.app`

### 运行应用

```bash
open .build/MenubarCalendar.app
```

应用以 accessory 模式运行（无 Dock 图标），菜单栏会出现 📅 图标。点击图标打开日历面板。

### 退出后重新启动

应用没有 Dock 图标，退出后需要手动重启：

```bash
# 方法 1：使用 open 命令
open .build/MenubarCalendar.app

# 方法 2：直接运行二进制
.build/MenubarCalendar.app/Contents/MacOS/MenubarCalendar &
```

**未来功能预留**：可添加登录项支持（`SMAppService.mainApp.register()`），让应用开机自动启动。当前 MVP 未实现此功能。

### 使用 Xcode 构建（可选）

如果你有完整 Xcode，可以创建 Swift Package 或 Xcode 项目：

1. 新建 macOS App 项目（macOS 13+ deployment target）
2. 将 `Sources/CalendarCore/` 和 `Sources/App/` 加入项目
3. 在 Target Settings 中设置 Bundle Identifier（替换 `com.example.menubar-calendar`）
4. 构建并运行

## 项目结构

```
menubar-calendar/
├── Sources/
│   ├── CalendarCore/          # 核心逻辑（解析器、缓存、管理器）
│   │   ├── ICSParser.swift    # RFC 5545 ICS 解析器
│   │   ├── CalendarSource.swift # 日历源注册表
│   │   ├── EventStore.swift   # JSON 本地缓存
│   │   ├── AppSettings.swift  # UserDefaults 设置持久化
│   │   └── CalendarManager.swift # ObservableObject 管理器
│   └── App/                   # SwiftUI UI 层
│       ├── MenubarCalendarApp.swift # @main 入口 + AppDelegate
│       ├── PopoverContentView.swift # 月视图日历 + 侧边栏
│       ├── SettingsView.swift       # 设置窗口
│       └── LocalizationHelper.swift # 本地化辅助函数
├── Resources/
│   └── Localizable.strings    # 中文字符串（可扩展为多语言）
├── scripts/
│   └── build-app.sh           # 无 Xcode 构建脚本
└── README.md
```

## App Store 发布前检查清单

### 必须完成

- [ ] **替换 Bundle Identifier**：在 `scripts/build-app.sh` 中修改 `BUNDLE_ID`（当前为 `com.example.menubar-calendar`）
- [ ] **开发者签名**：使用 Apple Developer 证书签名（非 ad-hoc）
- [ ] **App Sandbox 启用**：在 Xcode Target Settings → App Sandbox 勾选（网络客户端权限已需要）
- [ ] **隐私政策 URL**：提供隐私政策页面链接
- [ ] **应用图标**：设计 1024x1024 App Icon（当前使用 emoji 📅 作为菜单栏图标）
- [ ] **截图**：准备 macOS App Store 所需截图（至少 1 张，建议 3-5 张）
- [ ] **应用描述**：撰写中英文应用描述、关键词、分类

### 推荐完成

- [ ] **本地化**：添加英文 `Localizable.strings`（当前仅中文）
- [ ] **单元测试**：为 ICSParser 和 EventStore 编写测试用例
- [ ] **错误处理优化**：网络失败时的用户提示（当前静默记录到日志）
- [ ] **首次启动引导**：可选的 onboarding 流程介绍功能

### Pro 功能预留点

以下位置已为未来付费功能预留入口，MVP 未实现支付逻辑：

1. `CalendarSource.requiresPro` 字段 — 标记需要 Pro 权限的源
2. `AppSettings.proUnlocked` setter — 当前为空操作，后续接入 StoreKit
3. SettingsView 中的"解锁专业版"按钮 — 显示"即将推出"提示

## 已知限制（MVP）

- 仅支持 macOS 13+（未测试更早版本）
- ICS RRULE 展开上限 500 次出现（防止无限循环）
- 无农历支持（预留扩展点）
- 无提醒/通知功能
- 无多日历同步（iCloud/云端备份）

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

## 许可证

MIT License（示例项目，无实际分发许可）

## 贡献

欢迎提交 Issue 和 Pull Request。本项目为 MVP 演示，生产使用请自行评估代码质量。
