param(
  [int]$ParentPid = 0,
  [Parameter(Mandatory = $true)][string]$StatePath,
  [Parameter(Mandatory = $true)][string]$StatusPath,
  [Parameter(Mandatory = $true)][string]$LogPath,
  [switch]$SayOnly,
  [string]$SayText = '',
  [string]$Voice = '',
  [double]$Rate = 1.05,
  [string]$SimulateText = '',
  [string]$PlayerScript = '',
  [string]$PythonExe = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public sealed class RAWinSnap { public long Hwnd; public int X, Y, W, H; public bool Visible; }
public static class RAWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  struct RECT { public int L, T, R, B; }
  public static void DpiAware() { try { SetProcessDPIAware(); } catch {} }
  public static RAWinSnap Get(long hwnd) {
    IntPtr h = (IntPtr)hwnd; RECT r; if (!GetWindowRect(h, out r)) return null;
    return new RAWinSnap { Hwnd = hwnd, X = r.L, Y = r.T, W = r.R - r.L, H = r.B - r.T, Visible = IsWindowVisible(h) && !IsIconic(h) };
  }
  public static List<RAWinSnap> WindowsForPid(uint wanted) {
    List<RAWinSnap> list = new List<RAWinSnap>();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      uint pid; GetWindowThreadProcessId(h, out pid); if (pid != wanted) return true;
      RECT r; if (!GetWindowRect(h, out r)) return true;
      int w = r.R - r.L, ht = r.B - r.T; if (w < 420 || ht < 300) return true;
      list.Add(new RAWinSnap { Hwnd = h.ToInt64(), X = r.L, Y = r.T, W = w, H = ht, Visible = IsWindowVisible(h) && !IsIconic(h) });
      return true;
    }, IntPtr.Zero); return list;
  }
}
"@
[RAWin]::DpiAware()
$utf8 = New-Object System.Text.UTF8Encoding($false)
function Log-Msg([string]$m) { try { [IO.File]::AppendAllText($LogPath, ("[{0}] {1}`r`n" -f (Get-Date -Format 'HH:mm:ss.fff'), $m), $utf8) } catch {} }
$UIA = [System.Windows.Automation.AutomationElement]
$docCond = New-Object System.Windows.Automation.PropertyCondition($UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Document)
$textCond = New-Object System.Windows.Automation.PropertyCondition($UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)
$listItemCond = New-Object System.Windows.Automation.PropertyCondition($UIA::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem)
$readCond = [System.Windows.Automation.OrCondition]::new([System.Windows.Automation.Condition[]]@($textCond, $listItemCond))
$script:walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
$script:lastDocName = '__init__'
function Get-TranscriptAncestor($el) {
  $cur = $el
  for ($d = 0; $d -lt 7 -and $null -ne $cur; $d++) {
    try { $cls = [string]$cur.Current.ClassName } catch { break }
    if ($cls -match 'thread-scroll-container') { return $cur }
    try { if ($cur.Current.AutomationId -eq 'root') { break }; $cur = $script:walker.GetParent($cur) } catch { break }
  }
  return $null
}
$script:PlayerScript = if ($PlayerScript) { $PlayerScript } else { Join-Path $PSScriptRoot 'edge_player.py' }
$script:PythonExe = if ($PythonExe) { $PythonExe } elseif ($env:CODEX_READALOUD_PYTHON) { $env:CODEX_READALOUD_PYTHON } else { Join-Path $env:LOCALAPPDATA 'CodexReadAloud\tts-venv\Scripts\python.exe' }
$script:PlayerStatusPath = Join-Path (Split-Path -Parent $StatusPath) 'player.json'
$script:PlayerLogPath = Join-Path (Split-Path -Parent $LogPath) 'player.log'
$script:playerProc = $null
$script:playerIn = $null
$script:playerVoice = 'zh-CN-XiaoxiaoNeural'
$script:playerRate = 1.05
$script:enqueued = 0
$script:lastSpoken = ''
$script:lastStatus = ''

