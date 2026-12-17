# 全量回归：一键跑完 tools/verify_*.gd（除两个 live restore 脚本）。
# 用法：powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools\run_all_checks.ps1 [-ListOnly]
#   -ListOnly 只打印计划（脚本名 + Godot 参数），不启动 Godot、不改存档。
# 跳过：verify_snapshot_restore_live.gd / verify_snapshot_restore_quit.gd
#   这两个会改写真实存档，需 --allow-live-restore + 外层备份，由 run_live_restore_checks.ps1 单独跑。
# 判定：硬失败（FAIL / [FAIL] / SCRIPT ERROR / ERROR: / 失败汇总行 / 非零退出 / 超时）优先；
#   否则 danger 脚本需 OK: 行，safe 脚本需正向 PASS 标志；否则 UNKNOWN（也计入失败）。
#   只比存档 SHA256，不比 mtime。PS 5.1 兼容；stdout/stderr 判定只用 ASCII token。
param([switch]$ListOnly)

$OutputEncoding = [System.Text.Encoding]::UTF8
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8; [Console]::InputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$GodotExe = 'C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe'
$ProjectDir = 'D:\works\games'
$UserDir = Join-Path $env:APPDATA 'Godot\app_userdata\回响地牢 (Echo Dungeon)'
# 这四个脚本头部「用法」要求 --fixed-fps 60，且必须放在 --path 之前；
# 2026-12-17 补入 verify_run_stats.gd / verify_segment_flow.gd（实测加 fixed-fps 仍 PASS）。
# verify_juice.gd / verify_hitfeel.gd 加了会失败，其余脚本一律不加。
$FixedFpsScripts = @('verify_enemy_kinds.gd', 'verify_telegraph.gd', 'verify_run_stats.gd', 'verify_segment_flow.gd')
$SkipScripts = @('verify_snapshot_restore_live.gd', 'verify_snapshot_restore_quit.gd')
# 这两个脚本固定 quit(0)，失败只打印 FAIL/[FAIL]，且没有 PASS 结尾，必须靠 OK: 行判定。
$DangerScripts = @('verify_bg320.gd', 'verify_sprites16.gd')
$TimeoutSeconds = 150
$TimeoutMs = $TimeoutSeconds * 1000

