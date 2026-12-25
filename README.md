# 校园网自动登录（后台静默 · 每 30 分钟保活）

扬州大学（YZU）校园网半小时自动认证工具：每 30 分钟自动完成一次 CAS 登录并选择
运营商服务，全程后台运行，不弹窗、不占用键盘鼠标。双击打开即见**可视化配置界面**：
填学号、密码、选运营商，点"确定并开始"就自动跑起来；认证入口链接已**内置默认值**，
其余选项默认折叠在"高级配置"里。

> 为什么需要它：校园网在线会话会过期，过期就断网。这个工具在后台默默续期。

## 功能一览

| 双击即可 | 作用 |
| --- | --- |
| **`一键运行.cmd`** | **可视化配置界面**：填学号/密码/运营商 → 确定后立即登录一次 → 注册计划任务 → 显示状态 |
| **`设置.cmd`** | 同上（随时重开配置界面换学号/密码/运营商；认证入口链接/间隔/自启等在"高级配置"里） |
| **`开关自动登录.cmd`** | **运行开关**：后台自动登录的开启/暂停（含运行状态） |
| **`开关开机自启.cmd`** | **开机自启开关**：登录 Windows 后是否立即自动登录一次 |
| **`查看状态.cmd`** | 只读查看运行状态（配置/凭据/开关/上次结果/下次运行） |
| **`查询服务选项.cmd`** | 查询校园网可选服务名（如"电信互联网服务"） |
| **`一键卸载.cmd`** | **一键卸载**（先确认再动手）：删计划任务 + 凭据 + 配置日志，并自动删除本目录 |

## 环境要求

