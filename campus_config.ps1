# =============================================================
# campus_config.ps1 —— config.json（非机密配置）读写，供各脚本 dot-source 共用
# 配置文件与本文件同目录。账号密码不放这里（Windows 凭据管理器，见 setup_credential.ps1）
# 用法：. "$PSScriptRoot\campus_config.ps1" ；Get-CampusConfig / Save-CampusConfig
# =============================================================
$script:CampusRoot = Split-Path -Parent $PSCommandPath

function Get-CampusConfig {
    $cfg = [ordered]@{
        portalUrl       = ''                       # 认证入口链接（必填，自己浏览器里复制）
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
