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
