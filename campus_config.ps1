# =============================================================
# campus_config.ps1 —— config.json（非机密配置）读写，供各脚本 dot-source 共用
# 配置文件与本文件同目录。账号密码不放这里（Windows 凭据管理器，见 setup_credential.ps1）
# 用法：. "$PSScriptRoot\campus_config.ps1" ；Get-CampusConfig / Save-CampusConfig
# =============================================================
$script:CampusRoot = Split-Path -Parent $PSCommandPath

# 内置默认认证入口链接（统一身份认证平台，开箱即用；可在"高级配置"里换成自己的链接）
$script:DefaultPortalUrl = 'https://sso.yzu.edu.cn/login?service=http:%2F%2F10.245.2.19%2Feportal%2Findex.jsp%3Fwlanuserip%3De6518947639c5a7a6b4fcdb36f068033%26wlanacname%3D204fb75956663440122090a1411978d6%26ssid%3D%26nasip%3D7802d685e7e828a8f5db72f202a782be%26mac%3Df57bd6347e90e2236f13c300b4dbf1fa%26t%3Dwireless-v2%26url%3D19c83d46fc7990531826ce6940793da7847c128c2f6e78a06c2b9d0f7f2778add7b327c33d0d23b1'

function Get-CampusConfig {
    $cfg = [ordered]@{
        portalUrl       = $script:DefaultPortalUrl         # 认证入口链接（内置默认，可在高级配置改）
        serviceName     = '电信互联网服务'          # 校园网服务选项（可用 查询服务选项.cmd 查看可选值）
        intervalMinutes = 30                       # 自动登录间隔（分钟）
        autostart       = $true                    # 开机/登录后立即自动登录一次
        credTarget      = 'CampusNetworkAutoLogin/YZU'  # 凭据管理器目标名
        taskName        = 'CampusNetAutoLogin'     # 计划任务名（避免与他人/多副本冲突可改）
    }
    $p = Join-Path $script:CampusRoot 'config.json'
    if (Test-Path -LiteralPath $p) {
        try {
            $j = [IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false)) | ConvertFrom-Json
            foreach ($k in @($cfg.Keys)) {
                if ($k -eq 'autostart') { continue }   # 布尔单独处理，避免被当成字符串
                $v = $j.$k
                if ($null -ne $v -and "$v" -ne '') { $cfg[$k] = "$v" }
            }
            if ($null -ne $j.autostart) { $cfg.autostart = [System.Convert]::ToBoolean($j.autostart) }
        } catch {
            Write-Host ("【警告】config.json 解析失败，将使用默认值：{0}" -f $_.Exception.Message)
        }
    }
    $n = 0
    if ([int]::TryParse("$($cfg.intervalMinutes)", [ref]$n) -and $n -ge 1 -and $n -le 1440) { $cfg.intervalMinutes = $n }
    else { $cfg.intervalMinutes = 30 }
    return $cfg
}

