---
name: codex-readaloud
description: 把 Codex 新回复流式朗读，支持开关和音色切换。用户提到朗读、念出来、读给我听、关掉朗读、换男声/女声/方言、试听声音、调语速时使用。
---

# Codex 朗读

独立插件「Codex 朗读」：把新回复随生成进度逐句合成并播放。装好后在 Codex 的插件页显示为独立卡片「Codex 朗读」。

## 工具

| 工具 | 用途 |
|---|---|
| `readaloud_toggle` | 开/关流式朗读 |
| `readaloud_status` | 当前开关、音色、是否正在念 |
| `readaloud_voices` | 列出女声、男声、方言音色 |
| `readaloud_set_voice` | 换音色；可传音色名或“女声/男声/东北话/粤语男声/台湾腔”等 |
| `readaloud_set_rate` | 语速 0.7–1.6 |
| `readaloud_say` | 试听一句话（会临时停下自动朗读，完成后恢复） |

## 音色速查

- **女声**：晓晓（`zh-CN-XiaoxiaoNeural`，温柔自然，默认）、晓伊（`zh-CN-XiaoyiNeural`，灵动甜亮）
- **男声**：云希（`zh-CN-YunxiNeural`，清朗少年）、云扬（`zh-CN-YunyangNeural`，沉稳播音）、云健（`zh-CN-YunjianNeural`，浑厚成熟）、云夏（`zh-CN-YunxiaNeural`，清爽少年）
- **方言**：晓北（东北话女声）、晓妮（陕西话女声）、曉曼/雲龍（粤语女声/男声）、曉臻/雲哲（台湾女声/男声）

## 常用映射

- 「朗读 / 念出来 / 读给我听」→ `readaloud_toggle { enabled: true }`，再简短说明从下一条新回复开始。
- 「别念了 / 关掉朗读」→ `readaloud_toggle { enabled: false }`
- 「换成男声」→ `readaloud_set_voice { voice: "男声" }`（默认给云希；用户要沉稳就云扬，要浑厚就云健）
- 「换成女声」→ `readaloud_set_voice { voice: "女声" }`（默认晓晓；要甜一点给晓伊）
- 「东北话 / 陕西话 / 粤语 / 台湾腔」→ 对应 `晓北 / 晓妮 / 曉曼或雲龍 / 曉臻或雲哲`
- 「听听看 / 试一下这个声音」→ `readaloud_say {}`
- 用户同时说「开启朗读，用 X 的声音」→ 先 `readaloud_set_voice`，再 `readaloud_toggle { enabled: true }`。

## 说明

- 音色来自微软 Edge 在线神经语音（edge-tts），**朗读文字会发给微软语音服务**；不是本机离线合成。用户问隐私时如实说明。
- 自动朗读只读新回复正文；历史消息、用户提问、工具步骤不读，代码块跳过。
- 插件启用后由 MCP 服务按需拉起朗读 worker，关闭开关即停，不常驻托盘，没有独立界面。
