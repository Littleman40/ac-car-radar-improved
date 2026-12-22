<# :
@echo off
setlocal
title Car Radar Improved installer
set "CARRADARIMPROVED_INSTALLER=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:CARRADARIMPROVED_INSTALLER))"
set "CARRADARIMPROVED_EXIT_CODE=%ERRORLEVEL%"
pause
exit /b %CARRADARIMPROVED_EXIT_CODE%
#>
$ErrorActionPreference = 'Stop'
$PublicFolder = Split-Path -Parent $env:CARRADARIMPROVED_INSTALLER
$AppSource = Join-Path $PublicFolder 'CarRadarImproved'
$AppRelativeFolder = 'apps\lua\CarRadarImproved'

function Write-Done([string]$Text) { Write-Host "    [OK] $Text" -ForegroundColor Green }
function Write-Problem([string]$Text) { Write-Host "    [!]  $Text" -ForegroundColor Yellow }

function Find-AcFolder {
  $candidates = @()
  foreach ($registryKey in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam') {
    try {
      $steamSettings = Get-ItemProperty -Path $registryKey -ErrorAction Stop
      $steamFolder = if ($steamSettings.SteamPath) { $steamSettings.SteamPath } else { $steamSettings.InstallPath }
      if ($steamFolder) {
        $candidates += Join-Path $steamFolder 'steamapps\common\assettocorsa'
        $libraryFile = Join-Path $steamFolder 'steamapps\libraryfolders.vdf'
        if (Test-Path $libraryFile) {
          foreach ($libraryMatch in [regex]::Matches((Get-Content $libraryFile -Raw), '"path"\s+"([^"]+)"')) {
            $candidates += Join-Path ($libraryMatch.Groups[1].Value -replace '\\\\', '\') 'steamapps\common\assettocorsa'
          }
        }
      }
    } catch {}
  }
  foreach ($candidate in $candidates) { if (Test-Path (Join-Path $candidate 'acs.exe')) { return $candidate } }
  return $null
}

function Remove-InstalledFolder([string]$RelativeFolder) {
  $installedFolder = Join-Path $AcPath $RelativeFolder
  if (Test-Path $installedFolder) { Remove-Item $installedFolder -Recurse -Force; Write-Done "removed $installedFolder" }
}

try {
  if (-not (Test-Path (Join-Path $AppSource 'CarRadarImproved.lua'))) {
    Write-Problem 'The CarRadarImproved folder is not next to install.bat. Extract the whole download first.'
    exit 1
  }
  Write-Host ''
  Write-Host '  Car Radar Improved installer' -ForegroundColor Cyan
  Write-Host '    [1] Install or update'
  Write-Host '    [2] Uninstall'
  Write-Host '    [Q] Quit'
  $chosenAction = ''
  while (-not $chosenAction) {
    $choice = (Read-Host '    Your choice').Trim().ToLower()
    if ($choice -eq '1') { $chosenAction = 'install' }
    elseif ($choice -eq '2') { $chosenAction = 'uninstall' }
    elseif ($choice -eq 'q') { exit 0 }
  }

  $AcPath = Find-AcFolder
  if (-not $AcPath) {
    Write-Problem 'Assetto Corsa was not found through Steam.'
    $AcPath = (Read-Host '    Paste the folder that contains acs.exe').Trim('" ')
  }
  if (-not ($AcPath -and (Test-Path (Join-Path $AcPath 'acs.exe')))) {
    Write-Problem "acs.exe was not found in '$AcPath'."
    exit 1
  }
  Write-Done "Assetto Corsa: $AcPath"

  Remove-InstalledFolder $AppRelativeFolder
  if ($chosenAction -eq 'install') {
    $appFolder = Join-Path $AcPath $AppRelativeFolder
    Copy-Item $AppSource $appFolder -Recurse -Force
    Write-Done "copied to $appFolder"
    Write-Host '    Open Car Radar Improved from the CSP apps bar in game.'
  } else {
    Write-Done 'Car Radar Improved is uninstalled.'
  }
  exit 0
} catch {
  Write-Problem "Something went wrong: $($_.Exception.Message)"
  Write-Host '    Close Assetto Corsa and Content Manager, then run install.bat again.'
  exit 1
}
