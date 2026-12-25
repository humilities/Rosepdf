# RosePDF 产品、美学与系统架构指导文档

> **项目代号**：`RosePDF` (`github.com/humilities/Rosepdf`)  
> **目标平台**：Windows 桌面端 × Android 平板端（核心适配主动式手写笔）  
> **生态闭环**：Zotero（文献库） ↔ RosePDF（精读与手写批注） ↔ Obsidian（永久知识库）  
> **视觉基座**：承接 [`humilities/themes`](https://github.com/humilities/themes) 中的 **Prussian Blossom（普鲁士蓝晒 · 画境留白）**，融合 **Newsprint Editorial** 纸面排印与 **Prism Glass** 轻透边框美学。

---

## 1. 产品定位与核心目标

市面上几乎所有 PDF 阅读器都在**三个维度上割裂**：
1. **书籍 vs. 论文割裂**：电子书阅读器（如 ReadEra、KOReader）看书舒服，但没有双栏论文对照、引用预览和公式摘录；学术工具（如 Zotero 内置阅读器）查文献强，但平板手写手感、UI 美感与大部头扫描书阅读体验简陋。
2. **Windows vs. Android 平板割裂**：MarginNote、PDF Expert、Highlights 等顶级付费体验高度绑定 Apple 生态；Windows 上好用的 Drawboard / BookxNote 在 Android 平板上手写和同步体验断层。
3. **批注与知识库割裂**：大多数付费平板笔记软件（Flexcil、NoteIn、GoodNotes）把你的批注锁死在私有格式或孤立 PDF 副本里，难以和 Zotero 文献元数据及 Obsidian 双链笔记形成双向自动化闭环。

**RosePDF 的定位非常明确**：不做大而全的“商业 PDF 办公编辑器”（不碰合同盖章、PDF 转 Word、表单制作），而是把全部工程与审美预算聚焦到**“深度阅读 + 顶配手写 + 极致颜值 + Zotero/Obsidian 无缝知识流”**四件事上。

---

## 2. 付费 PDF 阅读器市场深度调研与功能取舍

下表调研了当前主流付费 PDF 阅读/批注软件的**核心付费墙（商业变现点）**与**真正让用户欲罢不能的好用功能**，并给出 RosePDF 的针对性吸收或舍弃策略：

| 软件名称 | 典型平台 | 核心付费模式与价格带 | 付费墙锁住的功能（厂商靠什么收钱） | 真正好用的核心功能（值得吸收） | RosePDF 策略 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **LiquidText** | iPad / Mac / Windows（无 Android） | 买断或订阅（Pro / LIVE 约 \$30–\$80+/年） | 手写笔墨迹、多文档项目工作区、无限白板摘录连线、云同步、OCR | **文档挤压对照（Pinch）**、摘录拖出保留**活体溯源链接**、多文档并排推演 | **吸收精髓**：实现同文档/多文档分屏 + 悬浮预览 + 摘录双向回链（先不做重度自由白板） |
| **MarginNote 4/5** | iPad / Mac（Apple 独占） | 买断 + 大版本/Max 订阅（\$13–\$17+/年） | 思维导图脑图同步、多文档摘录卡片、FSRS 复习闪卡、手写摘录、OCR | 圈选文字/公式自动变结构化卡片、**一键点击卡片跳回 PDF 原文高亮位置**、留白手写 | **吸收回源与卡片**：摘录卡片自动同步至 Obsidian，由 Obsidian 承担图谱与双链，不重复造笨重脑图轮子 |
| **Flexcil** | iPad / Android / Windows | 免费基础 + Standard/Pro 买断或订阅（\$10–\$15+） | 无限制笔记本、手势摘录拖拽、高级笔盒与模板、云备份同步 | **单笔手势交互**（划线即高亮、画圈即框选摘录、无需频繁切工具）、双页纵向丝滑滚动 | **重点吸收**：平板端核心交互标杆，引入“笔势识别 + 极简悬浮笔胶囊” |
| **NoteIn（一笔记） / 云记** | Android 平板 / iPad | 订阅或买断（约 ¥48–¥128+） | 多端云同步、无限画布、图层管理、压感笔刷扩展、OCR 与高级模板 | **安卓端超低延迟手写跟手度**、拟真钢笔压感/倾角、**PDF 页边扩展留白（Margin Expansion）** | **重点吸收**：Android 前缓冲低延迟手写 + 论文/书籍单页外扩手写留白区 |
| **Drawboard PDF** | Windows / iOS / Web | 高价月/年订阅（Pro 约 \$11–\$30/月） | 高精度矢量工程标尺、多图层批注、实时协作、无限云文档 | Windows 端标杆级 **Surface/Windows Ink 手写精度**、极简悬浮径向工具轮盘 | **吸收 Windows 交互**：原生接入 `WM_POINTER` 压感与紧凑浮动工具栏 |
| **PDF Expert / UPDF** | Mac / iOS / Windows / Android | 高价年订阅（\$40–\$80/年）或高价买断 | 去水印导出、PDF 文本/图像直接修改、格式转换（Word/PPT）、OCR、AI 总结翻译次数 | 500MB 大文档秒开与丝滑缩放、**智能文本重排/阅读主题**、干净克制的现代 UI、AI 伴读 | **取阅读与 AI、弃办公编辑**：吸收极速瓦片渲染与自带 API Key 的免费 AI 伴读；**彻底砍掉** PDF 改字/转 Word/填表 |
| **ReadCube Papers** | 全平台 | 学术年订阅（约 \$36–\$60/年） | 无限云文献库、DOI 自动抓取元数据、增强版 PDF 渲染、跨端同步 | **行内引用悬浮预览**（点击 `[12]` 原地弹窗显示文献信息与摘要）、相关文献联动 | **重点吸收**：解析论文内部引用/图表跳转锚点，原地卡片预览不丢阅读位置 |
| **BookxNote Pro** | Windows 为主 | 免费基础 + Pro 买断/订阅 | 高级脑图导出、多格式（EPUB/DJVU）支持、云盘同步 | Windows 键鼠看大部头电子书极顺手、**目录增强与大纲摘录侧栏** | **吸收桌面端体验**：键盘快捷键驱动（类 Vim 导航）、大纲与批注联动侧栏 |
| **ReadEra Premium** | Android | 免费无广告 + Premium 一次性买断 | 多设备同步、全库搜索、自定义字体、页面区域提取 | 纯粹流畅的**自动切白边**、双栏分页阅读、不折腾的护眼背景色调 | **重点吸收**：书籍模式自动切白边、双栏阅读器切片与纸面色调预设 |
| **Zotero** | Windows / Mac / Linux / iOS / Android（beta） | 软件完全免费，仅对 **>300MB 云存储**按年收费（\$20+/年） | 官方云空间容量（可用第三方 WebDAV 绕过） | 学术界最强文献元数据管理、Better BibTeX Citekey、开放生态 | **深度协同而非替代**：直接读取 Zotero 数据库/WebDAV/API，把文献管理交给 Zotero，把精读与颜值交给 RosePDF |

### 调研核心结论（RosePDF 的“杀手锏清单”）
商业软件最爱锁在付费墙后面的 **6 项高价值能力**，在 RosePDF 中将作为**一等原生免费能力**从架构底层设计好：
1. **平板原生低延迟手写 + 页边扩展留白**（对标 NoteIn / Flexcil）
2. **手势驱动的无打断批注**（划线高亮、画圈截公式，对标 Flexcil）
3. **论文非线性阅读套件**：行内引用/图表原地悬浮预览 + 同文档分屏对照（对标 ReadCube / LiquidText）
4. **Shader 级智能护眼纸面**（不破坏论文彩色图表与插图原色）+ 自动切白边
5. **零后端全端同步**（自带 WebDAV / Syncthing，打破 ReadCube / Zotero / Notewise 的云存储付费墙）
6. **BYOK（自带 API Key）划词翻译与公式/论文 AI 解读** + **Obsidian 双向回链**（打破 UPDF / Acrobat 的 AI 订阅墙）

---

## 3. 顶级技术栈选型与系统架构

综合**Windows + Android 平板双端原生性能、手写笔超低延迟、Prussian Blossom 像素级 UI 美学落地、大文档内存控制、以及 Rust 系统级生态对接能力**，选定以下 **四层混合架构** 为最优解：

### 3.1 技术栈最终定型

| 架构层级 | 最终选型 | 为什么这是当前最优解（对比淘汰方案） |
| :--- | :--- | :--- |
| **UI 与交互框架** | **Flutter 3 (Dart · Impeller 渲染引擎)** | 自绘 120Hz 渲染引擎，Windows 与 Android 视觉像素级统一，轻松实现自定义 GLSL Shader（智能纸张滤镜）、91–92% 轻透玻璃与微动效。<br>*淘汰 Tauri 2 (WebView)*：Android WebView 上 PDF.js 遇 300MB 扫描书极易 OOM，且 WebView 手写笔延迟与双指缩放惯性无法媲美原生自绘。<br>*淘汰 Compose Multiplatform*：Windows 桌面端手写墨迹、自定义窗口质感与 PDFium 生态成熟度不如 Flutter。 |
| **核心业务与数据引擎** | **Rust (`rose_core`) + `flutter_rust_bridge` v2** | 编译为 Windows `.dll` 与 Android `.so`，零拷贝 FFI 桥接。以极低内存和多线程（Tokio/Rayon）承接文档指纹、SQLite/边车存储、同步合并、PDF 内部引用解析、自动切白边图像分析、全文索引、Zotero 与 Obsidian 双向同步。 |
| **PDF 渲染内核** | **PDFium（Apache 2.0，Chrome 同源）** | 工业界最稳、渲染最准、字体与矢量公式兼容性最强的开源引擎；支持瓦片（Tile）分级渲染与精细内存回收。初期可直接借助成熟 Flutter 绑定 `pdfrx` 快速起飞，同时在 Rust 侧配合 `pdfium-render` 或 `lopdf` 处理结构化解析与标准批注回写。 |
| **平板超低延迟墨迹层** | **Android Kotlin (`androidx.ink` / `FrontBufferedRenderer`) + Windows Ink (`WM_POINTER`)** | 解决跨平台框架唯一短板：Android 平板在落笔瞬间由约 200 行 Kotlin 前缓冲预测绘制（接近 0 延迟），抬笔后立即将矢量控制点提交给 Flutter/Rust 持久层统一渲染，兼得顶级手感与跨端统一数据格式。 |

### 3.2 分层系统架构图

```mermaid
flowchart TB
    subgraph Presentation["1. 表现与交互层 · Flutter 3 (Impeller 120Hz)"]
        Theme["Prussian Blossom 设计令牌 + 纸张 Fragment Shader"]
        BookView["书籍阅读视图 (切白边 / 双页对开 / 书架)"]
        PaperView["论文工作台 (双栏切片 / 同文档分屏 / 引用悬浮窗)"]
        InkCanvas["矢量墨迹画布 + 笔势识别引擎"]
    end

    subgraph NativeShim["2. 极薄原生增强层"]
        AndroidInk["Android Kotlin: androidx.ink 前缓冲预测墨迹 + 防误触"]
        WinNative["Windows C++: WM_POINTER 压感 + 自定义无边框标题栏"]
    end

    subgraph RustCore["3. 跨端核心引擎 · Rust (rose_core via FRB v2)"]
        RenderSched["瓦片调度与 LRU 显存/内存缓存"]
        StructParser["PDF 结构解析 (目录 / 参考文献锚点 / 自动切白边)"]
        AnnotEngine["批注与墨迹引擎 (矢量曲线 / 框选截图 / 导出回写)"]
        SyncEngine["零后端同步引擎 (WebDAV / Syncthing LWW+CRDT 合并)"]
        BridgeEco["生态桥接器 (Zotero Reader / Obsidian Exporter / AI BYOK)"]
    end

    subgraph Storage["4. 存储与外部生态"]
        PDFium["PDFium C++ 内核"]
        LocalDB["SQLite (元数据/FTS5索引) + .rose.json 边车文件"]
        Zotero["Zotero (本地库 / Web API / WebDAV)"]
        Obsidian["Obsidian Vault (Markdown + 附件 + rosepdf:// 回链)"]
    end

    Presentation --> NativeShim
    Presentation --> RustCore
    NativeShim --> InkCanvas
    RenderSched --> PDFium
    StructParser --> PDFium
    AnnotEngine --> LocalDB
    SyncEngine --> LocalDB
    BridgeEco --> Zotero
    BridgeEco --> Obsidian
```

---

## 4. UI 美学与设计语言规范（承接 `humilities/themes`）

> 完整交互规范、毛玻璃与弹簧微动效参数、以及 **Windows 桌面端 vs. OPPO Pad 5 平板端生态分治明细** 详见专项文档：**[`docs/UI_DESIGN_SPEC.md`](./UI_DESIGN_SPEC.md)**。

RosePDF 的界面设计严格遵循你的个人旗舰设计范式 **Prussian Blossom（普鲁士蓝晒 · 画境留白）**，并针对长时阅读场景融合了 **Newsprint Editorial** 的纸张色温与 **Prism Glass** 的“外框轻透、纸面平静”理念。

### 4.1 美学红线（不可违背）
1. **画中有界，静中见活**：艺术氛围仅存在于书架大厅（Hero）与界面余光中；一旦进入 PDF 阅读区，界面 Chrome 退居幕后，核心纸面保持极致纯净。
2. **禁用廉价极端色**：界面绝不出现大面积刺眼纯白（`#ffffff`）与死黑（`#000000`），禁用高饱和荧光高亮笔，禁用厚重阴影与粗黑分割线。
3. **暖纸承冷墨（色温同源铁律）**：浅色宣纸底（`#f5f3ee`）上的卡片、弹窗、工具栏**必须**使用同色温暖白（`#fbf9f4eb`），严禁混入冷钢蓝/冷灰背景；冷色（普鲁士蓝 `#0e3f6e`）只用于文字、发丝细描边与主按钮。
4. **91%–92% 黄金轻透区间**：悬浮工具栏、参考文献预览窗、笔盒胶囊统一采用 91–92% 不透明度并配以发丝描边，既透出呼吸感，又将背后 PDF 文字压暗 90% 以上避免视觉打架。

### 4.2 核心 UI 令牌（双模式映射）

| 表面 / 角色 | 昼 · 宣纸青花（Light） | 夜 · 普鲁士蓝晒（Dark） | RosePDF 应用位置 |
| :--- | :---: | :---: | :--- |
| `sidebar`（L0 沉淀层） | `#ece9e1` | `#051629` | 目录树、缩略图栏、Zotero 集合侧栏 |
| `background`（L1 主画布） | `#f5f3ee` | `#071e36` | 阅读器底层画布（PDF 页间背景）、书架底色 |
| `card`（L2 承载层 · 91–92%） | `#fbf9f4eb` | `#0e2f50e8` | 悬浮笔胶囊、引用预览弹窗、划词翻译/AI 卡片、命令面板 |
| `cardStrong`（100% 兜底） | `#fffdf8` | `#12385e` | 高对比度设置面板、右键菜单 |
| `foreground`（主文字） | `#102a43` | `#e8f1f5` | 标题、目录项、侧栏正文（对比度 > 12:1） |
| `primary`（主强调） | `#0e3f6e` | `#7ec4e2` | 当前页指示、激活按钮、选中状态 |
| `border`（通用发丝线） | `#143d6626` | `#8ec5e02e` | 面板分割线、列表微隔线 |
| `cardBorder`（浮层描边） | `#234f7547` | `#9fd8f566` | 悬浮工具栏、引用预览窗细边框 |
| `homeGlow`（入口光晕） | `#234f751c` | `#6ec4ec52` | 书架顶部/当前在读书籍卡片柔晕 |

### 4.3 PDF 智能纸张滤镜（GLSL Fragment Shader）

普通阅读器的“深色模式”直接对整页做反色（`1 - RGB`），会导致论文里的实验曲线图、热力图和书籍插图全部色彩畸变。RosePDF 在 Flutter Impeller 中使用自定义 **Fragment Shader** 实现 **4 套护眼纸面预设**：

| 纸张预设 | 目标纸底色 | 目标字墨色 | 灵感来源 |
| :--- | :---: | :---: | :--- |
| **原纸直出（Original）** | PDF 原始白底 | PDF 原始黑字 | 精校印刷色彩、需要精确审图时 |
| **宣纸青花（Rice Paper）** | `#f5f3ee` | `#102a43` | *Prussian Blossom Light*（日间长读主力） |
| **新闻纸温白（Newsprint）** | `#f4f2ec` | `#231917` | *Newsprint Editorial Light*（经典纸书感） |
| **暖灯夜读（Warm Lamplight）** | `#1e1c1a` | `#dfd9cf` | *Newsprint Editorial Dark*（夜间护眼） |
| **普鲁士夜晒（Night Cyanotype）** | `#071e36` | `#e8f1f5` | *Prussian Blossom Dark*（与暗色 UI 浑然一体） |

**护图算法策略**：Shader 对像素做 HSL/Luminance 检测——对**低饱和度像素**（白纸、灰底、黑字、灰度公式）平滑映射到目标纸底色与字墨色；对**高饱和度像素**（彩色折线图、照片、彩色高亮）或由 PDFium 对象列表标记的 `FPDF_PAGEOBJ_IMAGE` 图像区域，仅做温和亮度压缩（暗色模式下防刺眼高光压缩，类似 `Prussian Blossom` 的 soft-knee 算法），**完整保留真实色相**！

### 4.4 画作原生批注与荧光笔色板

抛弃刺眼的系统默认荧光黄/荧光粉，批注色直接采样自 Prussian Blossom 语义色并绑定**学术语义预设**（可自定义映射至 Obsidian Callout 类型）：

| 学术语义 | 浅色纸面荧光色（带柔透） | 暗色纸面荧光色 | 笔迹实色（Light / Dark） | 导出 Obsidian Callout |
| :--- | :---: | :---: | :---: | :---: |
| **核心定义 / 结论** | 暖金 `#ebd08a59` | 琥珀金 `#e8c68240` | `#94610e` / `#ebd08a` | `> [!important]` |
| **方法 / 关键公式** | 瓷青 `#7ec4e252` | 冰蓝 `#7ec4e23d` | `#0e3f6e` / `#7ec4e2` | `> [!note]` |
| **实验 / 证据支撑** | 枝芽绿 `#7cd4b352` | 青碧 `#7cd4b33d` | `#1f6f54` / `#7cd4b3` | `> [!tip]` |
| **质疑 / 局限 / 待查** | 珊瑚红 `#f28b9452` | 柔珊瑚 `#f28b943d` | `#b53844` / `#f28b94` | `> [!warning]` |
| **跨篇关联 / 灵感** | 月影紫 `#c4b8f052` | 浅紫 `#c4b8f03d` | `#543c82` / `#c4b8f0` | `> [!quote]` |

### 4.5 三角色排印与双端布局策略

- **字体体系**（内置打包变量字体，跨 Windows/Android 100% 统一）：
  - **画境标题 / 摘录精读卡片**：`Source Serif 4` + `Noto Serif SC`（禁止高反差展示衬线与 `<=300` 极细字重）
  - **工作台 UI / 目录 / 侧栏**：`Inter`（开启 `cv11`/`ss01`）+ `Noto Sans SC`
  - **页码 / DOI / Citekey / 时间戳**：`JetBrains Mono`（强制 `tabular-nums` 等宽对齐）
- **Windows 桌面端布局**：Win32 DWM 日夜同步标题栏（零白边割裂）+ 极简 `44px` 统一顶栏 + 平滑折叠侧栏，全键盘快捷键驱动（`Ctrl+F` 全文检索、`Ctrl+K` 命令面板与快速跳页、`Ctrl+B` 目录、`Ctrl+\` 同文档分屏、`Ctrl+0` 适应宽度、`Esc` 退出专注/搜索/手写）。
- **Android 平板端（OPPO Pad 5 专项适配）**：针对 **12.1 英寸 7:5 ReadFit（2800×1980 · 120Hz）+ OPPO Pencil 4096 级压感** 打造——默认窄屏自动折叠侧栏、工具栏收缩为毛玻璃**可展开悬浮笔胶囊**，并在工具切换、模式滑动与翻页锚点处注入细腻的线性马达触感反馈（`HapticFeedback.selectionClick`）。
- **macOS 质感与微动效原则（简洁、克制、有物理阻尼）**：
  - **去装饰主义**：书库与阅读器禁止大面积花哨横幅或调试徽章，保持高留白与低视觉噪点；
  - **真实毛玻璃（Vibrancy）**：悬浮搜索栏、命令面板、专注还原胶囊与悬浮笔盒统一采用 `BackdropFilter(sigma: 18)` + 91–92% 轻透底 + 细微高光边缘；
  - **物理阻尼微动效**：采用无弹性过冲的 Apple 弹簧缓动曲线 `Cubic(0.22, 1.0, 0.36, 1.0)` 驱动侧栏展开/收起、顶栏专注滑隐、书籍/论文滑动切换胶囊、按钮按压缩放（`0.93–0.96`）与文档打开微缩放过渡。

---

## 5. 核心子系统详细设计

### 5.1 书籍与论文双栖阅读引擎
- **高清瓦片渲染（Tiled Rendering）**：缩放倍率 `> 1.5x` 时自动切换为 512×512 局部瓦片按视口懒渲染，配合 LRU 缓存池（限制显存峰值），确保 500MB 扫描版数学教材也能丝滑 120fps 缩放不卡顿、不爆内存。
- **智能自动切白边（Auto-Crop）**：Rust 侧对采样页计算非空白像素包围盒（区分奇偶页装订偏移），在渲染变换矩阵中直接裁除多余白边，平板与窗口屏占比瞬间提升 20%–35%。
- **双栏论文智能视图**：
  - 自动检测页面栏数（通过文本块 X 坐标直方图聚类）；
  - 双击任意一栏自动贴合该栏宽度居中，翻页/滚动时支持按「左栏上 → 左栏下 → 右栏上 → 右栏下」顺序平顺引导。
- **引用与图表原地悬浮预览（Zero-Jump Preview）**：
  - 解析 PDF 内部 `GoTo` 链接及正则匹配正文中的 `[12]`、`(Author, 2024)`、`Fig. 3`、`Table 2`、`Eq. (5)`；
  - 鼠标悬停（Windows）或手写笔轻点（Android）时，从 PDFium 异步渲染目标位置局部高清切片，在当前行旁弹出 `92%` 轻透玻璃小窗（支持钉住 Pin 成浮动便签！），彻底告别来回翻页迷路。
- **同文档分屏对照（Split View）**：同一份文档共享底层 PDFium 句柄与渲染缓存，但拥有两个独立的 Viewport 控制器——左边停在 Theorem / Figure，右边自由滚动推演证明。
- **页边留白扩展（Margin Expansion）**：平板读论文常苦于页边太窄写不下公式推导。支持单页或全局一键向外扩展虚拟空白画布（右侧/底部可调比例，渲染与正文同色温的宣纸/夜蓝底 + 极淡点阵网格），手写墨迹存储于扩展归一化坐标系中。

### 5.2 平板手写笔引擎（Android 核心体验）
- **硬件级防误触（Palm Rejection）**：严格按 `PointerDeviceKind` 分流——`stylus` / `invertedStylus` 独占墨迹与笔势通道，`touch` 独占翻页、平移与双指缩放（开启“仅笔书写模式”后手掌完全贴屏零误触）。
- **超低延迟前缓冲管线**：
  - Android 端引入 Jetpack `androidx.ink` / `FrontBufferedRenderer` 直接向硬件合成前缓冲提交预测笔迹（把端到端延迟压到 10ms 以内）；
  - 抬笔瞬间通过 **Catmull-Rom / 三次贝塞尔拟合 + RDP 抽稀算法** 将原始点列压缩为轻量高精度矢量路径（保留 `x, y, pressure, tiltX, tiltY, timestamp`），交由 Flutter/Impeller 统一重绘，同时支持无损放大 800% 边缘依然锐利。
- **智能笔势（借鉴 Flexcil）**：
  - 笔尖直接划过文字停顿 150ms → 自动吸附文本行转为规整荧光高亮；
  - 画闭合圈停顿 → 自动识别为矩形框选摘录（截取公式/图表），一键生成卡片或发送给 AI 解释；
  - 画直线/波浪线/矩形停顿 → 自动拉直为标准几何图形；
  - 笔尾擦 / 侧键按住 → 瞬间切换为“整笔擦除”或“局部像素级橡皮擦”。

### 5.3 存储架构与零后端跨端同步
- **PDF 原文件只读原则**：绝不在每次高亮或落笔时重写原 PDF（避免 50MB+ 论文反复写入导致卡顿与云盘冲突），仅在用户主动选择「导出带批注 PDF」时，由 Rust 引擎将高亮与矢量墨迹转换为标准 PDF `/Annots`（`Highlight` / `Ink`）写入副本。
- **毫秒级文档身份识别（文档指纹）**：
  - 不依赖文件路径，而是计算 `BLAKE3(file_size + head_64KB + middle_64KB + tail_64KB)` 作为 `doc_id`；
  - 哪怕你在 Windows 和 Android 上目录结构不同，或者重命名了文件，批注、手写与阅读进度都能精准绑定。
- **边车分片 + SQLite 索引（抗冲突同步）**：
  - 本地用 SQLite 存储全库书架索引、阅读统计、FTS5 全文检索；
  - 同步层采用**按文档拆分的增量日志/边车文件**（如 `.rosepdf/docs/<doc_id>/annotations.jsonl` 与 `ink_page_<n>.bin`），每条批注与每一笔画都有唯一 UUID + HLC（混合逻辑时钟）时间戳；
  - 通过 **WebDAV（坚果云 / 自建 NAS）** 或 **Syncthing** 同步文件夹时，两台设备同时批注不同页面或同一页的不同段落也能**无冲突自动合并**！

### 5.4 Zotero × Obsidian 深度生态闭环

```mermaid
flowchart LR
    Zotero["Zotero 文献库<br/>(本地 SQLite / Web API / WebDAV)"] -->|"拉取元数据 / Citekey / DOI / PDF"| Rose["RosePDF<br/>(Windows + Android 平板)"]
    Rose -->|"1. 划词高亮 + 语义色<br/>2. 框选公式/图表 (WebP/SVG)<br/>3. 手写笔记卡片"| Exporter["Rust 导出引擎"]
    Exporter -->|"增量更新 Markdown + Frontmatter<br/>保留用户手写思考区"| Obsidian["Obsidian Vault<br/>(Papers/ & Books/)"]
    Obsidian -->|"点击 rosepdf://open?doc=...&page=...&rect=..."| Rose
```

#### 1) Zotero 对接设计
- **Windows 桌面端**：支持指向 Zotero 数据目录，只读快照读取 `zotero.sqlite`（绝不与运行中的 Zotero 发生写锁冲突）或通过 **Better BibTeX JSON-RPC (`localhost:23119`)** 实时拉取文献的 `citekey`、作者、年份、期刊、DOI、摘要、集合（Collections）与附件路径。
- **Android 平板端**：通过配置 **Zotero Web API v3（获取元数据树）+ WebDAV（按需下载 PDF 附件）**，直接在平板书架浏览你的 Zotero 文件夹，点哪篇下哪篇，无需手动传文件。

#### 2) Obsidian 双向同步设计
- **无损增量更新（Managed Block）**：每份 PDF 对应 Obsidian 中的一篇文献笔记（如 `Literature/@vaswani2017attention.md`）。RosePDF 只更新被 `<!-- rosepdf:begin -->` 与 `<!-- rosepdf:end -->` 包裹的摘录区与 YAML Frontmatter 中的进度字段，**绝对不覆盖你在笔记里自己写的深度总结与双链**！
- **深度回链协议（`rosepdf://` URI Scheme）**：
  - Windows 注册系统 URL Protocol，Android 注册 Deep Link Intent Filter；
  - 每条摘录附带精准定位链接：
    `rosepdf://open?doc=<blake3_16>&page=4&rect=0.12,0.45,0.48,0.62&annot=<uuid>`
  - 在 Obsidian 中点击链接，瞬间唤起 RosePDF 跳转到第 4 页并闪烁定位框选区域。
- **导出示例（遵循 Newsprint Callout 风格）**：
  ```markdown
  ---
  title: "Attention Is All You Need"
  citekey: vaswani2017attention
  zotero: "zotero://select/library/items/ABCD1234"
  rosepdf_id: "9f86d081884c7d65"
  progress: 68%
  ---

  > [!important] 核心定义 · [p.3](rosepdf://open?doc=9f86d081884c7d65&page=3&annot=a1b2)
  > Scaled Dot-Product Attention computes the dot products of the query with all keys...
  >
  > ![[attachments/vaswani2017-p3-eq1.webp]]
  > *手写批注：除以 $\sqrt{d_k}$ 是为了防止内积方差随维度线性增长导致 Softmax 梯度消失。*
  ```

---

## 6. 仓库目录结构规划

严格按“表现层 / Rust 核心 / 原生增强 / 设计资产”解耦组织，保持工程清晰度：

| 路径 | 职责说明 |
| :--- | :--- |
| `docs/` | 产品架构文档、UI 规范、协议定义（如 `rosepdf://` URI 与同步格式规范） |
| `app/` | Flutter 3 跨端主工程（Windows + Android） |
| `app/lib/theme/` | Prussian Blossom 色彩令牌、字体排版、`Newsprint` 纸张 Shader 着色器源码（`.frag`） |
| `app/lib/features/library/` | 书架大厅（Hero 视觉）、Zotero 集合浏览、书籍/论文分类与搜索 |
| `app/lib/features/reader/` | 双栖阅读画布、同文档分屏、自动切白边、双栏切片、引用悬浮预览窗 |
| `app/lib/features/ink/` | 矢量墨迹画布、悬浮笔胶囊、笔势识别、压感/倾角曲线拟合 |
| `app/lib/features/bridge/` | Obsidian 导出面板、划词翻译与 BYOK AI 伴读侧栏 |
| `app/android/` | Android 端工程与 Kotlin `androidx.ink` 前缓冲手写 PlatformView |
| `app/windows/` | Windows 端工程与无边框窗口 / Windows Ink 原生增强 |
| `rust/rose_core/` | Rust 核心库（通过 `flutter_rust_bridge` 暴露给 Flutter） |
| `rust/rose_core/src/pdf/` | PDFium 辅助解析、自动切白边算法、引用/图表锚点识别、标准批注导出 |
| `rust/rose_core/src/storage/` | BLAKE3 文档指纹、SQLite + FTS5 索引、边车 JSONL/墨迹二进制编解码 |
| `rust/rose_core/src/sync/` | WebDAV 客户端、Syncthing 文件夹监听、HLC 增量无冲突合并引擎 |
| `rust/rose_core/src/ecosystem/` | Zotero 读取器（SQLite / BBT / Web API）与 Obsidian Markdown 模板导出器 |
| `assets/fonts/` | 内置字体（`Source Serif 4`、`Noto Serif SC`、`Inter`、`JetBrains Mono`） |
| `assets/art/` | 源自 `humilities/themes` 的 Prussian Blossom 轻量 WebP 壁纸与安全内联 SVG |
| `scripts/` | WCAG 对比度自动化校验、跨平台 PDFium 预编译库拉取与打包脚本 |

---

## 7. 分阶段开发路线图（Milestone Plan）

严格以**“早日自用、逐层叠加”**为原则，避免陷入功能膨胀：

### M0 · 工程基座与美学地基（1–2 周）
- 初始化 Flutter 3 + Rust (`flutter_rust_bridge` v2) 双端骨架，跑通 Windows 与 Android 真机编译；
- 落地 `Prussian Blossom` 日夜双模式主题引擎、内置三角色字体、以及自动化 WCAG 对比度校验脚本；
- 接入 PDFium（`pdfrx`），跑通大 PDF 流畅打开、目录大纲与基础渲染。

### M1 · 极致“看书 + 看论文”基础体验（2–3 周）
- 编写并调优 **GLSL 智能纸张滤镜 Shader**（4 套护眼预设 + 彩色图表保护）；
- 实现自动切白边（含奇偶页偏移）、双页对开、双栏论文智能适配；
- 实现 Windows 端同文档分屏对照、全局快捷键（`Ctrl+K`）、以及行内引用/图表原地悬浮预览窗；
- 完成 BLAKE3 文档指纹与本地 SQLite 书架进度记忆。

### M2 · 平板手写笔与批注核心（3–4 周）
- 打造 Android 平板端 **防误触 + 压感/倾角矢量墨迹引擎**，并接入 Kotlin 前缓冲低延迟优化；
- 实现悬浮笔胶囊、页边留白扩展（Margin Expansion）、画作原生 5 色语义荧光笔；
- 实现矩形框选公式/图表截图摘录与智能笔势（划线即高亮、画圈即摘录）。

### M3 · Zotero × Obsidian 闭环与零后端同步（2–3 周）
- 实现边车分片同步协议 + WebDAV / Syncthing 无冲突增量合并，打通 Windows ↔ Android 平板实时续读与批注同步；
- 对接 Zotero（本地只读库 + Web API/WebDAV）；
- 完成 Obsidian Markdown 模板增量导出、附件自动归档与双向 `rosepdf://` 深度回链注册。

### M4 · 学术生产力增强与打磨（持续演进）
- BYOK 划词翻译与大模型公式/段落伴读侧栏；
- 标准 PDF Annotation 导出回写（供分享给他人）；
- 本地/云端 OCR（为老旧扫描版书籍补全可搜索与可高亮文字层）；
- 性能红线验收：冷启动 `< 800ms`、300MB 扫描书翻页稳定 `60–120fps`、Android 书写笔迹跟手延迟 `< 15ms`。

---

## 8. 开发环境准备清单

在正式进入 `M0` 编码前，本地开发机建议就绪以下工具链：
1. **Flutter SDK**（Stable 最新版，启用 `flutter config --enable-windows-desktop`）与 **Visual Studio C++ 桌面开发工作负载**；
2. **Rust Toolchain**（`rustup`，添加 `aarch64-linux-android` 与 `x86_64-pc-windows-msvc` 目标）及 `flutter_rust_bridge_codegen`；
3. **Android SDK + NDK**（用于编译 Rust `.so` 与 Kotlin `androidx.ink` 层，配一台你的 Android 平板开启无线 ADB 调试即可实时真机调优手写手感）。
