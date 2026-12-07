#requires -Version 5.1
<#
.SYNOPSIS
  Local one-shot build helper for the guoapp (duanju_app) Flutter project.

.DESCRIPTION
  Resolves the local toolchains (Go, JDK 21, Flutter, Android SDK/NDK, Python),
  sets every environment variable the build scripts expect, then calls
  scripts/build_<target>.py. Prints the produced artifacts at the end.

  iOS packages cannot be built on Windows (needs macOS + Xcode); use
  `-Target ios` to see the CI hint.

.PARAMETER Target
  android | windows | macos | ios | native
  native = only rebuild the Go native core for the given ABI.

.PARAMETER Abi
  Android ABIs to build: arm64-v8a (default), armeabi-v7a, x86_64.

.PARAMETER AllSources
  Build the "guozihuangle" edition (all sources enabled, own package id/icon).

.PARAMETER DryRun
  Only print the resolved configuration, do not build.

.EXAMPLE
  .\build.ps1
  .\build.ps1 -Abi arm64-v8a,armeabi-v7a
  .\build.ps1 -AllSources
  .\build.ps1 -Target native -Abi arm64-v8a
  .\build.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [ValidateSet('android', 'windows', 'macos', 'ios', 'native')]
  [string[]]$Target = @('android'),

  [ValidateSet('arm64-v8a', 'armeabi-v7a', 'x86_64')]
  [string[]]$Abi = @('arm64-v8a'),

  [switch]$AllSources,

  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

function Write-Step($text) { Write-Host "==> $text" -ForegroundColor Cyan }
function Write-Note($text) { Write-Host "    $text" -ForegroundColor DarkGray }
function Fail($text) { Write-Host "ERROR: $text" -ForegroundColor Red; exit 1 }

function Find-Existing([string[]]$candidates) {
  foreach ($candidate in $candidates) {
    if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
    if (Test-Path $candidate) { return (Resolve-Path $candidate).Path }
  }
  return $null
}

function Test-Writable([string]$path) {
  try {
    New-Item -ItemType Directory -Force -Path $path | Out-Null
    $probe = Join-Path $path ('.write-probe-' + [Guid]::NewGuid().ToString('N'))
    Set-Content -Path $probe -Value 'ok' -ErrorAction Stop
    Remove-Item $probe -Force -ErrorAction SilentlyContinue
    return $true
  } catch {
    return $false
  }
}

if ($env:OS -ne 'Windows_NT') {
  Write-Note 'Non-Windows host: toolchain paths below are best effort.'
}

# ---------------------------------------------------------------- toolchains
Write-Step 'Resolving toolchains'

