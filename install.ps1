# SlovoKlad installer for Windows PowerShell 5.1+
$ErrorActionPreference = 'Stop'
$RepoUrl = 'https://github.com/Ikuyu/SlovoKlad.git'
$InstallDir = if ($env:SLOVOKLAD_INSTALL_DIR) { $env:SLOVOKLAD_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'SlovoKlad' }
$FontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$BackupStamp = Get-Date -Format 'yyyyMMdd-HHmmss'

function Info($Message) { Write-Host "[SlovoKlad] $Message" -ForegroundColor Cyan }
function Require-Command($Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "$Name is required. Install it and run this installer again." }
}

Require-Command git
Require-Command ruby
Require-Command bundle
Require-Command curl.exe
Require-Command tar.exe
$rubyVersion = ruby -e 'print RUBY_VERSION'
if ([version]$rubyVersion -lt [version]'3.2') { throw 'Ruby 3.2 or newer is required.' }
if (Test-Path $InstallDir) { throw "Target already exists: $InstallDir. The installer will not overwrite existing files." }

New-Item -ItemType Directory -Force -Path (Split-Path $InstallDir), $FontDir | Out-Null
Info "Cloning SlovoKlad into $InstallDir"
git clone --depth 1 $RepoUrl $InstallDir
if ($LASTEXITCODE -ne 0) { throw 'Git clone failed.' }

Info 'Installing Ruby dependencies'
Push-Location $InstallDir
try {
  bundle install
  if ($LASTEXITCODE -ne 0) { throw 'bundle install failed.' }
} finally { Pop-Location }

