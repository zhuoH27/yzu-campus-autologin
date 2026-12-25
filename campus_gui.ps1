# =============================================================
# campus_gui.ps1 —— 可视化配置界面（WinForms）
# 打开即见：学号 / 密码 / 运营商；其余选项（认证入口链接、间隔、开机自启、
# 凭据目标名、计划任务名）默认折叠在"高级配置"里。点"确定并开始"保存配置
# （密码只写 Windows 凭据管理器），由调用方（campus_tool.ps1）接着自动运行。
# 用法：powershell -NoProfile -ExecutionPolicy Bypass -File campus_gui.ps1
# 退出码：0 已保存；2 用户取消；1 输入有误/异常
# =============================================================
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'campus_config.ps1')

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$cfg = Get-CampusConfig
$cred = Get-StoredCredential -target $cfg.credTarget

# 运营商服务预设（与 campus_tool.ps1 保持一致；预设外的服务名可直接输入）
$servicePresets = @('学校互联网服务', '联通互联网服务', '移动互联网服务', '电信互联网服务', '校内免费服务')

$font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)

$form = New-Object System.Windows.Forms.Form
$form.Text = '校园网自动登录 · 配置'
$form.Font = $font
$form.AutoScaleMode = 'Font'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(440, 250)

# ---------- 基础三项 ----------
$lblHead = New-Object System.Windows.Forms.Label
$lblHead.Text = '填入学号、密码、运营商，点"确定并开始"即可自动运行'
$lblHead.ForeColor = [System.Drawing.Color]::Gray
$lblHead.SetBounds(16, 12, 410, 18)

$lblUser = New-Object System.Windows.Forms.Label
$lblUser.Text = '学号'
$lblUser.SetBounds(16, 42, 78, 23)
$lblUser.TextAlign = 'MiddleLeft'

$txtUser = New-Object System.Windows.Forms.TextBox
$txtUser.SetBounds(100, 39, 324, 23)
# 学号不从凭据管理器预填/回显，避免界面上暴露个人信息（密码同理，从不回显）

$lblPass = New-Object System.Windows.Forms.Label
$lblPass.Text = '密码'
$lblPass.SetBounds(16, 75, 78, 23)
$lblPass.TextAlign = 'MiddleLeft'

$txtPass = New-Object System.Windows.Forms.TextBox
$txtPass.UseSystemPasswordChar = $true
$txtPass.SetBounds(100, 72, 272, 23)

# 密码可见性开关（小按钮）：点一下明文检查输入是否正确，再点一下恢复掩码
$btnEye = New-Object System.Windows.Forms.Button
$btnEye.Text = '显示'
$btnEye.SetBounds(376, 72, 48, 23)
$tipEye = New-Object System.Windows.Forms.ToolTip
$tipEye.SetToolTip($btnEye, '显示/隐藏密码（便于检查输入是否正确）')

$lblHint = New-Object System.Windows.Forms.Label
$lblHint.Text = if ($cred) { '留空则保留已保存的密码' } else { '首次使用，请填写密码（仅存 Windows 凭据管理器）' }
$lblHint.ForeColor = [System.Drawing.Color]::Gray
$lblHint.SetBounds(100, 100, 324, 18)

$lblSvc = New-Object System.Windows.Forms.Label
$lblSvc.Text = '运营商'
$lblSvc.SetBounds(16, 128, 78, 23)
$lblSvc.TextAlign = 'MiddleLeft'

$cboService = New-Object System.Windows.Forms.ComboBox
$cboService.SetBounds(100, 125, 324, 23)
$cboService.DropDownStyle = 'DropDown'
foreach ($s in $servicePresets) { [void]$cboService.Items.Add($s) }
$cboService.Text = "$($cfg.serviceName)"

# ---------- 高级配置（默认折叠） ----------
$btnAdv = New-Object System.Windows.Forms.Button
$btnAdv.Text = '高级配置 ▸'
$btnAdv.SetBounds(16, 163, 130, 28)

$pnlAdv = New-Object System.Windows.Forms.Panel
$pnlAdv.SetBounds(12, 204, 416, 232)
$pnlAdv.Visible = $false

$lblPortal = New-Object System.Windows.Forms.Label
$lblPortal.Text = '认证入口链接'
$lblPortal.SetBounds(8, 10, 120, 20)

$txtPortal = New-Object System.Windows.Forms.TextBox
$txtPortal.SetBounds(8, 33, 400, 23)
$txtPortal.Text = "$($cfg.portalUrl)"

$btnReset = New-Object System.Windows.Forms.Button
$btnReset.Text = '恢复内置默认'
$btnReset.SetBounds(276, 62, 132, 26)

$lblInterval = New-Object System.Windows.Forms.Label
$lblInterval.Text = '间隔（分钟）'
$lblInterval.SetBounds(8, 98, 100, 20)

$numInterval = New-Object System.Windows.Forms.NumericUpDown
$numInterval.SetBounds(112, 95, 90, 23)
$numInterval.Minimum = 1
$numInterval.Maximum = 1440
$numInterval.Value = [Math]::Min([Math]::Max([int]$cfg.intervalMinutes, 1), 1440)

$chkAutostart = New-Object System.Windows.Forms.CheckBox
$chkAutostart.Text = '开机自启（登录 Windows 后立即自动登录一次）'
$chkAutostart.SetBounds(8, 127, 400, 24)
$chkAutostart.Checked = [bool]$cfg.autostart

