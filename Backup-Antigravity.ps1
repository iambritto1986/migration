<#
.SYNOPSIS
  Packages all Google Antigravity conversations, brain artifacts, skills, plugins,
  MCP configurations, UI state, .env secrets, and local project state into compressed
  archives inside OneDrive for seamless migration to a new Windows computer.
#>
param(
  [switch]$AllowLiveSnapshot,
  [string]$BackupRoot = (Join-Path $env:USERPROFILE "OneDrive\Antigravity_Migration_Backup")
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "   Google Antigravity - Full Laptop Migration Backup        " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 1. Check if Antigravity is running (unless -AllowLiveSnapshot is passed)
if (-not $AllowLiveSnapshot) {
  $agyProcs = Get-Process | Where-Object { $_.ProcessName -match "(?i)^(Antigravity|language_server_windows)" }
  if ($agyProcs) {
    Write-Host "`n[!] Antigravity is currently running ($($agyProcs.Count) processes)." -ForegroundColor Yellow
    Write-Host "    Closing Antigravity ensures SQLite conversation databases flush cleanly." -ForegroundColor Yellow
    $ans = Read-Host "    Would you like this script to close Antigravity now? (Y/N)"
    if ($ans -match "^[Yy]") {
      $agyProcs | Where-Object { $_.ProcessName -ieq "Antigravity" } | ForEach-Object { $_.CloseMainWindow() | Out-Null }
      Start-Sleep -Seconds 4
      Get-Process | Where-Object { $_.ProcessName -match "(?i)^(Antigravity|language_server_windows)" } | Stop-Process -Force -ErrorAction SilentlyContinue
      Start-Sleep -Seconds 2
      Write-Host "    [OK] Antigravity closed cleanly." -ForegroundColor Green
    } else {
      Write-Host "    [i] Proceeding with live shared-read snapshot..." -ForegroundColor Yellow
    }
  }
}

$UserProfilePath = $env:USERPROFILE
$GeminiDir       = Join-Path $UserProfilePath ".gemini"
$AppDataAgy      = Join-Path $env:APPDATA "Antigravity"
$DesktopDir      = if (Test-Path (Join-Path $UserProfilePath "OneDrive\Desktop")) {
                     Join-Path $UserProfilePath "OneDrive\Desktop"
                   } else {
                     [Environment]::GetFolderPath("Desktop")
                   }

$ArchivesDir = Join-Path $BackupRoot "archives"
$StagingDir  = Join-Path $env:TEMP ("agy_migration_staging_" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $ArchivesDir -Force | Out-Null
New-Item -ItemType Directory -Path $StagingDir -Force | Out-Null

# Helper: Add file to ZipArchive using FileShare.ReadWrite so locked/WAL files never fail
function Add-FileToZip {
  param(
    [System.IO.Compression.ZipArchive]$Zip,
    [string]$SourcePath,
    [string]$EntryName
  )
  $normalizedEntry = $EntryName.Replace('\', '/').TrimStart('/')
  $entry = $Zip.CreateEntry($normalizedEntry, [System.IO.Compression.CompressionLevel]::Fastest)
  try {
    $entry.LastWriteTime = (Get-Item -LiteralPath $SourcePath -Force).LastWriteTime
  } catch {}
  $inStream = [System.IO.File]::Open($SourcePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
  try {
    $outStream = $entry.Open()
    try {
      $inStream.CopyTo($outStream)
    } finally {
      $outStream.Dispose()
    }
  } finally {
    $inStream.Dispose()
  }
}

# Helper: Recursively add directory to ZipArchive
function Add-DirectoryToZip {
  param(
    [System.IO.Compression.ZipArchive]$Zip,
    [string]$SourceDir,
    [string]$EntryPrefix,
    [string[]]$ExcludeSubdirs = @()
  )
  if (-not (Test-Path -LiteralPath $SourceDir)) { return @{ Files = 0; Bytes = 0L } }
  $rootFull = (Get-Item -LiteralPath $SourceDir -Force).FullName.TrimEnd('\')
  $filesAdded = 0
  $bytesAdded = 0L

  $allFiles = Get-ChildItem -LiteralPath $rootFull -Recurse -File -Force -ErrorAction SilentlyContinue
  foreach ($f in $allFiles) {
    $rel = $f.FullName.Substring($rootFull.Length).TrimStart('\')
    $topSeg = ($rel -split '\\')[0]
    if ($ExcludeSubdirs -contains $topSeg) { continue }
    $entryPath = if ($EntryPrefix) { "$EntryPrefix/$rel" } else { $rel }
    try {
      Add-FileToZip -Zip $Zip -SourcePath $f.FullName -EntryName $entryPath
      $filesAdded++
      $bytesAdded += $f.Length
    } catch {
      Write-Warning "Skipped unreadable file: $($f.FullName) ($($_.Exception.Message))"
    }
  }
  return @{ Files = $filesAdded; Bytes = $bytesAdded }
}

$manifestSummary = [ordered]@{
  createdAt      = (Get-Date).ToString("o")
  sourceMachine  = $env:COMPUTERNAME
  sourceUsername = $env:USERNAME
  sourceProfile  = $UserProfilePath
  sourceDesktop  = $DesktopDir
  liveSnapshot   = [bool]$AllowLiveSnapshot
  archives       = @()
}

function Save-StagedZip {
  param([string]$ZipName, [scriptblock]$PopulateBlock)
  $stagedZip = Join-Path $StagingDir $ZipName
  $finalZip  = Join-Path $ArchivesDir $ZipName
  Write-Host "`n[*] Building $ZipName ..." -ForegroundColor Cyan

  $fs = [System.IO.File]::Open($stagedZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite)
  $stats = @{ Files = 0; Bytes = 0L }
  try {
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
    try {
      $stats = & $PopulateBlock $zip
    } finally {
      $zip.Dispose()
    }
  } finally {
    $fs.Dispose()
  }

  Move-Item -LiteralPath $stagedZip -Destination $finalZip -Force
  $zipInfo = Get-Item -LiteralPath $finalZip
  $hash = (Get-FileHash -LiteralPath $finalZip -Algorithm SHA256).Hash
  $compMB = [math]::Round($zipInfo.Length / 1MB, 2)
  $rawMB  = [math]::Round($stats.Bytes / 1MB, 2)
  Write-Host "    [OK] $ZipName -> $($stats.Files) files ($rawMB MB raw -> $compMB MB zipped)" -ForegroundColor Green

  $script:manifestSummary.archives += [ordered]@{
    fileName        = $ZipName
    fileCount       = $stats.Files
    uncompressedMB  = $rawMB
    compressedMB    = $compMB
    sha256          = $hash
  }
}

try {
  # ARCHIVE 1: Global Config, Plugins, Custom Skills, MCP Config, Project Definitions
  Save-StagedZip -ZipName "1_gemini_config_and_skills.zip" -PopulateBlock {
    param($zip)
    $s1 = Add-DirectoryToZip -Zip $zip -SourceDir (Join-Path $GeminiDir "config") -EntryPrefix "config"
    $s2 = Add-DirectoryToZip -Zip $zip -SourceDir (Join-Path $GeminiDir "skills") -EntryPrefix "skills"
    return @{ Files = ($s1.Files + $s2.Files); Bytes = ($s1.Bytes + $s2.Bytes) }
  }

  # ARCHIVE 2: Antigravity Conversations, SQLite DBs, Annotations, Scratch Repos & IDE State
  Save-StagedZip -ZipName "2_antigravity_conversations_and_state.zip" -PopulateBlock {
    param($zip)
    $totalFiles = 0
    $totalBytes = 0L
    $agyDir = Join-Path $GeminiDir "antigravity"
    $subDirs = @("conversations", "annotations", "chapter_titles", "knowledge", "plugin_data", "sidecar_data", "voice_chats", "scratch")
    foreach ($sd in $subDirs) {
      $res = Add-DirectoryToZip -Zip $zip -SourceDir (Join-Path $agyDir $sd) -EntryPrefix "antigravity/$sd"
      $totalFiles += $res.Files
      $totalBytes += $res.Bytes
    }
    # Root DB & state files in .gemini/antigravity
    Get-ChildItem -LiteralPath $agyDir -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
      Add-FileToZip -Zip $zip -SourcePath $_.FullName -EntryName "antigravity/$($_.Name)"
      $totalFiles++
      $totalBytes += $_.Length
    }
    # Also include .gemini/antigravity-ide state & conversations (skipping bin, builtin, crashes)
    $ideDir = Join-Path $GeminiDir "antigravity-ide"
    if (Test-Path -LiteralPath $ideDir) {
      $resIde = Add-DirectoryToZip -Zip $zip -SourceDir $ideDir -EntryPrefix "antigravity-ide" -ExcludeSubdirs @("bin", "builtin", "crashes", "cache")
      $totalFiles += $resIde.Files
      $totalBytes += $resIde.Bytes
    }
    return @{ Files = $totalFiles; Bytes = $totalBytes }
  }

  # ARCHIVE 3: Antigravity Brain (All Conversation Artifacts, Plans, Screenshots, Logs)
  Save-StagedZip -ZipName "3_antigravity_brain_artifacts.zip" -PopulateBlock {
    param($zip)
    $brainDir = Join-Path $GeminiDir "antigravity\brain"
    return (Add-DirectoryToZip -Zip $zip -SourceDir $brainDir -EntryPrefix "brain")
  }

  # ARCHIVE 4: Desktop UI State, All Git-Ignored .env Secrets, LOS App Bundle & Repo Manifest
  Save-StagedZip -ZipName "4_ui_state_env_secrets_and_los.zip" -PopulateBlock {
    param($zip)
    $totalFiles = 0
    $totalBytes = 0L

    # 4a. AppData\Roaming\Antigravity lightweight UI preferences (skipping 650MB GPU/Browser caches)
    if (Test-Path -LiteralPath $AppDataAgy) {
      foreach ($uiFile in @("app_storage.json", "Preferences", "window_state.json", "Local State")) {
        $p = Join-Path $AppDataAgy $uiFile
        if (Test-Path -LiteralPath $p) {
          $fi = Get-Item -LiteralPath $p -Force
          Add-FileToZip -Zip $zip -SourcePath $fi.FullName -EntryName "appdata_antigravity/$uiFile"
          $totalFiles++
          $totalBytes += $fi.Length
        }
      }
      $lsDir = Join-Path $AppDataAgy "Local Storage"
      if (Test-Path -LiteralPath $lsDir) {
        $rLs = Add-DirectoryToZip -Zip $zip -SourceDir $lsDir -EntryPrefix "appdata_antigravity/Local Storage"
        $totalFiles += $rLs.Files
        $totalBytes += $rLs.Bytes
      }
    }

    # 4b. Git-ignored .env* secret files across Desktop projects (up to depth 3, skipping node_modules)
    if (Test-Path -LiteralPath $DesktopDir) {
      $deskFull = (Get-Item -LiteralPath $DesktopDir -Force).FullName.TrimEnd('\')
      $envFiles = Get-ChildItem -LiteralPath $deskFull -Filter ".env*" -Recurse -Depth 3 -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch "\\node_modules\\" }
      foreach ($ef in $envFiles) {
        $rel = $ef.FullName.Substring($deskFull.Length).TrimStart('\')
        Add-FileToZip -Zip $zip -SourcePath $ef.FullName -EntryName "desktop_env_secrets/$rel"
        $totalFiles++
        $totalBytes += $ef.Length
      }

      # 4c. Full LOS directory (includes .git history + gitignored data/state.json & uploads)
      $losDir = Join-Path $deskFull "LOS"
      if (Test-Path -LiteralPath $losDir) {
        $rLos = Add-DirectoryToZip -Zip $zip -SourceDir $losDir -EntryPrefix "desktop_projects/LOS" -ExcludeSubdirs @("node_modules")
        $totalFiles += $rLos.Files
        $totalBytes += $rLos.Bytes
      }
    }

    # 4d. Repository manifest for automatic cloning on new machine if needed
    $reposManifest = @(
      @{ name = "App_ClaimsCoda";      target = "Desktop"; repo = "https://github.com/iambritto1986/Claims_Coda.git" },
      @{ name = "App_Org_Intelligence"; target = "Desktop"; repo = "https://github.com/iambritto1986/Org_intelligence-.git" },
      @{ name = "App_Precision_Match"; target = "Desktop"; repo = "https://github.com/iambritto1986/precision-match.git" },
      @{ name = "App_Product_Planner"; target = "Desktop"; repo = "https://github.com/iambritto1986/Backlog_Prioritisation.git" },
      @{ name = "Bubba";               target = "Desktop"; repo = "https://github.com/iambritto1986/Bubba.git" },
      @{ name = "Daily_App";           target = "Desktop"; repo = "https://github.com/iambritto1986/Still_Waters.git" },
      @{ name = "LOS";                 target = "Desktop"; repo = "https://github.com/iambritto1986/LOS.git" },
      @{ name = "iambritto1986";       target = "Scratch"; repo = "https://github.com/iambritto1986/iambritto1986.git" },
      @{ name = "iambritto1986.github.io"; target = "Scratch"; repo = "https://github.com/iambritto1986/iambritto1986.github.io.git" }
    )
    $reposJsonPath = Join-Path $StagingDir "repos_manifest.json"
    $reposManifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $reposJsonPath -Encoding UTF8
    Add-FileToZip -Zip $zip -SourcePath $reposJsonPath -EntryName "repos_manifest.json"
    $totalFiles++

    return @{ Files = $totalFiles; Bytes = $totalBytes }
  }

  $manifestPath = Join-Path $BackupRoot "backup_manifest.json"
  $manifestSummary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

  Write-Host "`n============================================================" -ForegroundColor Green
  Write-Host "   BACKUP COMPLETE! Saved to:                               " -ForegroundColor Green
  Write-Host "   $BackupRoot" -ForegroundColor White
  Write-Host "============================================================" -ForegroundColor Green
  Write-Host "   Wait for OneDrive to show a green checkmark on 'Antigravity_Migration_Backup'"
  Write-Host "   before shutting down this laptop." -ForegroundColor Cyan

} finally {
  if (Test-Path -LiteralPath $StagingDir) {
    Remove-Item -LiteralPath $StagingDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
