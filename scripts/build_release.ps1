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
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ($Step + " failed with exit code " + $LASTEXITCODE + ". No version bump or Git publish was performed.")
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
        $_ -notmatch '^ M analysis_options\.yaml
    if ($bad.Count -gt 0) {
        throw ("Git working tree has unrelated changes. Commit or stash them first:" + [Environment]::NewLine + ($bad -join [Environment]::NewLine))
    }
}

$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$destination = Join-Path $out ("medialog_pdf_creator_v" + $current)
$build = Join-Path $out (".build_" + $current)
if (Test-Path $destination) { throw ("Output already exists: " + $destination) }
if (Test-Path $build) { Remove-Item -LiteralPath $build -Recurse -Force }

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

Invoke-Checked 'flutter' @('pub','get') 'Resolve dependencies'
if (-not $SkipAnalyze) { Invoke-Checked 'flutter' @('analyze') 'Run analyzer' }
if (-not $SkipTests) { Invoke-Checked 'flutter' @('test') 'Run tests' }
Invoke-Checked 'flutter' @('build','windows','--release','--build-dir',$build,'--no-pub') 'Build Windows Release'

$release = Join-Path $build 'windows\x64\runner\Release'
if (-not (Test-Path $release)) { $release = Join-Path $build 'windows\runner\Release' }
if (-not (Test-Path $release)) { throw ("Release output directory not found under " + $build) }
$exe = Get-ChildItem -LiteralPath $release -Filter '*.exe' -File -Recurse | Select-Object -First 1
if (-not $exe) { throw 'Release output does not contain an EXE.' }

New-Item -ItemType Directory -Force -Path $destination | Out-Null
Copy-Item -Path (Join-Path $release '*') -Destination $destination -Recurse -Force
if (-not (Test-Path (Join-Path $destination $exe.Name))) { throw 'Executable copy verification failed.' }
Remove-Item -LiteralPath $build -Recurse -Force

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
 -and
        -not ($removedDefaultTest -and $_ -match '^ D test/widget_test\.dart
    if ($bad.Count -gt 0) {
        throw ("Git working tree has unrelated changes. Commit or stash them first:" + [Environment]::NewLine + ($bad -join [Environment]::NewLine))
    }
}

$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$destination = Join-Path $out ("medialog_pdf_creator_v" + $current)
$build = Join-Path $out (".build_" + $current)
if (Test-Path $destination) { throw ("Output already exists: " + $destination) }
if (Test-Path $build) { Remove-Item -LiteralPath $build -Recurse -Force }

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

Invoke-Checked 'flutter' @('pub','get') 'Resolve dependencies'
if (-not $SkipAnalyze) { Invoke-Checked 'flutter' @('analyze') 'Run analyzer' }
if (-not $SkipTests) { Invoke-Checked 'flutter' @('test') 'Run tests' }
Invoke-Checked 'flutter' @('build','windows','--release','--build-dir',$build,'--no-pub') 'Build Windows Release'

$release = Join-Path $build 'windows\x64\runner\Release'
if (-not (Test-Path $release)) { $release = Join-Path $build 'windows\runner\Release' }
if (-not (Test-Path $release)) { throw ("Release output directory not found under " + $build) }
$exe = Get-ChildItem -LiteralPath $release -Filter '*.exe' -File -Recurse | Select-Object -First 1
if (-not $exe) { throw 'Release output does not contain an EXE.' }

New-Item -ItemType Directory -Force -Path $destination | Out-Null
Copy-Item -Path (Join-Path $release '*') -Destination $destination -Recurse -Force
if (-not (Test-Path (Join-Path $destination $exe.Name))) { throw 'Executable copy verification failed.' }
Remove-Item -LiteralPath $build -Recurse -Force

$afterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updated = [regex]::Replace($afterBuild, '(?m)^version:\s*\d+\.\d+\.\d+\s*$', "version: $next", 1)
if ($updated -eq $afterBuild) { throw 'Could not update pubspec version after successful build.' }
Set-Content -LiteralPath $pubspecPath -Value $updated -Encoding UTF8
Write-Host ("Build " + $current + " complete: " + $destination) -ForegroundColor Green

if (-not $SkipGit) {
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
$build = Join-Path $out (".build_" + $current)
if (Test-Path $destination) { throw ("Output already exists: " + $destination) }
if (Test-Path $build) { Remove-Item -LiteralPath $build -Recurse -Force }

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

Invoke-Checked 'flutter' @('pub','get') 'Resolve dependencies'
if (-not $SkipAnalyze) { Invoke-Checked 'flutter' @('analyze') 'Run analyzer' }
if (-not $SkipTests) { Invoke-Checked 'flutter' @('test') 'Run tests' }
Invoke-Checked 'flutter' @('build','windows','--release','--build-dir',$build,'--no-pub') 'Build Windows Release'

$release = Join-Path $build 'windows\x64\runner\Release'
if (-not (Test-Path $release)) { $release = Join-Path $build 'windows\runner\Release' }
if (-not (Test-Path $release)) { throw ("Release output directory not found under " + $build) }
$exe = Get-ChildItem -LiteralPath $release -Filter '*.exe' -File -Recurse | Select-Object -First 1
if (-not $exe) { throw 'Release output does not contain an EXE.' }

New-Item -ItemType Directory -Force -Path $destination | Out-Null
Copy-Item -Path (Join-Path $release '*') -Destination $destination -Recurse -Force
if (-not (Test-Path (Join-Path $destination $exe.Name))) { throw 'Executable copy verification failed.' }
Remove-Item -LiteralPath $build -Recurse -Force

$afterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updated = [regex]::Replace($afterBuild, '(?m)^version:\s*\d+\.\d+\.\d+\s*$', "version: $next", 1)
if ($updated -eq $afterBuild) { throw 'Could not update pubspec version after successful build.' }
Set-Content -LiteralPath $pubspecPath -Value $updated -Encoding UTF8
Write-Host ("Build " + $current + " complete: " + $destination) -ForegroundColor Green

if (-not $SkipGit) {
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
