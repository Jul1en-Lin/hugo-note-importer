<#
.SYNOPSIS
Imports a markdown note into a Hugo repository as a page bundle and optionally commits and pushes it.

.DESCRIPTION
The script creates <RepoRoot>/<ContentRoot>/<post-name>/index.md, copies an assets directory when
present, copies locally referenced files that live under the source directory, verifies the site
with Hugo, and can commit and push only the imported post folder.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\MyNote `
  -RepoRoot D:\Hugo\dev

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File .\import-note.ps1 `
  -Source D:\notes\some-note.md `
  -AssetsPath D:\notes\some-note-assets `
  -PostName some-note `
  -RepoRoot D:\Hugo\dev `
  -SkipPush
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Source,

    [Parameter(Mandatory = $true)]
    [string]$RepoRoot,

    [string]$ContentRoot = "content/post",

    [string]$HugoExe,

    [string]$PostName,

    [string]$AssetsPath,

    [string]$CommitMessage,

    [string]$RemoteName = "origin",

    [string]$Branch,

    [switch]$Force,

    [switch]$SkipBuildCheck,

    [switch]$SkipGit,

    [switch]$SkipPush
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Read-Utf8File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $utf8 = New-Object System.Text.UTF8Encoding($false)
    return [System.IO.File]::ReadAllText($Path, $utf8)
}

function Write-Utf8File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string]$Content
    )

    $directory = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        [System.IO.Directory]::CreateDirectory($directory) | Out-Null
    }

    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8)
}

function Resolve-AbsolutePath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    return (Resolve-Path -LiteralPath $Path).Path
}

function Test-IsChildPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Parent,

        [Parameter(Mandatory = $true)]
        [string]$Child
    )

    $normalizedParent = [System.IO.Path]::GetFullPath($Parent)
    if (-not $normalizedParent.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
        $normalizedParent += [System.IO.Path]::DirectorySeparatorChar
    }

    $normalizedChild = [System.IO.Path]::GetFullPath($Child)
    return $normalizedChild.StartsWith($normalizedParent, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-PathRelativeToParent {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Parent,

        [Parameter(Mandatory = $true)]
        [string]$Child
    )

    $normalizedParent = [System.IO.Path]::GetFullPath($Parent)
    if (-not $normalizedParent.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
        $normalizedParent += [System.IO.Path]::DirectorySeparatorChar
    }

    $normalizedChild = [System.IO.Path]::GetFullPath($Child)
    if (-not $normalizedChild.StartsWith($normalizedParent, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Path is not under the expected parent: $normalizedChild"
    }

    return $normalizedChild.Substring($normalizedParent.Length)
}

function Remove-DirectorySafely {
    param(
        [Parameter(Mandatory = $true)]
        [string]$TargetPath,

        [Parameter(Mandatory = $true)]
        [string]$AllowedParent
    )

    $resolvedTarget = Resolve-AbsolutePath -Path $TargetPath
    $resolvedParent = Resolve-AbsolutePath -Path $AllowedParent

    if (-not (Test-IsChildPath -Parent $resolvedParent -Child $resolvedTarget)) {
        throw "Refusing to delete path outside allowed parent: $resolvedTarget"
    }

    Remove-Item -LiteralPath $resolvedTarget -Recurse -Force
}

function Get-DirectoryMarkdownFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$DirectoryPath
    )

    $allMarkdown = @(Get-ChildItem -LiteralPath $DirectoryPath -File -Filter *.md | Sort-Object Name)
    if ($allMarkdown.Count -eq 0) {
        throw "No markdown file found in source directory: $DirectoryPath"
    }

    $nonIndex = @($allMarkdown | Where-Object { $_.Name -ine "index.md" })
    if ($nonIndex.Count -eq 1) {
        return $nonIndex[0]
    }

    $folderName = Split-Path -Leaf $DirectoryPath
    $sameName = @($allMarkdown | Where-Object { $_.BaseName -ieq $folderName })
    if ($sameName.Count -eq 1) {
        return $sameName[0]
    }

    $indexFile = @($allMarkdown | Where-Object { $_.Name -ieq "index.md" })
    if ($indexFile.Count -eq 1 -and $allMarkdown.Count -eq 1) {
        return $indexFile[0]
    }

    if ($indexFile.Count -eq 1 -and $nonIndex.Count -eq 0) {
        return $indexFile[0]
    }

    if ($allMarkdown.Count -eq 1) {
        return $allMarkdown[0]
    }

    $candidateNames = ($allMarkdown | Select-Object -ExpandProperty Name) -join ", "
    throw "Multiple markdown files found. Use a directory with one note file or pass the markdown file directly. Candidates: $candidateNames"
}

