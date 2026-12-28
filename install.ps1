# SlovoKlad installer for Windows PowerShell 5.1+
$ErrorActionPreference = 'Stop'
$RepoUrl = 'https://github.com/Ikuyu/SlovoKlad.git'
$InstallDir = if ($env:SLOVOKLAD_INSTALL_DIR) { $env:SLOVOKLAD_INSTALL_DIR } else { Join-Path $env:LOCALAPPDATA 'SlovoKlad' }
$FontDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts'
$BinDir = Join-Path $InstallDir 'bin'
$BackupStamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Documents = [Environment]::GetFolderPath('MyDocuments')
if ([string]::IsNullOrWhiteSpace($Documents)) { $Documents = Join-Path $env:USERPROFILE 'Documents' }
$DefaultDataDir = Join-Path $Documents 'SlovoKlad'
Write-Host 'Choose your data folder'
Write-Host 'Your personal SlovoKlad data will be stored here and kept separate from the application.'
$DataDirInput = Read-Host "Data folder [$DefaultDataDir] (press Enter to use the default)"
$DataDir = if ([string]::IsNullOrWhiteSpace($DataDirInput)) { $DefaultDataDir } else { [Environment]::ExpandEnvironmentVariables($DataDirInput.Trim('"')) }
$DataDir = [IO.Path]::GetFullPath($DataDir)
Write-Host ''
function Info([string]$Message) { Write-Host "$Message" -ForegroundColor Cyan }

function Invoke-WithSpinner([string]$Message, [string]$Arguments) {
  $stdoutLog = [IO.Path]::GetTempFileName()
  $stderrLog = [IO.Path]::GetTempFileName()
  try {
    $process = Start-Process -FilePath $MiseExe -ArgumentList $Arguments -WorkingDirectory $InstallDir -NoNewWindow -PassThru -RedirectStandardOutput $stdoutLog -RedirectStandardError $stderrLog
    $frames = @('⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏')
    $index = 0
    $showSpinner = -not [Console]::IsOutputRedirected -and $env:TERM -ne 'dumb'
    while (-not $process.HasExited) {
      if ($showSpinner) {
        [Console]::Write("`r{0} {1}" -f $frames[$index % $frames.Length], $Message)
        $index++
      }
      Start-Sleep -Milliseconds 100
      $process.Refresh()
    }
    $process.WaitForExit()
    if ($showSpinner) { [Console]::Write("`r{0}`r" -f (' ' * ($Message.Length + 3))) }
    if ($process.ExitCode -ne 0) {
      if (Test-Path $stdoutLog) { Get-Content $stdoutLog | ForEach-Object { [Console]::Error.WriteLine($_) } }
      if (Test-Path $stderrLog) { Get-Content $stderrLog | ForEach-Object { [Console]::Error.WriteLine($_) } }
      throw "$Message failed (exit code $($process.ExitCode))."
    }
  } finally {
    Remove-Item $stdoutLog, $stderrLog -Force -ErrorAction SilentlyContinue
  }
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
    if ([string]::IsNullOrEmpty($answer) -and -not [string]::IsNullOrEmpty($Default)) { $answer = $Default }
    if ($Choices -contains $answer) { return $answer }
    Write-Host "Please choose one of: $($Choices -join ', ')."
  }
}
function Require-Command([string]$Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "$Name is required. Install it and run this installer again." }
}
function Ensure-Git-Installed {
  if ($InstallMode -ne 'source' -or (Get-Command git -ErrorAction SilentlyContinue)) { return }

  $Winget = Get-Command winget.exe -ErrorAction SilentlyContinue
  if (-not $Winget) {
    throw 'Git is required for the Ruby + Git installation. Install Git for Windows from https://git-scm.com/download/win, then run this installer again. (winget is not available.)'
  }

  $InstallGit = Read-KeyChoice 'Git is required for the Ruby + Git installation. Install Git for Windows with winget now?' @('y', 'n') 'y'
  if ($InstallGit -ne 'y') {
    throw 'Git installation was declined. Install Git for Windows from https://git-scm.com/download/win, then run this installer again.'
  }

  Info 'Installing Git for Windows with winget'
  & $Winget.Source install --id Git.Git --exact --silent --accept-package-agreements --accept-source-agreements
  if ($LASTEXITCODE -ne 0) { throw 'Git for Windows installation failed. Install it from https://git-scm.com/download/win, then run this installer again.' }

  # Make Git visible to this PowerShell process without requiring a restart.
  $env:Path = "$([Environment]::GetEnvironmentVariable('Path', 'Machine'));$([Environment]::GetEnvironmentVariable('Path', 'User'))"
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    $GitCandidates = @(
      (Join-Path $env:ProgramFiles 'Git\cmd\git.exe'),
      (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd\git.exe')
    )
    $GitExe = $GitCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($GitExe) { $env:Path = "$(Split-Path $GitExe);$env:Path" }
  }
  if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git was installed, but could not be found in this PowerShell session. Open a new terminal and run the installer again.'
  }
}
$InstallMode = 'source'
$InstallModeInput = if ($env:SLOVOKLAD_INSTALL_MODE) { $env:SLOVOKLAD_INSTALL_MODE.Trim().ToLowerInvariant() } else { '' }
if ($InstallModeInput) {
  switch ($InstallModeInput) {
    { $_ -in @('source', '1') } { $InstallMode = 'source'; break }
    { $_ -in @('standalone', '2') } { $InstallMode = 'standalone'; break }
    default { throw "SLOVOKLAD_INSTALL_MODE must be 'source' or 'standalone'." }
  }
} else {
  Write-Host 'Choose an installation method for SlovoKlad:'
  Write-Host '[1] Ruby environment and Git repository (recommended)'
  Write-Host '[2] Standalone executable (ready to run)'
  $InstallModeChoice = Read-KeyChoice 'Select an option' @('1', '2') ''
  if ($InstallModeChoice -eq '2') { $InstallMode = 'standalone' }
}
Require-Command curl.exe
Ensure-Git-Installed
if (Test-Path $InstallDir) { throw "Target already exists: $InstallDir. The installer will not overwrite existing files." }
$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
if ((Test-Path (Join-Path $StartMenuDir 'SlovoKlad.lnk')) -or (Test-Path (Join-Path $DesktopDir 'SlovoKlad.lnk'))) {
  throw 'A SlovoKlad Start Menu or Desktop shortcut already exists. Move or remove it before installing.'
}

