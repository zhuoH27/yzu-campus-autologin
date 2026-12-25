# AGENTS.md — Agent 安装/使用本工具须知

本仓库是扬州大学（YZU）校园网自动登录保活工具（Windows / PowerShell + Node.js）。
双击入口是 `一键运行.cmd`，会打开可视化配置界面（学号 / 密码 / 运营商，
其余选项折叠在"高级配置"），点"确定并开始"即自动运行。

## 安装行为（Agent 必须遵守）

当用户让你**安装 / 部署 / 配置**本工具时：

1. 安装完成后，**必须主动询问用户**："是否现在自动打开配置界面？"
2. **默认自动打开**：用户同意、未明确拒绝，或处于自动批准（auto-approve）模式时，
   安装完成后直接打开配置界面，由用户在界面里填学号 / 密码 / 运营商：
   - 双击 `一键运行.cmd`；或
   - `powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action setup`
3. 用户**明确拒绝**时才不打开，并告知手动打开方式（双击 `一键运行.cmd`）。
4. **确认窗口真实可见后才结束回复**：打开配置界面后，不得以"已执行启动命令"当作完成。
   必须用真实手段确认窗口已出现且可见，例如 PowerShell 查询
   `Get-Process powershell | Where-Object { $_.MainWindowTitle }` 校验窗口标题含
   "校园网自动登录"，并把窗口置前（SetForegroundWindow）/闪烁任务栏提醒用户；
   窗口未出现时排查启动报错并重试，直到确认可见；若最终仍失败，明确报告失败原因
   与手动打开方式（双击 `一键运行.cmd`），不得在窗口状态未知时结束回复。

## 安装步骤（参考）

1. 确认环境：Windows 10/11、Node.js ≥ 18.14（认证 HTTP 流程由 node 执行）。
2. **安装目录（默认）**：`D:\Program Files\yzu-campus-autologin`；若电脑没有 D 盘，
   安装到 `C:\Program Files\yzu-campus-autologin`（写入 Program Files 需要管理员权限）。
3. 按上面"安装行为"处理配置界面（询问是否打开，默认打开）。
4. 验证安装：`powershell -NoProfile -ExecutionPolicy Bypass -File campus_tool.ps1 -Action status`
   （或双击 `查看状态.cmd`）查看配置 / 凭据 / 计划任务状态。

## 其他约定

- 学号/密码只写 **Windows 凭据管理器**；严禁把密码写进任何文件、日志、命令行参数、
  环境变量残留或 git 提交。
- 不要擅自 `git commit`；用户的 `config.json`（含个人网络参数）已 `.gitignore`，不得上传。
- 无人值守自动化：`campus_tool.ps1 -Action setup -NoGui` 走控制台向导；
  `setup_credential.ps1` 支持 `CAMPUS_SETUP_PW` 环境变量传密码（用完即清，不落盘）。
- 需要临时打开配置界面排查时用 `-Action setup`；只看状态用 `-Action status`（只读）。