function Split-FrontMatter {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Text
    )

    $content = $Text.TrimStart([char]0xFEFF)

    $tomlMatch = [regex]::Match(
        $content,
        '(?s)\A\+\+\+\s*\r?\n(?<frontMatter>.*?)\r?\n\+\+\+\s*(?:\r?\n)?(?<body>.*)\z'
    )
    if ($tomlMatch.Success) {
        return @{
            Type = "toml"
            FrontMatter = $tomlMatch.Groups["frontMatter"].Value
            Body = $tomlMatch.Groups["body"].Value
        }
    }

    $yamlMatch = [regex]::Match(
        $content,
        '(?s)\A---\s*\r?\n(?<frontMatter>.*?)\r?\n---\s*(?:\r?\n)?(?<body>.*)\z'
    )
    if ($yamlMatch.Success) {
        return @{
            Type = "yaml"
            FrontMatter = $yamlMatch.Groups["frontMatter"].Value
            Body = $yamlMatch.Groups["body"].Value
        }
    }

    return @{
        Type = "none"
        FrontMatter = ""
        Body = $content
    }
}

function Get-QuotedValue {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RawValue
    )

    $value = $RawValue.Trim()
    if ($value.Length -ge 2) {
        $quote = $value.Substring(0, 1)
        if (($quote -eq "'" -or $quote -eq '"') -and $value.EndsWith($quote)) {
            return $value.Substring(1, $value.Length - 2).Trim()
        }
    }

    return $value
}

function Get-TitleFromContent {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$SplitContent,

        [Parameter(Mandatory = $true)]
        [string]$Fallback
    )

    if ($SplitContent.Type -eq "toml") {
        $tomlTitle = [regex]::Match(
            $SplitContent.FrontMatter,
            '(?m)^\s*title\s*=\s*(?<value>".*?"|''.*?'')\s*$'
        )
        if ($tomlTitle.Success) {
            return (Get-QuotedValue -RawValue $tomlTitle.Groups["value"].Value)
        }
    }

    if ($SplitContent.Type -eq "yaml") {
        $yamlTitle = [regex]::Match(
            $SplitContent.FrontMatter,
            '(?m)^\s*title\s*:\s*(?<value>.+?)\s*$'
        )
        if ($yamlTitle.Success) {
            return (Get-QuotedValue -RawValue $yamlTitle.Groups["value"].Value)
        }
    }

    $headingMatch = [regex]::Match(
        $SplitContent.Body,
        '(?m)^\#\s+(?<title>.+?)\s*$'
    )
    if ($headingMatch.Success) {
        return $headingMatch.Groups["title"].Value.Trim()
    }

    return $Fallback
}

function Normalize-ReferencedPath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PathValue
    )

    $value = $PathValue.Trim()
    if ($value.StartsWith("<") -and $value.EndsWith(">")) {
        $value = $value.Substring(1, $value.Length - 2).Trim()
    }

    $value = ($value -split '[?#]', 2)[0]
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $null
    }

    if ($value -match '^(?:[a-zA-Z][a-zA-Z0-9+\.-]*:)?//') {
        return $null
    }

    if ($value -match '^[a-zA-Z]:[\\/]') {
        return $null
    }

    if ($value.StartsWith("/")) {
        return $null
    }

    if ($value.StartsWith("./")) {
        $value = $value.Substring(2)
    }

    return ($value -replace '/', '\')
}

function Get-ReferencedRelativePaths {
    param(
        [Parameter(Mandatory = $true)]
        [string]$MarkdownBody
    )

    $paths = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $matches = [regex]::Matches($MarkdownBody, '!\[[^\]]*\]\((?<path>[^)]+)\)')
    foreach ($match in $matches) {
        $normalized = Normalize-ReferencedPath -PathValue $match.Groups["path"].Value
        if (-not [string]::IsNullOrWhiteSpace($normalized)) {
            [void]$paths.Add($normalized)
        }
    }

    return $paths
}

function Get-FrontMatterImage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$MarkdownBody
    )

    foreach ($relativePath in (Get-ReferencedRelativePaths -MarkdownBody $MarkdownBody)) {
        $portablePath = $relativePath -replace '\\', '/'
        if ($portablePath -match '\.(png|jpe?g|gif|svg|webp|avif)$') {
            return $portablePath
        }
    }

    return $null
}

