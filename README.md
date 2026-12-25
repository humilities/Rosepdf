# RosePDF

> **Painted Atmosphere, Living Restraint — 为书籍精读、学术论文研读与平板手写批注而生的跨端 PDF 阅读工作台。**

**RosePDF** 是一款面向 **Windows 桌面端** 与 **Android 平板端（深度手写笔适配）** 的个人高颜值 PDF 阅读与知识流工具，原生承接 [`humilities/themes`](https://github.com/humilities/themes) 中的 **Prussian Blossom（普鲁士蓝晒 · 画境留白）** 设计语言，并与 **Zotero**、**Obsidian** 形成无缝双向闭环。

---

## 核心特性蓝图

- **双栖阅读模式**：
  - **书籍模式**：自动切白边、双页对开、Shader 级护眼纸张着色（保留插图原色）、阅读进度与沉浸书架。
  - **论文模式**：双栏智能贴合、同文档分屏对照、参考文献 `[12]` / 图表 `Fig. 3` 悬浮原位预览、矩形公式/图表摘录、页边留白扩展（Margin Expansion）、划词翻译与 AI 解读。
- **平板原生级手写体验**：
  - 120Hz 压感与倾角矢量墨迹、严格防误触（笔写 / 指滑分离）、Android 前缓冲低延迟渲染（`androidx.ink`）、笔势直接高亮/圈选摘录。
- **Prussian Blossom 美学体系**：
  - 日夜双生镜像（昼·宣纸青花 `#f5f3ee` / 夜·普鲁士蓝晒 `#071e36`）、91–92% 黄金轻透玻璃悬浮层、画作原生低刺眼荧光笔色板、WCAG 对比度校验。
- **Zotero × Obsidian 知识闭环**：
  - 零后端 WebDAV / Syncthing 同步，PDF 原文件只读 + 边车 JSON/SQLite 增量合并；
  - Zotero 元数据与集合同步；
  - Obsidian Markdown 模板自动导出与 `rosepdf://` 精准定位回链。

---

## 系统架构概览

```mermaid
flowchart TB
    subgraph UI["表现层 · Flutter 3 (Impeller 120Hz)"]
        Shell["Prussian Blossom 主题引擎 + 纸张 Shader"]
        Reader["双栖阅读画布 (书籍 / 论文 / 同文档分屏)"]
        InkUI["手写墨迹层 (Windows Ink / Android FrontBufferedRenderer)"]
    end

    subgraph Bridge["零拷贝桥接 · flutter_rust_bridge"]
        FFI["Async Stream / Zero-Copy Buffer"]
    end

    subgraph Core["核心引擎层 · Rust (rose_core)"]
        PDF["PDFium 瓦片渲染与锚点解析"]
        Store["BLAKE3 文档指纹 + SQLite / 边车 JSON"]
        Sync["WebDAV / Syncthing CRDT 增量同步"]
        Eco["Zotero 读取器 + Obsidian 双向回链导出"]
    end

    UI --> Bridge
    Bridge --> Core
```

---

## 快速开始（Milestone M0 已落地）

> Windows 首次编译 Flutter 插件需在系统设置中开启一次 **开发者模式**（`start ms-settings:developers`）。

```powershell
# 1. 校验 Prussian Blossom WCAG 对比度红线
python scripts/verify_theme.py

# 2. 运行 Rust 核心引擎单元测试（BLAKE3 指纹 / SQLite LWW 同步 / Obsidian 无损导出）
cd rust/rose_core && cargo test

# 3. 运行 Flutter 静态检查与主题/界面测试
cd ../../app && flutter analyze && flutter test

# 4. 一键构建 Windows Release 并打包 rose_core.dll
cd .. && .\scripts\build_windows.ps1 -Mode release

# 5. 一键交叉编译 librose_core.so (arm64-v8a) 并打出 OPPO Pad 5 / Android Release APK
.\scripts\build_android.ps1          # 仅打包 APK
.\scripts\build_android.ps1 -Install # 打包并通过 adb 直装已连接的平板
```

---

## 文档导航

- **[UI 与交互设计规范 (`docs/UI_DESIGN_SPEC.md`)](./docs/UI_DESIGN_SPEC.md)** — 极简 Prussian Blossom 视觉体系、macOS 质感微动效、以及 Windows 桌面 vs. OPPO Pad 5 平板双生态分治规范
- **[架构与设计指导文档 (`docs/ARCHITECTURE_AND_DESIGN_GUIDE.md`)](./docs/ARCHITECTURE_AND_DESIGN_GUIDE.md)** — 付费 PDF 阅读器市场调研、四层混合架构、手写笔与 Zotero/Obsidian 闭环路线图

---

## 技术栈速览

| 层级 | 选型 | 职责 |
| :--- | :--- | :--- |
| **UI 与跨端交互** | **Flutter 3 (Dart · Impeller)** | Windows + Android 统一高帧率界面、自定义 Shader 纸张滤镜、流畅触控手势 |
| **平板超低延迟墨迹** | **Kotlin (`androidx.ink`) / Windows Ink** | 仅 200 行级原生预测笔迹前缓冲层，提交后合入矢量墨迹库 |
| **核心业务与数据引擎** | **Rust (`rose_core`)** | 文档指纹、SQLite/边车存储、同步合并、切白边、全文索引、Zotero/Obsidian 对接 |
| **PDF 解析与渲染** | **PDFium (Apache 2.0)** | Chrome 同源工业级渲染引擎，瓦片分级渲染与高精度文本/坐标提取 |
| **设计语言基准** | **Prussian Blossom + Newsprint + Prism Glass** | 源自 `humilities/themes` 的色板、排印与空间留白范式 |

---

## License

TBD (Personal Project · Planned MIT / Apache-2.0)