New-Item -ItemType Directory -Force -Path (Split-Path $InstallDir), $FontDir, $DataDir | Out-Null
if ($InstallMode -eq 'source') {
  Info "Cloning SlovoKlad into $InstallDir"
  git clone --depth 1 $RepoUrl $InstallDir
  if ($LASTEXITCODE -ne 0) { throw 'Git clone failed.' }
} else {
  $arch = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
  if ($arch -ne 'X64') { throw "No tested standalone Windows release is available for $arch. Windows x64 is currently supported." }
  $stagingDir = "$InstallDir.staging-$([guid]::NewGuid().ToString('N'))"
  New-Item -ItemType Directory -Force -Path (Join-Path $stagingDir 'assets') | Out-Null
  try {
    Info 'Downloading the latest standalone Windows x64 executable'
    $exe = Join-Path $stagingDir 'slovoklad.exe'
    curl.exe --fail --location --silent --show-error 'https://github.com/Ikuyu/SlovoKlad/releases/latest/download/slovoklad-windows-x86_64.exe' --output $exe
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $exe) -or (Get-Item $exe).Length -eq 0) { throw 'Could not download the standalone SlovoKlad executable.' }
    foreach ($asset in @('assets/logo.ico', 'assets/logo.png')) {
      $destination = Join-Path $stagingDir $asset
      curl.exe --fail --location --silent --show-error ("https://raw.githubusercontent.com/Ikuyu/SlovoKlad/main/" + $asset.Replace('\', '/')) --output $destination
      if ($LASTEXITCODE -ne 0) { throw "Could not download shared integration file $asset." }
    }
    Move-Item -LiteralPath $stagingDir -Destination $InstallDir
  } finally {
    if (Test-Path $stagingDir) { Remove-Item -LiteralPath $stagingDir -Recurse -Force -ErrorAction SilentlyContinue }
  }
}
Set-Content -Path (Join-Path $InstallDir '.slovoklad-install-mode') -Value $InstallMode -Encoding ASCII
Set-Content -Path (Join-Path $InstallDir '.slovoklad-install-marker') -Value 'SlovoKlad installer-managed directory' -Encoding ASCII
Set-Content -Path (Join-Path $InstallDir '.slovoklad-data-dir') -Value $DataDir -Encoding UTF8
Set-Content -Path (Join-Path $InstallDir '.slovoklad-bin-dir') -Value $BinDir -Encoding UTF8
Set-Content -Path (Join-Path $InstallDir '.slovoklad-font-dir') -Value $FontDir -Encoding UTF8

