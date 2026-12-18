# Folio Office

一个基于 **Flutter** 的跨平台办公套件：界面参照 **WPS Office**（功能区、文件后台、多文档标签、状态栏），
文件处理参照 **Univer**（命令式模型 + 稀疏单元格 + 公式引擎）与 **LibreOffice**（过滤器注册表 + OPC 打包）。

支持 **文字 / 表格 / 演示** 三个模块，可双向读写真实的 `.docx`、`.xlsx`、`.pptx` 文件，并只读导入旧版二进制与 WPS 私有格式（`.doc / .wps / .wpt`、`.xls / .et / .ett`、`.ppt / .dps / .dpt`）。

## 界面

| 文字 | 表格 |
| --- | --- |
| ![文字](docs/writer.png) | ![表格](docs/sheets.png) |

| 演示 | 打开文件 |
| --- | --- |
| ![演示](docs/slides.png) | ![打开](docs/open-dialog.png) |

```
lib/
├── core/                    # 与 UI 无关的基础设施
│   ├── document.dart        # OfficeDocument：快照式撤销栈、脏标记、统计信息
│   ├── units.dart           # twips / pt / px / EMU / 半磅 换算，纸张与页边距
│   ├── filter.dart          # OfficeFormat + OfficeFilter + FilterRegistry（检测打分）
│   ├── document_service.dart# 打开/保存的统一入口，UI 不直接接触具体过滤器
│   └── io/                  # OPC 包读写（archive + xml），平台 IO（web / io 条件导入）
├── model/
│   ├── text/                # TextDocument：段落块、字符 run、表格块
│   ├── sheet/               # Workbook / Sheet（稀疏矩阵）、公式解析与求值、数字格式
│   └── slide/               # Presentation / Slide / SlideShape
├── filters/
│   ├── ooxml/               # docx / xlsx / pptx 过滤器
│   ├── legacy/              # OLE2 容器 + doc / xls / ppt / wps / et / dps 只读导入
│   ├── text/                # csv / txt / html / 原生 folio
│   └── builtin_filters.dart # 启动时集中注册，对应 LibreOffice 的 SfxFilterContainer
└── ui/
    ├── app/                 # 主题（WPS 令牌）、AppState、MaterialApp
    ├── common/              # 功能区控件、色板对话框、通用对话框与按钮
    ├── shell/               # 标题栏、文档标签、功能区、文件后台、打开/保存对话框、起始页
    ├── writer/              # 分页 WYSIWYG 文字编辑器
    ├── sheets/              # 自绘表格网格、公式栏、工作表标签
    └── slides/              # 缩略图栏、画布、形状变换、放映视图
```

## 功能

**文字（Writer）**
- 分页版式：以与编辑器相同的 `TextSpan` 测量行高，页边距/纸张来自 `PageSetup`
- 段落样式：正文、标题 1–3、项目符号、编号、引用；对齐、行距、缩进
- 字符格式：字体、字号、加粗、倾斜、下划线、删除线、颜色、突出显示
- 回车分段（换行符不会进入模型）、表格块编辑、页眉页脚与页码
- 导入 `w:pStyle`、`w:rPr`、`w:tbl`、`w:sectPr`，导出完整 OOXML 包

**表格（Sheets）**
- 自绘网格：窗口化绘制、合并单元格、冻结窗格、列宽行高拖拽、填充柄
- 公式引擎：词法/语法分析 + 递归下降求值，约 60 个内置函数（SUM/IF/VLOOKUP/INDEX/MATCH/TEXTJOIN…），支持循环引用检测
- 数字格式：常规/数值/货币/会计/百分比/日期/时间/科学计数/文本
- 单元格样式、边框、排序、清除、复制粘贴、插入删除行列
- 多格选区浮出快捷工具条（加粗 / 倾斜 / 下划线 / 填充 / 合并 / 清除格式 / 复制）
- 单元格右键菜单：剪贴板、插入删除行列、合并、填充色、清除；行列表头各有独立菜单（插入、删除、冻结、排序）
- 与 `xlsx` 互通：共享字符串、样式表（字体/填充/边框/xf）、列宽、合并、冻结、公式

**演示（Slides）**
- 缩略图栏、画布缩放、形状（矩形/圆角/椭圆/直线/文本框）插入与拖拽缩放
- 就地文本编辑、层级调整、背景与主题色、备注栏、全屏放映（方向键/空格/Esc）
- 与 `pptx` 互通：`sldSz`、占位符继承（无 `a:xfrm` 时按版式推导）、`txBody` 段落与 run、主题与母版

**外壳（Shell）**
- WPS 风格：标题栏、多文档标签（脏标记/关闭）、功能区（可折叠）、文件后台、起始页、状态栏（字数/页码/缩放）
- 快捷键：`Ctrl+S` 保存、`Ctrl+Shift+S` 另存为、`Ctrl+O` 打开、`Ctrl+N` 新建、`Ctrl+W` 关闭、`Ctrl+Z/Y` 撤销重做、`Ctrl+B/I/U` 字符格式

