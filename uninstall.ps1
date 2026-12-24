# SlovoKlad uninstaller for Windows PowerShell 5.1+
$ErrorActionPreference = 'Stop'
$InstallDir = if ($env:SLOVOKLAD_INSTALL_DIR) { $env:SLOVOKLAD_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'SlovoKlad' }
$FontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$LauncherDir = Join-Path $InstallDir 'bin'
$FontManifest = Join-Path $InstallDir '.slovoklad-installed-fonts'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$DataDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'SlovoKlad'
$DataDirFile = Join-Path $InstallDir '.slovoklad-data-dir'
if (Test-Path $DataDirFile) {
  $recordedDataDir = (Get-Content -LiteralPath $DataDirFile -Raw).Trim()
  if ($recordedDataDir) { $DataDir = $recordedDataDir }
}

function Read-KeyChoice([string]$Prompt, [string[]]$Choices, [string]$Default) {
  while ($true) {
    $choiceLabels = @($Choices | ForEach-Object {
      if ($_ -eq $Default) { $_.ToUpperInvariant() } else { $_ }
    })
    Write-Host "$Prompt [$($choiceLabels -join '/')]" -NoNewline
    if ([Console]::IsInputRedirected) {
      $answer = Read-Host
    } else {
      $key = [Console]::ReadKey($true)
      $answer = [string]$key.KeyChar
      if ([string]::IsNullOrEmpty($answer)) { continue }
      Write-Host $answer
    }
    $answer = $answer.Trim().ToLowerInvariant()
    if ([string]::IsNullOrEmpty($answer)) { $answer = $Default }
    if ($Choices -contains $answer) { return $answer }
    Write-Host "Please choose one of: $($Choices -join ', ')."
  }
}
function Info([string]$Message) { Write-Host "[SlovoKlad] $Message" -ForegroundColor Cyan }
if (-not (Test-Path $InstallDir)) {
  throw "SlovoKlad installation not found at $InstallDir. Set SLOVOKLAD_INSTALL_DIR if you used a custom location."
}
if (-not (Test-Path (Join-Path $InstallDir '.slovoklad-install-marker'))) {
  throw "No SlovoKlad installer marker found in $InstallDir; refusing to remove this directory."
}

Write-Host ''
Write-Host 'This removes SlovoKlad program files, launchers, and fonts installed by its installer.'
Write-Host "Personal data folders are never removed (default: $DataDir)."
Write-Host 'Ghostty personal settings will be preserved.'
$answer = if ($env:SLOVOKLAD_UNINSTALL_CONFIRM) {
  $env:SLOVOKLAD_UNINSTALL_CONFIRM.Trim().ToLowerInvariant()
} else {
  Read-KeyChoice 'Continue with uninstall?' @('y','n') 'n'
}
if ($answer -notin @('y','yes')) {
  Info 'Uninstall cancelled.'
  return
}

# Remove only the two shortcuts created by the installer.
$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
Remove-Item (Join-Path $StartMenuDir 'SlovoKlad.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path $DesktopDir 'SlovoKlad.lnk') -Force -ErrorAction SilentlyContinue

# Remove only PATH entries that point to this installation's launcher directory.
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$keptEntries = @($userPath -split ';' | Where-Object {
  $_ -and ([IO.Path]::GetFullPath($_.TrimEnd('\')) -ine [IO.Path]::GetFullPath($LauncherDir.TrimEnd('\')))
})
[Environment]::SetEnvironmentVariable('Path', ($keptEntries -join ';'), 'User')

# Remove fonts only when the user explicitly opts in. The manifest contains
# only fonts installed by this installer, never pre-existing user fonts.
$RemoveFonts = $env:SLOVOKLAD_UNINSTALL_REMOVE_FONTS
if (Test-Path $FontManifest) {
  if ([string]::IsNullOrWhiteSpace($RemoveFonts)) {
    $RemoveFonts = Read-KeyChoice 'Also remove fonts installed by SlovoKlad?' @('y','n') 'n'
  }
  if ($RemoveFonts -in @('y','Y','yes','YES','1','true','TRUE')) {
    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    foreach ($manifestLine in (Get-Content $FontManifest | Where-Object { $_ })) {
      $parts = $manifestLine -split '\|', 2
      $fontPath = $parts[0]
      $fullFontPath = [IO.Path]::GetFullPath($fontPath)
      $fontRoot = [IO.Path]::GetFullPath($FontDir).TrimEnd('\') + '\'
      if (-not $fullFontPath.StartsWith($fontRoot, [StringComparison]::OrdinalIgnoreCase)) {
        Write-Warning "Ignoring font path outside the user font directory: $fullFontPath"
        continue
      }
      if ($parts.Count -gt 1 -and $parts[1]) {
        $displayName = $parts[1]
      } else {
        # Backward compatibility with manifests created by earlier installer revisions.
        $displayName = [IO.Path]::GetFileNameWithoutExtension($fullFontPath) + ' (TrueType)'
      }
      $registered = Get-ItemProperty -Path $regPath -Name $displayName -ErrorAction SilentlyContinue
      if ($registered -and $registered.PSObject.Properties[$displayName] -and
          [string]$registered.PSObject.Properties[$displayName].Value -ieq $fullFontPath) {
        Remove-ItemProperty -Path $regPath -Name $displayName -ErrorAction SilentlyContinue
      }
      Remove-Item -LiteralPath $fullFontPath -Force -ErrorAction SilentlyContinue
    }
    Info 'Removed fonts installed by SlovoKlad.'
  } else {
    Info 'Keeping fonts installed by SlovoKlad.'
  }
}
# Back up Ghostty config, then remove only SlovoKlad's marked block.
$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if (Test-Path $GhosttyConfig) {
  $configText = Get-Content -LiteralPath $GhosttyConfig -Raw
  $pattern = '(?ms)^# >>> SLOVOKLAD MANAGED SETTINGS >>>\r?\n.*?^# <<< SLOVOKLAD MANAGED SETTINGS <<<\r?\n?'
  if ($configText -match $pattern) {
    Copy-Item $GhosttyConfig "$GhosttyConfig.pre-uninstall-$Stamp"
    $updated = [regex]::Replace($configText, $pattern, '')
    Set-Content -LiteralPath $GhosttyConfig -Value $updated -NoNewline -Encoding UTF8
    Info "Removed the managed Ghostty block (backup: $GhosttyConfig.pre-uninstall-$Stamp)."
  }
}

Remove-Item -LiteralPath $InstallDir -Recurse -Force
Info 'SlovoKlad program files and installer-created launchers have been removed.'
Info "Personal data was kept at: $DataDir"
Info 'Any iTerm2 profile changes or imported key mappings must be reviewed manually; this uninstaller does not alter iTerm2.'
Info 'Open a new terminal session to refresh PATH.'
