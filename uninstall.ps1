# SlovoKlad Windows uninstaller (PowerShell 5.1+)
$ErrorActionPreference = 'Stop'
$InstallDir = if ($env:SLOVOKLAD_INSTALL_DIR) { $env:SLOVOKLAD_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'SlovoKlad' }
$Marker = Join-Path $InstallDir '.slovoklad-install-marker'
if (-not (Test-Path $Marker)) { throw "No installer-managed SlovoKlad installation found at $InstallDir." }

$DataDirFile = Join-Path $InstallDir '.slovoklad-data-dir'
$DataDir = if (Test-Path $DataDirFile) { Get-Content $DataDirFile -Raw } else { '(unknown)' }
Write-Host "This will remove SlovoKlad from $InstallDir." -ForegroundColor Cyan
Write-Host "Personal data will be preserved at $DataDir."
$answer = Read-Host 'Continue? [y/N]'
if ($answer -notmatch '^(?i)y$') { return }
$keepFonts = Read-Host 'Keep installed fonts? [Y/n]'
$removeFonts = $keepFonts -match '^(?i)n$'
$BinDirFile = Join-Path $InstallDir '.slovoklad-bin-dir'
$BinDir = if (Test-Path $BinDirFile) { (Get-Content $BinDirFile -Raw).Trim() } else { Join-Path $InstallDir 'bin' }
$FontDirFile = Join-Path $InstallDir '.slovoklad-font-dir'
$FontDir = if (Test-Path $FontDirFile) { (Get-Content $FontDirFile -Raw).Trim() } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
if ((Test-Path $Launcher) -and (Select-String -Path $Launcher -SimpleMatch $InstallDir -Quiet)) {
  Remove-Item -LiteralPath $Launcher -Force
}

