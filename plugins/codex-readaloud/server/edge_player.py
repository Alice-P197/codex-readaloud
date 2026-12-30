# -*- coding: utf-8 -*-
"""Neural read-aloud player for Codex 朗读. Persistent: reads JSON lines, synthesizes with edge-tts, plays WAV via winsound."""
import argparse, asyncio, json, os, shutil, sys, tempfile, threading, time, uuid
from pathlib import Path

TEMP_DIR = Path(tempfile.gettempdir()) / "codex-readaloud"
TEMP_DIR.mkdir(parents=True, exist_ok=True)

def find_ffmpeg():
    cands = [os.environ.get("CODEX_READALOUD_FFMPEG"), shutil.which("ffmpeg"), os.path.expandvars(r"%USERPROFILE%\dev\bin\ffmpeg.exe"), r"C:\ffmpeg\bin\ffmpeg.exe"]
    for c in cands:
        if c and os.path.exists(c):
            return c
    raise RuntimeError("找不到 ffmpeg，无法解码语音。")

def rate_to_str(speed):
    try:
        sp = float(speed)
    except Exception:
        sp = 1.05
    pct = int(round((sp - 1.0) * 100))
    pct = max(-45, min(80, pct))
    return f"{pct:+d}%"

def play_wav(path):
    try:
        import winsound
        winsound.PlaySound(str(path), winsound.SND_FILENAME)
    except Exception:
        pass

def stop_sound():
    try:
        import winsound
        winsound.PlaySound(None, 0)
    except Exception:
        pass

