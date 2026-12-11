# Agent Workspace Isolation

一个面向 Windows 和 PowerShell 7 的本地 Skill，用于规划源码、服务运行环境和业务工作区的分离，审核业务文件迁移，并检查示例 Claude 配置。

## 使用

将仓库复制到支持 Skill 的客户端目录中，例如 `%USERPROFILE%\.agents\skills\agent-workspace-isolation`，然后调用 `$agent-workspace-isolation`。先阅读 [SKILL.md](SKILL.md) 和 [架构与交接](references/architecture-and-handoff.md)，根据自己的环境明确指定全部路径。

脚本先用 `-DryRun` 预演，再按实际需要执行；`-Verify` 为只读检查。迁移文件须通过 `-IncludeFile` 明确选择。现有目标文件不会被覆盖。正式执行可能备份并修改指定的 Claude 配置，请先检查变更范围。

## 安全边界

应用配置和字符串匹配规则不是操作系统安全沙盒；不同客户端版本、会话和定时任务可能有独立权限。白名单和敏感词检查无法证明文件没有凭据，需要人工审核。运行中的浏览器资料不能靠普通复制保证一致性。脚本不会启动服务或自动复制浏览器会话。

## 许可证

[MIT License](LICENSE)。
