# Polka launcher. Put Polka.cmd and this file beside a folder `bin` that holds darner_native.dll, darner-native.exe, render.pack,
# render.pipelines and D3D12\D3D12Core.dll (README.md says how they are made). Game files are not part of Polka: you need your own copy.
#   Polka.cmd             starts the game
#   Polka.cmd -Prepare    only compiles the shaders and ends; the game does not open
#   Polka.cmd -NoFG       without frame generation
#   Polka.cmd -Game <dir> another game folder (asked for and remembered on the first start otherwise)
param([switch]$Prepare, [int]$Threads = 0, [switch]$NoFG, [switch]$Intro, [string]$Game)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$bin = Join-Path $here 'bin'
$kept = Join-Path $here 'polka-game.txt'
$exe = 'game_scarlett_master.exe'
if (-not $Game -and (Test-Path -LiteralPath $kept)) { $Game = (Get-Content -LiteralPath $kept -TotalCount 1).Trim() }
if (-not $Game -or -not (Test-Path -LiteralPath (Join-Path $Game $exe))) {
    Add-Type -AssemblyName System.Windows.Forms
    $ask = New-Object System.Windows.Forms.FolderBrowserDialog
    $ask.Description = "Polka: choose the folder of your copy of the game (the one with $exe)"
    if ($ask.ShowDialog() -ne 'OK') { throw 'no game folder chosen' }
    $Game = $ask.SelectedPath
    if (-not (Test-Path -LiteralPath (Join-Path $Game $exe))) { throw "there is no $exe in $Game" }
}
Set-Content -LiteralPath $kept -Value $Game -Encoding utf8
$title = Join-Path $Game $exe
$program = Join-Path $bin 'darner.exe'
foreach ($f in 'darner_native.dll', 'darner-native.exe', 'render.pack', 'render.pipelines', 'D3D12\D3D12Core.dll') {
    if (-not (Test-Path -LiteralPath (Join-Path $bin $f))) { throw "bin\$f is missing (README.md says how it is made)" }
}
if (Get-Process -Name 'darner' -ErrorAction SilentlyContinue) { throw 'the game is running already' }

# Only these switches: none taken over from the shell this is started in.
Get-ChildItem env:DARNER_*, env:POLKA_* | ForEach-Object { Remove-Item "env:$($_.Name)" }
$home_ = Join-Path $here 'home'
$env:DARNER_HOME = $home_
$env:DARNER_DATA_DIR = Join-Path $home_ 'data'
$env:DARNER_CACHE_DIR = Join-Path $home_ 'cache'
$env:DARNER_GAME_DIR = $Game
$env:DARNER_UPDATE_CHECK = '0'
$dlss = Join-Path $here 'dlss'
if (Test-Path -LiteralPath $dlss) { $env:DARNER_DLSS_PATH = $dlss }
$streamline = Join-Path $here 'streamline'
if (Test-Path -LiteralPath $streamline) { $env:DARNER_STREAMLINE_DIR = $streamline }
if ($NoFG) { $env:DARNER_FRAME_GENERATION = 'off' }
if (-not $Intro) { $env:DARNER_SKIP_INTRO = 'on' }
$logs = Join-Path $home_ 'logs'
New-Item -ItemType Directory -Force $env:DARNER_DATA_DIR, $env:DARNER_CACHE_DIR, $logs | Out-Null

# The game's Windows program is made from your own copy; that takes a second and does nothing if it is up to date.
& (Join-Path $bin 'darner-native.exe') pc-program $title $program 'Polka'
if ($LASTEXITCODE -ne 0) { throw 'the game''s Windows program was not made (see the line above)' }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$start = @{ FilePath = $program; WorkingDirectory = $bin; PassThru = $true }
if ($Prepare) {
    if ($Threads -le 0) { $Threads = [Math]::Max(1, [Environment]::ProcessorCount - 2) }
    $env:DARNER_PC_RENDER_COMPILE = "$Threads"
    $env:DARNER_LOG_FILE = Join-Path $logs "prepare-$stamp.log"
    $p = Start-Process @start -WindowStyle Hidden
    $p.PriorityClass = 'BelowNormal'
    $p.WaitForExit()
    Get-Content -LiteralPath $env:DARNER_LOG_FILE -Tail 3
    exit $p.ExitCode
}
$env:DARNER_LOG_FILE = Join-Path $logs "play-$stamp.log"
$p = Start-Process @start
Write-Host "started (process $($p.Id)); its log: $env:DARNER_LOG_FILE"
