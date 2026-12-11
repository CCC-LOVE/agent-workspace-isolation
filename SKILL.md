---
name: agent-workspace-isolation
description: 为 Claude 或多智能体自动化系统部署隔离业务工作区；用于隔离源码和浏览器会话、迁移业务数据、管理独立运行目录以及配置 Claude 权限规则或桌面目录授权。
---

# 自动化工作区隔离

先核对实际目录、现有授权及进程状态，再界定源码区、运行区和业务区。阅读 [架构与交接](references/architecture-and-handoff.md)，不要将历史快照当作当前配置。调用者对目标操作的授权仍然适用；不要擅自启动或停止服务、覆盖用户文件或修改现有登录态。

1. 识别源码目录、运行时目录、目标业务目录和账号会话位置。核对 MCP 桥接与定时任务的真实入口；备份并保留原文件。运行时更新须确认浏览器空闲，再独立复制、校验哈希并保留回滚版本；不要热拷贝正在使用的数据库。
2. 运行 `scripts/Setup-AgentWorkspace.ps1` 的 `-DryRun`，审核候选业务文件、路径映射和权限变更；仅选择确认为非敏感的文件，再传 `-IncludeFile` 执行。脚本不自动选择敏感性无法确定的数据。已有目标文件不会覆盖。
3. 运行 `-Verify`，检查规则、桌面授权、目标 JSON 和文件哈希；验证副本中的路径与目标存在性，列出跳过和不能验证的项目。若脚本提示未找到真实 MCP 文件系统配置，不要声称已经配置该权限。
4. 按参考文档交接：让事务主管与定时任务更新路径及独立权限；如桌面配置有变，提醒用户在托盘 Quit 后重启 Claude Desktop，并实测访问。失败或运行时状态无法确认时明确说明，不宣布全部生效。

脚本需要 PowerShell 7。示例（`IncludeFile` 是相对于 `SourceDir` 的已审核文件，按实际情况替换）：

```powershell
$s = Join-Path $env:USERPROFILE '.agents\skills\agent-workspace-isolation\scripts\Setup-AgentWorkspace.ps1'
$params = @{ SourceDir='C:\Example\source'; TargetWorkspace='C:\Example\workspace'; BusinessName='Business'; DenyPaths=@('C:\Example\source','C:\Example\runtime'); SettingsPath='C:\Example\settings.json'; DesktopConfigPath='C:\Example\desktop.json'; IncludeFile=@('data\progress.json','导出\list.csv') }
& $s @params -DryRun
& $s @params # 检查预演结果并确认范围后执行
& $s @params -Verify
```

正式运行会在有变更时备份并修改指定的 Claude 配置；`-DryRun` 和 `-Verify` 只读。自行选择 `-DenyPaths`，先确认不会误禁业务路径。默认旧版 `.xls` 和非 UTF-8 文本需人工安全审核后转换；关键字检查不能证明文件一定不含凭据。目标文件已存在时跳过，不自动覆盖或更新旧副本。

业务工作区严禁导入浏览器 profile、Cookies、Local Storage、IndexedDB、缓存、口令、Token、凭据、源码、脚本及系统/服务配置。白名单扩展名不是安全证明：检查文件内容、电子表格内嵌对象及外部链接，不确定时跳过。禁止把用户名单或客户私聊误认作公开数据。MCP 的说明和错误应去除内部路径、凭据和技术堆栈，同时保留验证、限流与结果未知等必要业务提示。

权限配置是应用层规则，不是操作系统安全沙盒：别名、其他工具、独立定时任务与同账户进程可能有不同权限。不要凭 JSON 结构或规则字符串存在，断言绕过不可能或所有会话已生效。操作前后必须说明待人工验证的边界。
