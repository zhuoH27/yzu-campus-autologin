# =============================================================
# setup_credential.ps1 —— 凭据一次性配置：写入 Windows 凭据管理器（OS 加密保管库）
# - 不在任何脚本/配置/日志中保存明文密码
# - 用法（命令行）：powershell -NoProfile -ExecutionPolicy Bypass -File setup_credential.ps1
#   然后按提示输入学号/用户名与密码（密码输入为掩码显示）
# - 或者：powershell ... -File setup_credential.ps1 -Username <你的学号>
#   （仅用户名作为参数，密码仍按提示输入）
# - 自动化通道：环境变量 CAMPUS_SETUP_PW 传密码（用完即清空，不落盘）
# 目标名默认读 config.json 的 credTarget（可分用户/多账号共存）
# =============================================================
param(
    [string]$Username,
    [string]$CredTarget = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'campus_config.ps1')

if (-not $CredTarget) { $CredTarget = (Get-CampusConfig).credTarget }

if (-not $Username) {
    $Username = Read-Host '校园网用户名/学号'
}
if ($env:CAMPUS_SETUP_PW) {
    # 自动化通道：密码经环境变量传入（不写入文件/命令行）
    $password = $env:CAMPUS_SETUP_PW
    $env:CAMPUS_SETUP_PW = $null
} else {
    $secure = Read-Host '校园网密码（输入不回显）' -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToGlobalAllocUnicode($secure)
    try {
        $password = [Runtime.InteropServices.Marshal]::PtrToStringUni($ptr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeGlobalAllocUnicode($ptr)
    }
}
if (-not $Username -or -not $password) { Write-Host '用户名或密码为空，未写入。'; exit 1 }

Set-StoredCredential -target $CredTarget -username $Username -password $password
$password = $null
Reset-LoginGuard   # 新凭据保存成功：清空登录护栏（密码纠错后自动恢复自动登录）

Write-Host "已写入 Windows 凭据管理器：目标=$CredTarget 用户=$Username"
Write-Host '提示：密码仅保存在系统凭据库（按你的 Windows 账户加密），未写入任何项目文件。'
