#Requires -Version 7.0
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\Setup-AgentWorkspace.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('workspace-isolation-test-' + [guid]::NewGuid().ToString('N'))
$src = Join-Path $root 'source'; $workspace = Join-Path $root 'workspace'
$settings = Join-Path $root 'settings.json'; $desktop = Join-Path $root 'desktop.json'; $deny = Join-Path $root 'sensitive'
New-Item -ItemType Directory -Path (Join-Path $src 'data'),(Join-Path $src '导出') -Force | Out-Null
$payload = @{ list=(Join-Path $src '导出\school.csv'); done=@(1,2) } | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path $src 'data\progress.json'), $payload, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $src '导出\school.csv'), "school`nexample", [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $src '导出\leak.txt'), 'password: TEST-DATA', [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText($settings, '{"permissions":{"deny":[]}}', [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText($desktop, '{"mcpServers":{},"preferences":{"remoteChatFolderGrants":{"test":{"folders":[]}},"remoteFolderConsentMemory":[]}}', [Text.UTF8Encoding]::new($false))
$fixture = @{ SourceDir=$src; TargetWorkspace=$workspace; BusinessName='Test'; DenyPaths=@($deny); SettingsPath=$settings; DesktopConfigPath=$desktop; IncludeFile=@('data\progress.json','导出\school.csv','导出\leak.txt') }
$oldSettings=(Get-FileHash $settings).Hash; $oldDesktop=(Get-FileHash $desktop).Hash
& $script @fixture -DryRun
if ((Test-Path $workspace) -or (Get-FileHash $settings).Hash -ne $oldSettings -or (Get-FileHash $desktop).Hash -ne $oldDesktop) { throw 'DryRun changed files' }
& $script @fixture
$dst=Join-Path $workspace 'Test'; $progress=Join-Path $dst 'progress.json'; $school=Join-Path $dst '导出\school.csv'
if (!(Test-Path $progress) -or !(Test-Path $school) -or (Test-Path (Join-Path $dst '导出\leak.txt'))) { throw 'Migration filter failed' }
$j=Get-Content $progress -Raw -Encoding utf8 | ConvertFrom-Json
if ($j.list -ne $school) { throw 'Path rewrite failed' }
$oldSettings=(Get-FileHash $settings).Hash; $oldDesktop=(Get-FileHash $desktop).Hash; $oldProgress=(Get-FileHash $progress).Hash
& $script @fixture -Verify
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw 'Verify failed' }
& $script @fixture
if ((Get-FileHash $settings).Hash -ne $oldSettings -or (Get-FileHash $desktop).Hash -ne $oldDesktop -or (Get-FileHash $progress).Hash -ne $oldProgress) { throw 'Repeat changed existing files' }
Write-Output 'Smoke test passed.'
