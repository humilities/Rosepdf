# RosePDF UI 与交互设计规范（UI Design Specification）

> **设计命题**：**Prussian Blossom 的色彩与纸感灵魂 × 极简克制主义 × macOS 级物理质感与微动效 × 桌面与平板双生态清晰分治**。  
> **参考基准**：[`humilities/themes/DESIGN_LANGUAGE.md`](https://github.com/humilities/themes/blob/main/DESIGN_LANGUAGE.md)（Prussian Blossom / Newsprint Editorial / Prism Glass）、macOS HIG（Preview / PDF Expert / Linear / Craft），以及 **OPPO Pad 5（12.1" 7:5 ReadFit · 120Hz · OPPO Pencil）** 硬件人体工学。

---

## 1. 核心美学原则（简洁、耐看、高实用）

1. **去装饰、零噪音（Content First）**
   * 阅读器的主角永远是书籍与论文纸面。严禁在书库首页放置占屏宣传横幅、口号标语、开发调试徽章或满屏高饱和边框。
   * 界面层次通过**同源三阶明度阶梯（L0 侧栏 → L1 主画布 → L2 浮层）**与极淡发丝分割线建立，而非粗重阴影或纯白/死黑撞色。
2. **克制而有生命力的物理质感（macOS Tactile Craft）**
   * 界面不是“加花哨动画”，而是用**符合直觉的物理阻尼**让每一次点击、开关、拖拽与搜索都有温润反馈——快响应、柔落定、零卡通回弹过冲。
3. **实用优先（Zero Friction）**
   * 任何美化都不得牺牲阅读效率：高频操作必须 1 步直达（桌面端快捷键 `Ctrl+F` / `Ctrl+K` / `Ctrl+\`；平板端悬浮笔胶囊与手势直达）。

---

## 2. 色彩与材质令牌体系

### 2.1 日夜双生表面（Twin-Canvas）

| 层级与令牌 | 昼 · 宣纸青花（Light） | 夜 · 普鲁士蓝晒（Dark） | 使用规范 |
| :--- | :---: | :---: | :--- |
| **L0 · `sidebar`** | `#ECE9E1` | `#051629` | 书库侧栏、阅读顶栏、目录栏、Windows 原生 DWM 标题栏 |
| **L1 · `background`** | `#F5F3EE` | `#071E36` | 书库主背景、PDF 页间画布底色 |
| **L2 · `card`（91–92%）** | `#FBF9F4EB` | `#0E2F50E8` | 毛玻璃浮层底色（命令面板、搜索栏、悬浮笔胶囊、专注还原胶囊） |
| **L2 · `cardStrong`** | `#FFFDF8` | `#12385E` | 菜单弹层、滑块高亮块（100% 不透明兜底） |
| **`foreground` / `muted`** | `#102A43` / `#4D6982` | `#E8F1F5` / `#8FB0CC` | 正文与次级元信息（实测对比度 > 12:1） |
| **`primary`** | `#0E3F6E` | `#7EC4E2` | 激活状态、主按钮、拖拽分割线高亮、当前焦点 |
| **`border`** | `#143D6626` | `#8EC5E02E` | 发丝级分割线（0.9–1.0px） |

> **色温铁律（暖纸承冷墨）**：浅色宣纸底上的一切浮层与卡片必须保持同色温暖白（`#FBF9F4EB`），严禁混入冷灰或冷钢蓝面板；冷色普鲁士蓝只用于文字、激活态与极细描边。

### 2.2 真实毛玻璃材质规范（`MacFrostedSurface`）
所有悬浮于阅读画布之上的交互容器（`Ctrl+F` 搜索栏、`Ctrl+K` 命令面板、悬浮笔胶囊、专注还原胶囊）必须遵守统一材质配方：
* **模糊**：`BackdropFilter(sigmaX: 18, sigmaY: 18)`
* **底色**：`PrussianBlossomPalette.card`（91%–92% 轻透，压暗背后 PDF 文字避免视觉打架）
* **高光发丝边**：Dark `#30B8E3F7` / Light `#2E143D66`（`0.9px` 模拟玻璃折光边缘）
* **环境柔影**：`blurRadius: 24, spreadRadius: -2, offset: (0, 8)`（绝不使用生硬深黑阴影）

### 2.3 五套护眼纸面预设与五色画作语义荧光笔
* **纸面预设**（实测均达到 WCAG AAA `>= 12.1:1`，通过 `pdfrx` 原生 `pageImageColorFilter` 仅作用于 PDF 页面图像，绝不污染 UI 与笔迹色相）：
  * 原纸直出 · 宣纸青花（`#F5F3EE` / `#102A43`）· 新闻纸温白（`#F4F2EC` / `#231917`）· 暖灯夜读（`#1E1C1A` / `#DFD9CF`）· 普鲁士夜晒（`#071E36` / `#E8F1F5`）
* **画作原生 5 色语义批注**：暖金（核心定义 `important`）、瓷青（方法公式 `note`）、枝芽绿（实验证据 `tip`）、珊瑚红（质疑局限 `warning`）、月影紫（关联灵感 `quote`）。

---

## 3. 排印规范（三角色解耦）

| 角色 | 字体栈（西文优先） | 适用范围 | 光学补偿 |
| :--- | :--- | :--- | :--- |
| **画境标题** | `Source Serif 4` → `Noto Serif SC` → `PT Serif` | 书库标题、品牌字样、摘录卡片标题 | Light `w700` / Dark `w600`（防止深底光晕粘连） |
| **工作台 UI** | `Inter` → `Noto Sans SC` → 系统无衬线 | 侧栏、顶栏、搜索栏、命令面板、目录树 | Dark 字距微松 `+0.12`；正文禁用 `<=300` 极细字重 |
| **秩序数字** | `JetBrains Mono` → `Consolas` | 页码 `1 / 14`、匹配数 `3 / 18`、文件大小、快捷键提示 | 强制开启 `FontFeature.tabularFigures()` 等宽防跳动 |

---

## 4. macOS 级微动效体系（`app/lib/widgets/mac_motion.dart`）

统一采用无过冲弹簧缓动曲线 **`MacMotion.spring = Cubic(0.22, 1.0, 0.36, 1.0)`**，适配 Windows 高刷与 OPPO Pad 5 **120Hz** 屏幕：

| 交互场景 | 动效机制 | 时长 | 触感细节 |
| :--- | :--- | :---: | :--- |
| **按钮 / 列表项按压** | `AnimatedScale(0.93–0.99)` + `AnimatedContainer` 悬停着色 | `130ms` | Android 端触发 `HapticFeedback.selectionClick()` |
| **书籍 / 论文切换** | `MacSlidingToggle` 滑块平移动画 | `230ms` | 仿 macOS `SegmentedControl` 实体滑动 |
| **侧栏 / 目录 / 顶栏收展** | `AnimatedContainer` 宽度/高度过渡 + `AnimatedOpacity` | `280ms` | 彻底告别生硬瞬切；分屏/目录变动后自动重算页宽 |
| **悬浮笔胶囊展开** | `AnimatedSize(alignment: centerRight)` 变形展开 + 色点缩放 | `230ms` | 收起时仅为一枚安静圆形小按钮 |
| **页内搜索栏滑入** | `AnimatedSlide(0, -0.35 -> 0)` + `AnimatedOpacity` | `230ms` | `Ctrl+F` 唤出、`Esc` 轻柔收起 |
| **命令面板弹层** | `ScaleTransition(0.96 -> 1.0)` + `FadeTransition` | `230ms` | `Ctrl+K` 居中毛玻璃浮层，输数字直接跳页 |
| **打开文档转场** | `buildMacPageRoute` 微缩放（`0.985 -> 1.0`）+ 淡入 | `260ms` | 模拟 macOS 原生文档窗口打开感 |

---

## 5. 核心界面交互规范

1. **极简书库页（`LibraryHomePage`）**：
   * 左侧可折叠极简侧栏（`204px`：`全部` / `论文` / `书籍` + 底部浅/深色切换）；
   * 右侧单行清爽顶栏（折叠按钮 + 当前分类标题 + 搜索框 + 单一主按钮 `+ 打开 PDF`）与高留白文档列表。
2. **沉浸阅读器（`PdfReaderPage`）**：
   * **极简顶栏**：桌面端 `44px`、平板端 `52px`，支持一键专注模式平滑滑隐（右上角保留毛玻璃页码还原胶囊）；
   * **可左右自由拖拽的同文档分屏**：
     * 左右屏比例 `_splitRatio` 支持在 `[25%, 75%]` 内自由横向拖拽调节；
     * 拖拽分割线在悬停或触摸时高亮并浮现居中抓手条，**拖拽过程中左右两屏实时无延迟自动适应新栏宽**（零裁切、零黑边）；
     * **双击分割线**一键丝滑重置回 `50% / 50%`。
   * **页面坐标锚定矢量墨迹（`PageInkOverlay`）**：
     * 所有手写与荧光笔轨迹以 `[0, 1]` 归一化坐标绑定到具体 PDF 页号并挂载在 `pageOverlaysBuilder` 中，滚动、缩放、分屏调整比例时笔迹严丝合缝贴附原文，且同文档左右屏实时同步、绝不串屏。

---

## 6. Windows 桌面生态 vs. Android 平板生态（OPPO Pad 5）分治规范

**绝不把桌面 UI 照搬到平板，也绝不把移动端大控件硬塞进桌面。** 代码中通过 [platform_profile.dart](file:///d:/c/Rosepdf/app/lib/core/platform_profile.dart)（`RoseDeviceProfile`）在编译与运行层显式隔离双端交互契约：

```mermaid
flowchart TB
    Core["统一内核 · RosePDF<br/>(Prussian Blossom 色彩 + PDFium + Rust rose_core)"]

    Core --> Win["Windows 桌面生态<br/>(键鼠 / 触控板 / 宽屏多任务)"]
    Core --> Pad["Android 平板生态 · OPPO Pad 5<br/>(12.1&quot; 7:5 120Hz / OPPO Pencil / 触控)"]

    Win --> WinUX["44px 紧凑顶栏 · 30px 图标<br/>Hover 浮现快捷操作与分割抓手<br/>Ctrl+F / Ctrl+K / Ctrl+\\ 全快捷键<br/>Win32 DWM 标题栏日夜同步<br/>默认关闭仅笔防误触（鼠标可测写）"]
    Win --> WinEco["Zotero 本地只读 SQLite / BBT RPC<br/>系统级 rosepdf:// URL Protocol"]

    Pad --> PadUX["52px 触控顶栏 · 38–44dp 热区<br/>严禁依赖 Hover 隐藏关键按钮<br/>分割抓手与文档操作常驻可见<br/>默认开启仅笔防误触（笔写/指滑分离）<br/>线性马达 HapticFeedback + 悬浮笔胶囊"]
    Pad --> PadEco["Zotero Web API v3 + WebDAV 按需缓存<br/>Android Deep Link Intent + androidx.ink 前缓冲"]
```

### 双端差异化明细表

| 交互维度 | Windows 桌面端（`RoseDeviceProfile.desktop`） | Android 平板端 · OPPO Pad 5（`RoseDeviceProfile.tablet`） |
| :--- | :--- | :--- |
| **顶栏高度 / 按钮热区** | `44px` 顶栏 / `30px` 紧凑图标（高精度光标） | `52px` 顶栏 / `38–44dp` 舒适触控热区 |
| **分屏拖拽条** | `10px` 命中区，悬停显示抓手条与 `resizeColumn` 光标 | `20px` 宽命中区，居中抓手胶囊**常驻微弱可见**，单指直接拖动 |
| **Hover 悬停交互** | 允许文档行悬停显现归类/移除操作、鼠标悬浮预览引用 `[12]` | **禁止依赖 Hover**：关键操作常驻或走轻点菜单；引用预览改为手写笔/单指轻点触发 |
| **手写防误触默认值** | 默认**关**（方便桌面键鼠直接测试批注；插数位板/触控屏可一键开启） | 默认**开**（OPPO Pencil 独占书写通道，手掌贴屏零误触，手指随时双指缩放/滑动翻页） |
| **快捷键提示** | Tooltip 与命令面板显示 `(Ctrl+F)` / `(Ctrl+K)` 提示 | 自动隐藏桌面快捷键文案（接外置键盘时快捷键依然生效） |
| **触感反馈（Haptics）** | 视觉微缩放反馈为主 | 叠加 `HapticFeedback.selectionClick()` 线性马达轻震 |
| **侧栏响应式策略** | 默认展开 `204px` 侧栏 | 竖屏或 ColorOS 小窗/分屏（`< 720dp`）自动收起侧栏，保证 7:5 阅读主视野 |
| **Zotero / Obsidian 通道** | 直连本地 Zotero 库 + Windows URL Protocol 注册 | Zotero Web API + WebDAV 按需同步 + Android Deep Link Intent |

---

## 7. 设计反模式红线（开发审查清单）

* **禁止**在书库或阅读器塞入装饰性大横幅、标语卡片、开发调试状态文字。
* **禁止**将手写墨迹画在全屏屏幕坐标上（必须锚定在归一化 PDF 页面坐标系中）。
* **禁止**在窗口或分屏宽度改变后放任 PDF 页面保持旧缩放导致文字裁切。
* **禁止**在深色模式下放任系统原生标题栏呈现刺眼纯白。
* **禁止**把核心功能藏在“仅鼠标 Hover 才出现”的状态里导致 OPPO Pad 5 平板无法操作。
