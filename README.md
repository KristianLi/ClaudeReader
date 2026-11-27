# ClaudeReader

**English** | [简体中文](#简体中文)

A native macOS reader for [Claude Docs](https://claude.ai). It opens a doc's share link in a WebKit view, so the page keeps claude.ai's own layout and sections, and adds a translation sidebar: select English text and get the full sentence with a free, offline Chinese translation.

> Status: Phase 3. Eudic extension support is experimental.

## Features

- Paste a Claude Doc link (`https://claude.ai/artifact/…`) and read the original page.
- **Library**: docs you open are kept in the sidebar. Drag to reorder; right-click to rename, copy the link, open in the browser or delete. Add many links at once (**+ → Add Links…**), or try the experimental **Import from claude.ai…**, which reads your Artifacts page using the in-app login.
- **Reading position**: each doc reopens where you left off, and the last doc reopens at launch.
- **Saved words**: click **Save** (⌘S) in the translation panel to pin the current word or sentence, with its translation and definition, to the open doc. **Saved in this doc** lists them; click one to expand, or use *Find in Document* to jump back to it. Nothing is written to the doc.
- **Local Markdown files** (⌘O, **+ → Open Markdown File…**, or drag onto the sidebar): rendered in the same reader with a **Contents** popover built from the headings. Translation, saving and reading position work as for Claude Docs. Files are read in place; to show relative images, right-click → *Allow Images from Folder…*.
- **Eudic browser extension (experimental)**: if Eudic is installed, the reader runs the Safari extension bundled with it, so Eudic's own translation (engines, AI context translation, paragraph translation, highlighting) works inside docs. Log in once via **Account → Log in to Eudic**; the Eudic toolbar button opens its panel. Turn it off in Settings → Eudic.
- **Open in Eudic**: for a single word, opens it in the Eudic app (main window or the small LightPeek popup, set in Settings).
- Select text: the selection is expanded to whole sentences (`NLTokenizer`) and translated English → Simplified Chinese with Apple's on-device [Translation](https://developer.apple.com/documentation/translation) framework. Results are cached.
- Select a single word: also shows the definition from the system dictionary (Dictionary.app).
- Persistent claude.ai login (log in once; cookies are kept). Log in / log out from the toolbar.
- English and Simplified Chinese interface (Settings → Language), dark mode.

ClaudeReader's own script never changes the page's content or styles: it runs in an isolated JavaScript world and only reads the selection and scroll position. (When the Eudic extension is on, Eudic adds its own overlays to the page.)

### Known limitations of the Eudic extension

- The extension was built to get your login from the Eudic app (Safari native messaging). ClaudeReader answers those requests itself: log in via **Account → Log in to Eudic**, and it passes the Eudic website session and login state to the extension. The login button inside Eudic's own panel does not work in ClaudeReader.
- Other features that need the Eudic desktop app are unavailable.
- It depends on Eudic's extension bundle and may stop working after an Eudic update.
- It must be enabled per Mac (it is loaded from `/Applications/Eudic.app`); it is not bundled with ClaudeReader.
- It runs on web pages (Claude Docs) only, not on local Markdown pages; there its popup says the page doesn't allow extensions. ClaudeReader's own translation panel works on both.

## Requirements

- macOS 26.0 or later (uses `TranslationSession(installedSource:target:)`)
- Xcode 26 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Swift packages (fetched by Xcode): [swift-markdown](https://github.com/swiftlang/swift-markdown) (Apache-2.0)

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

For development: `-openURL <link>` or `-openMarkdown <path>` opens it at launch, and `-useTemporaryLibrary YES` uses a throwaway library.

## Where data is stored

Everything stays on this Mac, in the app's sandbox container:

- `~/Library/Containers/dev.claudereader.ClaudeReader/Data/Library/Application Support/ClaudeReader/library.json`: docs, saved words, reading positions
- `…/ClaudeReader/translation-cache.json`: translation cache
- Local Markdown files stay where they are; the library stores security-scoped bookmarks to them
- claude.ai login cookies: in the app's WebKit data store

## First run

1. **Log in**: toolbar → account menu → *Log in to claude.ai*. Google sign-in is often blocked inside embedded web views; use **Continue with email** and enter the verification code instead.
2. **Translation language pack**: the sidebar asks you to download the English → Chinese (Simplified) pack once. macOS shows its own download sheet; afterwards translation works offline with no prompts.
3. **Dictionary definitions** come from the first enabled dictionary in Dictionary.app. For English → Chinese definitions, open Dictionary.app → Settings and enable (and drag to the top) *Simplified Chinese–English*.

## Project layout

| Path | Purpose |
|---|---|
| `project.yml` | XcodeGen project spec |
| `ClaudeReader/Web/` | WKWebView wrapper, injected `selection.js`, message bridge, Eudic extension host, `reader-md:` scheme for Markdown |
| `ClaudeReader/Library/` | Doc library and saved words (JSON), link parsing, claude.ai importer |
| `ClaudeReader/Services/` | Sentence extraction, translation (+ cache), dictionary lookup |
| `ClaudeReader/Views/` | SwiftUI views: main layout, sidebar, translation panel, saved list, sheets, settings |
| `ClaudeReader/Resources/*.lproj` | English and Simplified Chinese strings |

## License

Not yet chosen.

---

## 简体中文

[English](#claudereader) | **简体中文**

ClaudeReader 是一个 macOS 原生的 [Claude Docs](https://claude.ai) 阅读器。它用 WebKit 直接打开 doc 的分享链接，完整保留 claude.ai 原生的排版和章节划分，并在右侧提供翻译侧边栏：选中英文，即可看到完整句子和免费、离线的中文翻译。

> 当前状态：第 3 阶段。欧路插件支持属于实验性功能。

## 功能

- 粘贴 Claude Doc 链接（`https://claude.ai/artifact/…`），阅读原页面。
- **文档库**：打开过的文档保存在左侧栏。可拖动排序；右键可重命名、复制链接、在浏览器中打开或删除。可一次添加多条链接（**+ → 添加链接…**），也可试用实验性的 **从 claude.ai 导入…**，它借助应用内的登录状态读取你的 Artifact 页面。
- **阅读位置**：每篇文档都会回到上次读到的位置，启动时自动打开上次的文档。
- **收藏单词**：在翻译面板点 **收藏**（⌘S），把当前单词或句子连同翻译和释义保存到当前文档下。“本文档收藏”中列出所有收藏，点击可展开，或用“在文档中定位”跳回原文。不会修改文档本身。
- **本地 Markdown 文件**（⌘O、**+ → 打开 Markdown 文件…**，或拖到侧边栏）：在同一个阅读器中渲染，并根据标题生成 **目录**。翻译、收藏、阅读位置与 Claude Doc 一致。文件留在原处读取；如需显示相对路径的图片，右键 →“允许显示文件夹中的图片…”。
- **欧路浏览器插件（实验性）**：如果装了欧路，阅读器会运行欧路自带的 Safari 插件，让欧路自己的翻译（多引擎、AI 上下文翻译、段落翻译、高亮）在文档中可用。通过 **账户 → 登录欧路** 登录一次；工具栏的欧路按钮可打开它的面板。可在设置 → 欧路 中关闭。
- **在欧路中查看**：选中单个单词时，可在欧路 App 中打开（主窗口或 LightPeek 小窗口，可在设置中选择）。
- 划词翻译：用 `NLTokenizer` 把选区扩展为完整句子，再用苹果设备端 [Translation](https://developer.apple.com/documentation/translation) 框架翻译为简体中文，结果会缓存。
- 只选中一个单词时，额外显示系统词典（“词典” App）的释义。
- 持久化的 claude.ai 登录状态（登录一次即可）。可在工具栏登录/退出。
- 中英文界面（设置 → 语言），支持深色模式。

ClaudeReader 自己的脚本不会修改页面内容和样式：它运行在独立的 JavaScript 环境中，只读取选区和滚动位置。（开启欧路插件时，欧路会在页面上添加自己的浮层。）

### 欧路插件的已知限制

- 这个插件本来通过 Safari 原生消息从欧路 App 获取登录状态。ClaudeReader 会自己回应这些请求：通过 **账户 → 登录欧路** 登录后，它会把欧路网站的登录会话和登录状态提供给插件。欧路面板里自带的登录按钮在 ClaudeReader 中无效。
- 其他依赖欧路桌面 App 的功能不可用。
- 依赖欧路的插件包，欧路更新后可能失效。
- 插件从 `/Applications/Eudic.app` 加载，不随 ClaudeReader 分发。
- 它只在网页（Claude Doc）上运行，不支持本地 Markdown 页面，在那里它的面板会提示"当前页面不允许使用扩展"。ClaudeReader 自带的翻译面板两种页面都能用。

## 系统要求

- macOS 26.0 或更高（使用了 `TranslationSession(installedSource:target:)`）
- Xcode 26 或更高，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）
- Swift 依赖包（由 Xcode 自动获取）：[swift-markdown](https://github.com/swiftlang/swift-markdown)（Apache-2.0）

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

开发调试时：`-openURL <链接>` 或 `-openMarkdown <路径>` 在启动时直接打开，`-useTemporaryLibrary YES` 使用临时文档库。

## 数据存放位置

所有数据只保存在本机的应用沙盒中：

- `~/Library/Containers/dev.claudereader.ClaudeReader/Data/Library/Application Support/ClaudeReader/library.json`：文档列表、收藏、阅读位置
- `…/ClaudeReader/translation-cache.json`：翻译缓存
- 本地 Markdown 文件留在原处，文档库只保存指向它们的安全书签
- claude.ai 登录 Cookie：保存在应用的 WebKit 数据存储中

## 首次使用

1. **登录**：工具栏 → 账户菜单 → *登录 claude.ai*。内嵌网页中的 Google 登录通常会被拦截，请改用 **Continue with email（邮箱验证码登录）**。
2. **翻译语言包**：侧边栏会提示下载一次“英语 → 简体中文”语言包。macOS 会弹出系统下载窗口，之后翻译完全离线，不再弹窗。
3. **词典释义**来自“词典” App 中排在最前面的已启用词典。如需英汉释义，请打开“词典” App → 设置，勾选“简体中文-英文”并拖到最上面。

## 项目结构

| 路径 | 用途 |
|---|---|
| `project.yml` | XcodeGen 项目配置 |
| `ClaudeReader/Web/` | WKWebView 封装、注入脚本 `selection.js`、消息桥接、欧路插件宿主、Markdown 的 `reader-md:` 协议 |
| `ClaudeReader/Library/` | 文档库与收藏（JSON）、链接解析、claude.ai 导入 |
| `ClaudeReader/Services/` | 句子提取、翻译（含缓存）、词典查询 |
| `ClaudeReader/Views/` | SwiftUI 界面：主布局、侧边栏、翻译面板、收藏列表、弹窗、设置 |
| `ClaudeReader/Resources/*.lproj` | 英文和简体中文字符串 |

## 许可证

尚未确定。
