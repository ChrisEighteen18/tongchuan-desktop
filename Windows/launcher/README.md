# 音诺同传 Windows 启动器

适用于 Windows 10 或 11 x64，需已安装桌面版 Google Chrome。请先将分发包完整解压到本机磁盘，使 `InnAIOLive.exe` 和 `app` 文件夹处于同一目录。启动入口是 `app\index.html`。

启动器按顺序检查常用程序安装目录、当前用户和本机的 Chrome App Paths 注册表项。它使用宽字符 Windows API 读取路径，将页面路径转换为 UTF-8 百分号编码的本地 URL，并用 `ShellExecuteW` 打开 Chrome 独立应用窗口。唯一的浏览器参数是 `--app=file:///...`。启动器不发起网络请求，不需要管理员权限，也不会安装浏览器。浏览器中的语音和翻译功能取决于应用实现、浏览器版本及授权状态。

## 在 Windows 原生构建

安装 Visual Studio 的「使用 C++ 的桌面开发」组件和 Windows SDK。在 x64 Native Tools Command Prompt 中进入当前目录，运行以下命令。仓库中的 `app.ico` 可直接用于资源编译。

```bat
rc /nologo /fo app.res app.rc
cl /nologo /O1 /W4 /utf-8 /MT /DUNICODE /D_UNICODE /Fe:InnAIOLive.exe launcher.c app.res user32.lib advapi32.lib shell32.lib /link /MACHINE:X64 /SUBSYSTEM:WINDOWS /DYNAMICBASE /HIGHENTROPYVA /NXCOMPAT /MANIFEST:NO
dumpbin /headers /imports InnAIOLive.exe
```

`app.rc` 已将使用当前用户权限的 `app.manifest` 嵌入资源。链接时关闭额外生成的清单，避免重复。MSVC 构建采用标准运行时和 `wWinMain` 入口。

## 在 macOS 离线交叉构建

需要 Apple Clang、Xcode Command Line Tools、Python 3.9 或以上版本，以及同一项目下的 `../../Resources/AppIcon.icns`。在本目录运行以下命令。

```sh
python3 build.py
python3 test.py
```

`build.py` 使用 Clang 的 Windows x64 目标编译当前的 `launcher.c`，从项目图标读取五种尺寸，输出 `app.ico` 和 `InnAIOLive.exe`。脚本内的静态链接逻辑仅支持当前启动器的 COFF 结构和固定 Windows API 导入表。构建使用相同工具版本和相同输入可复现。Windows 原生构建采用不同编译器和运行时，产物哈希会有差异。

`test.py` 在 macOS 上用模拟的 Windows API 运行同一份路径处理代码，并校验交叉构建产物的 PE32+ 结构、程序权限、导入、图标、异常表和重定位表。它不会启动 Chrome 或请求音频权限。

## 分发前实机验证

在 Windows x64 上将完整包解压到带中文、空格及 # 号的目录，确认双击后 Chrome 打开独立应用窗口，且权限提示、音频捕获和字幕流程正常。另用临时副本分别检查缺失页面、未安装 Chrome 两种情况。交叉构建文件未作 Authenticode 签名。对外正式发布前应由发行方完成签名和实机验证。