function Get-SaveHashes {
    param([string]$Dir)
    $h = @{}
    if (-not (Test-Path -LiteralPath $Dir)) { return $h }
    foreach ($nm in @('save_main.json', 'save_main.bak.json', 'save_main.bak2.json', 'save.json')) {
        $p = Join-Path $Dir $nm
        if (Test-Path -LiteralPath $p) { $h[$nm] = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
    }
    $snap = Join-Path $Dir 'save_snapshots'
    if (Test-Path -LiteralPath $snap) {
        foreach ($f in (Get-ChildItem -LiteralPath $snap -File -ErrorAction SilentlyContinue)) {
            $h['save_snapshots\' + $f.Name] = (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash
        }
    }
    return $h
}

function Compare-SaveHashes {
    param($Before, $After)
    $diffs = @()
    $keys = @()
    foreach ($k in $Before.Keys) { $keys += $k }
    foreach ($k in $After.Keys) { if ($keys -notcontains $k) { $keys += $k } }
    foreach ($k in ($keys | Sort-Object)) {
        $b = $null; $a = $null
        if ($Before.ContainsKey($k)) { $b = $Before[$k] }
        if ($After.ContainsKey($k)) { $a = $After[$k] }
        if ($b -ne $a) {
            if ($null -eq $b) { $diffs += ($k + ' [MISSING_BEFORE]') }
            elseif ($null -eq $a) { $diffs += ($k + ' [MISSING_AFTER]') }
            else { $diffs += ($k + ' [CHANGED]') }
        }
    }
    return $diffs
}

function Get-Summary([string]$Out) {
    $best = ''
    # 优先展示最终 PASS / FAIL / OK 行；取最长匹配行作摘要，中文行只用于展示不参与判定。
    $markers = @('PASS:', 'PASS ', 'OK:', 'OK ', '=== 全部通过', '=== 全流程通过',
                 '=== 全流程贯通', '全流程验证通过', '=== 通过 ', '=== 剧情系统验证 通过',
                 '=== UI 验证通过', '=== 拾取段正常', '道具效果全部生效', '全部合格',
                 'FAIL:', 'SCRIPT ERROR', '=== 错误', '=== 失败', '=== 有 ')
    foreach ($raw in ($Out -split "`n")) {
        $line = $raw.Trim()
        foreach ($m in $markers) {
            if ($line.IndexOf($m, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -and $line.Length -gt $best.Length) { $best = $line }
        }
    }
    if ($best.Length -gt 110) { $best = $best.Substring(0, 110) + '...' }
    return $best
}

function Test-Verdict([string]$Name, [string]$Out, [int]$ExitCode, [bool]$TimedOut) {
    # 判定顺序：硬失败 > 正向标志 > UNKNOWN。绝不单看 exit code（danger 脚本恒 0）。
    if ($TimedOut) { return @{ Status='FAIL'; Reason=('timeout>' + $TimeoutSeconds + 's') } }
    if ($ExitCode -ne 0) { return @{ Status='FAIL'; Reason=('exit=' + $ExitCode) } }
    # 2026-12-17：Godot 退出时会间歇打印资源清理提示（不是测试失败），且每次命中的脚本随机——
    #   ERROR: N resources still in use at exit (run with --verbose for details).
    #   ERROR: N ObjectDB instances were leaked at exit (run with --verbose for details).
    # 只白名单这两条已知无害提示及其 "at: cleanup/clear(...)" 栈行，其余 ERROR: 仍然判 FAIL。
    $benign = '(?m)^\s*ERROR:\s*\d+\s*(resources still in use|ObjectDB instances were leaked)\s+at exit.*$'
    $cleaned = [regex]::Replace($Out, $benign, '')
    $cleaned = [regex]::Replace($cleaned, '(?m)^\s*at:\s*(cleanup|clear)\s+\(core/(object|io)/.*$', '')
    # 命中任一失败 token 即 FAIL，即便 exit=0、即便同时出现 PASS 标志。
    # [WARN] / WARNING 不在此列，可接受（verify_save.gd / verify_snapshot_ui.gd 会跳过部分断言）。
    # 只用 ASCII token，避免 PS5.1 子进程中文解码不稳定；中文失败汇总行因缺少正向 PASS 标志也会落到 UNKNOWN/FAIL。
    $failRegex = '(?m)^\s*(FAIL|X)\s*:?\s|\[FAIL\]|SCRIPT ERROR|ERROR:|ERROR - '
    if ($cleaned -match $failRegex) { return @{ Status='FAIL'; Reason='失败关键字(FAIL/[FAIL]/SCRIPT ERROR/ERROR:/失败汇总)' } }
    if ($DangerScripts -contains $Name) {
        # verify_bg320.gd / verify_sprites16.gd 输出多行 "OK: xxx"，没有专门的 PASS 结尾。
        if ($cleaned -match '(?m)^\s*OK:\s') { return @{ Status='PASS'; Reason='OK: 行且无 FAIL/ERROR' } }
        return @{ Status='UNKNOWN'; Reason='danger 脚本无 OK: 行' }
    }
    # safe 脚本必须有正向 PASS 标志，避免提前 return/exit 0 造成假绿。
    $markers = @('PASS:', 'PASS ', '=== 全部通过', '=== 全流程通过',
                 '=== 全流程贯通', '全流程验证通过', '=== 通过 \d+', '=== 剧情系统验证 通过',
                 '=== UI 验证通过', '=== 拾取段正常', '道具效果全部生效', '全部合格')
    foreach ($m in $markers) {
        if ($cleaned -match $m) { return @{ Status='PASS'; Reason='PASS 标志' } }
    }
    return @{ Status='UNKNOWN'; Reason='无 PASS/FAIL 标志' }
}

# ---- 发现脚本（自动扫描 tools/verify_*.gd） ----
if (-not (Test-Path -LiteralPath $GodotExe)) { Write-Host ('FAIL: Godot not found: ' + $GodotExe); exit 2 }
if (-not (Test-Path -LiteralPath $PSScriptRoot)) { Write-Host ('FAIL: tools dir not found: ' + $PSScriptRoot); exit 2 }
$all = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'verify_*.gd' -File | Sort-Object Name)
$targets = @($all | Where-Object { $SkipScripts -notcontains $_.Name })
$skipped = @($all | Where-Object { $SkipScripts -contains $_.Name })

Write-Host ("发现 verify 脚本 {0} 个；计划执行 {1} 个；跳过 {2} 个。" -f $all.Count, $targets.Count, $skipped.Count)
foreach ($s in $skipped) {
    Write-Host ("SKIPPED  {0}  需 --allow-live-restore + 外层备份，请用 tools\run_live_restore_checks.ps1 单独跑" -f $s.Name)
}

# 预构建命令行：--fixed-fps 60 必须放在 --path 之前；其余脚本一律不加。
# 禁止传 --shots / --shot= 参数（verify_story.gd / verify_corpse.gd 截图模式恒 exit 0 且断言失效）。
$plans = @()
foreach ($f in $targets) {
    $a = New-Object System.Collections.Generic.List[string]
    $a.Add('--headless')
    if ($FixedFpsScripts -contains $f.Name) { $a.Add('--fixed-fps'); $a.Add('60') }
    $a.Add('--path'); $a.Add($ProjectDir)
    $a.Add('--script'); $a.Add('res://tools/' + $f.Name)
    $plans += [pscustomobject]@{ Name = $f.Name; Args = $a.ToArray() }
}

if ($ListOnly) {
    Write-Host '[ListOnly] 计划清单（不执行）：'
    foreach ($p in $plans) {
        $quoted = @($p.Args | ForEach-Object { '"' + $_ + '"' })
        Write-Host ("  {0}  ->  {1} {2}" -f $p.Name, $GodotExe, ($quoted -join ' '))
    }
    Write-Host ("[ListOnly] 共 {0} 项；跳过 {1} 项。未启动 Godot，未改存档。" -f $plans.Count, $skipped.Count)
    exit 0
}

# ---- 真实存档 SHA256 快照（跑前 / 跑后对比，只比内容不比 mtime） ----
$beforeHashes = Get-SaveHashes $UserDir
Write-Host ("[save] 跑前快照：{0} 个文件（SHA256）" -f $beforeHashes.Count)

$results = @()
$prevEap = $ErrorActionPreference
foreach ($p in $plans) {
    # 子进程写 stderr 的 WARNING 不应中断脚本：期间用 Continue，并重定向后自行判定。
    $ErrorActionPreference = 'Continue'
    $stdout = ''
    $exitCode = -1
    $timedOut = $false
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $GodotExe
    # PS 5.1 / .NET Framework 没有 ArgumentList，必须用 Arguments 字符串；逐参数加引号防空格。
    $psi.Arguments = (@($p.Args | ForEach-Object { '"' + $_ + '"' })) -join ' '
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
        # 异步读完 stdout/stderr，避免管道缓冲填满造成子进程阻塞或 WARNING 被当成错误。
        $outTask = $proc.StandardOutput.ReadToEndAsync()
        $errTask = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit($TimeoutMs)) {
            $timedOut = $true
            try { $proc.Kill() } catch {}
            [void]$proc.WaitForExit(5000)
        }
        $stdout = $outTask.Result + "`n" + $errTask.Result
        if (-not $timedOut) { $exitCode = $proc.ExitCode }
    } catch {
        $stdout = 'EXCEPTION: ' + $_.Exception.Message
        try { if (-not $proc.HasExited) { $proc.Kill() } } catch {}
    } finally {
        $proc.Dispose()
        $ErrorActionPreference = $prevEap
    }
    $verdict = Test-Verdict $p.Name $stdout $exitCode $timedOut
    $summary = Get-Summary $stdout
    if ($summary -eq '') { $summary = $verdict.Reason }
    $status = $verdict.Status
    Write-Host ("{0}  {1}  {2}" -f $status.PadRight(7), $p.Name, $summary)
    $results += [pscustomobject]@{ Name=$p.Name; Status=$status; Summary=$summary }
}