function Test-PlayerAlive { return ($null -ne $script:playerProc -and -not $script:playerProc.HasExited) }
function Start-Player {
  if (Test-PlayerAlive) { return }
  if (-not (Test-Path -LiteralPath $script:PythonExe)) { throw "找不到朗读语音运行时：$($script:PythonExe)。请运行插件 scripts\install.ps1。" }
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $script:PythonExe
  $psi.Arguments = '"' + $script:PlayerScript + '" --status "' + $script:PlayerStatusPath + '" --log "' + $script:PlayerLogPath + '"'
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true
  $script:playerProc = [System.Diagnostics.Process]::Start($psi)
  $script:playerIn = New-Object System.IO.StreamWriter($script:playerProc.StandardInput.BaseStream, (New-Object System.Text.UTF8Encoding($false)))
  $script:playerIn.AutoFlush = $true
  Log-Msg ("player start pid=" + $script:playerProc.Id)
}
function Stop-Player {
  if ($null -eq $script:playerProc) { return }
  try { if ($script:playerIn) { $script:playerIn.Close() } } catch {}
  try { if (-not $script:playerProc.HasExited) { [void]$script:playerProc.WaitForExit(500) } } catch {}
  try { if (-not $script:playerProc.HasExited) { $script:playerProc.Kill() } } catch {}
  $script:playerProc = $null; $script:playerIn = $null
}
function Send-Player($obj) {
  if (-not (Test-PlayerAlive)) { Start-Player }
  $json = $obj | ConvertTo-Json -Compress -Depth 4
  $script:playerIn.WriteLine($json)
}
function Set-PlayerConfig($st) {
  $v = if ([string]$st.voice) { [string]$st.voice } else { 'zh-CN-XiaoxiaoNeural' }
  $r = [double]$st.rate; if ($r -lt 0.7) { $r = 0.7 }; if ($r -gt 1.6) { $r = 1.6 }
  if ($v -ne $script:playerVoice -or $r -ne $script:playerRate) {
    $script:playerVoice = $v; $script:playerRate = $r
    if (Test-PlayerAlive) { Send-Player ([ordered]@{ type = 'config'; voice = $v; rate = $r }) }
  }
}
function Get-State {
  try { return Get-Content -LiteralPath $StatePath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return [pscustomobject]@{ enabled = $false; voice = ''; rate = 1.05; revision = -1 } }
}
function Write-Status([bool]$enabled, [string]$stateName) {
  $obj = [ordered]@{ enabled = $enabled; state = $stateName; enqueued = $script:enqueued; lastText = $script:lastSpoken; updatedAt = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); pid = $PID }
  $json = $obj | ConvertTo-Json -Compress
  if ($json -ne $script:lastStatus) { $script:lastStatus = $json; try { [IO.File]::WriteAllText($StatusPath, $json, $utf8) } catch {} }
}

