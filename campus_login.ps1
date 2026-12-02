# =============================================================
# campus_login.ps1 —— 单次认证入口（调度壳 + 凭据桥）
# HTTP 全流程由 campus_login_node.js 执行（Node TLS 栈是唯一能通过
# sso.yzu.edu.cn CAS POST 校验的客户端；Schannel/Python 均被重渲染登录页）。
# 本脚本职责：读 config.json -> 读凭据管理器 -> 以 stdin(JSON) 交给 node -> 收日志/退出码。
# 凭据来源：Windows 凭据管理器（目标名见 config.json 的 credTarget），
#          由 setup_credential.ps1 一次性写入；本脚本与日志不包含明文密码。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File campus_login.ps1 [-Mode login|services]
# 退出码：0 成功；1 失败；2 凭据/配置缺失；3 node 不可用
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
    } else {
        Write-Log ("!!! 认证失败（node 退出码 {0}）" -f $exitCode)
    }
} catch {
    Write-Log ("!!! 失败：{0}" -f $_.Exception.Message)
    $exitCode = 1
}
exit $exitCode
