# =============================================================
# campus_tool.ps1 —— 一键工具（由双击 .cmd 调用，也可命令行直接用）
#   -Action setup         配置向导：认证入口链接 / 服务选项（按键选择）/ 间隔 / 学号密码
#   -Action run           一键运行：缺啥补啥 -> 立即登录一次 -> 确保计划任务已注册 -> 显示状态
#   -Action toggle-run    运行开关：整套后台自动登录的启用/暂停（含查看状态）
#   -Action toggle-autostart  开机自启开关：登录 Windows 后是否立即自动登录一次
#   -Action status        仅显示当前状态（配置/凭据/任务/开关/上次结果/下次运行）
#   -Action services      查询校园网可选服务名（需已配置并联网）
#   -Action cred          仅重新设置学号/密码（写入 Windows 凭据管理器）
# 命令行示例：powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action status
# =============================================================
param(
    [ValidateSet('setup', 'run', 'toggle-run', 'toggle-autostart', 'status', 'services', 'cred')]
    [string]$Action = 'run'
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
. (Join-Path $Root 'campus_config.ps1')
$psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Invoke-Script([string]$name, [string[]]$extra = @()) {
    # 子进程输出送宿主显示，函数只返回退出码（否则 stdout 行会混进返回值）
    & $psExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root $name) @extra | Out-Host
    return $LASTEXITCODE
}

function Get-TaskInfo([string]$taskName) {
    $t = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if (-not $t) { return $null }
    $info = $t | Get-ScheduledTaskInfo
    $xml = Export-ScheduledTask -TaskName $taskName
    return @{
        Task        = $t
        State       = $t.State
        LastResult  = $info.LastTaskResult
        LastRun     = $info.LastRunTime
        NextRun     = $info.NextRunTime
        Autostart   = ($xml -match '<LogonTrigger')
    }
}

function Show-Status {
    $cfg = Get-CampusConfig
    $cred = Get-StoredCredential -target $cfg.credTarget
    $ti = Get-TaskInfo $cfg.taskName
    Write-Host ''
    Write-Host '======== 运行状态 ========'
    $cfgOk = Test-CampusConfig $cfg
    Write-Host ('配置入口链接 : {0}' -f $(if ($cfgOk) { '已配置' } else { '未配置（双击 一键运行.cmd 或 设置.cmd 补齐）' }))
    if ($cfgOk) {
        Write-Host ('服务选项     : {0}（间隔 {1} 分钟）' -f $cfg.serviceName, $cfg.intervalMinutes)
    }
    Write-Host ('学号/密码    : {0}' -f $(if ($cred) { '已保存（Windows 凭据管理器）' } else { '未设置（双击 设置.cmd 设置）' }))
    if (-not $ti) {
        Write-Host ('运行开关     : 未生效（计划任务未注册，双击 一键运行.cmd 会自动注册）')
        Write-Host ('开机自启     : {0}' -f $(if ($cfg.autostart) { '已设置（随任务注册生效）' } else { '已关闭' }))
        return
    }
    $on = $ti.State -ne 'Disabled'
    Write-Host ('运行开关     : {0}' -f $(if ($on) { '已开启（后台每 ' + $cfg.intervalMinutes + ' 分钟自动登录）' } else { '已暂停（可双击 开关自动登录.cmd 恢复）' }))
    Write-Host ('开机自启     : {0}' -f $(if ($ti.Autostart) { '已开启（登录 Windows 后立即自动登录一次）' } else { '已关闭' }))
    Write-Host ('任务状态     : {0}，上次结果：{1}，上次运行：{2}' -f $ti.State, $ti.LastResult, $ti.LastRun)
    Write-Host ('下次运行     : {0}' -f $ti.NextRun)
}

function Read-DefaultValue([string]$prompt, [string]$current) {
    if ($current) {
        $v = Read-Host ("{0}（回车保持：{1}）" -f $prompt, $current)
        if (-not $v) { return $current }
        return $v
    }
    return (Read-Host $prompt)
}