function Get-PlayerStatus {
  try { return Get-Content -LiteralPath $script:PlayerStatusPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
}

if ($SayOnly) {
  $st = Get-State
  $sv = if ($Voice) { $Voice } elseif ([string]$st.voice) { [string]$st.voice } else { 'zh-CN-XiaoxiaoNeural' }
  $sr = if ($PSBoundParameters.ContainsKey('Rate')) { $Rate } else { [double]$st.rate }
  Log-Msg ("say: " + $SayText.Substring(0, [Math]::Min(30, $SayText.Length)))
  & $script:PythonExe $script:PlayerScript --status $script:PlayerStatusPath --log $script:PlayerLogPath --say $SayText --voice $sv --rate $sr | Out-Null
  Log-Msg 'say done'
  exit 0
}

function Sanitize-Speech([string]$text) {
  $t = [string]$text
  $t = [regex]::Replace($t, '```[\s\S]*?```', ' 代码块。 ')
  $t = [regex]::Replace($t, '!\[([^\]]*)\]\([^)]*\)', '$1')
  $t = [regex]::Replace($t, '\[([^\]]+)\]\([^)]*\)', '$1')
  $t = [regex]::Replace($t, 'https?://\S+', ' 链接 ')
  $t = [regex]::Replace($t, '[*_~`>#|]+', ' ')
  $t = [regex]::Replace($t, '(?m)^\s*[-+•]\s*', ' ')
  $t = [regex]::Replace($t, '[ \t\r\f\v]+', ' ')
  $t = [regex]::Replace($t, '\n+', '。')
  $t = [regex]::Replace($t, '。{2,}', '。')
  $t = $t.Trim()
  if (-not [regex]::IsMatch($t, '[\p{L}\p{N}]')) { return '' }
  return $t
}
function Speak-Segment([string]$text) {
  if ([string]::IsNullOrWhiteSpace($text)) { return }
  try {
    if (-not (Test-PlayerAlive)) { Start-Player }
    $script:enqueued++
    Send-Player ([ordered]@{ type = 'speak'; id = ('seg-' + $script:enqueued); text = $text; voice = $script:playerVoice; rate = $script:playerRate })
    $script:lastSpoken = if ($text.Length -gt 36) { $text.Substring(0, 36) } else { $text }
    $preview = if ($text.Length -gt 34) { $text.Substring(0, 34) } else { $text }
    Log-Msg ("say #{0} ({1} chars): {2}" -f $script:enqueued, $text.Length, $preview)
  } catch { Log-Msg ("player send failed: " + $_.Exception.Message); Stop-Player }
}
function Pump-Stream($st, [bool]$force) {
  $p = [string]$st.pending
  $p = [regex]::Replace($p, '```[\s\S]*?```', ' 代码块。 ')
  if ($p.Contains('```')) { if (-not $force) { $st.pending = $p; return }; $p = [regex]::Replace($p, '```[\s\S]*$', ' ') }
  $guard = 0
  while ($p.Length -gt 0 -and $guard++ -lt 40) {
    $softMin = if ($st.emittedAny) { 34 } else { 16 }
    $hardMax = if ($st.emittedAny) { 78 } else { 42 }
    $split = -1
    for ($i = 0; $i -lt $p.Length; $i++) {
      $ch = [string]$p[$i]
      if ("。！？!?；;`n".Contains($ch)) { $split = $i + 1; break }
      if (($i + 1) -ge $softMin -and '，,、：:'.Contains($ch)) { $split = $i + 1; break }
      if (($i + 1) -ge $hardMax) { $split = $i + 1; break }
    }
    if ($split -le 0) { break }
    $raw = $p.Substring(0, $split); $p = $p.Substring($split)
    $clean = Sanitize-Speech $raw
    if ($clean -and $clean.Length -ge 3) { $st.emittedAny = $true; Speak-Segment $clean }
  }
  if ($force) {
    $clean = Sanitize-Speech $p; $p = ''
    if ($clean) { $st.emittedAny = $true; Speak-Segment $clean }
  }
  $st.pending = $p
}
$script:lastTurnKey = ''
$script:answerText = ''
$script:turnDone = $true
$script:lastGrow = [int64]0
$script:replyStream = @{ pending = ''; emittedAny = $false; done = $false }
function Reset-Reader {
  $script:lastTurnKey = ''; $script:answerText = ''; $script:turnDone = $true; $script:lastGrow = [int64]0
  $script:replyStream = @{ pending = ''; emittedAny = $false; done = $false }
}
function Parse-DocTurn($doc) {
  if ($null -eq $doc) { return @{ key = ''; hasReply = $false; reply = '' } }
  try {
    $tp = $doc.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern)
    $full = $tp.DocumentRange.GetText(-1)
  } catch { return @{ key = ''; hasReply = $false; reply = '' } }
  $um = [regex]::Matches($full, '(?m)^\s*(?:你说|You said)\s*[：:]\s*')
  if ($um.Count -eq 0) { return @{ key = ''; hasReply = $false; reply = '' } }
  $lastU = $um[$um.Count - 1]
  $tail = $full.Substring($lastU.Index + $lastU.Length)
  $am = [regex]::Matches($tail, '(?m)^\s*(?:ChatGPT|Codex)\s*(?:说|said)\s*[：:]\s*')
  $userRaw = if ($am.Count -gt 0) { $tail.Substring(0, $am[0].Index) } else { $tail }
  # User prompt text is before the user message copy button; keep its first line as the turn key.
  $cm = [regex]::Match($userRaw, '(?m)^\s*(?:复制消息|Copy message)\s*$')
  $userText = if ($cm.Success) { $userRaw.Substring(0, $cm.Index) } else { $userRaw }
  $firstLine = (($userText.Trim() -split "`r?`n")[0]).Trim()
  if ($firstLine.Length -gt 120) { $firstLine = $firstLine.Substring(0, 120) }
  if ($am.Count -eq 0) { return @{ key = $firstLine; hasReply = $false; reply = '' } }
  $lastA = $am[$am.Count - 1]
  $block = $tail.Substring($lastA.Index + $lastA.Length)
  # Assistant message ends before its copy/more-actions buttons.
  $cut = [regex]::Match($block, '(?m)^\s*(?:复制|Copy|更多操作|More(?:\s+actions)?)\s*$')
  if ($cut.Success) { $block = $block.Substring(0, $cut.Index) }
  return @{ key = $firstLine; hasReply = $true; reply = $block.Trim() }
}
function Invoke-DocTurn($doc, [int64]$now) {
  $turn = Parse-DocTurn $doc
  if (-not $turn.key) { if ($script:lastTurnKey) { Reset-Reader }; return }
  if (-not $script:lastTurnKey) {
    $script:lastTurnKey = $turn.key; $script:replyStream = @{ pending = ''; emittedAny = $false; done = $false }; $script:lastGrow = $now
    if ($turn.hasReply -and $turn.reply) {
      # Already-completed reply present when the reader is enabled or when a page is re-entered: mark as seen, do not read history.
      $script:answerText = $turn.reply; $script:turnDone = $true
      Log-Msg ("skip existing reply chars=" + $turn.reply.Length)
    } else {
      $script:answerText = ''; $script:turnDone = $false
      Log-Msg 'new turn active'
    }
    return
  }
  if ($turn.key -ne $script:lastTurnKey) {
    $script:lastTurnKey = $turn.key; $script:answerText = ''; $script:turnDone = $false; $script:lastGrow = $now
    $script:replyStream = @{ pending = ''; emittedAny = $false; done = $false }
    Log-Msg ("new user turn: " + $turn.key.Substring(0, [Math]::Min(30, $turn.key.Length)))
  }
  if ($script:turnDone) { return }
  if (-not $turn.hasReply -or -not $turn.reply) { return }
  $block = $turn.reply; $cur = [string]$script:answerText
  if ($block -eq $cur) { return }
  $suffix = ''
  if ($block.StartsWith($cur, [System.StringComparison]::Ordinal)) { $suffix = $block.Substring($cur.Length) }
  else {
    $l = 0; $min = [Math]::Min($block.Length, $cur.Length)
    while ($l -lt $min -and $block[$l] -eq $cur[$l]) { $l++ }
    $suffix = $block.Substring($l)
  }
  $script:answerText = $block
  if ($suffix) {
    $script:replyStream.pending = [string]$script:replyStream.pending + $suffix
    $script:lastGrow = $now
    Pump-Stream $script:replyStream $false
  }
}
function Tick-Reader {
  if ($script:turnDone -or -not $script:answerText) { return }
  $now = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  if (([string]$script:replyStream.pending).Trim() -and ($now - $script:lastGrow -gt 1500)) { Pump-Stream $script:replyStream $true }
  elseif ((-not ([string]$script:replyStream.pending).Trim()) -and ($now - $script:lastGrow -gt 4200)) { $script:replyStream.done = $true; $script:turnDone = $true; Log-Msg 'turn done' }
}