function Copy-DirectoryContents {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$DestinationDirectory
    )

    [System.IO.Directory]::CreateDirectory($DestinationDirectory) | Out-Null
    $items = Get-ChildItem -LiteralPath $SourceDirectory -Force
    foreach ($item in $items) {
        Copy-Item -LiteralPath $item.FullName -Destination $DestinationDirectory -Recurse -Force
    }
}

function Copy-ReferencedFiles {
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourceDirectory,

        [Parameter(Mandatory = $true)]
        [string]$TargetDirectory,

        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.HashSet[string]]$RelativePaths
    )

    foreach ($relativePath in $RelativePaths) {
        $sourcePath = Join-Path $SourceDirectory $relativePath
        if (-not (Test-Path -LiteralPath $sourcePath)) {
            continue
        }

        $resolvedSource = Resolve-AbsolutePath -Path $sourcePath
        if (-not (Test-IsChildPath -Parent $SourceDirectory -Child $resolvedSource)) {
            throw "Referenced file resolves outside the source directory: $relativePath"
        }

        $destinationPath = Join-Path $TargetDirectory $relativePath
        $destinationParent = Split-Path -Parent $destinationPath
        if (-not [string]::IsNullOrWhiteSpace($destinationParent)) {
            [System.IO.Directory]::CreateDirectory($destinationParent) | Out-Null
        }

        Copy-Item -LiteralPath $resolvedSource -Destination $destinationPath -Force
    }
}

function Escape-TomlString {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Value
    )

    return ($Value -replace '\\', '\\\\' -replace '"', '\"')
}

function Invoke-ExternalCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Exe,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $output = & $Exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $commandText = "$Exe " + ($Arguments -join " ")
        throw "Command failed: $commandText`n$output"
    }

    return $output
}

function Resolve-HugoExecutable {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepoRootPath,

        [string]$ProvidedPath
    )

    if (-not [string]::IsNullOrWhiteSpace($ProvidedPath)) {
        if (Test-Path -LiteralPath $ProvidedPath) {
            return (Resolve-AbsolutePath -Path $ProvidedPath)
        }

        return $ProvidedPath
    }

    $repoLocalHugo = Join-Path $RepoRootPath "hugo.exe"
    if (Test-Path -LiteralPath $repoLocalHugo) {
        return $repoLocalHugo
    }

    $hugoFromPath = Get-Command hugo -ErrorAction SilentlyContinue
    if ($null -ne $hugoFromPath) {
        return $hugoFromPath.Source
    }

    throw "Unable to find Hugo. Pass -HugoExe or add hugo to PATH."
}

$resolvedRepoRoot = Resolve-AbsolutePath -Path $RepoRoot
$contentRootPath = Join-Path $resolvedRepoRoot $ContentRoot

if (-not (Test-Path -LiteralPath $contentRootPath)) {
    throw "Content root does not exist: $contentRootPath"
}

if (-not (Test-Path -LiteralPath $Source)) {
    throw "Source path does not exist: $Source"
}

$sourceItem = Get-Item -LiteralPath $Source
$sourceDirectory = $null
$sourceMarkdownFile = $null

if ($sourceItem.PSIsContainer) {
    $sourceDirectory = $sourceItem.FullName
    $sourceMarkdownFile = (Get-DirectoryMarkdownFile -DirectoryPath $sourceDirectory).FullName
    if (-not $PSBoundParameters.ContainsKey("PostName")) {
        $PostName = $sourceItem.Name
    }
}
else {
    $sourceMarkdownFile = $sourceItem.FullName
    $sourceDirectory = Split-Path -Parent $sourceMarkdownFile
    if (-not $PSBoundParameters.ContainsKey("PostName")) {
        $PostName = [System.IO.Path]::GetFileNameWithoutExtension($sourceItem.Name)
    }
}

if ([string]::IsNullOrWhiteSpace($PostName)) {
    throw "PostName cannot be empty."
}

$targetDirectory = Join-Path $contentRootPath $PostName
if (Test-Path -LiteralPath $targetDirectory) {
    if (-not $Force) {
        throw "Target directory already exists: $targetDirectory`nUse -Force to overwrite it."
    }

    Remove-DirectorySafely -TargetPath $targetDirectory -AllowedParent $contentRootPath
}

$rawMarkdown = Read-Utf8File -Path $sourceMarkdownFile
$splitContent = Split-FrontMatter -Text $rawMarkdown
$title = Get-TitleFromContent -SplitContent $splitContent -Fallback $PostName
$body = $splitContent.Body.Trim()
$frontMatterImage = Get-FrontMatterImage -MarkdownBody $body
$timestamp = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")