## 文件格式

| 格式 | 扩展名 | 导入 | 导出 | 说明 |
| --- | --- | --- | --- | --- |
| Word 文档 | `.docx` | ✅ | ✅ | WordprocessingML，含样式/编号/表格/节属性 |
| Excel 工作簿 | `.xlsx` | ✅ | ✅ | SpreadsheetML，含共享字符串/样式/公式/合并/冻结 |
| PowerPoint 演示 | `.pptx` | ✅ | ✅ | PresentationML，含母版/版式/主题 |
| Word 97-2003 | `.doc` / `.wps` / `.wpt` | ✅ | — | OLE2 + 分片表提取段落文本（不保留字符/段落格式与图片） |
| Excel 97-2003 | `.xls` / `.et` / `.ett` | ✅ | — | BIFF8：SST、数值/RK、公式缓存值、字体/对齐、合并、列宽行高 |
| PowerPoint 97-2003 | `.ppt` / `.dps` / `.dpt` | ✅ | — | 从 SlideContainer 文本记录提取标题与正文（按纯文本重排） |
| CSV | `.csv` | ✅ | ✅ | 分隔符自动识别，RFC 4180 引号转义 |
| 纯文本 | `.txt` | ✅ | ✅ | UTF-8 |
| 网页 | `.html` | — | ✅ | 内联样式的富文本导出 |
| Folio 原生 | `.folio` | ✅ | ✅ | JSON，保留完整模型（三个模块通用） |

过滤器通过 `OfficeFilter.match()` 打分（扩展名 40 分、内容族 60 分）选择实现，
新增格式只需实现 `OfficeFilter` 并注册到 `registerBuiltinFilters()`。

**关于旧版 / WPS 格式**：`lib/core/io/cfb.dart` 实现了 OLE2 复合文档读取，`lib/filters/legacy/`
下的三个解析器负责只读导入。旧版二进制格式只支持导入，另存为时仍输出 `docx/xlsx/pptx`。
`.wps/.et/.dps` 如果实际是 OOXML（zip）内容会自动走对应的 OOXML 过滤器；如果是 WPS 私有 OLE
容器且没有标准 `WordDocument` / `Workbook` / `PowerPoint Document` 流，则退回到从流中恢复可读文本。

## 运行与构建

使用 **Flutter 3.7.12（Dart 2.19）**。`pubspec.yaml` 的 SDK 约束保持 `>=2.17.0 <3.0.0`，
所以不使用 Dart 3 的 Flutter 版本；鸿蒙构建也使用同代的 OpenHarmony Flutter 分支。
所有平台共用同一份 Flutter 原生代码（自绘表格、分页文字排版、幻灯片画布），
桌面端分别是 C++（Windows）、GTK（Linux）、Cocoa（macOS）runner，**没有 WebView / Electron 外壳**。

