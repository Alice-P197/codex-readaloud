param([string]$BasePython)
$ErrorActionPreference = 'Stop'
$homeDir = Join-Path $env:LOCALAPPDATA 'CodexReadAloud'
$venv = Join-Path $homeDir 'tts-venv'
$py = Join-Path $venv 'Scripts\python.exe'
New-Item -ItemType Directory -Force -Path $homeDir | Out-Null
if (-not (Test-Path -LiteralPath $py)) {
  $basePy = $env:CODEX_READALOUD_BASE_PYTHON
  if (-not $basePy) { $basePy = $BasePython }
  if (-not $basePy) {
    $cmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -notmatch 'WindowsApps') { $basePy = $cmd.Source }
  }
  $uv = $env:UV_EXE
  if (-not $uv) { $cmdUv = Get-Command uv.exe -ErrorAction SilentlyContinue; if ($cmdUv) { $uv = $cmdUv.Source } }
  if (-not $uv) { $p = Join-Path $env:USERPROFILE '.local\bin\uv.exe'; if (Test-Path -LiteralPath $p) { $uv = $p } }
  if ($uv) {
    if ($basePy) { & $uv venv $venv --python $basePy --clear } else { & $uv venv $venv --clear }
    & $uv pip install --python $py edge-tts
  } elseif ($basePy) {
    & $basePy -m venv $venv
    & $py -m pip install --upgrade pip edge-tts
  } else {
    throw 'Python 3.10+ or uv is required to install edge-tts. Pass -BasePython or set CODEX_READALOUD_BASE_PYTHON.'
  }
}
& $py -c "import edge_tts; print('Codex Read Aloud runtime ready: edge-tts')"
$ffCandidates = @($env:CODEX_READALOUD_FFMPEG, (Join-Path $env:USERPROFILE 'dev\bin\ffmpeg.exe'))
$ffCmd = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
if ($ffCmd) { $ffCandidates += $ffCmd.Source }
$ff = $ffCandidates | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
if (-not $ff) { Write-Warning 'ffmpeg not found. Set CODEX_READALOUD_FFMPEG to ffmpeg.exe for audio decoding.' }