$lblCred = New-Object System.Windows.Forms.Label
$lblCred.Text = '凭据目标名'
$lblCred.SetBounds(8, 161, 100, 20)

$txtCredTarget = New-Object System.Windows.Forms.TextBox
$txtCredTarget.SetBounds(112, 158, 296, 23)
$txtCredTarget.Text = "$($cfg.credTarget)"

$lblTask = New-Object System.Windows.Forms.Label
$lblTask.Text = '计划任务名'
$lblTask.SetBounds(8, 194, 100, 20)

$txtTask = New-Object System.Windows.Forms.TextBox
$txtTask.SetBounds(112, 191, 296, 23)
$txtTask.Text = "$($cfg.taskName)"

$pnlAdv.Controls.AddRange(@($lblPortal, $txtPortal, $btnReset, $lblInterval, $numInterval, $chkAutostart, $lblCred, $txtCredTarget, $lblTask, $txtTask))

# ---------- 底部按钮 ----------
$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = '取消'
$btnCancel.SetBounds(216, 202, 88, 32)
$btnCancel.DialogResult = 'Cancel'

$btnOK = New-Object System.Windows.Forms.Button
$btnOK.Text = '确定并开始'
$btnOK.SetBounds(316, 202, 108, 32)

$form.Controls.AddRange(@($lblHead, $lblUser, $txtUser, $lblPass, $txtPass, $btnEye, $lblHint, $lblSvc, $cboService, $btnAdv, $pnlAdv, $btnCancel, $btnOK))
$form.AcceptButton = $btnOK
$form.CancelButton = $btnCancel

# 密码显示/隐藏切换
$btnEye.Add_Click({
    $txtPass.UseSystemPasswordChar = -not $txtPass.UseSystemPasswordChar
    $btnEye.Text = if ($txtPass.UseSystemPasswordChar) { '显示' } else { '隐藏' }
    $txtPass.Focus()
})

# 折叠/展开高级配置
$btnAdv.Add_Click({
    $show = -not $pnlAdv.Visible
    $pnlAdv.Visible = $show
    $form.ClientSize = New-Object System.Drawing.Size(440, $(if ($show) { 496 } else { 250 }))
    $btnOK.Top = $(if ($show) { 448 } else { 202 })
    $btnCancel.Top = $btnOK.Top
    $btnAdv.Text = $(if ($show) { '高级配置 ▾' } else { '高级配置 ▸' })
})

$btnReset.Add_Click({ $txtPortal.Text = $script:DefaultPortalUrl })

# 确定：校验 -> 存凭据 -> 存配置 -> 交给调用方自动运行
$btnOK.Add_Click({
    $user = $txtUser.Text.Trim()
    $svc = $cboService.Text.Trim()
    $portal = $txtPortal.Text.Trim()
    $credTarget = $txtCredTarget.Text.Trim()
    $err = $null
    if (-not $user) { $err = '请填写学号。' }
    elseif (-not $svc) { $err = '请填写运营商（可从下拉列表选择）。' }
    elseif ($portal -notmatch '^https?://.+\?.*service=') { $err = '认证入口链接无效：需为完整 CAS 登录链接（形如 https://sso.yzu.edu.cn/login?service=...）。' }
    elseif (-not $credTarget) { $err = '凭据目标名不能为空。' }
    elseif (-not $txtTask.Text.Trim()) { $err = '计划任务名不能为空。' }
    else {
        # 密码留空仅在"目标名下已有同名学号凭据"时允许（保留原密码）
        $existing = Get-StoredCredential -target $credTarget
        if (-not $txtPass.Text -and (-not $existing -or $existing.UserName -ne $user)) {
            $err = '请填写密码（首次使用或更换学号/凭据目标名时必须填写）。'
        }
    }
    if ($err) {
        [void][System.Windows.Forms.MessageBox]::Show($form, $err, '请检查输入', 'OK', 'Warning')
        return
    }
    try {
        if ($txtPass.Text) {
            Set-StoredCredential -target $credTarget -username $user -password $txtPass.Text
        }
        $cfg.portalUrl = $portal
        $cfg.serviceName = $svc
        $cfg.intervalMinutes = [int]$numInterval.Value
        $cfg.autostart = $chkAutostart.Checked
        $cfg.credTarget = $credTarget
        $cfg.taskName = $txtTask.Text.Trim()
        [void](Save-CampusConfig $cfg)
        Reset-LoginGuard   # 配置确认（含可能的新密码）：清空登录护栏，自动恢复自动登录
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($form, "保存失败：$($_.Exception.Message)", '错误', 'OK', 'Error')
        return
    }
    $txtPass.Text = ''
    $form.DialogResult = 'OK'
    $form.Close()
})

try {
    $result = $form.ShowDialog()
} catch {
    [void][System.Windows.Forms.MessageBox]::Show("界面启动失败：$($_.Exception.Message)", '错误', 'OK', 'Error')
    exit 1
}
$form.Dispose()

if ($result -eq 'OK') {
    Write-Host '【配置已保存】学号/密码已写入 Windows 凭据管理器，其余配置已写入 config.json'
    exit 0
}
Write-Host '【已取消】未做任何更改'
exit 2