| 平台 | 构建命令 | 产物 |
| --- | --- | --- |
| Web | `flutter build web --release` | `build/web/` |
| Android | `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| Linux | `flutter build linux --release` | `build/linux/x64/release/bundle/` |
| Windows | `flutter build windows --release` | `build/windows/runner/Release/`（`FolioOffice.exe`、`flutter_windows.dll`、`data/`） |
| macOS | `flutter build macos --release` | `build/macos/Build/Products/Release/folio_office.app` |
| iOS | `flutter build ios --release --no-codesign` | `build/ios/iphoneos/Runner.app` |
| HarmonyOS | `flutter build hap --release` | `ohos/entry/build/default/outputs/default/entry-default-unsigned.hap` |

- **Android**：JDK 17、Android SDK Platform 33、Build-Tools 33.0.2。包名 `com.folio.office`，
  minSdk 16，targetSdk 31。打开与保存走系统文档选择器（`ACTION_OPEN_DOCUMENT` / `ACTION_CREATE_DOCUMENT`），
  不申请存储权限。
- **Windows**：`windows/` 是完整的 Flutter 原生桌面工程（Visual Studio 2022 +「使用 C++ 的桌面开发」），
  产物目录解压即用、不是安装程序。CI 里用 `windows-2022` runner 构建并打成 zip。
- **Linux**：需要 `ninja-build`、`libgtk-3-dev` 与对应编译器的 C++ 运行库。
- **macOS / iOS**：产物未签名（ad-hoc / `--no-codesign`），在本机首次运行需要在
  「系统设置 → 隐私与安全性」放行；iOS 安装到真机需要自备开发者证书重签。
- **HarmonyOS**：需要 [OpenHarmony 版 Flutter SDK](https://gitee.com/openharmony-sig/flutter_flutter)
  `3.7.12-ohos` 分支、HarmonyOS Command Line Tools（5.0.5.200，SDK API 13）与 JDK 17。
  `flutter build hap --release` 产出的是未签名 HAP：用 DevEco Studio 打开 `ohos/` 工程勾选自动签名后可装到设备，
  正式签名需要华为开发者证书，无法在 CI 中完成。

## 自动化构建与发布

`.github/workflows/release.yml` 在 push `main`、推送 `v*` 标签或手动触发时，并行构建 7 个平台
（Web / Android / Linux / Windows / macOS / iOS / HarmonyOS），全部成功后自动发布到 GitHub Releases：

- push `main` → 更新 `nightly` 预发布，覆盖全部 7 个产物；
- 推送 `v1.0.0` 形式的标签 → 发布对应正式版本（版本号取自 workflow 的 `VERSION`，与 `pubspec.yaml` 保持一致）。

各平台产物命名：`folio-office-1.0.0-{android.apk, web.zip, linux-x64.tar.gz, windows-x64.zip, macos.zip, ios-unsigned.ipa, harmonyos-arm64-unsigned.hap}`。
最新产物见 [Releases](https://github.com/XRC111-code/folio-office/releases)。

`.github/workflows/ci.yml` 在 push / PR 上运行 `flutter analyze` 与 `flutter test`。

## 测试

```bash
flutter analyze
flutter test
```

- `test/formula_test.dart`：公式求值、循环引用、CSV 解析、数字格式
- `test/writer_test.dart`：段落输入、回车分段、撤销
- `test/filters_test.dart`：docx / xlsx / pptx / csv / folio 的导出导入往返

## 界面字体

UI 默认字体是 **HarmonyOS Sans SC**，字体文件随包分发（`assets/fonts/`，三个字重：
Regular 400 / Medium 500 / Bold 700），因此 Web、Windows、Android、Linux 上的界面
字形完全一致，不依赖系统是否装了这款字体。

`Wps.uiFont` 与 `Wps.uiFontFallback` 是唯一的字体入口：主题、`Wps.base()`、表格
表头绘制都从这里取族名，改字体只需要动这两个常量。文档内容字体与界面字体相互独立——
新建文字文档仍是宋体、演示仍是微软雅黑，避免导出的 docx / pptx 因缺字体而在 Word 里变样。

三个字重合计 23.6 MB，是产物体积的主要增长项：Web 构建产物 7.5 MB → 45 MB，APK 19.6 MB → 36.3 MB，
Windows 原生 zip 26.9 MB，Linux 25.4 MB，macOS 35.7 MB，iOS 38.3 MB，HarmonyOS HAP 41.8 MB。
布局上的代价只有两处需要留意：功能区在 1280 px 宽度下仍不换行；窄屏（< 620 px）的
标签栏和状态栏按原规则隐藏次要元素后没有出现溢出。

字体版权归华为终端有限公司所有，按 [HarmonyOS Sans Fonts License Agreement](assets/fonts/HarmonyOS_Sans_LICENSE.txt)
随本软件分发，未作修改；该许可要求显著标注，软件内「文件 → 关于」页有对应声明。
字体文件不在 MIT 许可范围内。

## 设计说明

- **撤销栈**：文档级快照（`pushUndo` / `pushUndoState`），连续按键按 600 ms 合并为一步，
  与 Univer 的 command/mutation 模型目标一致，但实现更轻。
- **过滤器**：`OfficeFilter` 负责 `match / import / export`，`FilterRegistry` 负责检测与默认导出格式，
  对应 LibreOffice 的 `SfxFilter` + `SfxFilterContainer`。
- **OPC**：`OoxmlPackage` 解析 `[Content_Types].xml` 与 `.rels` 关系图，`OoxmlWriter` 负责重新打包，
  三个 OOXML 过滤器共享同一套读写原语。
- **编辑器**：每个段落一个 `TextField`，输入期间只在停止输入 320 ms 后重排版，
  避免输入焦点在重建中抖动（Web 引擎在重建时会重新挂载 DOM 输入框，导致丢字）。
- **窄屏**：标题栏隐藏搜索与窗口按钮，新建卡片切为两列，最近文件与示例改为纵向堆叠，
  文字页保持 A4 宽度并可横向滚动，演示缩略图栏在 700 px 以下收起。
- **交互取舍（借鉴 Univer）**：选区工具条只放 7 个高频动作，其余留在功能区；
  上方被表头挡住时自动翻到选区下方。右键菜单按「剪贴板 / 结构 / 格式」分组，
  行列表头只显示与该方向相关的项，避免长菜单在小屏上被裁切。

## 目录之外

- `windows/`、`linux/`、`macos/`、`ios/`、`ohos/`：各平台原生 runner 工程（窗口标题、初始尺寸、图标与权限配置）。
- `.github/workflows/ci.yml`：push / PR 上的静态检查与单元测试。
- `.github/workflows/release.yml`：七平台并行构建，自动发布 GitHub Release（`main` → `nightly`，`v*` 标签 → 正式版）。

## 许可证

[MIT](LICENSE)。

界面风格参考 WPS Office，文件处理思路参考 Univer 与 LibreOffice，但代码均为独立实现，
与上述产品及其所属公司无任何关联，也未使用其源码或资源。
