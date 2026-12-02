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

$sig = @'
using System;
using System.Runtime.InteropServices;
public class CredWriteNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct CREDENTIAL {
        public int Flags; public int Type; public string TargetName; public string Comment;
        public long LastWritten; public int CredentialBlobSize; public IntPtr CredentialBlob;
        public int Persist; public int AttributeCount; public IntPtr Attributes;
        public string TargetAlias; public string UserName;
    }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredWrite(CREDENTIAL userCredential, int flags);
}
'@
Add-Type -TypeDefinition $sig | Out-Null

$blob = [Text.Encoding]::Unicode.GetBytes($password)
$blobPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal($blob.Length)
[Runtime.InteropServices.Marshal]::Copy($blob, 0, $blobPtr, $blob.Length)
try {
    $cred = New-Object CredWriteNative+CREDENTIAL
    $cred.Type = 1              # CRED_TYPE_GENERIC
    $cred.TargetName = $CredTarget
    $cred.UserName = $Username
    $cred.CredentialBlob = $blobPtr
    $cred.CredentialBlobSize = $blob.Length
    $cred.Persist = 2           # CRED_PERSIST_LOCAL_MACHINE（本机当前用户）
    if (-not [CredWriteNative]::CredWrite($cred, 0)) {
        $err = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
        throw "CredWrite 失败，Win32 错误码 $err"
    }
} finally {
    [Runtime.InteropServices.Marshal]::FreeHGlobal($blobPtr)
    $password = $null
}

Write-Host "已写入 Windows 凭据管理器：目标=$CredTarget 用户=$Username"
Write-Host '提示：密码仅保存在系统凭据库（按你的 Windows 账户加密），未写入任何项目文件。'