$FontManifest = Join-Path $InstallDir '.slovoklad-installed-fonts'
$FontRegistry = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
if ($removeFonts -and (Test-Path $FontManifest)) {
  foreach ($line in Get-Content $FontManifest) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $parts = $line -split '\|', 2
    if ($parts.Count -ne 2) { continue }
    $fontPath, $displayName = $parts
    $fontRoot = [IO.Path]::GetFullPath($FontDir).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    try { $resolvedFontPath = [IO.Path]::GetFullPath($fontPath) } catch { continue }
    if (-not $resolvedFontPath.StartsWith($fontRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
    $registered = Get-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
    if ($registered -and $registered.PSObject.Properties[$displayName] -and
        [string]$registered.$displayName -eq $fontPath) {
      Remove-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $fontPath -Force -ErrorAction SilentlyContinue
    }
  }
}

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if (Test-Path $GhosttyConfig) {
  $config = Get-Content $GhosttyConfig -Raw
  $updated = [regex]::Replace($config, '(?ms)^# >>> SLOVOKLAD MANAGED SETTINGS >>>\r?\n.*?^# <<< SLOVOKLAD MANAGED SETTINGS <<<\r?\n?', '')
  if ($updated -ne $config) { Set-Content -Path $GhosttyConfig -Value $updated -NoNewline }
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$entries = @($userPath -split ';' | Where-Object { $_ -and $_ -ne $BinDir })
[Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')

$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
$WshShell = New-Object -ComObject WScript.Shell
foreach ($shortcutPath in @((Join-Path $StartMenuDir 'SlovoKlad.lnk'), (Join-Path $DesktopDir 'SlovoKlad.lnk'))) {
  if (Test-Path $shortcutPath) {
    $shortcut = $WshShell.CreateShortcut($shortcutPath)
    if ($shortcut.TargetPath -like "$InstallDir*" -or $shortcut.Arguments -like "*$InstallDir*") {
      Remove-Item -LiteralPath $shortcutPath -Force
    }
  }
}

Remove-Item -LiteralPath $InstallDir -Recurse -Force
Write-Host 'SlovoKlad application removed. Personal data was preserved.' -ForegroundColor Cyan
) { return }
$keepFonts = Read-Host 'Keep installed fonts? [Y/n]'
$removeFonts = $keepFonts -match '^(?i)n

$BinDirFile = Join-Path $InstallDir '.slovoklad-bin-dir'
$BinDir = if (Test-Path $BinDirFile) { (Get-Content $BinDirFile -Raw).Trim() } else { Join-Path $InstallDir 'bin' }
$FontDirFile = Join-Path $InstallDir '.slovoklad-font-dir'
$FontDir = if (Test-Path $FontDirFile) { (Get-Content $FontDirFile -Raw).Trim() } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
if ((Test-Path $Launcher) -and (Select-String -Path $Launcher -SimpleMatch $InstallDir -Quiet)) {
  Remove-Item -LiteralPath $Launcher -Force
}

$FontManifest = Join-Path $InstallDir '.slovoklad-installed-fonts'
$FontRegistry = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
if (Test-Path $FontManifest) {
  foreach ($line in Get-Content $FontManifest) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $parts = $line -split '\|', 2
    if ($parts.Count -ne 2) { continue }
    $fontPath, $displayName = $parts
    $fontRoot = [IO.Path]::GetFullPath($FontDir).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    try { $resolvedFontPath = [IO.Path]::GetFullPath($fontPath) } catch { continue }
    if (-not $resolvedFontPath.StartsWith($fontRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
    $registered = Get-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
    if ($registered -and $registered.PSObject.Properties[$displayName] -and
        [string]$registered.$displayName -eq $fontPath) {
      Remove-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $fontPath -Force -ErrorAction SilentlyContinue
    }
  }
}

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if (Test-Path $GhosttyConfig) {
  $config = Get-Content $GhosttyConfig -Raw
  $updated = [regex]::Replace($config, '(?ms)^# >>> SLOVOKLAD MANAGED SETTINGS >>>\r?\n.*?^# <<< SLOVOKLAD MANAGED SETTINGS <<<\r?\n?', '')
  if ($updated -ne $config) { Set-Content -Path $GhosttyConfig -Value $updated -NoNewline }
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$entries = @($userPath -split ';' | Where-Object { $_ -and $_ -ne $BinDir })
[Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')

$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
$WshShell = New-Object -ComObject WScript.Shell
foreach ($shortcutPath in @((Join-Path $StartMenuDir 'SlovoKlad.lnk'), (Join-Path $DesktopDir 'SlovoKlad.lnk'))) {
  if (Test-Path $shortcutPath) {
    $shortcut = $WshShell.CreateShortcut($shortcutPath)
    if ($shortcut.TargetPath -like "$InstallDir*" -or $shortcut.Arguments -like "*$InstallDir*") {
      Remove-Item -LiteralPath $shortcutPath -Force
    }
  }
}

Remove-Item -LiteralPath $InstallDir -Recurse -Force
Write-Host 'SlovoKlad application removed. Personal data was preserved.' -ForegroundColor Cyan


$BinDirFile = Join-Path $InstallDir '.slovoklad-bin-dir'
$BinDir = if (Test-Path $BinDirFile) { (Get-Content $BinDirFile -Raw).Trim() } else { Join-Path $InstallDir 'bin' }
$FontDirFile = Join-Path $InstallDir '.slovoklad-font-dir'
$FontDir = if (Test-Path $FontDirFile) { (Get-Content $FontDirFile -Raw).Trim() } else { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
if ((Test-Path $Launcher) -and (Select-String -Path $Launcher -SimpleMatch $InstallDir -Quiet)) {
  Remove-Item -LiteralPath $Launcher -Force
}

$FontManifest = Join-Path $InstallDir '.slovoklad-installed-fonts'
$FontRegistry = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
if (Test-Path $FontManifest) {
  foreach ($line in Get-Content $FontManifest) {
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $parts = $line -split '\|', 2
    if ($parts.Count -ne 2) { continue }
    $fontPath, $displayName = $parts
    $fontRoot = [IO.Path]::GetFullPath($FontDir).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    try { $resolvedFontPath = [IO.Path]::GetFullPath($fontPath) } catch { continue }
    if (-not $resolvedFontPath.StartsWith($fontRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
    $registered = Get-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
    if ($registered -and $registered.PSObject.Properties[$displayName] -and
        [string]$registered.$displayName -eq $fontPath) {
      Remove-ItemProperty -Path $FontRegistry -Name $displayName -ErrorAction SilentlyContinue
      Remove-Item -LiteralPath $fontPath -Force -ErrorAction SilentlyContinue
    }
  }
}

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if (Test-Path $GhosttyConfig) {
  $config = Get-Content $GhosttyConfig -Raw
  $updated = [regex]::Replace($config, '(?ms)^# >>> SLOVOKLAD MANAGED SETTINGS >>>\r?\n.*?^# <<< SLOVOKLAD MANAGED SETTINGS <<<\r?\n?', '')
  if ($updated -ne $config) { Set-Content -Path $GhosttyConfig -Value $updated -NoNewline }
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$entries = @($userPath -split ';' | Where-Object { $_ -and $_ -ne $BinDir })
[Environment]::SetEnvironmentVariable('Path', ($entries -join ';'), 'User')

$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
$WshShell = New-Object -ComObject WScript.Shell
foreach ($shortcutPath in @((Join-Path $StartMenuDir 'SlovoKlad.lnk'), (Join-Path $DesktopDir 'SlovoKlad.lnk'))) {
  if (Test-Path $shortcutPath) {
    $shortcut = $WshShell.CreateShortcut($shortcutPath)
    if ($shortcut.TargetPath -like "$InstallDir*" -or $shortcut.Arguments -like "*$InstallDir*") {
      Remove-Item -LiteralPath $shortcutPath -Force
    }
  }
}

Remove-Item -LiteralPath $InstallDir -Recurse -Force
Write-Host 'SlovoKlad application removed. Personal data was preserved.' -ForegroundColor Cyan
