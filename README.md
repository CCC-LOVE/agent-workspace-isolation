# Agent Workspace Isolation

一个面向 Windows 的本地 AI Skill，帮助使用 Claude 或其他多智能体工具的人，规划业务工作区与自动化系统的目录边界，谨慎迁移业务文件，并检查部分 Claude 配置。

例如，你有一个自动化助手：它的源码、服务程序和浏览器登录资料都在电脑上；另一个 AI 员工只需要读取一份名单和一份进度文件。这个 Skill 帮助你梳理哪些文件应留在内部，哪些经过审核后可以复制到员工工作区，以及迁移后需要检查哪些路径和权限。

> **先理解边界：**本项目提供工作流和辅助脚本，不是操作系统安全沙盒。目录分开、配置规则存在或脚本显示通过，都不代表任何 AI 会话或进程都无法访问其他目录。生产环境使用前必须自行审核、备份并实际验证。

## Skill 是什么

Skill 是一组供支持该格式的 AI 客户端读取的指令。这里的 [SKILL.md](SKILL.md) 告诉 AI 在执行这类任务时先做什么、使用什么检查、遇到不确定情况如何处理；它可以调用仓库里的辅助脚本，也可以根据实际情况做额外核对。

它不会因为安装就自动运行、修改配置、上传数据或启动服务。只有在支持 Skill 的客户端加载它，并由用户发出具体任务后，AI 才会根据任务和授权开展工作。客户端支持的安装位置、调用方式和权限机制可能不同。

## 三层目录如何分工

```text
C:\Example\
├── source\       源码和构建区：项目代码、桥接程序、原始数据
├── runtime\      运行区：可执行文件、运行配置、浏览器会话
└── workspace\    业务区：人工审核后供 AI 处理的业务文件
    └── Business\
```

这只是一个示例，三个目录的实际位置由使用者决定。

| 区域 | 作用 | 应注意的内容 |
| --- | --- | --- |
| 源码和构建区 | 保存程序、项目配置和开发文件。 | 可能含源码、账号数据和配置，不应默认对业务员工开放。 |
| 运行区 | 保存服务需要的程序与数据。 | 浏览器资料、运行配置和日志可能敏感；把它独立出来并不会自动保护这些数据。 |
| 业务区 | 保存完成审核后，员工处理任务真正需要的文件。 | 仅放必要的业务资料；避免放登录态、Cookie、令牌、源码和服务配置。 |

目录区分有助于管理，但实际访问范围还取决于操作系统、客户端、MCP 工具、终端、其他进程和已授权会话。若需要强隔离，应另外评估独立系统账户、权限控制或受管理的隔离环境。

## 能做什么，不能自动做什么

这个 Skill 的主要工作包括：

1. **梳理架构**：确认源目录、目标目录、运行目录、会话数据、MCP 入口和任务的真实位置。
2. **审核迁移**：要求人工选定业务文件；脚本再检查文件名、类型、内容特征和部分表格风险，并复制合格的文件。
3. **调整副本中的路径**：对新复制的 JSON、TXT 和 Markdown 中符合约定的旧路径做替换；原文件保留。
4. **检查示例配置**：对符合脚本预期结构的 Claude 权限和会话目录配置，预演或追加规则，并在修改前备份。
5. **提供交接提示**：提醒使用者核对 MCP、定时任务、原有命令授权和新路径，并在需要时重启客户端实测。

脚本**不会**创建或更新运行时镜像、复制浏览器会话、修改 MCP 工具描述、启动或停止服务，也不会自动修改定时任务。这些工作需要 AI 或使用者结合具体环境另行处理。参考文档中的相关内容是核查指南，不代表脚本已经完成这些操作。

## 安装和调用

环境要求：**Windows、PowerShell 7**，以及支持加载 `SKILL.md` 的 AI 客户端。下面是 Git 安装示例；如果客户端使用其他目录，请按客户端的实际约定操作。