# Test/simulation path: feed chunks through the same sentence pump and neural player queue.
if ($SimulateText) {
  $st = Get-State; Set-PlayerConfig $st; Start-Player; if (Test-PlayerAlive) { Send-Player ([ordered]@{ type = 'config'; voice = $script:playerVoice; rate = $script:playerRate }) }
  Log-Msg ("simulate start chars=" + $SimulateText.Length)
  $stream = @{ text = ''; pending = ''; emittedAny = $false; lastGrow = 0; lastSeen = 0; missingSince = 0; done = $false; created = 0 }
  $step = 7
  for ($i = 0; $i -lt $SimulateText.Length; $i += $step) {
    $piece = $SimulateText.Substring($i, [Math]::Min($step, $SimulateText.Length - $i))
    $stream.pending = [string]$stream.pending + $piece; $stream.text = [string]$stream.text + $piece
    Pump-Stream $stream $false; Write-Status $true 'speaking'; Start-Sleep -Milliseconds 100
  }
  Pump-Stream $stream $true
  $deadline = (Get-Date).AddSeconds(70); $sawBusy = $false; $idle = 0
  while ((Get-Date) -lt $deadline) {
    $ps = Get-PlayerStatus
    $busy = ($null -ne $ps -and ([bool]$ps.speaking -or [int]$ps.pending -gt 0))
    if ($busy) { $sawBusy = $true; $idle = 0; Write-Status $true 'speaking' }
    elseif ($sawBusy) { $idle++; if ($idle -ge 5) { break } }
    Start-Sleep -Milliseconds 160
  }
  Write-Status $true 'listening'; Stop-Player; Log-Msg 'simulate done'; exit 0
}

