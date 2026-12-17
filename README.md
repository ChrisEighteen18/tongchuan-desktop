# 译澜 LingoWave 2.0.0

译澜是一款免费桌面同传应用。选声音、选两种语言，即可开始。双方可以共用一个麦克风，也可以在同一段视频里交替发言。没有订阅、点数、剩余时间或网页会议入口。

[查看已发布的版本](https://github.com/ChrisEighteen18/tongchuan-desktop/releases) · [测试报告](验证/测试报告.md) · [自动化验收](https://github.com/ChrisEighteen18/tongchuan-desktop/actions/workflows/windows-check.yml)

仅推送代码不会发布安装包。发布 2.0.0 需要对应提交的编译、语音模型、双端打包、Windows 解压启动四项检查全部通过，再由维护者推送 `v2.0.0` 标签。发布流程按提交核对记录，直接使用该次验证过的安装包并附带 SHA-256。

| 平台 | 本地构建文件 | 运行条件 |
| --- | --- | --- |
| macOS | `LingoWave-2.0.0-macOS-arm64.dmg` 或 `LingoWave-2.0.0-macOS-arm64.zip` | Apple 芯片，macOS 26.0 及以上 |
| Windows | `LingoWave-2.0.0-Windows-x64.zip` | Windows 10/11 x64 和支持本机识别、翻译的新版桌面 Chrome |

应用和安装包生成在 `发布包`。Mac 拖入“应用程序”。Windows 完整解压后双击 `LingoWave.exe`，请保留同目录的 `app` 文件夹。Mac 使用本地临时签名，Windows 尚无发行商签名。遇到系统拦截请等待正式签名版。

## 日常使用

1. 选“电脑声音”“麦克风”或“同时收音”。先测试声音，确认有音量变化。只授权需要的音源。Windows 共享时需勾选音频。
2. 选择两种语言。Mac 点“开始同传”，Windows 首次先点“准备语言”。根据系统提示准备本机语言包。准备好后，在同一个音源上说任意一方的语言即可。
3. 可选双语、仅原文、仅译文，点星标保留关键句。悬浮字幕支持锁定和隐藏工具栏，单击字幕即可恢复。Mac 锁定后防止拖动，Windows 由系统管理标题栏，锁定后防止误触控件。
4. 结束后在记录中搜索原文或译文，筛选标记，修改标题，导出 TXT 或 SRT。TXT 包含方向和标记，SRT 保留纯字幕。生成标题优先使用已安装的本机模型，不可用时摘取简短发言。用户编辑的多行标题完整保存。
5. 详细操作见 [Mac 使用说明](使用说明.txt) 和 [Windows 使用说明](Windows/使用说明.txt)。

## 语言和识别边界

界面提供简体中文、英语、德语、法语、日语、西班牙语和意大利语。可选同传语言另含韩语。每种语言组合的实际可用性取决于系统、语言包和本地设备限制。Mac 选同一种语言时仅转写。

- 每个音源分别识别两种语言，比较声学置信度、文字和语种证据。相反方向使用独立翻译队列。未能翻译时保留原文。短语、同语系、重叠发言、外放回声和一句内混杂多种语言仍可能造成错误。
- Mac 使用原生 SwiftUI 和 AppKit、系统音频捕获、SpeechAnalyzer 和 Translation。macOS 26.4 及以上请求高保真翻译策略。实际使用哪种模型取决于设备。标题使用可用的 Foundation Models。
- Windows 使用原生 x64 启动器和独立 Chrome 应用窗口。通过 Web Audio 分离声音，使用 `processLocally`、Translator 和可用的 LanguageDetector。悬浮窗依赖 Document Picture-in-Picture，生成式标题依赖已安装的 Summarizer。选定语种缺少本机模型或设备并发能力不足时会提示，不会自动改用远程识别。

## 账号和数据

访客可直接使用。用邮箱或中国大陆手机号创建的账号只用于本机记录隔离，需要密码。密码无法找回。应用不验证手机号或邮箱归属，不连接外部账号或手机端同步服务。

语音不会存为录音。Mac 访客历史为本机明文，密码账号的新记录加密保存。Windows 记录依赖 Chrome 配置文件，清除浏览数据可能丢失记录。为兼容 1.x，保留历史数据目录、数据库标识和旧密钥的认证上下文。导出文件为明文。

## 构建与复测

在 Apple 芯片 Mac 上准备 macOS 26.4 或更新 SDK、Swift、Clang、Python 3 和 Node.js 22 以上版本。应用不依赖 npm 包。完整 DOM 测试另用 jsdom 22.1.0。

```bash
mkdir -p .build/dom .build/screens
npm install --prefix .build/dom --ignore-scripts --no-audit --no-fund jsdom@22.1.0
export NODE_PATH="$PWD/.build/dom/node_modules"
PREVIEW_DIR="$PWD/.build/screens" ./Scripts/test.sh --dom
./Scripts/build.sh
./Scripts/dmg.sh
python3 Windows/scripts/package.py
./Scripts/verify.sh
```

`Scripts/verify.sh` 检查哈希、应用签名、语言资源、DMG 内容、ZIP 解压一致性及 Windows 文件清单。Windows 原生构建见 [启动器说明](Windows/launcher/README.md)。Windows 工作流分别运行原生编译与窗口启动、前端自动化、Chrome 本机模型验收。任一项缺失都不会记为通过。通过后仍需单独触发发布。

## 语音验收

- `./Scripts/quality.sh --app` 生成独立验收应用 `.build/acceptance/LingoWaveQA.app`。打开后先检查已安装的语言资源，必要时点“准备系统语言包”，再运行“实时检查”。它将同一条连续合成音轨交给正式双语识别管线，核对判向、原文和译文。加速检查用于定位延迟结果和串句。测试不访问麦克风，不使用真实会议数据。
- `./Scripts/quality.sh --batch-app` 生成 `.build/acceptance/StreamTest.app`。打开后按需准备系统模型，交替运行两轮加速和两轮实时测试。逐句记录位于 `.build/acceptance/stream-check.log`。请检查末尾是否为 `Completed: 4/4 rounds passed`，并复核实际译文。每次打开会更新日志。
- `./Scripts/quality.sh` 是命令行严格检查。缺资源、超时、少句、方向或关键语义不正确均返回非零。命令行环境不能访问系统服务时，使用上面的图形应用实测，保留实际结果。
- Windows 在相同 Chrome 环境打开 `Windows/tests/quality.html`，检查中英语音包可用性并实际翻译双向固定文本。该页面只使用已安装的模型，不采集声音。另需从真实启动器进入，分别核验三种声音来源的交替发言。
- GitHub Actions 的 `models` 作业在 Windows x64 新建一次性 Chrome 配置。在桌面端使用的本地文件环境中，先创建两个方向的翻译器，核对八条实际译文，再安装语音包。电脑声音和麦克风各使用一条合成音轨，先后以相反顺序播放中英文，最后同时播放两条音轨。每条轨道均须独立完成双向识别和翻译。输入由 Piper 在临时目录合成，模型权重按 SHA-256 核对，音频和生成器均不进入安装包。`lingowave-model-check.json` 保留模型状态、候选文本和最终译文。临时回环地址仅供排查权限差异。
- 实地验证还应检查权限、暂停和恢复、长会话、真实对话、跨应用悬浮字幕与安装流程。正式签名或公证后需要重新核对文件与校验值。模拟回调、未安装、跳过或只有编译通过均不能证明实际翻译质量。