# 运营商服务预设：配置向导【2/4】按键选择用，免手动输入（预设外的服务名可直接改 config.json）
$script:ServicePresets = @('学校互联网服务', '联通互联网服务', '移动互联网服务', '电信互联网服务', '校内免费服务')

function Select-ServiceName([string]$current) {
    $presets = $script:ServicePresets
    $n = $presets.Count
    for ($i = 0; $i -lt $n; $i++) {
        $mark = if ($presets[$i] -eq $current) { '（当前）' } else { '' }
        Write-Host ('  [{0}] {1}{2}' -f ($i + 1), $presets[$i], $mark)
    }
    if ($current -and $presets -notcontains $current) {
        Write-Host ('  （当前值不在预设中：{0}，回车保持）' -f $current)
    }
    $ask = '请选择 1-{0}（回车保持：{1}）' -f $n, $(if ($current) { $current } else { '未设置' })
    $pick = $null
    if ([Console]::IsInputRedirected) {
        # 管道/自动化输入：退回行输入
        $pick = "$(Read-Host $ask)".Trim()
        if (-not $pick) { return $current }
    } else {
        Write-Host $ask
        while ($null -eq $pick) {
            $k = $null
            try { $k = [Console]::ReadKey($true) } catch {
                # 无控制台可读键的环境：退回行输入
                $pick = "$(Read-Host $ask)".Trim()
                if (-not $pick) { return $current }
                break
            }
            if ($k.Key -eq 'Enter') { return $current }
            if ("$($k.KeyChar)" -match '^[1-9]$') { $pick = "$($k.KeyChar)" }   # 其余按键忽略，菜单保持可见
        }
    }
    $idx = 0
    if ([int]::TryParse($pick, [ref]$idx) -and $idx -ge 1 -and $idx -le $n) {
        Write-Host ('已选：{0}' -f $presets[$idx - 1])
        return $presets[$idx - 1]
    }
    Write-Host ('  输入无效，保持 {0}' -f $current)
    return $current
}

function Invoke-Setup {
    $cfg = Get-CampusConfig
    Write-Host '======== 配置向导 ========'
    Write-Host '【1/4】认证入口链接：连校园网后浏览器自动弹出的认证页地址栏完整复制'
    Write-Host '        （形如 https://sso.yzu.edu.cn/login?service=... ，每个链接含本人网络参数，别发给他人）'
    $cfg.portalUrl = (Read-DefaultValue '粘贴认证入口链接' $cfg.portalUrl).Trim()
    Write-Host ''
    Write-Host '【2/4】校园网服务选项（按键选择，无需手动输入）'
    $cfg.serviceName = Select-ServiceName $cfg.serviceName
    Write-Host ''
    Write-Host '【3/4】自动登录间隔（分钟，1-1440）'
    $ivRaw = (Read-DefaultValue '间隔分钟数' "$($cfg.intervalMinutes)").Trim()
    $iv = 0
    if ([int]::TryParse($ivRaw, [ref]$iv) -and $iv -ge 1 -and $iv -le 1440) { $cfg.intervalMinutes = $iv }
    else { Write-Host ('  输入无效，保持 {0} 分钟' -f $cfg.intervalMinutes) }
    Write-Host ''
    Write-Host '【4/4】开机自启（登录 Windows 后立即自动登录一次）'
    $cur = if ($cfg.autostart) { 'y' } else { 'n' }
    $a = (Read-DefaultValue '开机自启 y/n' $cur).Trim().ToLower()
    $cfg.autostart = ($a -ne 'n')
    $p = Save-CampusConfig $cfg
    Write-Host ''
    Write-Host "已保存配置：$p"
    Write-Host ''
    Write-Host '接下来设置学号/密码（密码输入不回显，仅存 Windows 凭据管理器）...'
    $code = Invoke-Script 'setup_credential.ps1'
    if ($code -ne 0) { Write-Host '【提示】凭据未设置完成，可稍后双击 设置.cmd 重设'; }
    Show-Status
}

