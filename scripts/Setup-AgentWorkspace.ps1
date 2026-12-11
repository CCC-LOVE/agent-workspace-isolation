#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SourceDir,
    [Parameter(Mandatory)][string]$TargetWorkspace,
    [Parameter(Mandatory)][string]$BusinessName,
    [Parameter(Mandatory)][string[]]$DenyPaths,
    [string[]]$IncludeFile = @(),
    [Parameter(Mandatory)][string]$SettingsPath,
    [Parameter(Mandatory)][string]$DesktopConfigPath,
    [switch]$DryRun,
    [switch]$Verify
)
$ErrorActionPreference = 'Stop'
if ($DryRun -and $Verify) { throw 'DryRun 和 Verify 不能同时使用。' }
if ($BusinessName -notmatch '^[\p{L}\p{N}_ -]+$') { throw 'BusinessName 只能包含文字、数字、空格、下划线和连字符。' }
$source = [IO.Path]::GetFullPath($SourceDir).TrimEnd('\','/')
$workspace = [IO.Path]::GetFullPath($TargetWorkspace).TrimEnd('\','/')
$target = [IO.Path]::GetFullPath((Join-Path $workspace $BusinessName)).TrimEnd('\','/')
$denies = @($DenyPaths | ForEach-Object { [IO.Path]::GetFullPath($_).TrimEnd('\','/') })
function Is-Within([string]$path, [string]$parent) {
    $p = $parent.TrimEnd('\','/'); $v = $path.TrimEnd('\','/')
    return $v.Equals($p,[StringComparison]::OrdinalIgnoreCase) -or $v.StartsWith($p+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)
}
if ((Is-Within $target $source) -or (Is-Within $source $target)) { throw '源目录和业务目标目录不能重叠。' }
foreach ($d in $denies) { if (Is-Within $target $d) { throw '业务目录不能位于拒绝访问的路径内。' } }

function Require-PlainPath([string]$path) {
    $p = [IO.Path]::GetFullPath($path)
    while ($p) {
        if (Test-Path -LiteralPath $p) {
            $i = Get-Item -LiteralPath $p -Force
            if (($i.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw "拒绝链接或重解析路径: $p" }
        }
        $parent = [IO.Directory]::GetParent($p)
        if ($null -eq $parent) { break }; $p = $parent.FullName
    }
}
function Read-Object([string]$path) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { throw "找不到配置: $path" }
    $obj = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($obj -isnot [System.Collections.IDictionary]) { throw "配置必须为 JSON 对象: $path" }; return $obj
}
function Hash-Bytes([byte[]]$bytes) { return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) }
function Validate-Business([string]$path, [string]$relative) {
    $segments = $relative -split '[\\/]'
    foreach ($segment in $segments) {
        if ($segment -match '(?i)profile|cookies?|local storage|indexeddb|cache|token|secret|credential|password|passwd|credential|config|settings|\.env|口令|密码|凭据|登录|规则') { throw "敏感名称: $relative" }
    }
    $ext = [IO.Path]::GetExtension($path).ToLowerInvariant()
    if ($ext -notin @('.xlsx','.xls','.csv','.json','.txt','.md')) { throw "扩展名不在白名单: $relative" }
    if ($ext -eq '.xls') { throw "旧版 XLS 无法可靠检查，请人工转换并审核: $relative" }
    if ((Get-Item -LiteralPath $path).Length -gt 20MB) { throw "文件过大，需人工审核: $relative" }
    $pattern = '(?i)(cookie|token|password|passwd|secret|credential|authorization|bearer\s+[a-z0-9]|api[_-]?key|密码|口令|凭据|登录态|私钥|-----BEGIN [A-Z ]*PRIVATE KEY-----)'
    if ($ext -eq '.xlsx') {
        $zip = [IO.Compression.ZipFile]::OpenRead($path)
        try {
            $total = [long]0
            foreach ($entry in $zip.Entries) {
                $total += $entry.Length
                if ($total -gt 40MB -or $entry.FullName -match '(?i)externalLinks/|embeddings/|vbaProject|connections\.xml') { throw "表格含外部链接、嵌入对象或解压内容过大: $relative" }
                if ($entry.FullName -match '(?i)\.rels$|xl/sharedStrings\.xml$|xl/worksheets/.*\.xml$') {
                    $reader = [IO.StreamReader]::new($entry.Open())
                    try { $xml = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    if ($xml -match '(?i)TargetMode\s*=\s*["'']External["'']') { throw "表格含外部关系: $relative" }
                    if ($xml -match $pattern) { throw "表格包含凭据相关内容，需人工审核: $relative" }
                }
            }
        } finally { $zip.Dispose() }
    } else {
        $bytes = [IO.File]::ReadAllBytes($path)
        $utf8 = [Text.UTF8Encoding]::new($false,$true)
        try { $body = $utf8.GetString($bytes).TrimStart([char]0xFEFF) } catch { throw "非 UTF-8 文本需要人工审核: $relative" }
        if ($body -match $pattern) { throw "文件包含凭据相关内容，需人工审核: $relative" }
        if ($body -match '(?i)```|<script|\b(?:powershell|node|python)\s+-|\.ps1\b|\.exe\b') { throw "文件含脚本或命令，需人工审核: $relative" }
        if ($ext -eq '.json') { $null = $body | ConvertFrom-Json -ErrorAction Stop }
    }
}
function Get-Destination([string]$relative) {
    $parts = $relative -split '[\\/]'
    if ([IO.Path]::IsPathRooted($relative) -or $parts -contains '..' -or $parts -contains '.' -or $parts.Count -eq 0) { throw "不安全的相对路径: $relative" }
    if ($parts[0] -ieq 'data') { $parts = @($parts | Select-Object -Skip 1) }
    if ($parts.Count -eq 0) { throw "请选择文件: $relative" }
    $out = $target
    foreach ($part in $parts) { $out = Join-Path $out $part }
    $out = [IO.Path]::GetFullPath($out)
    if (!(Is-Within $out $target)) { throw "目标越界: $relative" }; return $out
}
function Adapt-Bytes([string]$path, [byte[]]$bytes) {
    if ([IO.Path]::GetExtension($path).ToLowerInvariant() -notin @('.json','.txt','.md')) { return ,$bytes }
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xef -and $bytes[1] -eq 0xbb -and $bytes[2] -eq 0xbf
    $encoding = [Text.UTF8Encoding]::new($false,$true)
    $text = $encoding.GetString($bytes).TrimStart([char]0xFEFF)
    foreach ($sub in @('data','导出')) {
        $old = (Join-Path $source $sub).TrimEnd('\','/') + '\'
        $new = $(if ($sub -eq 'data') { $target } else { Join-Path $target '导出' }).TrimEnd('\','/') + '\'
        foreach ($kind in @('escaped','normal','slash')) {
            $a=$old; $b=$new
            if ($kind -eq 'escaped') { $a=$a.Replace('\','\\'); $b=$b.Replace('\','\\') }
            if ($kind -eq 'slash') { $a=$a.Replace('\','/'); $b=$b.Replace('\','/') }
            $text = $text.Replace($a,$b,[StringComparison]::OrdinalIgnoreCase)
        }
    }
    if ([IO.Path]::GetExtension($path) -ieq '.json') { $null = $text | ConvertFrom-Json -ErrorAction Stop }
    $out = $encoding.GetBytes($text)
    if ($bom) { return ,([byte[]](@(0xef,0xbb,0xbf) + $out)) }; return ,$out
}

$rules = [Collections.Generic.List[string]]::new()
foreach ($d in $denies) {
    if ($d -notmatch '^([a-zA-Z]):[\\/](.+)$' -or $d -match '[*?\[\]()]') { throw "拒绝路径必须是普通 Windows 绝对路径: $d" }
    $drive=$Matches[1].ToLowerInvariant(); $suffix=$Matches[2].Replace('\','/').TrimEnd('/')
    foreach ($tool in @('Read','Edit','Write','Glob','Grep')) {
        foreach ($form in @("//$drive/$suffix/**", "$($drive.ToUpperInvariant()):/$suffix/**", ($d+'\**'))) { $rules.Add("$tool($form)") }
    }
    $leaf = [IO.Path]::GetFileName($d)
    if (!$leaf -or $leaf -match '[*?\[\]()]') { throw "拒绝路径末段无效: $d" }
    $rules.Add("Bash(*$leaf*)"); $rules.Add("PowerShell(*$leaf*)")
}
$settings = Read-Object $SettingsPath
$desktop = Read-Object $DesktopConfigPath
if ($settings.permissions -isnot [System.Collections.IDictionary] -or $settings.permissions.deny -isnot [array]) { throw 'settings.json 缺少 permissions.deny 数组。' }
if ($desktop.preferences -isnot [System.Collections.IDictionary] -or $desktop.preferences.remoteChatFolderGrants -isnot [System.Collections.IDictionary] -or $desktop.preferences.remoteChatFolderGrants.Count -eq 0) { throw '桌面配置没有可识别的会话授权；不虚构授权列表。' }
foreach ($name in @($desktop.mcpServers.Keys)) { if ($name -match '(?i)filesystem') { throw '发现文件系统 MCP，需人工检查其独立授权，脚本不会猜测格式。' } }
$missing = @($rules | Where-Object { $_ -cnotin $settings.permissions.deny })
$grantMissing = @()
foreach ($key in $desktop.preferences.remoteChatFolderGrants.Keys) {
    $grant=$desktop.preferences.remoteChatFolderGrants[$key]
    if ($grant.folders -isnot [array]) { throw '会话 folders 格式异常。' }
    if ($workspace -notin $grant.folders) { $grantMissing += $key }
}
Write-Output "规则缺失: $($missing.Count)；会话未授权: $($grantMissing.Count)；目标: $target"
if (!$desktop.preferences.ContainsKey('remoteFolderConsentMemory')) { $desktop.preferences.remoteFolderConsentMemory = @() }
if ($desktop.preferences.remoteFolderConsentMemory -isnot [array]) { throw 'remoteFolderConsentMemory 格式异常。' }

$plans = [Collections.Generic.List[object]]::new()
foreach ($relative in $IncludeFile) {
    $src = [IO.Path]::GetFullPath((Join-Path $source $relative)); $dst = Get-Destination $relative
    if (!(Is-Within $src $source)) { throw "源路径越界: $relative" }
    Require-PlainPath $src; Require-PlainPath $dst
    if (!(Test-Path -LiteralPath $src -PathType Leaf)) { throw "源文件不存在: $relative" }
    try { Validate-Business $src $relative } catch { Write-Warning "跳过 $relative ：$($_.Exception.Message)"; continue }
    $bytes = [IO.File]::ReadAllBytes($src); $adapted = Adapt-Bytes $src $bytes
    $plans.Add([pscustomobject]@{ Source=$src; Destination=$dst; SourceHash=(Hash-Bytes $bytes); ExpectedHash=(Hash-Bytes $adapted); Bytes=$adapted })
}
if (!$Verify -and !$DryRun -and $IncludeFile.Count -eq 0) { throw '正式迁移需要通过 IncludeFile 指定逐一审核后的业务相对路径。' }

if ($Verify) {
    $bad = 0
    foreach ($p in $plans) {
        if (!(Test-Path -LiteralPath $p.Destination -PathType Leaf)) { Write-Warning "缺少: $($p.Destination)"; $bad++; continue }
        $actual = (Get-FileHash -LiteralPath $p.Destination -Algorithm SHA256).Hash
        if ($actual -ne $p.ExpectedHash) { Write-Warning "哈希不匹配: $($p.Destination)"; $bad++ } else { Write-Output "SHA-256 OK: $($p.Destination) $actual" }
    }
    if (Test-Path -LiteralPath $target -PathType Container) {
        Get-ChildItem -LiteralPath $target -Filter '*.json' -File -Recurse | ForEach-Object {
            try { Require-PlainPath $_.FullName; $null=Get-Content -LiteralPath $_.FullName -Raw -Encoding utf8 | ConvertFrom-Json -ErrorAction Stop }
            catch { Write-Warning "JSON 异常: $($_.FullName)"; $bad++ }
        }
    } else { Write-Warning '业务目标目录不存在。'; $bad++ }
    if ($IncludeFile.Count -eq 0) { Write-Warning '未提供 IncludeFile，无法核对文件完整性或哈希。' }
    Write-Output '本检查不证明进程级隔离或定时任务的独立授权；未修改任何文件。'
    if ($missing.Count -or $grantMissing.Count -or $bad) { exit 2 }; exit 0
}

if ($DryRun) {
    foreach ($p in $plans) { Write-Output "预演复制: $($p.Source) -> $($p.Destination)；SHA-256 $($p.ExpectedHash)" }
    if ($IncludeFile.Count -eq 0) { Write-Warning '请先人工审核业务文件，再用 IncludeFile 指定相对路径。' }
    Write-Output "预演：将追加 $($missing.Count) 条规则并授权 $($grantMissing.Count) 个会话；不写入任何文件。"; exit 0
}

Require-PlainPath $target
foreach ($p in $plans) {
    if (Test-Path -LiteralPath $p.Destination) { Write-Warning "目标已存在，跳过: $($p.Destination)"; continue }
    if ((Get-FileHash -LiteralPath $p.Source -Algorithm SHA256).Hash -ne $p.SourceHash) { throw "源文件已变化: $($p.Source)" }
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p.Destination)) | Out-Null
    $stream = [IO.File]::Open($p.Destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($p.Bytes,0,$p.Bytes.Length) } finally { $stream.Dispose() }
    $actual=(Get-FileHash -LiteralPath $p.Destination -Algorithm SHA256).Hash
    if ($actual -ne $p.ExpectedHash) { throw "复制哈希不一致: $($p.Destination)" }
    Write-Output "SHA-256 OK: $($p.Destination) $actual"
}
[IO.Directory]::CreateDirectory((Join-Path $target '导出')) | Out-Null
function Save-Config([string]$path, $object) {
    $before=[IO.File]::ReadAllBytes($path); $backup=$path+'.bak-'+[datetime]::UtcNow.ToString('yyyyMMdd-HHmmss-fff')
    [IO.File]::Copy($path,$backup,$false)
    if ((Hash-Bytes ([IO.File]::ReadAllBytes($path))) -ne (Hash-Bytes $before)) { throw "配置发生变化，拒绝覆盖: $path" }
    $json=$object | ConvertTo-Json -Depth 100
    $null=$json | ConvertFrom-Json -ErrorAction Stop
    $temp=$path+'.tmp-'+[guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllText($temp,$json,[Text.UTF8Encoding]::new($false))
    if ((Hash-Bytes ([IO.File]::ReadAllBytes($path))) -ne (Hash-Bytes $before)) { throw "配置发生变化，拒绝覆盖: $path；临时文件: $temp" }
    [IO.File]::Move($temp,$path,$true)
    $null = Read-Object $path
    Write-Output "配置备份: $backup"
}
if ($missing.Count) { $settings.permissions.deny=@($settings.permissions.deny)+$missing; Save-Config $SettingsPath $settings }
if ($grantMissing.Count -or $workspace -notin $desktop.preferences.remoteFolderConsentMemory) {
    foreach ($key in $grantMissing) { $desktop.preferences.remoteChatFolderGrants[$key].folders=@($desktop.preferences.remoteChatFolderGrants[$key].folders)+@($workspace) }
    if ($workspace -notin $desktop.preferences.remoteFolderConsentMemory) { $desktop.preferences.remoteFolderConsentMemory=@($desktop.preferences.remoteFolderConsentMemory)+@($workspace) }
    Save-Config $DesktopConfigPath $desktop
}
Write-Output '完成。请核对独立定时任务权限和路径；桌面配置变动后从托盘 Quit 并重启 Claude Desktop，再实测。'
