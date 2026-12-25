# =============================================================
# campus_login.ps1 —— 单次认证入口（调度壳 + 凭据桥）
# HTTP 全流程由 campus_login_node.js 执行（Node TLS 栈是唯一能通过
# sso.yzu.edu.cn CAS POST 校验的客户端；Schannel/Python 均被重渲染登录页）。
# 本脚本职责：读 config.json -> 读凭据管理器 -> 以 stdin(JSON) 交给 node -> 收日志/退出码。
# 凭据来源：Windows 凭据管理器（目标名见 config.json 的 credTarget），
#          由 setup_credential.ps1 一次性写入；本脚本与日志不包含明文密码。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File campus_login.ps1 [-Mode login|services]
# 退出码：0 成功；1 失败（可重试）；2 凭据/配置缺失；3 node 不可用；
#        4 凭据被拒绝（账号/密码错误、验证码、锁定，已计入登录护栏）；5 护栏暂停（本次未执行）
# 登录护栏（仅 -Mode login）：凭据被拒绝连续 3 次自动暂停自动登录（防反复尝试触发账号风控），
# 重新保存凭据（设置.cmd / setup_credential.ps1）或登录成功后自动恢复。
# =============================================================
param(
    [ValidateSet('login', 'services')]
    [string]$Mode = 'login',
    [string]$NodeExe    = '',
    [string]$NodeScript = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'campus_config.ps1')

$LogDir = Join-Path $PSScriptRoot 'logs'
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir | Out-Null }
$LogFile = Join-Path $LogDir ("campus_login_{0}.log" -f (Get-Date -Format 'yyyyMMdd'))