# ---- 存档一致性复核 ----
$afterHashes = Get-SaveHashes $UserDir
$hashDiffs = Compare-SaveHashes $beforeHashes $afterHashes
if ($hashDiffs.Count -gt 0) {
    Write-Host '[save] FAIL: 真实存档 SHA256 与跑前不一致（仅比内容）：'
    foreach ($d in $hashDiffs) { Write-Host ('  ' + $d) }
} else {
    Write-Host ("[save] 真实存档 SHA256 与跑前一致（{0} 个文件，内容未变）" -f $beforeHashes.Count)
}

$pass = @($results | Where-Object { $_.Status -eq 'PASS' }).Count
$fail = @($results | Where-Object { $_.Status -ne 'PASS' }).Count
Write-Host '================ 总计 ================'
Write-Host ("通过: {0}   失败/未知: {1}   跳过: {2}   总发现: {3}" -f $pass, $fail, $skipped.Count, $all.Count)
if ($fail -gt 0) {
    Write-Host '失败/未知脚本清单:'
    foreach ($r in (@($results | Where-Object { $_.Status -ne 'PASS' }))) {
        Write-Host ("  {0}  {1}  {2}" -f $r.Status, $r.Name, $r.Summary)
    }
}
Write-Host ("存档哈希一致: {0}" -f $(if ($hashDiffs.Count -eq 0) { 'YES' } else { 'NO' }))
if ($fail -eq 0 -and $hashDiffs.Count -eq 0) { Write-Host '[RESULT] PASS: 全量回归通过'; exit 0 }
Write-Host '[RESULT] FAIL: 存在失败脚本或存档变化'; exit 1
