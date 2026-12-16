# 快照「真实恢复路径」端到端检查（2026-12-16）
# 用法： pwsh -NoProfile -File tools\run_live_restore_checks.ps1 [-Godot <exe>]
# 这两个测试会临时改写真实的 user://save_main*.json 与 user://save_snapshots/（模拟正常游玩恢复）：
#   1) verify_snapshot_restore_live.gd —— 自带备份/还原，验证 UI 两段确认 → 磁盘恢复 → 旧主进 bak →
#      自动 before_restore 快照 → 冻结写档 → 可再退回
#   2) verify_snapshot_restore_quit.gd —— 自身不还原；验证恢复后 0.9s 进程自动退出
# 本脚本在跑之前把真实存档三件套 + 整个 save_snapshots 目录备份到系统临时目录，
# 两个测试跑完后逐字节还原并与测试前 SHA256 比对。任何时候检测到 Godot 在运行都会直接退出。
# 不会写 settings.cfg，不会动 _clobber_* / _pre_snapshot_backup 等归档目录。

param([string]$Godot = 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe')

$ErrorActionPreference = 'Stop'
$projectDir = Split-Path -Parent $PSScriptRoot
$userDir = Join-Path $env:APPDATA 'Godot\app_userdata\回响地牢 (Echo Dungeon)'

if (-not (Test-Path -LiteralPath $Godot)) { Write-Host "FAIL: Godot not found: $Godot"; exit 2 }
if (-not (Test-Path -LiteralPath $userDir)) { Write-Host "FAIL: user data dir not found: $userDir"; exit 2 }
$running = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like '*Godot*' }
if ($running) {
    Write-Host 'FAIL: Godot is currently running. Close it before running live restore checks.'
    $running | ForEach-Object { Write-Host ("  pid {0}  {1}" -f $_.Id, $_.MainWindowTitle) }
    exit 3
}

$bk = Join-Path $env:TEMP ('snapshot_live_outer_backup_' + (Get-Date -Format 'yyyyMMdd_HHmmss'))
New-Item -ItemType Directory -Path (Join-Path $bk 'snapshots') -Force | Out-Null
$mainNames = @('save_main.json', 'save_main.bak.json', 'save_main.bak2.json')
$before = @{}
foreach ($nm in $mainNames) {
    $p = Join-Path $userDir $nm
    if (Test-Path -LiteralPath $p) {
        Copy-Item -LiteralPath $p -Destination (Join-Path $bk $nm) -Force
        $before[$nm] = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
    }
}
$snapDir = Join-Path $userDir 'save_snapshots'
if (Test-Path -LiteralPath $snapDir) {
    Get-ChildItem -LiteralPath $snapDir -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path (Join-Path $bk 'snapshots') $_.Name) -Force
    }
}
$snapBefore = @{}
Get-ChildItem -LiteralPath $snapDir -File -ErrorAction SilentlyContinue | ForEach-Object { $snapBefore[$_.Name] = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }
Write-Host "[backup] $($before.Count) main files + $($snapBefore.Count) snapshots => $bk"

function Restore-RealSave {
    foreach ($nm in $mainNames) {
        $src = Join-Path $bk $nm
        $dst = Join-Path $userDir $nm
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination $dst -Force }
        elseif (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force }
    }
    if (Test-Path -LiteralPath $snapDir) {
        Get-ChildItem -LiteralPath $snapDir -File | ForEach-Object {
            if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $bk 'snapshots') $_.Name))) { Remove-Item -LiteralPath $_.FullName -Force }
        }
    }
    Get-ChildItem -LiteralPath (Join-Path $bk 'snapshots') -File | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $snapDir $_.Name) -Force
    }
}

function Test-RealSaveRestored([string]$label) {
    $ok = $true
    foreach ($nm in $mainNames) {
        $p = Join-Path $userDir $nm
        if ($before.ContainsKey($nm)) {
            if (-not (Test-Path -LiteralPath $p)) { Write-Host "  [$label] MISSING $nm"; $ok = $false; continue }
            $h = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
            if ($h -ne $before[$nm]) { Write-Host "  [$label] MISMATCH $nm"; $ok = $false }
        }
    }
    $nowNames = @()
    Get-ChildItem -LiteralPath $snapDir -File -ErrorAction SilentlyContinue | ForEach-Object { $nowNames += $_.Name }
    foreach ($nm in $snapBefore.Keys) {
        if ($snapBefore[$nm] -ne (Get-FileHash -LiteralPath (Join-Path $snapDir $nm) -Algorithm SHA256).Hash) { Write-Host "  [$label] SNAPSHOT MISMATCH $nm"; $ok = $false }
    }
    foreach ($nm in $nowNames) { if (-not $snapBefore.ContainsKey($nm)) { Write-Host "  [$label] EXTRA SNAPSHOT LEFT: $nm"; $ok = $false } }
    Write-Host "  [$label] main files + snapshots identical to pre-test state: $ok"
    return $ok
}

$allOk = $true
$liveOut = & $Godot --headless --path $projectDir --script res://tools/verify_snapshot_restore_live.gd -- --allow-live-restore 2>&1 | Out-String
($liveOut -split "`n" | Where-Object { $_ -match 'PASS:|FAIL:|^\s+X |before_restore|真实存档三件套' }) | ForEach-Object { Write-Host ("  live> " + $_.Trim()) }
if ($liveOut -notmatch 'PASS: 快照真实恢复路径验证全部通过') { $allOk = $false }
$ok1 = Test-RealSaveRestored 'live'
if (-not $ok1) { $allOk = $false }

$quitOut = & $Godot --headless --path $projectDir --script res://tools/verify_snapshot_restore_quit.gd -- --allow-live-restore 2>&1 | Out-String
($quitOut -split "`n" | Where-Object { $_ -match 'QUITVERIFY' }) | ForEach-Object { Write-Host ("  quit> " + $_.Trim()) }
if ($quitOut -notmatch 'QUITVERIFY msg=已恢复' -or $quitOut -notmatch 'disk main materials=111') { $allOk = $false }
if ($quitOut -notmatch 'QUITVERIFY before-content recoverable snapshot=snap_main_\S+ reason=\S+ mats=230 farthest=家') { $allOk = $false }
if ($quitOut -match 'QUITVERIFY_FAIL') { $allOk = $false }
Restore-RealSave
$ok2 = Test-RealSaveRestored 'quit'
if (-not $ok2) { $allOk = $false }

# 清理外层临时备份
Remove-Item -LiteralPath $bk -Recurse -Force
Write-Host ('[result] ' + $(if ($allOk) { 'PASS: live restore checks passed, real save restored' } else { 'FAIL: see above' }))
if ($allOk) { exit 0 } else { exit 1 }
