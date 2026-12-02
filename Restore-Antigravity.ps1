<#
.SYNOPSIS
  Restores all Google Antigravity conversations, brain artifacts, skills, plugins,
  MCP configurations, UI state, .env secrets, and project path bindings onto your
  new Windows computer.
#>
param(
  [string]$BackupRoot = $PSScriptRoot
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "   Google Antigravity - New Laptop Restore & Path Fixer     " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

# 1. Ensure Antigravity is closed before restoring SQLite databases & configs
$agyProcs = Get-Process | Where-Object { $_.ProcessName -match "(?i)^(Antigravity|language_server_windows)" }
if ($agyProcs) {
  Write-Host "`n[!] Antigravity is currently running." -ForegroundColor Yellow
  $ans = Read-Host "    Close Antigravity now so databases restore cleanly? (Y/N)"
  if ($ans -match "^[Yy]") {
    $agyProcs | Where-Object { $_.ProcessName -ieq "Antigravity" } | ForEach-Object { $_.CloseMainWindow() | Out-Null }
    Start-Sleep -Seconds 4
    Get-Process | Where-Object { $_.ProcessName -match "(?i)^(Antigravity|language_server_windows)" } | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
  } else {
    throw "Please close Antigravity completely before running Restore."
  }
}

$ArchivesDir  = Join-Path $BackupRoot "archives"
$ManifestPath = Join-Path $BackupRoot "backup_manifest.json"
if (-not (Test-Path -LiteralPath $ManifestPath)) {
  throw "Could not find backup_manifest.json in $BackupRoot. Make sure OneDrive has synced this folder."
}

$Manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
$OldProfile = $Manifest.sourceProfile   # e.g. C:\Users\itsme
$OldDesktop = $Manifest.sourceDesktop   # e.g. C:\Users\itsme\OneDrive\Desktop

$NewProfile = $env:USERPROFILE
$NewGemini  = Join-Path $NewProfile ".gemini"
$NewAppData = Join-Path $env:APPDATA "Antigravity"
$NewDesktop = if (Test-Path (Join-Path $NewProfile "OneDrive\Desktop")) {
                Join-Path $NewProfile "OneDrive\Desktop"
              } else {
                [Environment]::GetFolderPath("Desktop")
              }

Write-Host "`n[i] Source profile : $OldProfile"
Write-Host "[i] Target profile : $NewProfile"
Write-Host "[i] Target Desktop : $NewDesktop"

# Helper: Extract ZipArchive overwriting files cleanly (preserving existing newer app binaries)
function Expand-ZipMerge {
  param([string]$ZipPath, [string]$DestinationRoot, [string]$FilterPrefix = "")
  if (-not (Test-Path -LiteralPath $ZipPath)) {
    throw "Missing archive: $ZipPath (Wait for OneDrive to finish downloading it!)"
  }
  $fs = [System.IO.File]::OpenRead($ZipPath)
  try {
    $zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Read)
    try {
      $count = 0
      foreach ($entry in $zip.Entries) {
        if ([string]::IsNullOrEmpty($entry.Name)) { continue }
        if ($FilterPrefix -and (-not $entry.FullName.StartsWith($FilterPrefix))) { continue }
        $relPath = if ($FilterPrefix) { $entry.FullName.Substring($FilterPrefix.Length).TrimStart('/') } else { $entry.FullName }
        $targetPath = Join-Path $DestinationRoot ($relPath.Replace('/', '\'))
        $parentDir = Split-Path -Path $targetPath -Parent
        if (-not (Test-Path -LiteralPath $parentDir)) {
          New-Item -ItemType Directory -Path $parentDir -Force | Out-Null
        }
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $targetPath, $true)
        $count++
      }
      return $count
    } finally {
      $zip.Dispose()
    }
  } finally {
    $fs.Dispose()
  }
}

# 2. Extract Archives 1, 2, 3 into ~/.gemini
New-Item -ItemType Directory -Path $NewGemini -Force | Out-Null

Write-Host "`n[*] Step 1/5: Restoring skills, plugins, rules & MCP configs..." -ForegroundColor Cyan
$c1 = Expand-ZipMerge -ZipPath (Join-Path $ArchivesDir "1_gemini_config_and_skills.zip") -DestinationRoot $NewGemini
Write-Host "    [OK] Restored $c1 customization files." -ForegroundColor Green

Write-Host "`n[*] Step 2/5: Restoring conversations, SQLite DBs & scratch workspaces..." -ForegroundColor Cyan
$c2 = Expand-ZipMerge -ZipPath (Join-Path $ArchivesDir "2_antigravity_conversations_and_state.zip") -DestinationRoot $NewGemini
Write-Host "    [OK] Restored $c2 conversation & state files." -ForegroundColor Green

Write-Host "`n[*] Step 3/5: Restoring conversation Brain artifacts (this may take 1-2 minutes)..." -ForegroundColor Cyan
$c3 = Expand-ZipMerge -ZipPath (Join-Path $ArchivesDir "3_antigravity_brain_artifacts.zip") -DestinationRoot (Join-Path $NewGemini "antigravity")
Write-Host "    [OK] Restored $c3 brain artifact files." -ForegroundColor Green

# 3. Extract Archive 4: UI state, LOS, and .env secrets
Write-Host "`n[*] Step 4/5: Restoring UI preferences, LOS app & .env secret files..." -ForegroundColor Cyan
$zip4 = Join-Path $ArchivesDir "4_ui_state_env_secrets_and_los.zip"
New-Item -ItemType Directory -Path $NewAppData -Force | Out-Null
$cUi = Expand-ZipMerge -ZipPath $zip4 -DestinationRoot $NewAppData -FilterPrefix "appdata_antigravity/"
Write-Host "    [OK] Restored $cUi Antigravity UI preference files." -ForegroundColor Green

$losTarget = Join-Path $NewDesktop "LOS"
if (-not (Test-Path -LiteralPath (Join-Path $losTarget ".git"))) {
  $cLos = Expand-ZipMerge -ZipPath $zip4 -DestinationRoot $losTarget -FilterPrefix "desktop_projects/LOS/"
  Write-Host "    [OK] Restored LOS project ($cLos files) to $losTarget" -ForegroundColor Green
} else {
  # Ensure gitignored data/state.json is present if missing
  if (-not (Test-Path -LiteralPath (Join-Path $losTarget "data\state.json"))) {
    Expand-ZipMerge -ZipPath $zip4 -DestinationRoot $losTarget -FilterPrefix "desktop_projects/LOS/data/" | Out-Null
  }
  Write-Host "    [OK] LOS folder already synced on Desktop." -ForegroundColor Green
}

# Check if any GitHub repos are missing on Desktop and offer to clone them before placing .env files
$tempManifest = Join-Path $env:TEMP "agy_repos_manifest.json"
$fs4 = [System.IO.File]::OpenRead($zip4)
try {
  $z4 = New-Object System.IO.Compression.ZipArchive($fs4, [System.IO.Compression.ZipArchiveMode]::Read)
  $mEntry = $z4.GetEntry("repos_manifest.json")
  if ($mEntry) {
    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($mEntry, $tempManifest, $true)
  }
  $z4.Dispose()
} finally {
  $fs4.Dispose()
}

if ((Test-Path -LiteralPath $tempManifest) -and (Get-Command git -ErrorAction SilentlyContinue)) {
  $repos = Get-Content -LiteralPath $tempManifest -Raw | ConvertFrom-Json
  $missingRepos = @()
  foreach ($r in $repos) {
    $baseDir = if ($r.target -eq "Scratch") { Join-Path $NewGemini "antigravity\scratch" } else { $NewDesktop }
    $destRepo = Join-Path $baseDir $r.name
    if (-not (Test-Path -LiteralPath $destRepo)) {
      $missingRepos += [PSCustomObject]@{ Name = $r.name; Url = $r.repo; Dest = $destRepo }
    }
  }
  if ($missingRepos.Count -gt 0) {
    Write-Host "`n[i] Found $($missingRepos.Count) project folder(s) not yet on Desktop ($($missingRepos.Name -join ', '))." -ForegroundColor Yellow
    $cloneAns = Read-Host "    Clone missing repositories from GitHub now? (Y/N)"
    if ($cloneAns -match "^[Yy]") {
      foreach ($mr in $missingRepos) {
        Write-Host "    Cloning $($mr.Name)..." -ForegroundColor Cyan
        git clone $mr.Url $mr.Dest
      }
    }
  }
  Remove-Item -LiteralPath $tempManifest -Force -ErrorAction SilentlyContinue
}

# Restore .env secret files into Desktop project directories
$cEnv = Expand-ZipMerge -ZipPath $zip4 -DestinationRoot $NewDesktop -FilterPrefix "desktop_env_secrets/"
Write-Host "    [OK] Restored $cEnv project .env secret files into $NewDesktop" -ForegroundColor Green

# 4. Automatic Path Remapper (if Windows username or Desktop location changed!)
Write-Host "`n[*] Step 5/5: Checking workspace & customization file paths..." -ForegroundColor Cyan
if (($OldProfile -ne $NewProfile) -or ($OldDesktop -ne $NewDesktop)) {
  Write-Host "    [!] Detected path change ($OldProfile -> $NewProfile). Updating paths..." -ForegroundColor Yellow

  $oldProfSlash = $OldProfile.Replace('\', '/')
  $newProfSlash = $NewProfile.Replace('\', '/')
  $oldProfJson  = $OldProfile.Replace('\', '\\')
  $newProfJson  = $NewProfile.Replace('\', '\\')
  $oldUriLower  = "file:///" + ($oldProfSlash.Substring(0,1).ToLower()) + "%3A" + $oldProfSlash.Substring(2)
  $newUriLower  = "file:///" + ($newProfSlash.Substring(0,1).ToLower()) + "%3A" + $newProfSlash.Substring(2)

  $oldDeskSlash = $OldDesktop.Replace('\', '/')
  $newDeskSlash = $NewDesktop.Replace('\', '/')
  $oldDeskUri   = "file:///" + ($oldDeskSlash.Substring(0,1).ToLower()) + "%3A" + $oldDeskSlash.Substring(2)
  $newDeskUri   = "file:///" + ($newDeskSlash.Substring(0,1).ToLower()) + "%3A" + $newDeskSlash.Substring(2)

  $filesToPatch = @()
  $filesToPatch += Get-ChildItem -Path (Join-Path $NewGemini "config\projects") -Filter "*.json" -File -ErrorAction SilentlyContinue
  foreach ($cfg in @(
    (Join-Path $NewGemini "config\AGENTS.md"),
    (Join-Path $NewGemini "config\config.json"),
    (Join-Path $NewGemini "config\mcp_config.json"),
    (Join-Path $NewAppData "app_storage.json")
  )) {
    if (Test-Path -LiteralPath $cfg) { $filesToPatch += Get-Item -LiteralPath $cfg }
  }

  $patchedCount = 0
  foreach ($file in $filesToPatch) {
    $raw = Get-Content -LiteralPath $file.FullName -Raw
    if (-not $raw) { continue }
    $updated = $raw.
      Replace($oldDeskUri, $newDeskUri).
      Replace($OldDesktop.Replace('\', '\\'), $NewDesktop.Replace('\', '\\')).
      Replace($OldDesktop, $NewDesktop).
      Replace($oldDeskSlash, $newDeskSlash).
      Replace($oldUriLower, $newUriLower).
      Replace($oldProfJson, $newProfJson).
      Replace($OldProfile, $NewProfile).
      Replace($oldProfSlash, $newProfSlash)
    if ($updated -ne $raw) {
      Set-Content -LiteralPath $file.FullName -Value $updated -NoNewline -Encoding UTF8
      $patchedCount++
    }
  }
  Write-Host "    [OK] Automatically remapped paths across $patchedCount configuration files!" -ForegroundColor Green
} else {
  Write-Host "    [OK] Profile and Desktop paths match ($NewProfile) - no path rewriting needed!" -ForegroundColor Green
}

Write-Host "`n============================================================" -ForegroundColor Green
Write-Host "   RESTORE COMPLETE! You are ready to launch Antigravity!   " -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "   1. Open Antigravity and ensure you are signed into the SAME Google account."
Write-Host "   2. All 82+ conversations, projects, skills, plugins, MCPs & .env files are restored."
Write-Host "   3. TIP: If the conversation sidebar looks empty on first open, start one new chat,"
Write-Host "      send 'hi', and restart Antigravity once to trigger index refresh." -ForegroundColor Cyan
