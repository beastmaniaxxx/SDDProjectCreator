@echo off
setlocal EnableExtensions
set "SDD_SELF=%~f0"
set "SDD_TARGET_ROOT=%~1"
if not defined SDD_TARGET_ROOT set "SDD_TARGET_ROOT=%CD%"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $lines=Get-Content -LiteralPath $env:SDD_SELF; $marker='# POWERSHELL_PAYLOAD'; $idx=[Array]::IndexOf($lines,$marker); if ($idx -lt 0) { throw 'PowerShell payload marker not found.' }; $code=($lines[($idx+1)..($lines.Length-1)] -join [Environment]::NewLine); & ([scriptblock]::Create($code))"
exit /b %ERRORLEVEL%

# POWERSHELL_PAYLOAD
$ErrorActionPreference = 'Stop'

function Write-Step([string]$Message) {
  Write-Host "[SDD agents] $Message"
}

function Resolve-TargetRoot([string]$Path) {
  if ([string]::IsNullOrWhiteSpace($Path)) {
    $Path = (Get-Location).Path
  }
  $full = [System.IO.Path]::GetFullPath($Path)
  if (-not (Test-Path -LiteralPath $full)) {
    New-Item -ItemType Directory -Force -Path $full | Out-Null
  }
  return (Resolve-Path -LiteralPath $full).Path
}

$Root = Resolve-TargetRoot $env:SDD_TARGET_ROOT
Set-Location -LiteralPath $Root
Write-Step "Target root: $Root"

function Resolve-InRoot([string]$Path) {
  $full = [System.IO.Path]::GetFullPath((Join-Path $Root $Path))
  if (-not ($full.Equals($Root, [System.StringComparison]::OrdinalIgnoreCase) -or $full.StartsWith($Root + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase))) {
    throw "Path escapes target root: $Path -> $full"
  }
  return $full
}