$goExe = Find-Existing @(
  $env:GO_EXE,
  'E:\自用软件\Go\bin\go.exe',
  'C:\Program Files\Go\bin\go.exe',
  (Get-Command go.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
)
$goDir = if ($goExe) { Split-Path -Parent $goExe } else { $null }

$javaHome = Find-Existing @(
  $env:JAVA_HOME,
  'E:\自用软件\jdk21',
  'C:\Program Files\Eclipse Adoptium\jdk-21.0.13.9-hotspot',
  'C:\Program Files\Java\jdk-21'
)

$flutterBin = Find-Existing @(
  $env:FLUTTER_BIN,
  'C:\Windows\flutter\bin',
  'C:\flutter\bin',
  (Get-Command flutter.bat -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source | Split-Path -Parent)
)
$dartBin = if ($flutterBin) { Join-Path $flutterBin 'cache\dart-sdk\bin' } else { $null }

$androidSdk = Find-Existing @(
  $env:ANDROID_SDK_ROOT,
  $env:ANDROID_HOME,
  'E:\自用软件\Android\sdk',
  (Join-Path $env:LOCALAPPDATA 'Android\Sdk')
)

$pythonExe = Find-Existing @(
  $env:PYTHON_EXE,
  'C:\Users\Administrator\AppData\Local\Programs\Python\Python313\python.exe',
  (Get-Command python.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source)
)

# ---------------------------------------------------------------- caches
$preferredModuleCache = Find-Existing @($env:GOMODCACHE, 'E:\临时缓存\gomodcache')
$preferredGradleHome = Find-Existing @($env:GRADLE_USER_HOME, 'E:\临时缓存\gradle-home')

$workCache = Join-Path $root '.build-cache'
$goCache = Join-Path $workCache 'gocache'
$goPath = Join-Path $workCache 'gopath'
$moduleCache = if ($preferredModuleCache -and (Test-Path (Join-Path $preferredModuleCache 'github.com'))) {
  $preferredModuleCache
} else {
  Join-Path $workCache 'gomodcache'
}
$gradleHome = if ($preferredGradleHome) { $preferredGradleHome } else { Join-Path $workCache 'gradle-home' }

$pubCache = Find-Existing @(
  $env:PUB_CACHE,
  (Join-Path $env:LOCALAPPDATA 'Pub\Cache')
)

Write-Note "go        : $(if ($goExe) { $goExe } else { '<missing>' })"
Write-Note "jdk21     : $(if ($javaHome) { $javaHome } else { '<missing>' })"
Write-Note "flutter   : $(if ($flutterBin) { $flutterBin } else { '<missing>' })"
Write-Note "android   : $(if ($androidSdk) { $androidSdk } else { '<missing>' })"
Write-Note "python    : $(if ($pythonExe) { $pythonExe } else { '<missing>' })"
Write-Note "gomodcache: $moduleCache"
Write-Note "gradle    : $gradleHome"
Write-Note "pubcache  : $(if ($pubCache) { $pubCache } else { '<default>' })"

if (-not $pythonExe) { Fail 'Python 3 is required to run scripts/build_*.py' }
if (-not $goExe) { Fail 'Go toolchain not found; set GO_EXE or install Go 1.24.1+' }

$needFlutter = $false
$needAndroid = $false
foreach ($t in $Target) {
  if ($t -in @('android', 'windows', 'macos', 'ios')) { $needFlutter = $true }
  if ($t -eq 'android') { $needAndroid = $true }
}
if ($needFlutter -and -not $flutterBin) { Fail 'Flutter SDK not found; set FLUTTER_BIN' }
if ($needAndroid -and -not $androidSdk) { Fail 'Android SDK not found; set ANDROID_SDK_ROOT' }
if ($needAndroid -and -not $javaHome) { Fail 'JDK 21 not found; set JAVA_HOME' }

# ---------------------------------------------------------------- environment
Write-Step 'Configuring environment'

$pathParts = @()
if ($goDir) { $pathParts += $goDir }
if ($javaHome) { $pathParts += (Join-Path $javaHome 'bin') }
if ($flutterBin) { $pathParts += $flutterBin }
if ($dartBin) { $pathParts += $dartBin }
if ($androidSdk) {
  $pathParts += (Join-Path $androidSdk 'platform-tools')
  $pathParts += (Join-Path $androidSdk 'cmdline-tools\latest\bin')
}
$pathParts += $env:PATH
$env:PATH = ($pathParts | Where-Object { $_ }) -join ';'

$env:GOCACHE = $goCache
$env:GOPATH = $goPath
$env:GOMODCACHE = $moduleCache
$env:GOFLAGS = '-mod=mod'
$env:GOPROXY = if ($env:GOPROXY) { $env:GOPROXY } else { 'https://goproxy.cn,direct' }
$env:GOSUMDB = if ($env:GOSUMDB) { $env:GOSUMDB } else { 'off' }
if ($javaHome) { $env:JAVA_HOME = $javaHome }
if ($androidSdk) {
  $env:ANDROID_HOME = $androidSdk
  $env:ANDROID_SDK_ROOT = $androidSdk
}
$env:GRADLE_USER_HOME = $gradleHome
if ($pubCache) { $env:PUB_CACHE = $pubCache }
# The build scripts decode child process output; without UTF-8 they die on GBK hosts.
$env:PYTHONUTF8 = '1'
$env:PYTHONIOENCODING = 'utf-8'
$env:GIT_TERMINAL_PROMPT = '0'

New-Item -ItemType Directory -Force -Path $workCache, $goCache, $goPath | Out-Null

$variant = @()
if ($AllSources) { $variant = @('--all-sources') }
$abiArgs = @()
foreach ($a in $Abi) { $abiArgs += @('--abi', $a) }

$version = (Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(.+)$' |
  Select-Object -First 1).Matches.Groups[1].Value.Trim()
Write-Note "version   : $version"
Write-Note "targets   : $($Target -join ', ')"
Write-Note "abi       : $($Abi -join ', ')"
Write-Note "edition   : $(if ($AllSources) { 'guozihuangle (all sources)' } else { 'guozishule' })"

if ($DryRun) {
  Write-Step 'Dry run: no build executed'
  exit 0
}

# ---------------------------------------------------------------- build
$failed = @()
foreach ($t in $Target) {
  Write-Step "Building target: $t"
  $started = Get-Date
  try {
    switch ($t) {
      'android' { & $pythonExe (Join-Path $root 'scripts\build_android.py') @abiArgs @variant }
      'windows' { & $pythonExe (Join-Path $root 'scripts\build_windows.py') @variant }
      'macos' { & $pythonExe (Join-Path $root 'scripts\build_macos.py') @variant }
      'native' { & $pythonExe (Join-Path $root 'scripts\build_native.py') '--platform' 'android' @abiArgs @variant }
      'ios' {
        Write-Host 'iOS packages need macOS + Xcode.' -ForegroundColor Yellow
        Write-Host 'Either run this on a Mac, or push to the ui-preview branch and download the' -ForegroundColor Yellow
        Write-Host 'unsigned IPA from the "iOS preview" workflow artifacts.' -ForegroundColor Yellow
        $failed += 'ios (host not macOS)'
        continue
      }
    }
    if ($LASTEXITCODE -ne 0) { throw "scripts/build_$t.py exited with $LASTEXITCODE" }
    Write-Note ("done in {0:n1}s" -f ((Get-Date) - $started).TotalSeconds)
  } catch {
    Write-Host "FAILED: $t - $($_.Exception.Message)" -ForegroundColor Red
    $failed += $t
  }
}

# ---------------------------------------------------------------- artifacts
Write-Step 'Artifacts'
foreach ($dir in @('dist\android', 'dist\windows', 'dist\macos', 'dist\ios')) {
  $full = Join-Path $root $dir
  if (-not (Test-Path $full)) { continue }
  Get-ChildItem $full -File |
    Where-Object { $_.LastWriteTime -gt (Get-Date).AddHours(-6) } |
    Sort-Object LastWriteTime |
    ForEach-Object {
      $hash = (Get-FileHash $_.FullName -Algorithm SHA256).Hash
      Write-Host ("    {0}  {1:n1} MB  sha256={2}" -f $_.FullName, ($_.Length / 1MB), $hash)
    }
}
Get-ChildItem (Join-Path $root 'android\app\src\main\jniLibs') -Recurse -Filter 'libduanju_core.so' -ErrorAction SilentlyContinue |
  ForEach-Object { Write-Host ("    {0}  {1:n1} MB" -f $_.FullName, ($_.Length / 1MB)) }

if ($failed.Count -gt 0) {
  Write-Host "`nFailed targets: $($failed -join ', ')" -ForegroundColor Red
  exit 1
}
Write-Step 'All targets finished'
