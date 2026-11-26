# ClaudeReader

**English** | [简体中文](#简体中文)

A native macOS reader for [Claude Docs](https://claude.ai). It opens a doc's share link in a WebKit view, so the page keeps claude.ai's own layout and sections, and adds a translation sidebar: select English text and get the full sentence with a free, offline Chinese translation.

> Status: Phase 1 (MVP). Document list, reading-position memory and Eudic integration are planned for later phases.

## Features (Phase 1)

- Paste a Claude Doc link (`https://claude.ai/artifact/…`) and read the original page.
- Select text: the selection is expanded to whole sentences (`NLTokenizer`) and translated English → Simplified Chinese with Apple's on-device [Translation](https://developer.apple.com/documentation/translation) framework. Results are cached.
- Select a single word: also shows the definition from the system dictionary (Dictionary.app).
- Persistent claude.ai login (log in once; cookies are kept). Log in / log out from the toolbar.
- English and Simplified Chinese interface (Settings → Language), dark mode.

The app never changes the page's content or styles. An injected script, running in its own isolated JavaScript world, only reads the current selection.

## Requirements

- macOS 26.0 or later (uses `TranslationSession(installedSource:target:)`)
- Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Build and run

```bash
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ClaudeReader -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/ClaudeReader.app
```

Run the tests:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ClaudeReader -derivedDataPath build test
```

Or open `ClaudeReader.xcodeproj` in Xcode after `xcodegen generate` and press ⌘R.

For development, `ClaudeReader -openURL <link>` opens a link at launch.

## First run

1. **Log in**: toolbar → account menu → *Log in to claude.ai*. Google sign-in is often blocked inside embedded web views; use **Continue with email** and enter the verification code instead.
2. **Translation language pack**: the sidebar asks you to download the English → Chinese (Simplified) pack once. macOS shows its own download sheet; afterwards translation works offline with no prompts.
3. **Dictionary definitions** come from the first enabled dictionary in Dictionary.app. For English → Chinese definitions, open Dictionary.app → Settings and enable (and drag to the top) *Simplified Chinese–English*.

## Project layout

| Path | Purpose |
|---|---|
| `project.yml` | XcodeGen project spec |
| `ClaudeReader/Web/` | WKWebView wrapper, injected `selection.js`, script message bridge |
| `ClaudeReader/Services/` | Sentence extraction, translation (+ cache), dictionary lookup |
| `ClaudeReader/Views/` | SwiftUI views: main layout, translation panel, settings |
| `ClaudeReader/Resources/*.lproj` | English and Simplified Chinese strings |

## License

Not yet chosen.

---

## 简体中文

[English](#claudereader) | **简体中文**

ClaudeReader 是一个 macOS 原生的 [Claude Docs](https://claude.ai) 阅读器。它用 WebKit 直接打开 doc 的分享链接，完整保留 claude.ai 原生的排版和章节划分，并在右侧提供翻译侧边栏：选中英文，即可看到完整句子和免费、离线的中文翻译。

> 当前状态：第 1 阶段（MVP）。文档列表、阅读位置记忆和欧路词典集成将在后续阶段加入。

## 功能（第 1 阶段）

- 粘贴 Claude Doc 链接（`https://claude.ai/artifact/…`），阅读原页面。
- 划词翻译：用 `NLTokenizer` 把选区扩展为完整句子，再用苹果设备端 [Translation](https://developer.apple.com/documentation/translation) 框架翻译为简体中文，结果会缓存。
- 只选中一个单词时，额外显示系统词典（“词典” App）的释义。
- 持久化的 claude.ai 登录状态（登录一次即可）。可在工具栏登录/退出。
- 中英文界面（设置 → 语言），支持深色模式。

应用不会修改页面内容和样式。注入的脚本运行在独立的 JavaScript 环境中，只读取当前选区。

## 系统要求

- macOS 26.0 或更高（使用了 `TranslationSession(installedSource:target:)`）
- Xcode 26 或更高，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

## 编译与运行

```bash
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ClaudeReader -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/ClaudeReader.app
```

运行测试：

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ClaudeReader -derivedDataPath build test
```

也可以在 `xcodegen generate` 之后用 Xcode 打开 `ClaudeReader.xcodeproj`，按 ⌘R 运行。

开发调试时，可用 `ClaudeReader -openURL <链接>` 在启动时直接打开链接。

## 首次使用

1. **登录**：工具栏 → 账户菜单 → *登录 claude.ai*。内嵌网页中的 Google 登录通常会被拦截，请改用 **Continue with email（邮箱验证码登录）**。
2. **翻译语言包**：侧边栏会提示下载一次“英语 → 简体中文”语言包。macOS 会弹出系统下载窗口，之后翻译完全离线，不再弹窗。
3. **词典释义**来自“词典” App 中排在最前面的已启用词典。如需英汉释义，请打开“词典” App → 设置，勾选“简体中文-英文”并拖到最上面。

## 项目结构

| 路径 | 用途 |
|---|---|
| `project.yml` | XcodeGen 项目配置 |
| `ClaudeReader/Web/` | WKWebView 封装、注入脚本 `selection.js`、消息桥接 |
| `ClaudeReader/Services/` | 句子提取、翻译（含缓存）、词典查询 |
| `ClaudeReader/Views/` | SwiftUI 界面：主布局、翻译面板、设置 |
| `ClaudeReader/Resources/*.lproj` | 英文和简体中文字符串 |

## 许可证

尚未确定。
