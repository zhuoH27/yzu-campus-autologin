# =============================================================
# register_task.ps1 —— 计划任务注册/移除：每 N 分钟后台静默执行 campus_login.ps1
# 任务名与间隔读 config.json（taskName / intervalMinutes），可多用户/多副本共存。
# 用法：
#   注册：powershell -NoProfile -ExecutionPolicy Bypass -File register_task.ps1
#   移除：powershell -NoProfile -ExecutionPolicy Bypass -File register_task.ps1 -Remove
# =============================================================
param(
    [switch]$Remove,
    [string]$TaskName = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'campus_config.ps1')
$cfg = Get-CampusConfig
if (-not $TaskName) { $TaskName = $cfg.taskName }
$interval = [int]$cfg.intervalMinutes

if ($Remove) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "已移除计划任务：$TaskName"
    exit 0
}

$scriptPath = Join-Path $PSScriptRoot 'campus_login.ps1'
if (-not (Test-Path $scriptPath)) { throw "找不到 $scriptPath" }
$vbsPath = Join-Path $PSScriptRoot 'run_hidden.vbs'
if (-not (Test-Path $vbsPath)) { throw "找不到 $vbsPath" }
$wscript = Join-Path $env:SystemRoot 'System32\wscript.exe'

# 经 wscript(GUI 子系统,天生无窗口) + run_hidden.vbs 以完全隐藏方式拉起 powershell，
# 避免 powershell 控制台"先建窗再隐藏"的闪窗（-WindowStyle Hidden 治不了）
$action = New-ScheduledTaskAction -Execute $wscript `
    -Argument ('"{0}"' -f $vbsPath)

# 触发器1：注册后 1 分钟起，每 intervalMinutes 重复（不写 Duration 即无限期；
# [TimeSpan]::MaxValue 会序列化成 P99999999DT23H59M59S 被任务计划 XML 拒绝）
$triggerRepeat = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) `
    -RepetitionInterval (New-TimeSpan -Minutes $interval)

$triggers = @($triggerRepeat)
if ($cfg.autostart) {
    # 触发器2：用户登录时立即跑一次（开机后快速恢复网络；限定当前用户 DOMAIN\user，
    # 裸用户名会被任务 XML 拒绝）；autostart=false 时不注册该触发器
    $triggers += New-ScheduledTaskTrigger -AtLogOn -User ($env:USERDOMAIN + '\' + $env:USERNAME)
}

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -MultipleInstances IgnoreNew `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 10)

Register-ScheduledTask -TaskName $TaskName `
    -Action $action -Trigger $triggers `
    -Settings $settings -RunLevel Limited -Force `
    -Description ('校园网自动认证：每{0}分钟登录一次并选择“{1}”，全程后台无窗口' -f $interval, $cfg.serviceName) | Out-Null

Write-Host "已注册计划任务：$TaskName"
Write-Host ("  - 每 {0} 分钟执行一次（错过会在唤醒后补跑一次）" -f $interval)
if ($cfg.autostart) { Write-Host '  - 用户登录时立即执行一次（开机自启已开）' }
else { Write-Host '  - 开机自启已关（仅按周期执行）' }
Write-Host '  - 后台隐藏窗口运行，不占用键盘鼠标'
Write-Host "查看：schtasks /query /tn $TaskName /v /fo list"