function Get-RelativePathCompat([string]$Base, [string]$Child) {
  $baseFull = [System.IO.Path]::GetFullPath($Base).TrimEnd('\') + '\'
  $childFull = [System.IO.Path]::GetFullPath($Child)
  if (-not $childFull.StartsWith($baseFull, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Child path is not under base: $Child"
  }
  return $childFull.Substring($baseFull.Length)
}

function Test-ReparsePoint([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $false }
  $item = Get-Item -LiteralPath $Path -Force
  return (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Merge-Directory([string]$SourceRel, [string]$DestRel, [string]$BackupRoot) {
  $src = Resolve-InRoot $SourceRel
  if (-not (Test-Path -LiteralPath $src)) {
    return @{ BackedUp = 0; Moved = 0; Overwritten = 0; Kept = 0 }
  }

  if (Test-ReparsePoint $src) {
    Write-Step "Skip existing link: $SourceRel"
    return @{ BackedUp = 0; Moved = 0; Overwritten = 0; Kept = 0 }
  }

  $destRoot = Resolve-InRoot $DestRel
  New-Item -ItemType Directory -Force -Path $destRoot | Out-Null

  $backupDest = Join-Path $BackupRoot $SourceRel
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $backupDest) | Out-Null
  Copy-Item -LiteralPath $src -Destination $backupDest -Recurse -Force

  $moved = 0
  $overwritten = 0
  $kept = 0

  Get-ChildItem -LiteralPath $src -Directory -Recurse -Force | ForEach-Object {
    $relDir = Get-RelativePathCompat $src $_.FullName
    New-Item -ItemType Directory -Force -Path (Join-Path $destRoot $relDir) | Out-Null
  }

  Get-ChildItem -LiteralPath $src -File -Recurse -Force | ForEach-Object {
    $rel = Get-RelativePathCompat $src $_.FullName
    $dest = Join-Path $destRoot $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null

    if (Test-Path -LiteralPath $dest) {
      $dstItem = Get-Item -LiteralPath $dest -Force
      if ($_.LastWriteTimeUtc -gt $dstItem.LastWriteTimeUtc -or $_.Length -gt $dstItem.Length) {
        Move-Item -LiteralPath $_.FullName -Destination $dest -Force
        $overwritten++
      } else {
        Remove-Item -LiteralPath $_.FullName -Force
        $kept++
      }
    } else {
      Move-Item -LiteralPath $_.FullName -Destination $dest
      $moved++
    }
  }

  Remove-Item -LiteralPath $src -Recurse -Force
  return @{ BackedUp = 1; Moved = $moved; Overwritten = $overwritten; Kept = $kept }
}

function Remove-EmptyConfigFolder([string]$FolderRel) {
  $folder = Resolve-InRoot $FolderRel
  if (-not (Test-Path -LiteralPath $folder)) { return }
  $children = @(Get-ChildItem -LiteralPath $folder -Force)
  if ($children.Count -eq 0) {
    Remove-Item -LiteralPath $folder -Force
  }
}

function New-Junction([string]$LinkRel, [string]$TargetRel) {
  $link = Resolve-InRoot $LinkRel
  $target = Resolve-InRoot $TargetRel
  New-Item -ItemType Directory -Force -Path $target | Out-Null

  if (Test-Path -LiteralPath $link) {
    if (Test-ReparsePoint $link) {
      Remove-Item -LiteralPath $link -Force
    } else {
      throw "Cannot create junction because a real path already exists: $LinkRel"
    }
  }

  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $link) | Out-Null
  cmd /c mklink /J "$link" "$target" | Out-Null
}

function Add-GitIgnoreEntries([string[]]$Entries) {
  $gitignore = Resolve-InRoot '.gitignore'
  $existing = @()
  if (Test-Path -LiteralPath $gitignore) {
    $existing = @(Get-Content -LiteralPath $gitignore)
  }

  $toAdd = @()
  foreach ($entry in $Entries) {
    if ($existing -notcontains $entry) {
      $toAdd += $entry
    }
  }

  if ($toAdd.Count -eq 0) { return }

  if ((Test-Path -LiteralPath $gitignore) -and $existing.Count -gt 0 -and $existing[-1] -ne '') {
    Add-Content -LiteralPath $gitignore -Value ''
  }
  Add-Content -LiteralPath $gitignore -Value $toAdd
}

New-Item -ItemType Directory -Force -Path (Resolve-InRoot '.agents') | Out-Null
New-Item -ItemType Directory -Force -Path (Resolve-InRoot '.agents\skills') | Out-Null
New-Item -ItemType Directory -Force -Path (Resolve-InRoot '.agents\agents') | Out-Null

$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupRoot = Resolve-InRoot ".migration-backups\agents-consolidation-$timestamp"
New-Item -ItemType Directory -Force -Path $backupRoot | Out-Null

$mappings = @(
  @{ Source = '.claude\skills'; Dest = '.agents\skills' },
  @{ Source = '.cursor\skills'; Dest = '.agents\skills' },
  @{ Source = '.gemini\skills'; Dest = '.agents\skills' },
  @{ Source = '.gemini\agents'; Dest = '.agents\agents' },
  @{ Source = '.codex\agents'; Dest = '.agents\agents' },
  @{ Source = '.github\skills'; Dest = '.agents\skills' }
)

$totalBackedUp = 0
$totalMoved = 0
$totalOverwritten = 0
$totalKept = 0

foreach ($m in $mappings) {
  $result = Merge-Directory $m.Source $m.Dest $backupRoot
  $totalBackedUp += $result.BackedUp
  $totalMoved += $result.Moved
  $totalOverwritten += $result.Overwritten
  $totalKept += $result.Kept
}

foreach ($folder in '.claude', '.cursor', '.gemini', '.codex', '.github') {
  Remove-EmptyConfigFolder $folder
  New-Item -ItemType Directory -Force -Path (Resolve-InRoot $folder) | Out-Null
}

New-Junction '.claude\skills' '.agents\skills'
New-Junction '.cursor\skills' '.agents\skills'
New-Junction '.gemini\skills' '.agents\skills'
New-Junction '.gemini\agents' '.agents\agents'
New-Junction '.github\skills' '.agents\skills'
New-Junction '.codex\agents' '.agents\agents'

Add-GitIgnoreEntries @(
  '.claude/skills/',
  '.cursor/skills/',
  '.gemini/skills/',
  '.gemini/agents/',
  '.codex/agents/',
  '.github/skills/',
  '.migration-backups/'
)

Write-Step "Backup: $backupRoot"
Write-Step "Source directories backed up: $totalBackedUp"
Write-Step "Files moved as new: $totalMoved"
Write-Step "Files overwritten: $totalOverwritten"
Write-Step "Existing files kept: $totalKept"

$links = '.claude\skills', '.cursor\skills', '.gemini\skills', '.gemini\agents', '.codex\agents', '.github\skills'
foreach ($linkRel in $links) {
  $item = Get-Item -LiteralPath (Resolve-InRoot $linkRel) -Force
  Write-Step ("Junction: {0} -> {1}" -f $linkRel, ($item.Target -join ','))
}

if (Test-Path -LiteralPath (Resolve-InRoot '.git')) {
  Write-Step 'git status --short --untracked-files=all'
  git status --short --untracked-files=all
} else {
  Write-Step 'No .git directory found; skipped git status.'
}
