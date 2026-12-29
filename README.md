# MenubarCalendar — macOS 菜单栏日历

轻量的 macOS 菜单栏日历：中国节气与节假日、澳大利亚各州公共假期和学校假期，内置截图与翻译工具。

**[下载最新版](https://github.com/d680054/menubar-calendar/releases/latest/download/MenubarCalendar.dmg)** · [下载页](https://d680054.github.io/menubar-calendar/) · [English](https://d680054.github.io/menubar-calendar/en/)

<img src="docs/assets/screenshot-calendar.png" alt="菜单栏日历月视图" width="300">

## 日历

- 菜单栏显示日期，四种样式可选；点击打开月视图，可翻月、回到今天
- 中国二十四节气、法定节假日（含调休）和农历
- 澳大利亚 8 个州/领地的公共假期和 2026–2028 学校假期
- 添加自己的 HTTPS ICS 订阅，按来源开关
- 点任意日期记任务或备注
- 离线可用，定时刷新，开机自动启动（可关）

## 截图

- 框选区域或点选窗口，定时 3 / 5 / 10 秒
- 标注：形状、箭头、画笔、文字、序号、荧光笔高亮（6 色）、马赛克、实心遮盖
- 复制、保存为 jpg / png、用预览打开、钉在屏幕上
- 本机识别中文和英文文字
- 中英互译
- 滚动截图（试验中）

## 安装

1. 下载 `MenubarCalendar.dmg`，打开后把 MenubarCalendar 拖进 Applications。
2. 首次打开会提示 Apple 无法验证：点「完成」，到 **系统设置 → 隐私与安全性** 点「仍要打开」（尝试打开后约 1 小时内可用）。macOS 14 及更早版本也可以右键 App → 打开。
3. 若提示“已损坏”，在终端执行 `xattr -dr com.apple.quarantine /Applications/MenubarCalendar.app`。

系统要求：日历 macOS 13+，截图 macOS 14+，翻译 macOS 15+；Apple 芯片和 Intel 芯片用同一个安装包。第一次截图时请求「屏幕录制」权限，授权后请退出并重新打开应用。

## 快捷键

| 按键 | 作用 |
|---|---|
| ⌃⌘A | 开始截图（可在设置里修改） |
| 回车 / ⌘S | 复制 / 保存 |
| Esc | 退出当前工具；再按取消截图 |
| 1–9、0 | 矩形、椭圆、直线、箭头、画笔、马赛克、文字、序号、高亮、实心遮盖 |
| ⌘Z | 撤销 |
| O / L | 识别文字 / 翻译 |
| T / P / S | 钉图 / 用预览打开 / 滚动截图 |

## 隐私

应用自己联网只为下载日历订阅（ICS）；截图、识别的文字、译文和备注留在本机，应用不上传。
翻译用 Apple 的系统翻译在本机处理，Apple 说明它可能收集使用数据，但不包括文字内容。

## 已知限制

- 自签名、未经 Apple 公证，下载的新版本需要重新放行一次。
- Intel 版只在 Rosetta 下测试过（文字识别除外），还没有在真实 Intel Mac 上测试，文字识别和翻译可能不可用。
- 翻译的语言包可能需要下载一次。
- 滚动截图只支持向下滚动，图案背景、动画和部分复杂页面拼不好。
- 没有日程提醒和云同步。

## 数据来源

澳大利亚公共假期与学校假期来自 [simplecalendar.com.au](https://www.simplecalendar.com.au/school-term-dates/)（依据各州教育部公布信息整理，按其条款署名使用，非官方出版物）。
节气与中国节假日来自公开 ICS 源：[24-jieqi-ics](https://github.com/KaitoHH/24-jieqi-ics)、[ChinaCalendar](https://github.com/yangh9/ChinaCalendar)。

开发、构建和功能细节见 [DEVELOPMENT.md](DEVELOPMENT.md)。

## 许可证

MIT License（示例项目，无实际分发许可）