$main = @{}
$lastDiscover = [datetime]::MinValue
$lastTextPoll = [datetime]::MinValue
$lastStatusCheck = [datetime]::MinValue
$lastStateRev = -999
$wasEnabled = $false
$lastParentCheck = [datetime]::MinValue
Log-Msg ("worker start pid=" + $PID + " parent=" + $ParentPid)
while ($true) {
  try {
    $now = Get-Date
    if ($ParentPid -gt 0 -and ($now - $lastParentCheck).TotalMilliseconds -gt 1000) {
      $lastParentCheck = $now
      if (-not (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue)) { Log-Msg 'parent gone'; break }
    }
    $st = Get-State
    $rev = if ($null -ne $st.revision) { [int]$st.revision } else { 0 }
    if ($rev -ne $lastStateRev) { $lastStateRev = $rev; Set-PlayerConfig $st; if ($wasEnabled) { Send-Player ([ordered]@{ type = 'config'; voice = $script:playerVoice; rate = $script:playerRate }) }; Log-Msg ("state rev=" + $rev + " enabled=" + [bool]$st.enabled + " voice=" + [string]$st.voice + " rate=" + [double]$st.rate) }
    $enabled = [bool]$st.enabled
    if ($enabled -and -not $wasEnabled) { Set-PlayerConfig $st; Start-Player; Send-Player ([ordered]@{ type = 'config'; voice = $script:playerVoice; rate = $script:playerRate }); Reset-Reader; Log-Msg 'reader enabled' }
    if (-not $enabled -and $wasEnabled) { Stop-Player; Reset-Reader; Write-Status $false 'off'; Log-Msg 'reader disabled' }
    $wasEnabled = $enabled
    if (-not $enabled) { Start-Sleep -Milliseconds 180; continue }

    if (($now - $lastDiscover).TotalSeconds -gt 3 -or $main.Count -eq 0) {
      $fresh = @{}
      foreach ($proc in @(Get-Process -Name ChatGPT -ErrorAction SilentlyContinue)) {
        foreach ($wi in [RAWin]::WindowsForPid([uint32]$proc.Id)) {
          if (-not $wi.Visible) { continue }
          try {
            $root = $UIA::FromHandle([IntPtr]$wi.Hwnd); if ($null -eq $root) { continue }
            $doc = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $docCond)
            if ($null -ne $doc) {
              $allNodes = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
              if ($allNodes.Count -gt 80) { $fresh[[string]$wi.Hwnd] = @{ hwnd = [int64]$wi.Hwnd } }
            }
          } catch {}
        }
      }
      $main = $fresh; $lastDiscover = $now
    }
    $wins = @()
    foreach ($kv in $main.GetEnumerator()) {
      $wi = [RAWin]::Get([int64]$kv.Value.hwnd)
      if ($null -ne $wi -and $wi.W -gt 0 -and $wi.Visible) { $wins += $wi }
    }
    if ($wins.Count -gt 0 -and ($now - $lastTextPoll).TotalMilliseconds -gt 240) {
      $lastTextPoll = $now
      $target = $wins | Sort-Object @{ Expression = { $_.W * $_.H }; Descending = $true } | Select-Object -First 1
      try {
        $root = $UIA::FromHandle([IntPtr]$target.Hwnd)
        $docNow = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $docCond)
        $docName = if ($null -ne $docNow) { [string]$docNow.Current.Name } else { '' }
        if ($script:lastDocName -ne $docName) { $script:lastDocName = $docName; Reset-Reader; Log-Msg ('page changed: ' + $docName.Substring(0, [Math]::Min(34, $docName.Length))) }
        Invoke-DocTurn $docNow ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
      } catch { Log-Msg ("uia poll err: " + $_.Exception.Message) }
    }
    Tick-Reader
    if (($now - $lastStatusCheck).TotalMilliseconds -gt 350) {
      $lastStatusCheck = $now
      $ps = Get-PlayerStatus
      $sname = if ($null -ne $ps -and [bool]$ps.speaking) { 'speaking' } else { 'listening' }
      Write-Status $true $sname
    }
    Start-Sleep -Milliseconds 140
  } catch {
    Log-Msg ("worker loop err: " + $_.Exception.Message)
    Start-Sleep -Milliseconds 300
  }
}
Stop-Player
Log-Msg 'worker exit'
