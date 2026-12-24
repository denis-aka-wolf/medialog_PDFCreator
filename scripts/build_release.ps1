[CmdletBinding()]
param(
    [switch]$SkipAnalyze,
    [switch]$SkipTests,
    [switch]$SkipGit
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked {
    param([string]$File, [string[]]$Arguments, [string]$Step)
    Write-Host ([Environment]::NewLine + '==> ' + $Step) -ForegroundColor Cyan
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $commandOutput = @(& $File @Arguments 2>&1)
        $commandExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    $commandOutput | ForEach-Object { Write-Host $_ }
    if ($commandExitCode -ne 0) {
        throw ($Step + " failed with exit code " + $commandExitCode + ". No version bump or Git publish was performed.")
    }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root
$pubspecPath = Join-Path $root 'pubspec.yaml'
$pubspec = Get-Content -LiteralPath $pubspecPath -Raw
$m = [regex]::Match($pubspec, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\s*$')
if (-not $m.Success) { throw 'pubspec.yaml must contain version MAJOR.MINOR.PATCH.' }
$current = "$($m.Groups[1].Value).$($m.Groups[2].Value).$($m.Groups[3].Value)"
$next = "$($m.Groups[1].Value).$($m.Groups[2].Value).$([int]$m.Groups[3].Value + 1)"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'Flutter was not found in PATH.' }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Git was not found in PATH.' }

$testFile = Join-Path $root 'test\widget_test.dart'
$removedDefaultTest = $false
if (Test-Path $testFile) {
    $testText = Get-Content -LiteralPath $testFile -Raw
    if ($testText -match 'package:material_ui/material_ui.dart' -and $testText -match '\bMyApp\b') {
        Remove-Item -LiteralPath $testFile -Force
        $removedDefaultTest = $true
        Write-Host 'Removed incompatible default Flutter widget test.' -ForegroundColor Yellow
    }
}

if (-not $SkipGit) {
    $status = @(git status --porcelain)
    if ($LASTEXITCODE -ne 0) { throw 'git status failed.' }
    $bad = @($status | Where-Object {
        $_ -notmatch '^\?\? windows/' -and
        $_ -notmatch '^\?\? \.metadata$' -and
        $_ -notmatch '^ M analysis_options\.yaml$' -and
        -not ((-not (Test-Path $testFile)) -and $_ -match '^ D test/widget_test\.dart
    })
    if ($bad.Count -gt 0) {
        throw ("Git working tree has unrelated changes. Commit or stash them first:" + [Environment]::NewLine + ($bad -join [Environment]::NewLine))
    }
}

$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$destination = Join-Path $out ("medialog_pdf_creator_v" + $current)
$staging = Join-Path $out (".staging_" + $current + "_" + [guid]::NewGuid().ToString('N'))
$build = Join-Path $root 'build'
if (Test-Path $destination) { throw ("Output already exists: " + $destination) }

$windows = Join-Path $root 'windows'
if (-not (Test-Path $windows)) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("medialog_runner_" + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-Checked 'flutter' @('create','--platforms=windows','--project-name','medialog_pdf_creator',$temp) 'Generate temporary Windows runner'
        Copy-Item -LiteralPath (Join-Path $temp 'windows') -Destination $windows -Recurse
    } finally {
        if (Test-Path $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Checked 'flutter' @('clean') 'Clean previous build artifacts'
Invoke-Checked 'flutter' @('pub','get') 'Resolve dependencies'
if (-not $SkipAnalyze) {
    Write-Host ([Environment]::NewLine + '==> Run analyzer') -ForegroundColor Cyan
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell can promote native stderr to terminating errors
        # when ErrorActionPreference is Stop. Keep analyzer output capturable.
        $ErrorActionPreference = 'Continue'
        $analyzerOutput = @(& flutter analyze 2>&1)
        $analyzerExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $analyzerText = ($analyzerOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    $analyzerOutput | ForEach-Object { Write-Host $_ }

    # Flutter analyzer may return a non-zero exit code for informational lints.
    # Errors and warnings are blocking; info-level notices are not.
    if ($analyzerText -match '(?m)^\s*(error|warning)\s-') {
        throw 'Run analyzer reported errors or warnings. No version bump or Git publish was performed.'
    }
    if ($analyzerExitCode -ne 0 -and $analyzerText -notmatch '(?m)^\s*info\s-') {
        throw ("Run analyzer failed with exit code " + $analyzerExitCode + ". No version bump or Git publish was performed.")
    }
}
if (-not $SkipTests) { Invoke-Checked 'flutter' @('test') 'Run tests' }

# Flutter's Windows build command uses the standard project build directory.
Invoke-Checked 'flutter' @('build','windows','--release','--no-pub') 'Build Windows Release'

$release = Join-Path $build 'windows\x64\runner\Release'
if (-not (Test-Path $release)) { $release = Join-Path $build 'windows\runner\Release' }
if (-not (Test-Path $release)) { throw ("Release output directory not found. Expected build\windows\x64\runner\Release under " + $root) }

$expectedExe = Join-Path $release 'medialog_pdf_creator.exe'
if (-not (Test-Path $expectedExe -PathType Leaf)) { throw ("Expected executable was not produced: " + $expectedExe) }
if (-not (Test-Path (Join-Path $release 'flutter_windows.dll') -PathType Leaf)) { throw 'Release output is missing flutter_windows.dll.' }
if (-not (Test-Path (Join-Path $release 'data\flutter_assets') -PathType Container)) { throw 'Release output is missing data\flutter_assets.' }

New-Item -ItemType Directory -Force -Path $staging | Out-Null
try {
    Get-ChildItem -LiteralPath $release -Force | Copy-Item -Destination $staging -Recurse -Force
    if (-not (Test-Path (Join-Path $staging 'medialog_pdf_creator.exe') -PathType Leaf)) { throw 'Executable copy verification failed.' }
    if (-not (Test-Path (Join-Path $staging 'flutter_windows.dll') -PathType Leaf)) { throw 'Runtime DLL copy verification failed.' }
    if (-not (Test-Path (Join-Path $staging 'data\flutter_assets') -PathType Container)) { throw 'Flutter assets copy verification failed.' }
    Move-Item -LiteralPath $staging -Destination $destination
} finally {
    if (Test-Path $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
}

$afterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updated = [regex]::Replace($afterBuild, '(?m)^version:\s*\d+\.\d+\.\d+\s*$', "version: $next", 1)
if ($updated -eq $afterBuild) { throw 'Could not update pubspec version after successful build.' }
Set-Content -LiteralPath $pubspecPath -Value $updated -Encoding UTF8
Write-Host ("Build " + $current + " complete: " + $destination) -ForegroundColor Green

if (-not $SkipGit) {
    if (-not (Test-Path $testFile)) { Invoke-Checked 'git' @('add','-u','--','test/widget_test.dart') 'Stage removal of incompatible default test' }
    Invoke-Checked 'git' @('add','pubspec.yaml') 'Stage version change'
    if ((git status --porcelain -- analysis_options.yaml) -match '^ M analysis_options\.yaml$') {
        Invoke-Checked 'git' @('add','analysis_options.yaml') 'Stage analyzer configuration'
    }
    if (Test-Path $windows) { Invoke-Checked 'git' @('add','windows') 'Stage Windows runner' }
    $metadata = Join-Path $root '.metadata'
    if (Test-Path $metadata) { Invoke-Checked 'git' @('add','.metadata') 'Stage Flutter metadata' }
    Invoke-Checked 'git' @('commit','-m',"chore(release): bump version to $next") 'Create release commit'
    Invoke-Checked 'git' @('push','origin','HEAD') 'Push release commit'
}
Write-Host ("Done. Built " + $current + "; next version is " + $next + ".") -ForegroundColor Green
)
    })
    if ($bad.Count -gt 0) {
        throw ("Git working tree has unrelated changes. Commit or stash them first:" + [Environment]::NewLine + ($bad -join [Environment]::NewLine))
    }
}

$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$destination = Join-Path $out ("medialog_pdf_creator_v" + $current)
$staging = Join-Path $out (".staging_" + $current + "_" + [guid]::NewGuid().ToString('N'))
$build = Join-Path $root 'build'
if (Test-Path $destination) { throw ("Output already exists: " + $destination) }

$windows = Join-Path $root 'windows'
if (-not (Test-Path $windows)) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("medialog_runner_" + [guid]::NewGuid().ToString('N'))
    try {
        Invoke-Checked 'flutter' @('create','--platforms=windows','--project-name','medialog_pdf_creator',$temp) 'Generate temporary Windows runner'
        Copy-Item -LiteralPath (Join-Path $temp 'windows') -Destination $windows -Recurse
    } finally {
        if (Test-Path $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
    }
}

Invoke-Checked 'flutter' @('clean') 'Clean previous build artifacts'
Invoke-Checked 'flutter' @('pub','get') 'Resolve dependencies'
if (-not $SkipAnalyze) {
    Write-Host ([Environment]::NewLine + '==> Run analyzer') -ForegroundColor Cyan
    $previousErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell can promote native stderr to terminating errors
        # when ErrorActionPreference is Stop. Keep analyzer output capturable.
        $ErrorActionPreference = 'Continue'
        $analyzerOutput = @(& flutter analyze 2>&1)
        $analyzerExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
    $analyzerText = ($analyzerOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    $analyzerOutput | ForEach-Object { Write-Host $_ }

    # Flutter analyzer may return a non-zero exit code for informational lints.
    # Errors and warnings are blocking; info-level notices are not.
    if ($analyzerText -match '(?m)^\s*(error|warning)\s-') {
        throw 'Run analyzer reported errors or warnings. No version bump or Git publish was performed.'
    }
    if ($analyzerExitCode -ne 0 -and $analyzerText -notmatch '(?m)^\s*info\s-') {
        throw ("Run analyzer failed with exit code " + $analyzerExitCode + ". No version bump or Git publish was performed.")
    }
}
if (-not $SkipTests) { Invoke-Checked 'flutter' @('test') 'Run tests' }

# Flutter's Windows build command uses the standard project build directory.
Invoke-Checked 'flutter' @('build','windows','--release','--no-pub') 'Build Windows Release'

$release = Join-Path $build 'windows\x64\runner\Release'
if (-not (Test-Path $release)) { $release = Join-Path $build 'windows\runner\Release' }
if (-not (Test-Path $release)) { throw ("Release output directory not found. Expected build\windows\x64\runner\Release under " + $root) }

$expectedExe = Join-Path $release 'medialog_pdf_creator.exe'
if (-not (Test-Path $expectedExe -PathType Leaf)) { throw ("Expected executable was not produced: " + $expectedExe) }
if (-not (Test-Path (Join-Path $release 'flutter_windows.dll') -PathType Leaf)) { throw 'Release output is missing flutter_windows.dll.' }
if (-not (Test-Path (Join-Path $release 'data\flutter_assets') -PathType Container)) { throw 'Release output is missing data\flutter_assets.' }

New-Item -ItemType Directory -Force -Path $staging | Out-Null
try {
    Get-ChildItem -LiteralPath $release -Force | Copy-Item -Destination $staging -Recurse -Force
    if (-not (Test-Path (Join-Path $staging 'medialog_pdf_creator.exe') -PathType Leaf)) { throw 'Executable copy verification failed.' }
    if (-not (Test-Path (Join-Path $staging 'flutter_windows.dll') -PathType Leaf)) { throw 'Runtime DLL copy verification failed.' }
    if (-not (Test-Path (Join-Path $staging 'data\flutter_assets') -PathType Container)) { throw 'Flutter assets copy verification failed.' }
    Move-Item -LiteralPath $staging -Destination $destination
} finally {
    if (Test-Path $staging) { Remove-Item -LiteralPath $staging -Recurse -Force }
}

$afterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updated = [regex]::Replace($afterBuild, '(?m)^version:\s*\d+\.\d+\.\d+\s*$', "version: $next", 1)
if ($updated -eq $afterBuild) { throw 'Could not update pubspec version after successful build.' }
Set-Content -LiteralPath $pubspecPath -Value $updated -Encoding UTF8
Write-Host ("Build " + $current + " complete: " + $destination) -ForegroundColor Green

if (-not $SkipGit) {
    if ($removedDefaultTest) { Invoke-Checked 'git' @('add','-u','--','test/widget_test.dart') 'Stage removal of incompatible default test' }
    Invoke-Checked 'git' @('add','pubspec.yaml') 'Stage version change'
    if ((git status --porcelain -- analysis_options.yaml) -match '^ M analysis_options\.yaml$') {
        Invoke-Checked 'git' @('add','analysis_options.yaml') 'Stage analyzer configuration'
    }
    if (Test-Path $windows) { Invoke-Checked 'git' @('add','windows') 'Stage Windows runner' }
    $metadata = Join-Path $root '.metadata'
    if (Test-Path $metadata) { Invoke-Checked 'git' @('add','.metadata') 'Stage Flutter metadata' }
    Invoke-Checked 'git' @('commit','-m',"chore(release): bump version to $next") 'Create release commit'
    Invoke-Checked 'git' @('push','origin','HEAD') 'Push release commit'
}
Write-Host ("Done. Built " + $current + "; next version is " + $next + ".") -ForegroundColor Green