function Write-Log([string]$msg, [switch]$Raw) {
    $line = if ($Raw) { $msg } else { '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg }
    try { Add-Content -Path $LogFile -Value $line -Encoding UTF8 } catch { }   # 日志写入失败不致整体崩溃
    Write-Host $line
}

# ---------- 配置 ----------
$cfg = Get-CampusConfig
if (-not (Test-CampusConfig $cfg)) {
    Write-Log '!!! 未配置认证入口链接（config.json 的 portalUrl），请双击 一键运行.cmd 进入引导'
    exit 2
}

# ---------- 登录护栏（仅 login 模式）：连续凭据被拒绝后暂停，避免反复尝试触发账号风控 ----------
if ($Mode -eq 'login') {
    $guard = Get-LoginGuard
    if ($guard.paused) {
        Write-Log ("【护栏暂停】连续 {0} 次凭据被拒绝，已暂停自动登录（不再自动尝试，保护账号）。" -f $guard.failures)
        Write-Log '【补救】双击 设置.cmd 重新输入正确的学号/密码，保存后自动恢复；若账号已锁定，请先按学校流程解锁后再设置。'
        exit 5
    }
}

# ---------- 定位 node 与执行脚本 ----------
function Resolve-NodeExe {
    param([string]$Preferred)
    if ($Preferred -and (Test-Path $Preferred)) { return $Preferred }
    $cmd = Get-Command node.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return $cmd.Source }
    foreach ($p in @("$env:ProgramFiles\nodejs\node.exe", "${env:ProgramFiles(x86)}\nodejs\node.exe")) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

if (-not $NodeScript) { $NodeScript = Join-Path $PSScriptRoot 'campus_login_node.js' }
$nodeExe = Resolve-NodeExe -Preferred $NodeExe
if (-not $nodeExe) {
    Write-Log '!!! 未找到 node.exe（已查 PATH / Program Files\nodejs），请安装 Node.js >= 18.14'
    exit 3
}
if (-not (Test-Path $NodeScript)) {
    Write-Log "!!! 未找到执行脚本：$NodeScript"
    exit 3
}

$exitCode = 1
try {
    # ---- 取凭据 ----
    $cred = Get-StoredCredential -target $cfg.credTarget
    if (-not $cred) {
        Write-Log ("未找到凭据({0})，请先运行 setup_credential.ps1" -f $cfg.credTarget)
        exit 2
    }

    # ---- 凭据与配置经 stdin 管道(JSON)交给 node 子进程：不进命令行/环境变量/日志/临时文件 ----
    $payload = [ordered]@{
        user      = $cred.UserName
        pass      = $cred.Password
        service   = $cfg.serviceName
        portalUrl = $cfg.portalUrl
        mode      = $Mode
    }
    $credJson = ($payload | ConvertTo-Json -Compress)
    try {
        Write-Log ("开始认证（node: {0}，服务: {1}）" -f $nodeExe, $cfg.serviceName)
        # ProcessStartInfo 原生管道传递：stdin 写 JSON，stdout/stderr 按 UTF-8 读回；
        # 避免 PS5.1 管道按控制台编码(GBK)误解 UTF-8，也避免 cmd 中间层/临时文件
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $nodeExe
        $psi.Arguments = ('"{0}"' -f $NodeScript)
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
        $psi.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
        $psi.CreateNoWindow = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        try {
            # 直接向 stdin 基础流写 UTF-8 字节（.NET Framework 无 StandardInputEncoding，
            # StreamWriter 默认 GBK 会弄坏中文服务名）
            $inBytes = [Text.UTF8Encoding]::new($false).GetBytes($credJson + "`n")
            $proc.StandardInput.BaseStream.Write($inBytes, 0, $inBytes.Length)
            $proc.StandardInput.BaseStream.Flush()
            $proc.StandardInput.Close()
            # 先并行排空 stdout/stderr 再等待，避免管道缓冲写满导致死锁
            $outTask = $proc.StandardOutput.ReadToEndAsync()
            $errTask = $proc.StandardError.ReadToEndAsync()
            $proc.WaitForExit()
            $exitCode = $proc.ExitCode
            if ($null -eq $exitCode) { $exitCode = 1 }
            foreach ($line in (($outTask.Result + "`n" + $errTask.Result) -split "`r?`n")) {
                if ($line -ne '') { Write-Log ('[node] ' + $line) -Raw }
            }
        } finally {
            if (-not $proc.HasExited) { try { $proc.Kill() } catch { } }
            $proc.Dispose()
        }
    } finally {
        $credJson = ''
        $payload = $null
        $cred.Password = ''
    }

    if ($exitCode -eq 0) {
        Write-Log "=== 校园网认证完成 ==="
        if ($Mode -eq 'login') { Reset-LoginGuard }   # 登录成功清空护栏计数
    } elseif ($exitCode -eq 4 -and $Mode -eq 'login') {
        # 凭据被拒绝（密码错误/验证码/锁定）：计入护栏，连续达上限即暂停自动登录
        $guard = Get-LoginGuard
        $guard.failures = [int]$guard.failures + 1
        $guard.lastAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        $guard.lastError = '凭据被拒绝（账号或密码错误/验证码/锁定）'
        if ([int]$guard.failures -ge [int]$script:LoginGuardMax) {
            $guard.paused = $true
            $guard.reason = ('连续 {0} 次账号/密码被拒绝' -f $guard.failures)
        }
        Save-LoginGuard $guard
        if ($guard.paused) {
            Write-Log ("!!! 【护栏触发】连续 {0} 次凭据被拒绝，已暂停自动登录（不再自动尝试，保护账号）。" -f $guard.failures)
            Write-Log '!!! 【补救】双击 设置.cmd 重新输入正确的学号/密码，保存后自动恢复；若账号已锁定，请先按学校流程解锁。'
        } else {
            Write-Log ("!!! 凭据被拒绝（账号或密码错误/验证码/锁定），累计 {0}/{1} 次；连续 {1} 次将自动暂停自动登录" -f $guard.failures, $script:LoginGuardMax)
        }
    } else {
        Write-Log ("!!! 认证失败（node 退出码 {0}）" -f $exitCode)
    }
} catch {
    Write-Log ("!!! 失败：{0}" -f $_.Exception.Message)
    $exitCode = 1
}
exit $exitCode
