# 校园网自动登录（后台静默 · 每 30 分钟保活）

扬州大学（YZU）校园网半小时自动认证工具：每 30 分钟自动完成一次 CAS 登录并选择
运营商服务，全程后台运行，不弹窗、不占用键盘鼠标。支持自定义学号/密码、服务选项、
运行开关、开机自启开关。

> 为什么需要它：校园网在线会话会过期，过期就断网。这个工具在后台默默续期。

## 功能一览

| 双击即可 | 作用 |
| --- | --- |
| **`一键运行.cmd`** | **缺啥补啥**（首次引导配置）→ 立即登录一次 → 注册计划任务 → 显示状态 |
| **`设置.cmd`** | **配置向导**：认证入口链接 / 服务选项（按键选择）/ 间隔 / 学号密码（随时可改） |
| **`开关自动登录.cmd`** | **运行开关**：后台自动登录的开启/暂停（含运行状态） |
| **`开关开机自启.cmd`** | **开机自启开关**：登录 Windows 后是否立即自动登录一次 |
| **`查看状态.cmd`** | 只读查看运行状态（配置/凭据/开关/上次结果/下次运行） |
| **`查询服务选项.cmd`** | 查询校园网可选服务名（如"电信互联网服务"） |

## 环境要求

- Windows 10/11
- [Node.js](https://nodejs.org) ≥ 18.14（认证 HTTP 流程由 node 执行，原因见文末）
- 校园网环境（能打开 `sso.yzu.edu.cn` 认证页）

## 快速开始

1. **下载**本仓库（Code → Download ZIP）并解压到任意目录（建议路径不含特殊符号）；
2. **双击 `一键运行.cmd`**：首次会进入配置向导，按提示完成 4 项配置：

   | 配置项 | 哪里找 |
   | --- | --- |
   | **认证入口链接** | 连上校园网后，浏览器随便打开一个网页会自动跳转到认证页，**把地址栏整条链接复制下来**（形如 `https://sso.yzu.edu.cn/login?service=...`）。链接里的 `wlanuserip/mac` 等是你自己的网络参数，**请勿发给他人** |
   | **服务选项** | **按键选择**运营商服务（`学校互联网服务` / `联通互联网服务` / `移动互联网服务` / `电信互联网服务` / `校内免费服务`），无需手动输入；回车保持当前值 |
   | **间隔分钟数** | 默认 30（半小时），可改 |
   | **学号 / 密码** | 你的校园网账号；密码输入不回显，**只写入 Windows 凭据管理器**，不进任何文件/日志 |

3. 完成后自动注册计划任务：之后每 30 分钟后台静默登录，登录 Windows 后也立即跑一次。

**换学号 / 换密码 / 改服务选项**：随时双击 `设置.cmd`。

**暂停 / 恢复**：双击 `开关自动登录.cmd`（暂停后不会有任何自动登录，随时可恢复）。

**彻底卸载**：双击 `开关自动登录.cmd` 暂停 → 命令行执行 `register_task.ps1 -Remove`
删除计划任务 → 在"控制面板 → 凭据管理器 → Windows 凭据"里删除 `CampusNetworkAutoLogin/YZU`
条目 → 删除本目录。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `campus_tool.ps1` | 一键工具（setup/run/toggle-run/toggle-autostart/status/services/cred） |
| `campus_login.ps1` | 单次认证入口壳：读配置 + 凭据管理器 → 交给 node → 记日志/退出码 |
| `campus_login_node.js` | HTTP 执行体：CAS 登录、选服务、状态复核全流程（Node.js ≥ 18.14） |
| `campus_config.ps1` | config.json 读写 + 凭据读取（各脚本共用） |
| `setup_credential.ps1` | 学号/密码写入 **Windows 凭据管理器**（掩码输入） |
| `register_task.ps1` | 注册/移除 Windows 计划任务（每 N 分钟 + 可选登录时触发） |
| `run_hidden.vbs` | 计划任务的无窗口启动器（运行全程不闪窗） |
| `config.example.json` | 配置模板；实际配置存本目录 `config.json`（已 .gitignore，不上传） |
| `logs/` | 运行日志（按天一个文件，只记状态，不含密码） |

## 配置项（config.json）

| 键 | 默认 | 说明 |
| --- | --- | --- |
| `portalUrl` | *(必填)* | 认证入口链接（见"快速开始"） |
| `serviceName` | `电信互联网服务` | 校园网服务选项（预设五选一，配置向导按键选择） |
| `intervalMinutes` | `30` | 自动登录间隔（分钟） |
| `autostart` | `true` | 登录 Windows 后是否立即自动登录一次 |
| `credTarget` | `CampusNetworkAutoLogin/YZU` | 凭据管理器目标名（多账号并存可改） |
| `taskName` | `CampusNetAutoLogin` | 计划任务名（多副本并存可改） |

命令行用法（等价于各 .cmd）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action status
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action toggle-run
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action toggle-autostart
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action services

# 手动跑一次 / 查看任务 / 手动触发 / 删任务 / 看日志
powershell -NoProfile -ExecutionPolicy Bypass -File campus_login.ps1
schtasks /query /tn CampusNetAutoLogin /v /fo list
schtasks /run /tn CampusNetAutoLogin
powershell -NoProfile -ExecutionPolicy Bypass -File register_task.ps1 -Remove
Get-Content logs\campus_login_$(Get-Date -Format yyyyMMdd).log -Tail 20
```

退出码：`0` 成功；`1` 认证失败；`2` 凭据/配置缺失；`3` node 不可用。

## 工作原理（简述）

1. 打开 CAS 登录页，取当次的加密密钥（`login-croypto`）与流程令牌（`login-page-flowkey`）；
2. 提交登录表单（密码 AES-ECB 加密，仅密文出网）；
3. 跟随跳转到 eportal 建立校园网会话；
4. 若落地为"选择服务"页，自动调用 `loginOfCas` 选择目标服务；若已自动选择则跳过；
5. 复核在线状态（`getOnlineUserInfo` 轮询），写日志、做一次外网连通性抽检。

> **为什么 HTTP 走 Node**：`sso.yzu.edu.cn` 的 CAS POST 对 TLS 客户端栈敏感，实测
> 仅 Node(OpenSSL) 的 TLS 栈能拿到 302，.NET(Schannel)/curl/Python 一律被重渲染
> 登录页（200）——请求字节完全一致也一样。故认证流程固定经 node 执行，
> PowerShell 只做凭据与调度。

## 常见问题

- **日志提示"未找到凭据"**：双击 `设置.cmd` 设置学号密码。
- **日志提示"未找到 node.exe"**：安装 Node.js（https://nodejs.org），装完重开 `一键运行.cmd`。
- **提示"CAS 登录未跳转"并要求验证码**：可能触发了风控，用浏览器手动登录一次后再试。
- **登录后提示 WRONG-SERVICE（服务不符）**：自动选择的服务与你配置的不一致；若你能接受
  当前服务则忽略，否则双击 `查询服务选项.cmd` 核对服务名后回 `设置.cmd` 重新选择（预设五项
  之外的服务名可直接编辑 `config.json` 的 `serviceName`）。
- **只想临时手动登录**：浏览器打开认证入口按平时操作即可，与本脚本互不影响。

## 安全说明

- 学号/密码仅保存在 **Windows 凭据管理器**（按你的 Windows 账户加密），不写入任何
  项目文件、配置或日志；密码出网前经 AES 加密（与网页前端一致）。
- `config.json` 含你自己的认证入口链接（内含网络参数），已加入 `.gitignore`，不会上传。
- 本工具只做登录保活，不收集、不上传任何额外数据。

## License

[MIT](LICENSE)
