# Windows 便携版封装

Flutter 不支持从 Linux/macOS 交叉编译 Windows 桌面程序（`flutter build windows` 需要 Windows + Visual Studio）。
如果手上没有 Windows 机器，可以用这里的方案产出一个可双击运行的 Windows 版本：
**Electron 外壳 + 同一份 Flutter Web 产物**。功能与 Web 版一致，代价是体积更大、启动稍慢。

> 想要原生版本，请在 Windows 上执行 `flutter create --platforms=windows .` 补上 `windows/` 工程，
> 然后用 `flutter build windows --release` 构建，产物在 `build/windows/x64/runner/Release/`。

## 构建

```bash
bash packaging/windows-electron/build.sh 1.0.0
# 产物：dist/folio-office-windows-x64-1.0.0.zip
```

脚本做四件事：

1. `flutter build web --release`；
2. 从镜像下载 Electron 的 `win32-x64` 运行时；
3. 把 Web 产物、`main.js`、图标装进 `resources/app/`，重命名 `electron.exe`，裁掉多余语言包；
4. 打成 zip（解压即用的文件夹，不是安装程序）。

可选：`cd packaging/windows-electron && npm i` 后用 `node patch-exe.mjs` 替换 exe 图标与版本信息，
脚本检测到 `node_modules/resedit` 会自动执行这一步。它直接改写 PE 资源节，无需 wine 或 rcedit。

## 外壳做了什么

- 起一个只监听 `127.0.0.1` 随机端口的静态服务，把 `resources/app/web` 喂给窗口（`file://` 下 CanvasKit 加载不了）；
- 另存 docx/xlsx/pptx 走系统保存对话框，完成后提示路径并可打开所在文件夹；
- 单实例运行，重复双击只把已有窗口提到前面；
- 去掉菜单栏，窗口标题交给应用自己控制。

## 注意

- 没有代码签名证书，首次运行会触发 SmartScreen「已保护你的电脑」，点「更多信息 → 仍要运行」。
- `Folio Office.exe` 与同目录的 dll、pak、locales 是一个整体，不能单独移动 exe。
- 用户数据（最近文件索引等）存在 `%APPDATA%\Folio Office`，删掉文件夹即完成卸载。
