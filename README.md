# Codex 朗读（codex-readaloud）

把 Codex 新回复随生成进度逐句合成并朗读的独立插件。装好后在 Codex「插件」页显示为「Codex 朗读」。

- 可随时开关；默认关闭。
- 只朗读**当前对话里新出现的回复正文**，不读历史消息、你的提问、工具步骤、输入框草稿，也不读插件页等非对话界面。
- 代码块自动略过；支持语速 0.7–1.6。
- 使用微软 Edge 神经网络语音（`edge-tts`），音色自然，可选男声、女声、方言。

## 音色

| 分组 | 音色 | id | 特点 |
|---|---|---|---|
| 女声 | 晓晓（默认） | `zh-CN-XiaoxiaoNeural` | 温柔自然 |
| 女声 | 晓伊 | `zh-CN-XiaoyiNeural` | 灵动甜亮 |
| 男声 | 云希 | `zh-CN-YunxiNeural` | 清朗少年 |
| 男声 | 云扬 | `zh-CN-YunyangNeural` | 沉稳播音 |
| 男声 | 云健 | `zh-CN-YunjianNeural` | 浑厚成熟 |
| 男声 | 云夏 | `zh-CN-YunxiaNeural` | 清爽少年 |
| 方言 | 晓北 | `zh-CN-liaoning-XiaobeiNeural` | 东北话女声 |
| 方言 | 晓妮 | `zh-CN-shaanxi-XiaoniNeural` | 陕西话女声 |
| 方言 | 曉曼 / 曉佳 | `zh-HK-HiuMaanNeural` / `zh-HK-HiuGaaiNeural` | 粤语女声 |
| 方言 | 雲龍 | `zh-HK-WanLungNeural` | 粤语男声 |
| 方言 | 曉臻 / 曉雨 | `zh-TW-HsiaoChenNeural` / `zh-TW-HsiaoYuNeural` | 台湾女声 |
| 方言 | 雲哲 | `zh-TW-YunJheNeural` | 台湾男声 |

## 安装

要求：Windows 10/11、Codex 桌面端（支持本地插件与 UIA 的版本）、Node.js、PowerShell、联网；`uv`（或 Python 3.10+）用于创建 `edge-tts` 运行环境，`ffmpeg` 用于解码音频。

```powershell
# 1. 建立插件私有 Python 环境并安装 edge-tts（会放在 %LOCALAPPDATA%\CodexReadAloud\tts-venv）
cd plugins\codex-readaloud
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1
# 若 Python 不在 PATH：加 -BasePython "C:\Python312\python.exe"；uv 可通过环境变量 UV_EXE 指定
# ffmpeg 用 PATH / %USERPROFILE%\dev\bin\ffmpeg.exe / CODEX_READALOUD_FFMPEG 指定

# 2. 把本仓库作为 marketplace 添加，再安装插件
cd ..\..
codex plugin marketplace add .
codex plugin add codex-readaloud@codex-readaloud
```

重启 Codex 或新开对话后，在「插件」页应看到「Codex 朗读」。

## 工具（MCP）

| 工具 | 用途 |
|---|---|
| `readaloud_toggle` | 开/关流式朗读 |
| `readaloud_status` | 开关、音色、是否正在念、最近错误 |
| `readaloud_voices` | 列出女声、男声、方言 |
| `readaloud_set_voice` | 换音色；可传 id、中文名或“女声/男声/东北话/粤语男声/台湾腔”等 |
| `readaloud_set_rate` | 语速 0.7–1.6 |
| `readaloud_say` | 试听一句（会临时停自动朗读，完成后恢复） |

对话示例：「开启朗读，用云希的声音」「换成东北话」「换成女声」「说慢一点」「试听一下」「关掉朗读」。

## 工作方式

- 插件 MCP 服务按需启动内部 worker；关闭开关即停，无独立窗口、无托盘。
- worker 通过 Windows UI Automation 读取 Codex 对话滚动区里**新出现/正在变长**的回复段落（普通文字与列表项），切句后送进合成队列。它只接受 `thread-scroll-container` 里的内容，因此不会读取输入框/联想候选、工具状态或插件页。
- `edge_player.py` 常驻：句段一边生成，一边并发向 `edge-tts` 请求 MP3，`ffmpeg` 解码成 WAV，然后按顺序播放；下一句会提前合成。
- 数据目录：`%LOCALAPPDATA%\CodexReadAloud`；音频临时文件播完即删。

## 隐私与已知边界

- **文字会发给微软 Edge 在线语音服务**（这是神经音色的来源），不是离线合成；介意时请关闭朗读。
- 首次合成有约 2–5 秒网络延迟；断网时 `player.json.lastError` 记录错误，不会偷偷换成机械的系统旧声线。
- 依赖 Codex 桌面端以 UI Automation 暴露对话正文；若未来 Codex 改动界面结构导致读不到，需要更新 `readaloud-worker.ps1` 的选择器。
- 仅 Windows 实现（PowerShell + UI Automation + winsound）。

## 目录

```text
.agents/plugins/marketplace.json
plugins/codex-readaloud/
  .codex-plugin/plugin.json
  .mcp.json
  skills/codex-readaloud/SKILL.md
  server/readaloud-server.cjs
  server/readaloud-worker.ps1
  server/edge_player.py
  server/voices.cjs
  assets/icon.png
  scripts/install.ps1
```
