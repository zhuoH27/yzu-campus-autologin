# =============================================================
# campus_tool.ps1 —— 一键工具（由双击 .cmd 调用，也可命令行直接用）
#   -Action setup         配置界面：学号 / 密码 / 运营商，其余选项折叠"高级配置"；
#                         确定后保存并自动运行（登录一次 + 注册计划任务）
#   -Action run           一键运行：先打开配置界面（学号/密码/运营商手动填）-> 自动运行
#   -Action toggle-run    运行开关：整套后台自动登录的启用/暂停（含查看状态）
#   -Action toggle-autostart  开机自启开关：登录 Windows 后是否立即自动登录一次
#   -Action status        仅显示当前状态（配置/凭据/任务/开关/上次结果/下次运行）
#   -Action services      查询校园网可选服务名（需已配置并联网）
#   -Action cred          仅重新设置学号/密码（控制台输入，写入 Windows 凭据管理器）
#   -Action uninstall     一键卸载：删计划任务/凭据/配置日志（先确认），目录由 一键卸载.cmd 自删
#   -NoGui                不弹图形界面，走原控制台向导（自动化/排障用）
# 命令行示例：powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action status
# =============================================================
param(
    [ValidateSet('setup', 'run', 'toggle-run', 'toggle-autostart', 'status', 'services', 'cred', 'uninstall')]
    [string]$Action = 'run',
    [switch]$NoGui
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
    $guard = Get-LoginGuard
    if ($guard.paused) {
        Write-Host ('登录护栏   : 已暂停自动登录——{0}（{1}）' -f $guard.reason, $guard.lastAt)
        Write-Host '             补救：双击 设置.cmd 重新输入正确密码，保存后自动恢复'
    } elseif ([int]$guard.failures -gt 0) {
        Write-Host ('登录护栏   : 已累计 {0} 次登录被拒绝（连续 {1} 次将自动暂停自动登录）' -f $guard.failures, $script:LoginGuardMax)
    }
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

# 运营商服务预设：控制台向导（-NoGui）按键选择用，免手动输入（预设外的服务名可直接改 config.json）
# GUI 下拉列表的预设见 campus_gui.ps1（两处保持一致）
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
    # 控制台向导（-NoGui 用）：默认配置走 campus_gui.ps1 图形界面
    $cfg = Get-CampusConfig
    Write-Host '======== 配置向导（控制台）========'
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

function Invoke-RunAfterConfig {
    # 配置确定后的"自动运行"：立即登录一次 -> 确保计划任务已注册 -> 显示状态
    $cfg = Get-CampusConfig
    $code = Invoke-Script 'campus_login.ps1'
    if ($code -eq 2 -and -not (Get-StoredCredential -target $cfg.credTarget)) {
        Write-Host ''
        Write-Host '【提示】凭据缺失，请在下方设置学号密码（密码输入不回显）...'
        $setup = Invoke-Script 'setup_credential.ps1'
        if ($setup -ne 0) { Write-Host '【失败】凭据设置未完成'; exit 2 }
        $code = Invoke-Script 'campus_login.ps1'
    }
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
    } elseif ($code -eq 4) {
        Write-Host '【完成】登录被拒绝：账号或密码错误（或验证码/锁定）。请双击 设置.cmd 重新输入正确密码；连续 3 次被拒绝会自动暂停自动登录以保护账号。'
    } elseif ($code -eq 5) {
        Write-Host '【完成】自动登录处于护栏暂停状态（此前连续多次登录被拒绝）。请双击 设置.cmd 重新输入正确密码，保存后自动恢复。'
    } else {
        Write-Host ('【完成】本次登录失败（退出码 {0}，详见 logs\ 目录）' -f $code)
    }
    exit $code
}

function Invoke-GuiSetup {
    # 可视化配置界面（campus_gui.ps1）：0=已保存 2=用户取消
    return (Invoke-Script 'campus_gui.ps1')
}

function Invoke-Uninstall {
    # 一键卸载：删计划任务 + 凭据 + config.json/logs（先确认再动手）
    $cfg = Get-CampusConfig
    Write-Host '======== 一键卸载 ========'
    Write-Host '将执行以下清理（不可恢复）：'
    Write-Host ("  1. 删除计划任务   : {0}" -f $cfg.taskName)
    Write-Host ("  2. 删除凭据管理器 : {0}（含学号/密码）" -f $cfg.credTarget)
    Write-Host '  3. 删除配置与日志 : config.json、logs\'
    Write-Host ("  4. 删除程序目录   : {0}" -f $Root)
    Write-Host ''
    $a = (Read-Host '确认卸载？输入 y 确认（其它任意键取消）').Trim().ToLower()
    if ($a -ne 'y') { Write-Host '已取消卸载，未做任何更改。'; exit 2 }
    Write-Host ''

    if (Get-TaskInfo $cfg.taskName) {
        Unregister-ScheduledTask -TaskName $cfg.taskName -Confirm:$false -ErrorAction SilentlyContinue
        Write-Host ('[已删除] 计划任务 {0}' -f $cfg.taskName)
    } else {
        Write-Host ('[跳过] 计划任务 {0} 不存在' -f $cfg.taskName)
    }
    if (Get-StoredCredential -target $cfg.credTarget) {
        [void](Remove-StoredCredential -target $cfg.credTarget)
        Write-Host ('[已删除] 凭据 {0}' -f $cfg.credTarget)
    } else {
        Write-Host ('[跳过] 凭据 {0} 不存在' -f $cfg.credTarget)
    }
    $p = Join-Path $Root 'config.json'
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; Write-Host '[已删除] config.json' }
    $logDir = Join-Path $Root 'logs'
    if (Test-Path -LiteralPath $logDir) { Remove-Item -LiteralPath $logDir -Recurse -Force; Write-Host '[已删除] logs\' }

    # 目录删除交给 一键卸载.cmd（纯 cmd 延迟自删）；不在此隐藏启动 PowerShell，
    # 避免安全软件"隐藏执行 PowerShell"拦截（实测会被拦）
    Write-Host ''
    Write-Host '【卸载完成】双击 一键卸载.cmd 卸载时本目录会自动删除；直接命令行运行请手动删除：'
    Write-Host "  $Root"
    exit 0
}

switch ($Action) {
    'setup' {
        if ($NoGui) { Invoke-Setup; break }   # 控制台向导（原有行为，不含自动运行）
        $code = Invoke-GuiSetup
        if ($code -eq 2) { Write-Host '已取消，未做任何更改。'; exit 0 }
        if ($code -ne 0) { exit $code }
        Write-Host ''
        Write-Host '【自动运行】配置已保存，立即登录并注册计划任务...'
        Invoke-RunAfterConfig
    }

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
        if ($NoGui) {
            # 控制台路径：缺啥补啥（配置缺失进向导，凭据缺失由 Invoke-RunAfterConfig 补）
            $cfg = Get-CampusConfig
            if (-not (Test-Path -LiteralPath (Join-Path $Root 'config.json')) -or -not (Test-CampusConfig $cfg)) {
                Write-Host '【首次使用】先完成基础配置...'
                Invoke-Setup
            }
        } else {
            # 可视化界面：直接填 学号/密码/运营商（其余在"高级配置"），确定后自动运行
            $code = Invoke-GuiSetup
            if ($code -eq 2) { Write-Host '已取消，未做任何更改。'; exit 0 }
            if ($code -ne 0) { exit $code }
            Write-Host ''
            Write-Host '【自动运行】立即登录并确保计划任务已注册...'
        }
        Invoke-RunAfterConfig
    }

    'status' { Show-Status }

    'uninstall' { Invoke-Uninstall }
}
exit 0