$lines = @(
    "+++"
    ('date = "{0}"' -f (Escape-TomlString -Value $timestamp))
    "draft = false"
    ('title = "{0}"' -f (Escape-TomlString -Value $title))
)

if (-not [string]::IsNullOrWhiteSpace($frontMatterImage)) {
    $lines += ('image = "{0}"' -f (Escape-TomlString -Value $frontMatterImage))
}

$lines += "+++"
$lines += ""
$lines += $body
$indexContent = $lines -join [Environment]::NewLine

[System.IO.Directory]::CreateDirectory($targetDirectory) | Out-Null
$targetIndex = Join-Path $targetDirectory "index.md"
Write-Utf8File -Path $targetIndex -Content $indexContent

$resolvedSourceDirectory = Resolve-AbsolutePath -Path $sourceDirectory

if ($PSBoundParameters.ContainsKey("AssetsPath")) {
    if (-not (Test-Path -LiteralPath $AssetsPath)) {
        throw "Assets path does not exist: $AssetsPath"
    }

    $resolvedAssetsPath = Resolve-AbsolutePath -Path $AssetsPath
    $targetAssetsDirectory = Join-Path $targetDirectory "assets"
    Copy-DirectoryContents -SourceDirectory $resolvedAssetsPath -DestinationDirectory $targetAssetsDirectory
}
elseif (Test-Path -LiteralPath (Join-Path $resolvedSourceDirectory "assets")) {
    $targetAssetsDirectory = Join-Path $targetDirectory "assets"
    Copy-DirectoryContents -SourceDirectory (Join-Path $resolvedSourceDirectory "assets") -DestinationDirectory $targetAssetsDirectory
}

Copy-ReferencedFiles `
    -SourceDirectory $resolvedSourceDirectory `
    -TargetDirectory $targetDirectory `
    -RelativePaths (Get-ReferencedRelativePaths -MarkdownBody $body)

Write-Host ("Imported markdown from: {0}" -f $sourceMarkdownFile)
Write-Host ("Created Hugo bundle: {0}" -f $targetDirectory)

if (-not $SkipBuildCheck) {
    $resolvedHugoExe = Resolve-HugoExecutable -RepoRootPath $resolvedRepoRoot -ProvidedPath $HugoExe
    $cacheDir = Join-Path $resolvedRepoRoot ".hugo-note-importer-cache"
    Invoke-ExternalCommand -Exe $resolvedHugoExe -Arguments @("--renderToMemory", "--cacheDir", $cacheDir, "-D") | Out-Null
    Write-Host "Hugo build check passed."
}

if ($SkipGit) {
    Write-Host "Git step skipped."
    return
}

if (-not (Test-Path -LiteralPath (Join-Path $resolvedRepoRoot ".git"))) {
    throw "RepoRoot is not a git repository: $resolvedRepoRoot"
}

$cachedDiff = Invoke-ExternalCommand -Exe "git" -Arguments @("-C", $resolvedRepoRoot, "diff", "--cached", "--name-only")
if (($cachedDiff | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
    throw "There are already staged changes in the repository. Commit or unstage them before running this script."
}

$relativeTargetPath = Get-PathRelativeToParent -Parent $resolvedRepoRoot -Child $targetDirectory
Invoke-ExternalCommand -Exe "git" -Arguments @("-C", $resolvedRepoRoot, "add", "--", $relativeTargetPath) | Out-Null

if ([string]::IsNullOrWhiteSpace($CommitMessage)) {
    $CommitMessage = "post: publish $PostName"
}

Invoke-ExternalCommand -Exe "git" -Arguments @("-C", $resolvedRepoRoot, "commit", "-m", $CommitMessage) | Out-Null

$currentBranch = (Invoke-ExternalCommand -Exe "git" -Arguments @("-C", $resolvedRepoRoot, "branch", "--show-current") | Select-Object -First 1).Trim()
if ([string]::IsNullOrWhiteSpace($Branch)) {
    $Branch = $currentBranch
}

if ([string]::IsNullOrWhiteSpace($Branch)) {
    throw "Unable to determine the git branch to push."
}

Write-Host ("Committed imported post on branch: {0}" -f $currentBranch)

if ($SkipPush) {
    Write-Host "Push step skipped."
    return
}

Invoke-ExternalCommand -Exe "git" -Arguments @("-C", $resolvedRepoRoot, "push", $RemoteName, $Branch) | Out-Null
Write-Host ("Pushed branch '{0}' to remote '{1}'." -f $Branch, $RemoteName)