```powershell
$skillsDir = Join-Path $env:USERPROFILE '.agents\skills'
New-Item -ItemType Directory -Path $skillsDir -Force | Out-Null
git clone https://github.com/CCC-LOVE/agent-workspace-isolation.git (Join-Path $skillsDir 'agent-workspace-isolation')
```

在支持该语法的客户端里，可以使用 `$agent-workspace-isolation` 调用，或直接描述任务并指定该 Skill。若客户端尚未发现新 Skill，按其文档刷新或开启新会话。

项目文件的作用：

| 文件 | 用途 |
| --- | --- |
| [SKILL.md](SKILL.md) | AI 使用该 Skill 时读取的核心指令。 |
| [scripts/Setup-AgentWorkspace.ps1](scripts/Setup-AgentWorkspace.ps1) | 预演、迁移和配置检查的 PowerShell 脚本。 |
| [references/architecture-and-handoff.md](references/architecture-and-handoff.md) | 架构边界、配置注意事项和交接模板。 |
| [tests/Smoke.ps1](tests/Smoke.ps1) | 使用临时测试数据验证主要行为。 |

## 使用流程

### 1. 先盘点和审核

确认源和目标路径、可能被影响的账号与会话、配置文件的真实位置。**不要将正在使用的浏览器数据库当作普通文件热复制。**本脚本不会替你迁移登录态，也不能保证复制 Profile 后仍然登录。

明确选出需要迁移的文件。优先只选业务所需的名单、进度或表格；不要选择浏览器 Profile、Cookie、Local Storage、IndexedDB、缓存、凭据、源码、脚本或服务配置。客户名单和聊天记录即使不含密码，也可能属于敏感业务数据，应按实际用途单独审核。

### 2. 指定参数并预演

下面的路径都是**虚构示例**，需要全部替换成你自己确认过的路径。`IncludeFile` 中每一项都是相对于 `SourceDir` 的文件路径；脚本不会自动替你判断并选择整个目录。

```powershell
$script = Join-Path $env:USERPROFILE '.agents\skills\agent-workspace-isolation\scripts\Setup-AgentWorkspace.ps1'
$options = @{
    SourceDir         = 'C:\Example\source'
    TargetWorkspace   = 'C:\Example\workspace'
    BusinessName      = 'Business'
    DenyPaths         = @('C:\Example\source', 'C:\Example\runtime')
    SettingsPath      = 'C:\Example\settings.json'
    DesktopConfigPath = 'C:\Example\desktop.json'
    IncludeFile       = @('data\progress.json', '导出\list.csv')
}

& $script @options -DryRun
```

`-DryRun` 只读：显示经脚本筛选的复制计划、目标哈希以及缺少的规则和会话授权，不创建目录、不复制文件、不修改配置。请检查输出中的每一项和警告。**关键字检查不能证明文件一定安全**，即使预演通过也要人工审核。

### 3. 确认后执行

确认目标文件和配置修改范围后，在相同参数下运行：

```powershell
& $script @options
```

脚本会根据选择的文件创建业务目录及 `导出` 子目录，复制符合检查的文件，必要时改写新副本中的路径并校验 SHA-256。**已有目标文件会跳过，不会被覆盖或自动更新。**

对于匹配预期结构的配置，脚本会在有变更时先备份，再追加缺少的权限拒绝规则和会话目录授权；若发现名为 filesystem 的 MCP，会停止并要求人工检查，不猜测其独立权限格式。脚本不会删除原有规则或撤销原有授权。整个过程不是事务：如果中途报错，前面已复制的文件或已完成的配置修改可能保留；应检查输出和备份后再决定如何处理。

### 4. 只读验证和交接

```powershell
& $script @options -Verify
```