- Windows 10/11
- [Node.js](https://nodejs.org) ≥ 18.14（认证 HTTP 流程由 node 执行，原因见文末）
- 校园网环境（能打开 `sso.yzu.edu.cn` 认证页）

## 快速开始

1. **下载**本仓库（Code → Download ZIP）并解压到任意目录（建议路径不含特殊符号）；
2. **双击 `一键运行.cmd`**：弹出可视化配置界面，只填三项即可——

   | 填什么 | 说明 |
   | --- | --- |
   | **学号 / 密码** | 你的校园网账号；密码默认掩码显示，点旁边**"显示"**按钮可切换明文、检查输入是否正确；**只写入 Windows 凭据管理器**，不进任何文件/日志 |
   | **运营商** | 下拉选择（`学校互联网服务` / `联通互联网服务` / `移动互联网服务` / `电信互联网服务` / `校内免费服务`） |
   | **高级配置（默认折叠）** | 认证入口链接（**已内置默认值，一般无需改动**）/ 间隔分钟数（默认 30）/ 开机自启 / 凭据目标名 / 计划任务名 |

3. 点**"确定并开始"**：立即登录一次并自动注册计划任务——之后每 30 分钟后台静默登录，
   登录 Windows 后也立即跑一次。

**换学号 / 换密码 / 换运营商**：随时双击 `设置.cmd`（或 `一键运行.cmd`）重开配置界面。

**暂停 / 恢复**：双击 `开关自动登录.cmd`（暂停后不会有任何自动登录，随时可恢复）。

**彻底卸载**：双击 `一键卸载.cmd`，输入 `y` 确认后自动删除计划任务、Windows 凭据管理器
条目、`config.json` 与 `logs\`，并自动删除本目录（装在 Program Files 时删目录可能需要
管理员权限，未删掉就手动删除即可）。

## 文件说明

| 文件 | 作用 |
| --- | --- |
| `campus_tool.ps1` | 一键工具（setup/run/toggle-run/toggle-autostart/status/services/cred/uninstall） |
| `campus_gui.ps1` | 可视化配置界面（学号/密码/运营商 + 默认折叠的高级配置），确定后保存并自动运行 |
| `campus_login.ps1` | 单次认证入口壳：读配置 + 凭据管理器 → 交给 node → 记日志/退出码 |
| `campus_login_node.js` | HTTP 执行体：CAS 登录、选服务、状态复核全流程（Node.js ≥ 18.14） |
| `campus_config.ps1` | config.json 读写 + 凭据读取 + 登录护栏状态（各脚本共用） |
| `setup_credential.ps1` | 学号/密码写入 **Windows 凭据管理器**（掩码输入） |
| `register_task.ps1` | 注册/移除 Windows 计划任务（每 N 分钟 + 可选登录时触发） |
| `run_hidden.vbs` | 计划任务的无窗口启动器（运行全程不闪窗） |
| `config.example.json` | 配置模板；实际配置存本目录 `config.json`（已 .gitignore，不上传） |
| `logs/` | 运行日志（按天一个文件，只记状态，不含密码） |

## 配置项（config.json）

| 键 | 默认 | 说明 |
| --- | --- | --- |
| `portalUrl` | *（内置默认）* | 认证入口链接，默认统一身份认证平台入口（见下方）；可在"高级配置"里换成自己的 |
| `serviceName` | `电信互联网服务` | 校园网服务选项（预设五选一，配置界面下拉选择） |
| `intervalMinutes` | `30` | 自动登录间隔（分钟） |
| `autostart` | `true` | 登录 Windows 后是否立即自动登录一次 |
| `credTarget` | `CampusNetworkAutoLogin/YZU` | 凭据管理器目标名（多账号并存可改） |
| `taskName` | `CampusNetAutoLogin` | 计划任务名（多副本并存可改） |

内置默认认证入口链接（`portalUrl` 默认值，开箱即用；若失效可在"高级配置"里粘贴你自己的链接——连上校园网后浏览器自动跳转的认证页，地址栏整条复制）：

```
https://sso.yzu.edu.cn/login?service=http:%2F%2F10.245.2.19%2Feportal%2Findex.jsp%3Fwlanuserip%3De6518947639c5a7a6b4fcdb36f068033%26wlanacname%3D204fb75956663440122090a1411978d6%26ssid%3D%26nasip%3D7802d685e7e828a8f5db72f202a782be%26mac%3Df57bd6347e90e2236f13c300b4dbf1fa%26t%3Dwireless-v2%26url%3D19c83d46fc7990531826ce6940793da7847c128c2f6e78a06c2b9d0f7f2778add7b327c33d0d23b1
```

命令行用法（等价于各 .cmd）：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action status
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action toggle-run
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action toggle-autostart
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action services

# 图形配置界面 / 控制台向导（-NoGui，自动化排障用）
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action setup
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action setup -NoGui

# 一键卸载（等价于双击 一键卸载.cmd；先确认再删任务/凭据/配置并自删目录）
powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action uninstall

# 手动跑一次 / 查看任务 / 手动触发 / 删任务 / 看日志
powershell -NoProfile -ExecutionPolicy Bypass -File campus_login.ps1
schtasks /query /tn CampusNetAutoLogin /v /fo list
schtasks /run /tn CampusNetAutoLogin
powershell -NoProfile -ExecutionPolicy Bypass -File register_task.ps1 -Remove
Get-Content logs\campus_login_$(Get-Date -Format yyyyMMdd).log -Tail 20
```

退出码：`0` 成功；`1` 认证失败（可重试）；`2` 凭据/配置缺失；`3` node 不可用；
`4` 凭据被拒绝（账号/密码错误、验证码、锁定）；`5` 护栏暂停（连续失败已达上限，本次未执行）。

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

## 密码错误容错（登录护栏）

密码输错时不会无限重试去撞账号：

- 登录被明确拒绝（账号/密码错误、要求验证码、账号锁定）时记为一次**凭据被拒绝**；
- **连续 3 次**被拒绝后自动**暂停自动登录**（计划任务照常触发但直接跳过执行，不再尝试），
  避免反复试错触发校园网账号风控/异常；
- 暂停期间 `查看状态.cmd` 会显示暂停原因与补救方法；
- **补救**：双击 `设置.cmd` 重新输入正确的学号/密码（密码框旁有**"显示"**按钮，可先
  检查输入是否正确），保存后护栏自动清零、自动登录自动恢复；
- 登录成功也会自动清零计数；网络波动等临时失败不计入护栏。

## 常见问题

- **日志提示"未找到凭据"**：双击 `设置.cmd` 设置学号密码。
- **日志提示"未找到 node.exe"**：安装 Node.js（https://nodejs.org），装完重开 `一键运行.cmd`。
- **提示"CAS 登录未跳转"并要求验证码**：可能触发了风控，用浏览器手动登录一次后再试。
- **登录后提示 WRONG-SERVICE（服务不符）**：自动选择的服务与你配置的不一致；若你能接受
  当前服务则忽略，否则双击 `查询服务选项.cmd` 核对服务名后回 `设置.cmd` 重新选择（预设五项
  之外的服务名可直接编辑 `config.json` 的 `serviceName`）。
- **只想临时手动登录**：浏览器打开认证入口按平时操作即可，与本脚本互不影响。

## 给 Agent / 自动化助手的安装说明

如果你让 AI Agent（如 Kimi Code、Claude Code、Codex 等）帮你安装本工具，Agent 应当：

1. **默认安装到** `D:\Program Files\yzu-campus-autologin`；若电脑没有 D 盘，
   安装到 `C:\Program Files\yzu-campus-autologin`（写入 Program Files 需要管理员权限）；
2. **安装完成后主动询问你**："是否现在自动打开配置界面？"
3. **默认自动打开**：你同意、未明确拒绝（或处于自动批准模式）时，直接打开配置界面供你
   填学号/密码/运营商（双击 `一键运行.cmd`，或执行
   `powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action setup`），
   点"确定并开始"即自动运行；
4. 你明确拒绝时才不打开，并告知手动打开方式（双击 `一键运行.cmd`）；
5. **确认配置界面窗口真实可见后才结束回复**：查询窗口标题（如
   `Get-Process powershell | Where-Object { $_.MainWindowTitle }`）并把窗口置前提醒用户；
   窗口未出现就排查启动报错并重试，不得以"已执行启动命令"代替"窗口已确认可见"。

仓库根目录的 `AGENTS.md` 写明了上述规则，支持该文件的 Agent 会自动遵循。

## 安全说明

- 学号/密码仅保存在 **Windows 凭据管理器**（按你的 Windows 账户加密），不写入任何
  项目文件、配置或日志；密码出网前经 AES 加密（与网页前端一致）。
- `config.json` 含你的实际配置（如改用自己的认证入口链接则内含本人网络参数），
  已加入 `.gitignore`，不会上传。
- 内置默认认证入口链接写在 `campus_config.ps1` 便于开箱即用；不想内置可在"高级配置"
  里换成自己的链接。
- 本工具只做登录保活，不收集、不上传任何额外数据。

## License

[MIT](LICENSE)