class Player:
    def __init__(self, status_path, say_text=None, voice=None, rate=None, log_path=None):
        self.status_path = Path(status_path)
        self.log_path = Path(log_path) if log_path else None
        self.temp_dir = TEMP_DIR / ("p-" + uuid.uuid4().hex[:8])
        self.temp_dir.mkdir(parents=True, exist_ok=True)
        self.voice = voice or os.environ.get("CODEX_READALOUD_VOICE") or "zh-CN-XiaoxiaoNeural"
        self.rate = float(rate or os.environ.get("CODEX_READALOUD_RATE") or 1.05)
        self.gen = 0
        self.order = None
        self.tasks = {}
        self.current = None
        self.pending = 0
        self.last_error = ""
        self.speaking = False
        self.say_text = say_text
        self.ffmpeg = find_ffmpeg()
        self.last_status = ""

    def log(self, msg):
        if not self.log_path:
            return
        try:
            with open(self.log_path, "a", encoding="utf-8") as f:
                f.write(f"[{time.strftime('%H:%M:%S')}] {msg}\n")
        except Exception:
            pass

    def write_status(self, force=False):
        data = {"speaking": bool(self.speaking), "pending": int(self.pending), "currentId": (self.current or {}).get("id", ""), "currentText": (self.current or {}).get("text", "")[:80],
                "lastError": self.last_error, "voice": self.voice, "rate": self.rate, "pid": os.getpid(), "updatedAt": int(time.time() * 1000)}
        js = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
        if js == self.last_status and not force:
            return
        self.last_status = js
        try:
            tmp = str(self.status_path) + ".tmp"
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(js)
            os.replace(tmp, self.status_path)
        except Exception:
            pass

    async def _synth(self, item, gen):
        mp3 = self.temp_dir / f"{item['id']}.mp3"
        wav = self.temp_dir / f"{item['id']}.wav"
        try:
            import edge_tts
            rate = item.get("rate", self.rate)
            voice = item.get("voice", self.voice)
            self.log(f"synth start {item['id']} {voice} rate={rate} chars={len(item['text'])}")
            last_exc = None
            for attempt in range(3):
                try:
                    comm = edge_tts.Communicate(item["text"], voice, rate=rate_to_str(rate))
                    await asyncio.wait_for(comm.save(str(mp3)), timeout=25)
                    last_exc = None
                    break
                except asyncio.CancelledError:
                    raise
                except Exception as e:
                    last_exc = e
                    await asyncio.sleep(0.35 + attempt * 0.5)
            if last_exc is not None or not mp3.exists() or mp3.stat().st_size < 500:
                raise RuntimeError(f"语音合成失败：{last_exc or '空音频'}")
            proc = await asyncio.create_subprocess_exec(self.ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", str(mp3), "-acodec", "pcm_s16le", "-ar", "24000", "-ac", "1", str(wav),
                                                         stdout=asyncio.subprocess.DEVNULL, stderr=asyncio.subprocess.PIPE)
            _, err = await proc.communicate()
            if proc.returncode != 0 or not wav.exists():
                raise RuntimeError("音频转码失败：" + (err or b"").decode("utf-8", "ignore")[:120])
            self.log(f"synth done {item['id']} bytes={wav.stat().st_size}")
            return wav
        except asyncio.CancelledError:
            for p in (mp3, wav):
                try: p.unlink()
                except Exception: pass
            raise
        except Exception:
            for p in (mp3, wav):
                try: p.unlink()
                except Exception: pass
            raise

    async def _add_line(self, line):
        try:
            msg = json.loads(line)
        except Exception:
            return
        typ = msg.get("type")
        if typ == "stop":
            await self._stop()
        elif typ == "config":
            if msg.get("voice"):
                self.voice = str(msg["voice"])
            if msg.get("rate") is not None:
                try: self.rate = float(msg["rate"])
                except Exception: pass
            self.write_status()
        elif typ == "speak":
            text = str(msg.get("text", "")).strip()
            if not text:
                return
            item = {"id": str(msg.get("id") or uuid.uuid4().hex[:8]), "text": text, "voice": msg.get("voice") or self.voice,
                    "rate": float(msg.get("rate") or self.rate), "gen": self.gen}
            task = asyncio.create_task(self._synth(item, self.gen))
            self.tasks[item["id"]] = (task, item)
            self.pending = len(self.tasks)
            self.write_status()
            await self.order.put(item)
        elif typ == "clear_error":
            self.last_error = ""
            self.write_status()

    async def _stop(self):
        self.gen += 1
        for tid, (task, _item) in list(self.tasks.items()):
            task.cancel()
        self.tasks.clear()
        # Drain queued order items.
        while True:
            try:
                it = self.order.get_nowait()
                if it is None:
                    await self.order.put(None)
                    break
            except asyncio.QueueEmpty:
                break
        self.current = None
        self.pending = 0
        self.speaking = False
        await asyncio.to_thread(stop_sound)
        self.write_status(True)

    async def _play_loop(self):
        while True:
            item = await self.order.get()
            if item is None:
                break
            if item.get("gen") != self.gen:
                continue
            entry = self.tasks.get(item["id"])
            if not entry:
                continue
            task, _ = entry
            try:
                wav = await task
            except asyncio.CancelledError:
                continue
            except Exception as e:
                self.tasks.pop(item["id"], None)
                self.pending = len(self.tasks)
                self.last_error = str(e)
                self.write_status(True)
                self.log("synth error " + str(e))
                continue
            if item.get("gen") != self.gen:
                self.tasks.pop(item["id"], None)
                self.pending = len(self.tasks)
                try: wav.unlink()
                except Exception: pass
                continue
            self.tasks.pop(item["id"], None)
            self.current = item
            self.pending = len(self.tasks)
            self.speaking = True
            self.last_error = ""
            self.write_status(True)
            self.log(f"play {item['id']} {len(self.tasks)} queued")
            try:
                await asyncio.to_thread(play_wav, wav)
            finally:
                try: wav.unlink()
                except Exception: pass
            if item.get("gen") == self.gen:
                self.current = None
                self.speaking = False
                self.pending = len(self.tasks)
                self.write_status(True)
                self.log(f"played {item['id']}")
        # On EOF wait for all queued speech to finish? The play loop already drains order.

    async def run(self):
        loop = asyncio.get_running_loop()
        self.order = asyncio.Queue()
        self.write_status(True)
        if self.say_text is not None:
            # one-shot preview
            await self._add_line(json.dumps({"type": "speak", "id": "say-" + uuid.uuid4().hex[:6], "text": self.say_text, "voice": self.voice, "rate": self.rate}, ensure_ascii=False))
            await self.order.put(None)
            await self._play_loop()
            return
        submitted = []
        def reader_thread():
            try:
                for raw in sys.stdin:
                    line = raw.strip()
                    if not line:
                        continue
                    fut = asyncio.run_coroutine_threadsafe(self._add_line(line), loop)
                    submitted.append(fut)
                if submitted:
                    for fut in submitted:
                        try: fut.result(timeout=5)
                        except Exception: pass
                asyncio.run_coroutine_threadsafe(self.order.put(None), loop).result(timeout=5)
            except Exception as e:
                self.log("stdin thread error " + str(e))
                try: asyncio.run_coroutine_threadsafe(self.order.put(None), loop)
                except Exception: pass
        threading.Thread(target=reader_thread, daemon=True).start()
        await self._play_loop()

async def amain(args):
    p = Player(args.status, args.say, args.voice, args.rate, args.log)
    try:
        await p.run()
    finally:
        try:
            await asyncio.to_thread(stop_sound)
        except Exception: pass
        try:
            shutil.rmtree(p.temp_dir, ignore_errors=True)
        except Exception: pass

def main():
    try:
        sys.stdin.reconfigure(encoding='utf-8', errors='replace')
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
        sys.stderr.reconfigure(encoding='utf-8', errors='replace')
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--status", required=True)
    ap.add_argument("--say", default=None)
    ap.add_argument("--voice", default=None)
    ap.add_argument("--rate", type=float, default=None)
    ap.add_argument("--log", default=None)
    args = ap.parse_args()
    try:
        asyncio.run(amain(args))
    except KeyboardInterrupt:
        pass

if __name__ == "__main__":
    main()