此模式检查指定的文件是否存在、其哈希是否符合脚本计算的预期、目标目录中的 JSON 是否可以解析，以及指定规则和已有会话授权是否缺失。没有提供 `IncludeFile` 时，脚本会警告无法核对文件完整性或哈希。被安全筛选跳过的文件会显示警告，不应被当成已经迁移。

接着核对每个员工或定时任务实际使用的路径和独立权限。如修改了 Claude Desktop 配置，可在托盘选择 Quit、重新打开后，按客户端的授权机制做一次实际读写验证。交接文字可参考 [架构与交接](references/architecture-and-handoff.md)。

## 参数说明

| 参数 | 必需 | 作用 |
| --- | --- | --- |
| `SourceDir` | 是 | 业务文件来源的根目录。 |
| `TargetWorkspace` | 是 | 业务工作区根目录；脚本向现有会话授权追加的是这个目录。 |
| `BusinessName` | 是 | 业务子目录名称；目标为 `TargetWorkspace\BusinessName`。 |
| `DenyPaths` | 是 | 需要生成应用层拒绝规则的目录数组。应先确认这些目录不会与业务目标重叠。 |
| `SettingsPath` | 是 | 要检查或更新的 Claude 配置文件，须已存在并含预期的 `permissions.deny` 数组。 |
| `DesktopConfigPath` | 是 | 要检查或更新的桌面配置文件，须已存在并含脚本可识别的会话授权结构。 |
| `IncludeFile` | 正式迁移时是 | 已人工审核、相对于 `SourceDir` 的文件路径数组。 |
| `DryRun` | 否 | 只读预演，不执行迁移或配置写入。 |
| `Verify` | 否 | 只读检查；不能与 `DryRun` 同时使用。 |

## 文件筛选和路径规则

脚本接受 `.xlsx`、`.csv`、`.json`、`.txt` 和 `.md` 作为候选，但扩展名合格不代表文件安全。旧版 `.xls` 和非 UTF-8 文本会跳过，需人工审核并转换后再处理。它也会检查文件或目录名称、部分敏感关键词、文本中的脚本迹象，以及 `.xlsx` 的部分外部关系和嵌入对象。大小和内容异常的文件会跳过并提示。

对于源文件路径：

- `data\progress.json` 会复制为 `Business\progress.json`。
- `导出\list.csv` 会复制为 `Business\导出\list.csv`。
- 其他相对目录会保留在 `Business` 下；禁止路径穿越及已检测到的链接或重解析路径。

对新复制的 JSON、TXT 和 Markdown，脚本只替换指向源目录下 `data\` 或 `导出\` 的路径前缀，兼容单反斜杠、JSON 双反斜杠和正斜杠。它不会修改已有目标文件，也不会扫描或重写任务提示、配置之外的路径引用。JSON 在改写后会重新解析；表格和 CSV 内容不会做路径替换。

## 权限和兼容性

脚本根据传入的 `DenyPaths` 生成 `Read`、`Edit`、`Write`、`Glob`、`Grep`、`Bash` 和 `PowerShell` 的示例拒绝规则。它们是应用层字符串规则；路径别名、命令变形、不同工具或同一系统账户下的其他进程可能不受这些规则约束。具体规则的支持情况与生效方式必须以实际客户端为准。

桌面配置部分依赖特定的 `preferences.remoteChatFolderGrants` 和 `remoteFolderConsentMemory` 结构；不同版本或安装方式可能没有这些字段。脚本会拒绝处理未识别的结构，且不会创建文件系统 MCP。它向**已有会话**追加工作区根目录，不代表未来会话、Claude Code、定时任务或其他 MCP 自动继承该权限。

## 运行测试

在 PowerShell 7 中运行：

```powershell
& '.\tests\Smoke.ps1'
```

测试在系统临时目录创建样本配置和文件，检查预演、敏感文本跳过、路径改写、验证与重复执行。它不会操作真实生产配置；测试完成后会保留临时样本，方便检查。

## 许可证

本项目使用 [MIT License](LICENSE)。