switch ($Action) {
    'setup' { Invoke-Setup }

    'cred' {
        $code = Invoke-Script 'setup_credential.ps1'
        if ($code -eq 0) { Show-Status }
        exit $code
    }

    'services' {
        $cfg = Get-CampusConfig
        if (-not (Test-CampusConfig $cfg)) {
            Write-Host '【提示】请先配置认证入口链接（双击 设置.cmd）'; exit 2
        }
        $code = Invoke-Script 'campus_login.ps1' @('-Mode', 'services')
        exit $code
    }

    'toggle-autostart' {
        $cfg = Get-CampusConfig
        $cfg.autostart = -not $cfg.autostart
        [void](Save-CampusConfig $cfg)
        $ti = Get-TaskInfo $cfg.taskName
        if ($ti) {
            # 重新注册任务以增删登录触发器；保持原有启停状态不被 Register 悄悄打开
            $wasDisabled = $ti.State -eq 'Disabled'
            [void](Invoke-Script 'register_task.ps1')
            if ($wasDisabled) { Disable-ScheduledTask -TaskName $cfg.taskName | Out-Null }
        }
        if ($cfg.autostart) {
            Write-Host '【开机自启】已开启：登录 Windows 后立即自动登录一次'
        } else {
            Write-Host '【开机自启】已关闭：仅按周期后台自动登录'
        }
        Show-Status
    }

    'toggle-run' {
        $cfg = Get-CampusConfig
        $ti = Get-TaskInfo $cfg.taskName
        if (-not $ti) {
            [void](Invoke-Script 'register_task.ps1')
            Write-Host '【运行开关】计划任务不存在，已注册并开启后台自动登录'
        } elseif ($ti.State -eq 'Disabled') {
            Enable-ScheduledTask -TaskName $cfg.taskName | Out-Null
            Write-Host ('【运行开关】已开启：后台每 {0} 分钟自动登录' -f $cfg.intervalMinutes)
        } else {
            Disable-ScheduledTask -TaskName $cfg.taskName | Out-Null
            Write-Host '【运行开关】已暂停：后台自动登录停止（随时可再开）'
        }
        Show-Status
    }

    'run' {
        # 1) 缺啥补啥：配置缺失进向导（只补缺项），凭据缺失补凭据
        $cfg = Get-CampusConfig
        if (-not (Test-CampusConfig $cfg)) {
            Write-Host '【首次使用】先完成基础配置...'
            Invoke-Setup
            $cfg = Get-CampusConfig
        }
        # 2) 立即登录一次；凭据缺失（退出码 2）则先引导一次性设置后重试
        $code = Invoke-Script 'campus_login.ps1'
        if ($code -eq 2 -and -not (Get-StoredCredential -target $cfg.credTarget)) {
            Write-Host ''
            Write-Host '【提示】首次使用需设置学号密码（密码输入不回显），请在下方输入...'
            $setup = Invoke-Script 'setup_credential.ps1'
            if ($setup -ne 0) { Write-Host '【失败】凭据设置未完成'; exit 2 }
            $code = Invoke-Script 'campus_login.ps1'
        }
        # 3) 计划任务缺失则注册（node 不可用时不注册，避免空转）
        if ($code -ne 3) {
            $ti = Get-TaskInfo $cfg.taskName
            if (-not $ti) {
                Write-Host ''
                Write-Host '【注册】计划任务不存在，正在注册...'
                [void](Invoke-Script 'register_task.ps1')
            }
        }
        Show-Status
        if ($code -eq 0) {
            Write-Host '【完成】本次登录成功'
        } else {
            Write-Host ('【完成】本次登录失败（退出码 {0}，详见 logs\ 目录）' -f $code)
        }
        exit $code
    }

    'status' { Show-Status }
}
exit 0
