'use strict';
// Codex 朗读 MCP server: neural streaming read-aloud, managed as a plugin sidecar.
const fs = require('fs'), os = require('os'), path = require('path'), { spawn, spawnSync } = require('child_process');
const { VOICES, DEFAULT_VOICE, resolveVoice } = require('./voices.cjs');
const PLUGIN_DIR = path.resolve(__dirname, '..');
const WORKER = path.join(__dirname, 'readaloud-worker.ps1'), PLAYER = path.join(__dirname, 'edge_player.py');
const HOME = process.env.CODEX_READALOUD_HOME || path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), 'AppData', 'Local'), 'CodexReadAloud');
const STATE_FILE = path.join(HOME, 'state.json'), STATUS_FILE = path.join(HOME, 'status.json'), PLAYER_FILE = path.join(HOME, 'player.json');
const PID_FILE = path.join(HOME, 'worker.pid'), WLOG = path.join(HOME, 'worker.log'), PLOG = path.join(HOME, 'player.log');
const PYTHON = process.env.CODEX_READALOUD_PYTHON || path.join(HOME, 'tts-venv', 'Scripts', 'python.exe');
const PS = process.env.SystemRoot ? path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe') : 'powershell.exe';
try { fs.mkdirSync(HOME, { recursive: true }); } catch {}
const clamp = (v, lo, hi, fb) => { const n = Number(v); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : fb; };
function defaults() { return { enabled: false, voice: DEFAULT_VOICE, rate: 1.05, revision: 0 }; }
function normalize(raw) { const d = defaults(); raw = raw && typeof raw === 'object' ? raw : {}; const v = resolveVoice(raw.voice) || VOICES.find(x => x.id === DEFAULT_VOICE); return { enabled: raw.enabled === true, voice: v.id, rate: clamp(raw.rate, .7, 1.6, d.rate), revision: Number(raw.revision) || 0 }; }
function readState() { try { return normalize(JSON.parse(fs.readFileSync(STATE_FILE, 'utf8'))); } catch { return defaults(); } }
function writeState(s) { s.revision = (Number(s.revision) || 0) + 1; fs.writeFileSync(STATE_FILE + '.tmp', JSON.stringify(s, null, 2), 'utf8'); try { fs.renameSync(STATE_FILE + '.tmp', STATE_FILE); } catch { fs.writeFileSync(STATE_FILE, JSON.stringify(s, null, 2), 'utf8'); } return s; }
function readJson(file) { try { return JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '')); } catch { return null; } }
function pidAlive(pid) { try { if (!pid || !Number.isFinite(pid)) return false; process.kill(pid, 0); return true; } catch { return false; } }
function workerPid() { try { return parseInt(fs.readFileSync(PID_FILE, 'utf8').trim(), 10) || 0; } catch { return 0; } }
function isRunning() { return pidAlive(workerPid()); }
function startWorker() {
  if (isRunning()) return workerPid();
  for (const f of [STATUS_FILE, PLAYER_FILE]) { try { fs.unlinkSync(f); } catch {} }
  const child = spawn(PS, ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', WORKER, '-ParentPid', String(process.pid), '-StatePath', STATE_FILE, '-StatusPath', STATUS_FILE, '-LogPath', WLOG, '-PythonExe', PYTHON], { windowsHide: true, stdio: 'ignore', env: { ...process.env, CODEX_READALOUD_HOME: HOME } });
  child.unref(); try { fs.writeFileSync(PID_FILE, String(child.pid), 'utf8'); } catch {} return child.pid;
}
function stopWorker() {
  const pl = readJson(PLAYER_FILE); if (pl && pidAlive(Number(pl.pid))) { try { process.kill(Number(pl.pid)); } catch {} }
  const pid = workerPid(); if (pidAlive(pid)) { try { process.kill(pid); } catch {} }
  try { fs.unlinkSync(PID_FILE); } catch {}
  try { fs.unlinkSync(PLAYER_FILE); } catch {}
}
function voiceInfo(v) { return { id: v.id, name: v.name, group: v.group, style: v.style }; }
function summary(s, extra) {
  const ws = readJson(STATUS_FILE), ps = readJson(PLAYER_FILE), v = resolveVoice(s.voice) || VOICES[0];
  const running = isRunning();
  const stateName = !s.enabled ? 'off' : (running ? (ps && ps.speaking ? 'speaking' : 'listening') : 'starting');
  return { ok: true, enabled: s.enabled, running, state: stateName, voice: voiceInfo(v), rate: s.rate, lastText: (ws && ws.lastText) || '', enqueued: (ws && ws.enqueued) || 0, speaking: !!(ps && ps.speaking), pending: (ps && ps.pending) || 0, lastError: (ps && ps.lastError) || '', degraded: false, ...(extra || {}) };
}
const TOOL_VOICE_HINT = '音色：女声=晓晓(Xiaoxiao，温柔自然)、晓伊(Xiaoyi，灵动甜亮)；男声=云希(Yunxi，清朗少年)、云扬(Yunyang，沉稳播音)、云健(Yunjian，浑厚成熟)、云夏(Yunxia，清爽少年)；方言=晓北(东北话女声)、晓妮(陕西话女声)、曉曼/雲龍(粤语女声/男声)、曉臻/雲哲(台湾女声/男声)。也可以直接传“女声”“男声”“东北话”“粤语男声”“台湾腔”等。';
const tools = [
  { name: 'readaloud_toggle', description: '打开或关闭 Codex 回复的流式朗读。开启后，从下一条新回复开始随文字生成逐句朗读。', inputSchema: { type: 'object', properties: { enabled: { type: 'boolean' } }, additionalProperties: false } },
  { name: 'readaloud_status', description: '查看朗读开关、当前音色（男声/女声/方言）、是否正在朗读和最近一次错误。', inputSchema: { type: 'object', properties: {}, additionalProperties: false } },
  { name: 'readaloud_voices', description: '列出可选神经音色：' + TOOL_VOICE_HINT, inputSchema: { type: 'object', properties: { group: { type: 'string', description: '可选筛选：女声、男声、方言' } }, additionalProperties: false } },
  { name: 'readaloud_set_voice', description: '切换朗读音色，支持男声、女声、方言。' + TOOL_VOICE_HINT, inputSchema: { type: 'object', properties: { voice: { type: 'string', description: '音色 id、中文名或类型，如 zh-CN-YunxiNeural / 云希 / 男声 / 东北话' } }, required: ['voice'], additionalProperties: false } },
  { name: 'readaloud_set_rate', description: '调整朗读语速，0.7 到 1.6，默认 1.05。', inputSchema: { type: 'object', properties: { rate: { type: 'number' } }, required: ['rate'], additionalProperties: false } },
  { name: 'readaloud_say', description: '用当前或指定音色试听一句话。会短暂停止自动朗读，试听结束后恢复原来的开关状态。', inputSchema: { type: 'object', properties: { text: { type: 'string', description: '要试听的内容，默认“你好，这是新的声音。”' }, voice: { type: 'string', description: '可选，指定本次试听音色' } }, additionalProperties: false } }
];
function callTool(name, args) {
  args = args && typeof args === 'object' ? args : {}; let s = readState();
  if (name === 'readaloud_status') return summary(s);
  if (name === 'readaloud_voices') { let list = VOICES; if (args.group) { const g = String(args.group); list = list.filter(v => v.group === g || g.includes(v.group) || g === '全部'); } return { ok: true, defaultVoice: DEFAULT_VOICE, groups: { '女声': list.filter(v => v.group === '女声').map(voiceInfo), '男声': list.filter(v => v.group === '男声').map(voiceInfo), '方言': list.filter(v => v.group === '方言').map(voiceInfo) }, voices: list.map(voiceInfo) }; }
  if (name === 'readaloud_toggle') {
    const want = typeof args.enabled === 'boolean' ? args.enabled : !s.enabled; s.enabled = want; writeState(s);
    if (want) startWorker(); else stopWorker();
    return summary(s, { message: want ? '朗读已开启，从下一条新回复开始。' : '朗读已关闭。' });
  }
  if (name === 'readaloud_set_voice') {
    const v = resolveVoice(args.voice); if (!v) return { ok: false, error: '没有这个音色。' + TOOL_VOICE_HINT, voices: VOICES.map(voiceInfo) };
    s.voice = v.id; writeState(s); if (s.enabled) startWorker(); return summary(s, { message: `已换成 ${v.group}「${v.name}」：${v.style}。` });
  }
  if (name === 'readaloud_set_rate') {
    s.rate = clamp(args.rate, .7, 1.6, s.rate); writeState(s); if (s.enabled) startWorker(); return summary(s, { message: `语速已调到 ${s.rate.toFixed(2)}×。` });
  }
  if (name === 'readaloud_say') {
    if (!fs.existsSync(PYTHON)) throw new Error('朗读语音运行时未安装，请先运行插件 scripts/install.ps1。');
    const v = args.voice ? resolveVoice(args.voice) : (resolveVoice(s.voice) || VOICES[0]); if (!v) return { ok: false, error: '没有这个试听音色。' };
    const text = String(args.text || '你好，这是新的声音。').slice(0, 180);
    const wasEnabled = s.enabled; if (isRunning()) stopWorker();
    const statusTmp = path.join(HOME, 'preview-status.json');
    const res = spawnSync(PYTHON, [PLAYER, '--status', statusTmp, '--log', PLOG, '--say', text, '--voice', v.id, '--rate', String(s.rate)], { windowsHide: true, timeout: 28000, encoding: 'utf8' });
    let err = ''; try { const p = JSON.parse(fs.readFileSync(statusTmp, 'utf8')); err = p.lastError || ''; } catch {}
    if (wasEnabled) { writeState(s); startWorker(); }
    if (res.error) err = String(res.error.message || res.error);
    return { ok: !err, voice: voiceInfo(v), text, error: err || undefined, message: err ? '这次试听没合成出来，检查网络后再试。' : `已用${v.group}「${v.name}」试听。` };
  }
  throw new Error('未知工具：' + name);
}
function send(o) { process.stdout.write(JSON.stringify(o) + '\n'); }
function handle(msg) {
  if (!msg || msg.jsonrpc !== '2.0') return; const id = msg.id, method = msg.method;
  try {
    if (method === 'initialize') {
      const s = readState(); if (s.enabled) startWorker();
      send({ jsonrpc: '2.0', id, result: { protocolVersion: (msg.params && msg.params.protocolVersion) || '2025-06-18', capabilities: { tools: {} }, serverInfo: { name: 'codex-readaloud', version: '0.1.0' } } }); return;
    }
    if (method === 'notifications/initialized' || method === 'notifications/cancelled') return;
    if (method === 'ping') { if (id !== undefined) send({ jsonrpc: '2.0', id, result: {} }); return; }
    if (method === 'tools/list') { send({ jsonrpc: '2.0', id, result: { tools } }); return; }
    if (method === 'tools/call') { const p = msg.params || {}, out = callTool(p.name, p.arguments || {}); send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: JSON.stringify(out, null, 2) }], structuredContent: out, isError: out && out.ok === false } }); return; }
    if (method === 'resources/list') { send({ jsonrpc: '2.0', id, result: { resources: [] } }); return; }
    if (method === 'prompts/list') { send({ jsonrpc: '2.0', id, result: { prompts: [] } }); return; }
    if (id !== undefined) send({ jsonrpc: '2.0', id, error: { code: -32601, message: 'Method not found: ' + method } });
  } catch (e) { if (method === 'tools/call') send({ jsonrpc: '2.0', id, result: { content: [{ type: 'text', text: String(e && e.message || e) }], isError: true } }); else if (id !== undefined) send({ jsonrpc: '2.0', id, error: { code: -32603, message: String(e && e.message || e) } }); }
}
let buf = ''; process.stdin.setEncoding('utf8');
process.stdin.on('data', chunk => { buf += chunk; let i; while ((i = buf.indexOf('\n')) >= 0) { const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1); if (!line) continue; try { handle(JSON.parse(line)); } catch {} } });
process.stdin.on('end', () => process.exit(0));