if ($InstallMode -eq 'source') {
if (-not (Get-Command mise.exe -ErrorAction SilentlyContinue) -and
    -not (Test-Path (Join-Path $HOME '.local\bin\mise.exe'))) {
  Info 'Installing Mise'
  Invoke-Expression (Invoke-RestMethod 'https://mise.run/powershell')
}
$MiseCommand = Get-Command mise.exe -ErrorAction SilentlyContinue
$MiseExe = if ($MiseCommand) { $MiseCommand.Source } else { Join-Path $HOME '.local\bin\mise.exe' }
if (-not (Test-Path $MiseExe)) { throw 'Mise could not be installed or located.' }
$env:Path = "$(Split-Path $MiseExe);$env:Path"

Info 'Installing the latest Ruby version requested by SlovoKlad with Mise'
Push-Location $InstallDir
try {
  & $MiseExe install ruby@latest
  if ($LASTEXITCODE -ne 0) { throw 'Mise could not install the configured Ruby version.' }
  & $MiseExe exec -- ruby -e 'require "rubygems/version"; abort "Ruby 3.2 or newer is required." if Gem::Version.new(RUBY_VERSION) < Gem::Version.new("3.2")'
  if ($LASTEXITCODE -ne 0) { throw 'SlovoKlad requires Ruby 3.2 or newer; check mise.toml.' }

  # RubyInstaller2 uses the MSYS2 MinGW64 toolchain for native extensions.
  $MsysRoot = if ($env:MSYS2_ROOT) { $env:MSYS2_ROOT } else { 'C:\msys64' }
  $Pacman = Join-Path $MsysRoot 'usr\bin\pacman.exe'
  if (-not (Test-Path $Pacman) -and (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    $InstallMsys2 = Read-KeyChoice 'MSYS2 is required for native build tools and FriBidi. Install MSYS2 with winget now?' @('y', 'n') 'n'
    if ($InstallMsys2 -eq 'y') {
      winget.exe install --id MSYS2.MSYS2 --exact --silent --accept-package-agreements --accept-source-agreements
      if ($LASTEXITCODE -ne 0) { throw 'MSYS2 installation failed. Install MSYS2 from https://www.msys2.org/ and rerun this installer.' }
    } else { throw 'MSYS2 is required. Install it from https://www.msys2.org/ and rerun this installer.' }
  }
  if (-not (Test-Path $Pacman)) { throw "MSYS2 pacman was not found at $Pacman. Install MSYS2 and set MSYS2_ROOT if it is in another location." }
  $InstallMsysPackages = Read-KeyChoice 'Install the MSYS2 MinGW64 build tools and GNU FriBidi now?' @('y', 'n') 'n'
  if ($InstallMsysPackages -ne 'y') { throw 'Native build tools and GNU FriBidi installation was declined.' }
  & $Pacman -Syu --noconfirm
  if ($LASTEXITCODE -ne 0) { throw 'Could not update MSYS2. Close MSYS2 terminals, update it, and rerun the installer.' }
  & $Pacman -S --needed --noconfirm base-devel mingw-w64-x86_64-toolchain mingw-w64-x86_64-fribidi
  if ($LASTEXITCODE -ne 0) { throw 'Could not install the MSYS2 native build tools and FriBidi packages.' }
  $MsysBin = Join-Path $MsysRoot 'mingw64\bin'
  if (-not (Test-Path (Join-Path $MsysBin 'libfribidi-0.dll'))) { throw 'FriBidi DLL was not found after the MSYS2 package installation.' }
  $env:Path = "$MsysBin;$env:Path"
  $UserPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  $UserEntries = @($UserPath -split ';' | Where-Object { $_ })
  if ($UserEntries -notcontains $MsysBin) {
    [Environment]::SetEnvironmentVariable('Path', ((@($UserEntries) + $MsysBin) -join ';'), 'User')
  }

  $env:BUNDLE_GEMFILE = Join-Path $InstallDir 'Gemfile'
  & $MiseExe exec -- bundle --version *> $null
  if ($LASTEXITCODE -ne 0) {
    Invoke-WithSpinner 'Installing Bundler' 'exec -- gem install bundler'
  }
  & $MiseExe exec -- bundle config set --local path vendor/bundle
  if ($LASTEXITCODE -ne 0) { throw 'Could not configure the private Bundler directory.' }
  Invoke-WithSpinner 'Installing SlovoKlad gems' 'exec -- bundle install'
} finally { Pop-Location }
}


# Clear any remembered library once after this installation is first launched.
Set-Content -Path (Join-Path $InstallDir '.slovoklad-first-launch') -Value 'installed' -Encoding ASCII

$FONT_MANIFEST = Join-Path $InstallDir '.slovoklad-installed-fonts'
Set-Content -Path $FONT_MANIFEST -Value '' -Encoding UTF8

function Register-UserFont([string]$Source, [string]$Destination, [string]$ExpectedFile, [string]$DisplayName) {
  $regPath = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
  New-Item -Path $regPath -Force | Out-Null
  $existingRegistration = Get-ItemProperty -Path $regPath -Name $DisplayName -ErrorAction SilentlyContinue
  if ($existingRegistration -and $existingRegistration.PSObject.Properties[$DisplayName]) {
    Write-Warning "A Windows font registration named '$DisplayName' already exists; leaving it and $ExpectedFile untouched."
    return
  }
  if (Test-Path $Destination) {
    Write-Warning "$ExpectedFile already exists; leaving the existing font file untouched."
    return
  }
  Copy-Item $Source $Destination
  try {
    New-ItemProperty -Path $regPath -Name $DisplayName -Value $Destination -PropertyType String -ErrorAction Stop | Out-Null
  } catch {
    Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    throw
  }
  Add-Content -Path $FONT_MANIFEST -Value "$Destination|$DisplayName" -Encoding UTF8
}
function Install-ZipFont([string]$Url, [string]$Archive, [string]$ExpectedFile) {
  $temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
  New-Item -ItemType Directory -Force -Path $temp | Out-Null
  try {
    $zip = Join-Path $temp $Archive
    curl.exe --fail --location --silent --show-error $Url --output $zip
    if ($LASTEXITCODE -ne 0) { throw "Could not download $Archive" }
    $expanded = Join-Path $temp 'expanded'
    Expand-Archive -LiteralPath $zip -DestinationPath $expanded
    $font = Get-ChildItem -Path $expanded -Recurse -File | Where-Object { $_.Name -ieq $ExpectedFile } | Select-Object -First 1
    if (-not $font) { throw "Font file $ExpectedFile was not found in $Archive" }
    $displayName = switch -Exact ($ExpectedFile) {
      'JetBrainsMono-Regular.ttf' { 'JetBrains Mono Regular (TrueType)' }
      'VictorMono-Regular.ttf' { 'Victor Mono Regular (TrueType)' }
      'BloxwapMonoHebrew-Regular.ttf' { 'Bloxwap Mono Hebrew Regular (TrueType)' }
      'BloxwapMonoArabic-Regular.ttf' { 'Bloxwap Mono Arabic Regular (TrueType)' }
      default { throw "No Windows font registration name is defined for $ExpectedFile" }
    }
    Register-UserFont $font.FullName (Join-Path $FontDir $ExpectedFile) $ExpectedFile $displayName
  } finally { Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue }
}

Info 'Installing JetBrains Mono Regular'
$jbRelease = Invoke-RestMethod 'https://api.github.com/repos/JetBrains/JetBrainsMono/releases/latest'
$jbAsset = $jbRelease.assets | Where-Object { $_.name -like '*.zip' } | Select-Object -First 1
if (-not $jbAsset) { throw 'No JetBrains Mono ZIP asset was found.' }
Install-ZipFont $jbAsset.browser_download_url 'jetbrains-mono.zip' 'JetBrainsMono-Regular.ttf'
Info 'Installing Victor Mono Regular'
Install-ZipFont 'https://raw.githubusercontent.com/rubjo/victor-mono/a5d059ff7a098a4c63ca74ab4c9ff8b9876534bf/public/VictorMonoAll.zip' 'victor-mono.zip' 'VictorMono-Regular.ttf'
Info 'Installing Bloxwap Mono Hebrew and Arabic'
Install-ZipFont 'https://github.com/bloxwap/font/releases/download/v0.4.0/BloxwapMonoHebrew.zip' 'BloxwapMonoHebrew.zip' 'BloxwapMonoHebrew-Regular.ttf'
Install-ZipFont 'https://github.com/bloxwap/font/releases/download/v0.4.0/BloxwapMonoArabic.zip' 'BloxwapMonoArabic.zip' 'BloxwapMonoArabic-Regular.ttf'

$GhosttyConfig = Join-Path $env:APPDATA 'ghostty\config'
if ((Get-Command ghostty -ErrorAction SilentlyContinue) -or (Test-Path (Split-Path $GhosttyConfig))) {
  $dir = Split-Path $GhosttyConfig
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  if (Test-Path $GhosttyConfig) { Copy-Item $GhosttyConfig "$GhosttyConfig.slovoklad-backup-$BackupStamp" }
  else { New-Item -ItemType File -Path $GhosttyConfig | Out-Null }
  $configText = Get-Content $GhosttyConfig -Raw
  if ($configText -notmatch '(?m)^# >>> SLOVOKLAD MANAGED SETTINGS >>>$') {
    Add-Content -Path $GhosttyConfig -Value @'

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
    Info 'Added SlovoKlad Ghostty settings and keybindings.'
  } else { Write-Warning 'Existing SlovoKlad Ghostty block detected; left it unchanged.' }
}

New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
$Launcher = Join-Path $BinDir 'slovoklad.cmd'
if ($InstallMode -eq 'standalone') {
@"
@echo off
pushd "$DataDir"
"$InstallDir\slovoklad.exe" %*
set "EXIT_CODE=%ERRORLEVEL%"
popd
exit /b %EXIT_CODE%
"@ | Set-Content -Encoding ASCII $Launcher
} else {
@"
@echo off
set "BUNDLE_GEMFILE=$InstallDir\Gemfile"
pushd "$InstallDir"
"$MiseExe" exec -- bundle exec ruby -C "$DataDir" "$InstallDir\app.rb" %*
set "EXIT_CODE=%ERRORLEVEL%"
popd
exit /b %EXIT_CODE%
"@ | Set-Content -Encoding ASCII $Launcher
}

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$pathEntries = @($userPath -split ';' | Where-Object { $_ })
if ($pathEntries -notcontains $BinDir) {
  [Environment]::SetEnvironmentVariable('Path', ((@($pathEntries) + $BinDir) -join ';'), 'User')
  $env:Path = "$BinDir;$env:Path"
}

$WshShell = New-Object -ComObject WScript.Shell
$StartMenuDir = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'
$DesktopDir = [Environment]::GetFolderPath('Desktop')
foreach ($shortcutPath in @((Join-Path $StartMenuDir 'SlovoKlad.lnk'), (Join-Path $DesktopDir 'SlovoKlad.lnk'))) {
  $shortcut = $WshShell.CreateShortcut($shortcutPath)
  $ghostty = Get-Command ghostty.exe -ErrorAction SilentlyContinue
  $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
  if ($ghostty) {
    $shortcut.TargetPath = $ghostty.Source
    $shortcut.Arguments = ('--working-directory="' + $DataDir + '" -e cmd.exe /k "' + $Launcher + '"')
  } elseif ($wt) {
    $shortcut.TargetPath = $wt.Source
    $shortcut.Arguments = ('-d "' + $DataDir + '" cmd /k "' + $Launcher + '"')
  } else {
    $shortcut.TargetPath = "$env:WINDIR\System32\cmd.exe"
    $shortcut.Arguments = ('/k "' + $Launcher + '"')
  }
  $shortcut.IconLocation = (Join-Path $InstallDir 'assets\logo.ico') + ',0'
  $shortcut.WorkingDirectory = $DataDir
  $shortcut.Save()
}

Write-Host ''
Info "Installation type: $InstallMode"
Info "Installation: $InstallDir"
Info "Launcher: $Launcher"
Info "Data folder: $DataDir"
Info 'Start Menu and Desktop shortcuts created.'
Info 'Open a new terminal session, then run: slovoklad'
Write-Warning 'Review INSTALL.md for terminal-specific instructions. iTerm2 preferences are not changed by the installer.'