function Save-CampusConfig([System.Collections.IDictionary]$cfg) {
    $p = Join-Path $script:CampusRoot 'config.json'
    $out = [ordered]@{
        portalUrl       = "$($cfg.portalUrl)".Trim()
        serviceName     = "$($cfg.serviceName)".Trim()
        intervalMinutes = [int]$cfg.intervalMinutes
        autostart       = [bool]$cfg.autostart
        credTarget      = "$($cfg.credTarget)".Trim()
        taskName        = "$($cfg.taskName)".Trim()
    }
    # UTF-8 无 BOM 写盘（node / PS 双端一致读取）
    [IO.File]::WriteAllText($p, ($out | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
    return $p
}

function Test-CampusConfig([System.Collections.IDictionary]$cfg) {
    # 入口链接必须是完整 CAS 登录链接（含 service=），否则视为未配置
    return ("$($cfg.portalUrl)" -match '^https?://.+\?.*service=')
}

# ---------- 登录护栏（密码错误容错）：状态存 logs\login_guard.json ----------
# 凭据被拒绝（账号/密码错误、验证码、锁定）连续达上限后暂停自动登录，
# 避免反复尝试触发账号风控；重新保存凭据或登录成功即自动恢复。
$script:LoginGuardMax = 3

function Get-LoginGuardPath { Join-Path $script:CampusRoot 'logs\login_guard.json' }

function Get-LoginGuard {
    $g = @{ failures = 0; paused = $false; reason = ''; lastAt = ''; lastError = '' }
    $p = Get-LoginGuardPath
    if (Test-Path -LiteralPath $p) {
        try {
            $j = [IO.File]::ReadAllText($p, [Text.UTF8Encoding]::new($false)) | ConvertFrom-Json
            if ($null -ne $j.failures) { $g.failures = [int]$j.failures }
            if ($null -ne $j.paused) { $g.paused = [bool]$j.paused }
            $g.reason = "$($j.reason)"; $g.lastAt = "$($j.lastAt)"; $g.lastError = "$($j.lastError)"
        } catch { }   # 状态损坏按无状态处理
    }
    return $g
}

function Save-LoginGuard([System.Collections.IDictionary]$guard) {
    $p = Get-LoginGuardPath
    $dir = Split-Path -Parent $p
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $out = [ordered]@{
        failures  = [int]$guard.failures
        paused    = [bool]$guard.paused
        reason    = "$($guard.reason)"
        lastAt    = "$($guard.lastAt)"
        lastError = "$($guard.lastError)"
    }
    [IO.File]::WriteAllText($p, ($out | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
}

function Reset-LoginGuard {
    $p = Get-LoginGuardPath
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}

# ---------- Windows 凭据管理器读取（CredRead P/Invoke），写入见 setup_credential.ps1 ----------
function Get-StoredCredential([string]$target) {
    $sig = @'
using System;
using System.Runtime.InteropServices;
public class CredNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct CREDENTIAL {
        public int Flags; public int Type; public string TargetName; public string Comment;
        public long LastWritten; public int CredentialBlobSize; public IntPtr CredentialBlob;
        public int Persist; public int AttributeCount; public IntPtr Attributes;
        public string TargetAlias; public string UserName;
    }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredRead(string target, int type, int flags, out IntPtr credPtr);
    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern void CredFree(IntPtr buffer);
}
'@
    Add-Type -TypeDefinition $sig -ErrorAction SilentlyContinue | Out-Null
    $ptr = [IntPtr]::Zero
    if (-not [CredNative]::CredRead($target, 1, 0, [ref]$ptr)) { return $null }
    try {
        $cred = [Runtime.InteropServices.Marshal]::PtrToStructure($ptr, [type][CredNative+CREDENTIAL])
        $blob = New-Object byte[] $cred.CredentialBlobSize
        [Runtime.InteropServices.Marshal]::Copy($cred.CredentialBlob, $blob, 0, $cred.CredentialBlobSize)
        $password = [Text.Encoding]::Unicode.GetString($blob)
        return @{ UserName = $cred.UserName; Password = $password }
    } finally { [CredNative]::CredFree($ptr) }
}

# ---------- Windows 凭据管理器写入/删除（与读取同一保管库） ----------
function Set-StoredCredential([string]$target, [string]$username, [string]$password) {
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
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredDelete(string target, int type, int flags);
}
'@
    Add-Type -TypeDefinition $sig -ErrorAction SilentlyContinue | Out-Null
    $blob = [Text.Encoding]::Unicode.GetBytes($password)
    $blobPtr = [Runtime.InteropServices.Marshal]::AllocHGlobal($blob.Length)
    [Runtime.InteropServices.Marshal]::Copy($blob, 0, $blobPtr, $blob.Length)
    try {
        $cred = New-Object CredWriteNative+CREDENTIAL
        $cred.Type = 1              # CRED_TYPE_GENERIC
        $cred.TargetName = $target
        $cred.UserName = $username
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
}

function Remove-StoredCredential([string]$target) {
    $sig = @'
using System;
using System.Runtime.InteropServices;
public class CredDeleteNative {
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool CredDelete(string target, int type, int flags);
}
'@
    Add-Type -TypeDefinition $sig -ErrorAction SilentlyContinue | Out-Null
    return [CredDeleteNative]::CredDelete($target, 1, 0)
}