function Install-BloxwapFont([string]$Archive, [string]$ExpectedFile) {
  $temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
  New-Item -ItemType Directory -Force -Path $temp | Out-Null
  try {
    $url = "https://github.com/bloxwap/font/releases/download/v0.4.0/$Archive"
    $zip = Join-Path $temp $Archive
    curl.exe --fail --location --silent --show-error $url --output $zip
    if ($LASTEXITCODE -ne 0) { throw "Could not download $Archive" }
    Expand-Archive -LiteralPath $zip -DestinationPath $temp
    $font = Get-ChildItem -Path $temp -Recurse -File | Where-Object { $_.Name -ieq $ExpectedFile } | Select-Object -First 1
    if (-not $font) { throw "Font file $ExpectedFile was not found in $Archive" }
    $destination = Join-Path $FontDir $ExpectedFile
    Copy-Item $font.FullName $destination -Force
    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    New-Item -Path $regPath -Force | Out-Null
    New-ItemProperty -Path $regPath -Name ($ExpectedFile -replace '\.ttf$',' (TrueType)') -Value $destination -PropertyType String -Force | Out-Null
  } finally { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
function Install-RegularFontFromZip([string]$Url, [string]$Archive, [string]$ExpectedFile) {
  $temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
  New-Item -ItemType Directory -Force -Path $temp | Out-Null
  try {
    $zip = Join-Path $temp $Archive
    curl.exe --fail --location --silent --show-error $Url --output $zip
    if ($LASTEXITCODE -ne 0) { throw "Could not download $Archive" }
    Expand-Archive -LiteralPath $zip -DestinationPath $temp
    $font = Get-ChildItem -Path $temp -Recurse -File | Where-Object { $_.Name -ieq $ExpectedFile } | Select-Object -First 1
    if (-not $font) { throw "Font file $ExpectedFile was not found in $Archive" }
    Copy-Item $font.FullName (Join-Path $FontDir $ExpectedFile) -Force
    $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    New-Item -Path $regPath -Force | Out-Null
    New-ItemProperty -Path $regPath -Name ($ExpectedFile -replace '\\.ttf
Install-BloxwapFont 'BloxwapMonoHebrew.zip' 'BloxwapMonoHebrew-Regular.ttf'
Install-BloxwapFont 'BloxwapMonoArabic.zip' 'BloxwapMonoArabic-Regular.ttf'

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if ((Get-Command ghostty -ErrorAction SilentlyContinue) -or (Test-Path (Split-Path $GhosttyConfig))) {
  $dir = Split-Path $GhosttyConfig
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  if (Test-Path $GhosttyConfig) {
    Copy-Item $GhosttyConfig "$GhosttyConfig.slovoklad-backup-$BackupStamp"
  } else { New-Item -ItemType File -Path $GhosttyConfig | Out-Null }
  $content = Get-Content $GhosttyConfig -Raw
  if ($content -notmatch '(?m)^# >>> SLOVOKLAD MANAGED SETTINGS >>>$') {
    Add-Content $GhosttyConfig @'

# >>> SLOVOKLAD MANAGED SETTINGS >>>
mouse-shift-capture = true
font-family = "JetBrains Mono"
font-family = "Victor Mono"
font-family = "Bloxwap Mono Hebrew"
font-family = "Bloxwap Mono Arabic"
keybind = super+a=csi:97;6u
keybind = ctrl+shift+a=csi:97;6u
keybind = super+c=text:\x03
keybind = super+v=text:\x16
keybind = super+shift+c=copy_to_clipboard
keybind = super+shift+v=paste_from_clipboard
keybind = super+x=text:\x18
keybind = super+z=text:\x1a
keybind = super+shift+z=text:\x19
keybind = ctrl+shift+z=csi:122;6u
keybind = super+backspace=text:\x15
keybind = super+shift+backspace=text:\x15
keybind = alt+delete=esc:d
keybind = super+up=csi:H
keybind = super+down=csi:F
keybind = super+left=csi:H
keybind = super+right=csi:F
keybind = shift+page_up=csi:5;2~
keybind = shift+page_down=csi:6;2~
keybind = super+shift+up=csi:1;10H
keybind = super+shift+down=csi:1;10F
keybind = super+shift+left=csi:1;10H
keybind = super+shift+right=csi:1;10F
keybind = super+f=text:\x06
keybind = super+r=text:\x08
keybind = super+shift+f=text:\x08
keybind = ctrl+shift+f=csi:102;6u
keybind = super+g=text:n
keybind = super+shift+g=text:N
keybind = ctrl+shift+l=csi:108;6u
keybind = ctrl+shift+b=csi:98;6u
keybind = super+physical:one=esc:1
keybind = super+physical:two=esc:2
keybind = super+physical:three=esc:3
keybind = super+physical:four=esc:4
keybind = super+physical:five=esc:5
keybind = ctrl+quote=text:\u{0301}
# <<< SLOVOKLAD MANAGED SETTINGS <<<
'@
    Info 'Added SlovoKlad font and mouse settings to Ghostty.'
  }
}

$BinDir = Join-Path $env:LOCALAPPDATA 'SlovoKlad\bin'
New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
@"
@echo off
pushd "$InstallDir"
bundle exec ruby app.rb %*
set "EXIT_CODE=%ERRORLEVEL%"
popd
exit /b %EXIT_CODE%
"@ | Set-Content -Encoding ASCII $Launcher

Write-Host ''
Info "Installation: $InstallDir"
Info "Launcher: $Launcher"
Write-Warning 'Add the launcher folder to PATH if you want to run slovoklad from any terminal.'
Write-Warning 'Review INSTALL.md for Ghostty keybindings and the manual iTerm2-equivalent terminal configuration.'
,' (TrueType)') -Value $ExpectedFile -PropertyType String -Force | Out-Null
  } finally { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
Info 'Installing JetBrains Mono Regular'
$jbRelease = Invoke-RestMethod 'https://api.github.com/repos/JetBrains/JetBrainsMono/releases/latest'
$jbAsset = $jbRelease.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
if (-not $jbAsset) { throw 'No JetBrains Mono ZIP asset was found.' }
Install-RegularFontFromZip $jbAsset.browser_download_url 'jetbrains-mono.zip' 'JetBrainsMono-Regular.ttf'
Info 'Installing Victor Mono Regular'
Install-RegularFontFromZip 'https://raw.githubusercontent.com/rubjo/victor-mono/a5d059ff7a098a4c63ca74ab4c9ff8b9876534bf/public/VictorMonoAll.zip' 'victor-mono.zip' 'VictorMono-Regular.ttf'

Info 'Installing Bloxwap Mono Hebrew and Arabic fonts'
Install-BloxwapFont 'BloxwapMonoHebrew.zip' 'BloxwapMonoHebrew-Regular.ttf'
Install-BloxwapFont 'BloxwapMonoArabic.zip' 'BloxwapMonoArabic-Regular.ttf'

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if ((Get-Command ghostty -ErrorAction SilentlyContinue) -or (Test-Path (Split-Path $GhosttyConfig))) {
  $dir = Split-Path $GhosttyConfig
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  if (Test-Path $GhosttyConfig) {
    Copy-Item $GhosttyConfig "$GhosttyConfig.slovoklad-backup-$BackupStamp"
  } else { New-Item -ItemType File -Path $GhosttyConfig | Out-Null }
  $content = Get-Content $GhosttyConfig -Raw
  if ($content -notmatch '(?m)^# >>> SLOVOKLAD MANAGED SETTINGS >>>$') {
    Add-Content $GhosttyConfig @'

# >>> SLOVOKLAD MANAGED SETTINGS >>>
mouse-shift-capture = true
font-family = "JetBrains Mono"
font-family = "Victor Mono"
font-family = "Bloxwap Mono Hebrew"
font-family = "Bloxwap Mono Arabic"
keybind = super+a=csi:97;6u
keybind = ctrl+shift+a=csi:97;6u
keybind = super+c=text:\x03
keybind = super+v=text:\x16
keybind = super+shift+c=copy_to_clipboard
keybind = super+shift+v=paste_from_clipboard
keybind = super+x=text:\x18
keybind = super+z=text:\x1a
keybind = super+shift+z=text:\x19
keybind = ctrl+shift+z=csi:122;6u
keybind = super+backspace=text:\x15
keybind = super+shift+backspace=text:\x15
keybind = alt+delete=esc:d
keybind = super+up=csi:H
keybind = super+down=csi:F
keybind = super+left=csi:H
keybind = super+right=csi:F
keybind = shift+page_up=csi:5;2~
keybind = shift+page_down=csi:6;2~
keybind = super+shift+up=csi:1;10H
keybind = super+shift+down=csi:1;10F
keybind = super+shift+left=csi:1;10H
keybind = super+shift+right=csi:1;10F
keybind = super+f=text:\x06
keybind = super+r=text:\x08
keybind = super+shift+f=text:\x08
keybind = ctrl+shift+f=csi:102;6u
keybind = super+g=text:n
keybind = super+shift+g=text:N
keybind = ctrl+shift+l=csi:108;6u
keybind = ctrl+shift+b=csi:98;6u
keybind = super+physical:one=esc:1
keybind = super+physical:two=esc:2
keybind = super+physical:three=esc:3
keybind = super+physical:four=esc:4
keybind = super+physical:five=esc:5
keybind = ctrl+quote=text:\u{0301}
# <<< SLOVOKLAD MANAGED SETTINGS <<<
'@
    Info 'Added SlovoKlad font and mouse settings to Ghostty.'
  }
}

$BinDir = Join-Path $env:LOCALAPPDATA 'SlovoKlad\bin'
New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
@"
@echo off
pushd "$InstallDir"
bundle exec ruby app.rb %*
set "EXIT_CODE=%ERRORLEVEL%"
popd
exit /b %EXIT_CODE%
"@ | Set-Content -Encoding ASCII $Launcher

Write-Host ''
Info "Installation: $InstallDir"
Info "Launcher: $Launcher"
Write-Warning 'Add the launcher folder to PATH if you want to run slovoklad from any terminal.'
Write-Warning 'Review INSTALL.md for Ghostty keybindings and the manual iTerm2-equivalent terminal configuration.'
