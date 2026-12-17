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
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8; [Console]::InputEncoding = [System.Text.Encoding]::UTF8 } catch {}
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
# 2026-12-17：全程用 try/finally 包住，无论测试成功/失败/异常都先还原真实存档再退出。
# PowerShell 5.1 在 ErrorActionPreference=Stop 时，子进程写 stderr 的 WARNING 会被当成 NativeCommandError 中断脚本，
# 所以跑 godot 期间临时改为 Continue，并改用脚本打印的纯 ASCII 断言 token（中文在 PS5.1 子进程 stdout 解码时可能乱码）。
$prevEAP = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    $liveOut = & $Godot --headless --path $projectDir --script res://tools/verify_snapshot_restore_live.gd -- --allow-live-restore 2>&1 | Out-String
    ($liveOut -split "`n" | Where-Object { $_ -match 'PASS:|FAIL:|^\s+X |before_restore' }) | ForEach-Object { Write-Host ("  live> " + $_.Trim()) }
    if ($liveOut -notmatch 'PASS: ' -or $liveOut -match 'FAIL:') { $allOk = $false }
    $ok1 = Test-RealSaveRestored 'live'
    if (-not $ok1) { $allOk = $false }

    $quitOut = & $Godot --headless --path $projectDir --script res://tools/verify_snapshot_restore_quit.gd -- --allow-live-restore 2>&1 | Out-String
    ($quitOut -split "`n" | Where-Object { $_ -match 'QUITVERIFY' }) | ForEach-Object { Write-Host ("  quit> " + $_.Trim()) }
    # 纯 ASCII token：磁盘主存档=111 / 冻结写档 / 提示含「已恢复」
    if ($quitOut -notmatch 'QUITVERIFY_ASCII disk_materials=111 no_persist=true restore_msg_ok=true') { $allOk = $false }
    if ($quitOut -match 'QUITVERIFY_FAIL') { $allOk = $false }
    # 恢复前那一刻的原主存档内容必须能从某份快照完整取回：脚本自己读当前 save_main.json 作指纹并打 QUITVERIFY_RECOVER_OK；
    # 这里核对它报告的 mats 与外层备份里的原主存档材料一致（不再写死 230/家，2026-12-17）。
    $origMain = Get-Content -LiteralPath (Join-Path $bk 'save_main.json') -Encoding UTF8 -Raw | ConvertFrom-Json
    $expectRecover = 'QUITVERIFY_RECOVER_OK mats=' + ([int]$origMain.materials).ToString() + ' '
    if ($quitOut -notmatch [regex]::Escape($expectRecover)) { Write-Host ("  quit> 未看到期望的恢复前内容可取回（mats=" + [int]$origMain.materials + "）"); $allOk = $false }
    ($quitOut -split "`n" | Where-Object { $_ -match 'QUITVERIFY original main fingerprint|QUITVERIFY_RECOVER_OK|QUITVERIFY_FAIL' }) | ForEach-Object { Write-Host ("  quit> " + $_.Trim()) }
} catch {
    Write-Host ("  [exception] " + $_.Exception.Message)
    $allOk = $false
} finally {
    $ErrorActionPreference = $prevEAP
    Restore-RealSave
    $ok2 = Test-RealSaveRestored 'quit'
    if (-not $ok2) { $allOk = $false }
    if (Test-Path -LiteralPath $bk) { Remove-Item -LiteralPath $bk -Recurse -Force }
}
Write-Host ('[result] ' + $(if ($allOk) { 'PASS: live restore checks passed, real save restored' } else { 'FAIL: see above' }))
if ($allOk) { exit 0 } else { exit 1 }
