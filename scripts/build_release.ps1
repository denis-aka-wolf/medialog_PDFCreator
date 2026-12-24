[CmdletBinding()]
param(
    [switch]$SkipAnalyze,
    [switch]$SkipTests,
    [switch]$SkipGit
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$Step
    )

    Write-Host ([Environment]::NewLine + '==> ' + $Step) -ForegroundColor Cyan
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ($Step + " failed with exit code " + $LASTEXITCODE + ". Version bump and Git publish were skipped.")
    }
}

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $projectRoot

$pubspecPath = Join-Path $projectRoot 'pubspec.yaml'
$pubspec = Get-Content -LiteralPath $pubspecPath -Raw
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\s*$')
if (-not $versionMatch.Success) {
    throw 'Could not parse pubspec.yaml version. Expected MAJOR.MINOR.PATCH.'
}

$major = [int]$versionMatch.Groups[1].Value
$minor = [int]$versionMatch.Groups[2].Value
$patch = [int]$versionMatch.Groups[3].Value
$currentVersion = "$major.$minor.$patch"
$nextVersion = "$major.$minor.$($patch + 1)"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter SDK was not found in PATH.'
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git was not found in PATH.'
}

if (-not $SkipGit) {
    $status = git status --porcelain
    if ($LASTEXITCODE -ne 0) { throw 'Could not inspect Git working tree.' }
    if ($status) {
        throw ("Git working tree is not clean. Commit or stash changes first:" +
            [Environment]::NewLine + ($status -join [Environment]::NewLine))
    }
}

$outRoot = Join-Path $projectRoot 'out'
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null
$outputDir = Join-Path $outRoot "medialog_pdf_creator_v$currentVersion"
$buildDir = Join-Path $outRoot ".build_$currentVersion"

if (Test-Path $outputDir) {
    throw "Output directory already exists: $outputDir. Remove or rename it before rebuilding."
}
if (Test-Path $buildDir) {
    Remove-Item -LiteralPath $buildDir -Recurse -Force
}

$windowsDir = Join-Path $projectRoot 'windows'
if (-not (Test-Path $windowsDir)) {
    Invoke-Checked -File 'flutter' -Arguments @('create', '--platforms=windows', '.') -Step 'Create Windows runner'
}

Invoke-Checked -File 'flutter' -Arguments @('pub', 'get') -Step 'Resolve Flutter dependencies'

if (-not $SkipAnalyze) {
    Invoke-Checked -File 'flutter' -Arguments @('analyze') -Step 'Run static analysis'
}
if (-not $SkipTests) {
    Invoke-Checked -File 'flutter' -Arguments @('test') -Step 'Run tests'
}

Invoke-Checked -File 'flutter' -Arguments @('build', 'windows', '--release', '--build-dir', $buildDir, '--no-pub') -Step 'Build Windows Release'

$releaseDir = Join-Path $buildDir 'windows\x64\runner\Release'
if (-not (Test-Path $releaseDir)) {
    $releaseDir = Join-Path $buildDir 'windows\runner\Release'
}
if (-not (Test-Path $releaseDir)) {
    throw "Flutter build completed but Release directory was not found under: $buildDir"
}
$exe = Get-ChildItem -LiteralPath $releaseDir -Filter '*.exe' -File -Recurse | Select-Object -First 1
if (-not $exe) {
    throw "No EXE was found in Release directory: $releaseDir"
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
Copy-Item -Path (Join-Path $releaseDir '*') -Destination $outputDir -Recurse -Force
if (-not (Test-Path (Join-Path $outputDir $exe.Name))) {
    throw 'Release executable was not copied to the output directory.'
}
Remove-Item -LiteralPath $buildDir -Recurse -Force

Write-Host ([Environment]::NewLine + "Build " + $currentVersion + " completed successfully.") -ForegroundColor Green
Write-Host ("Output: " + $outputDir) -ForegroundColor Green

$pubspecAfterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updatedPubspec = [regex]::Replace(
    $pubspecAfterBuild,
    '(?m)^version:\s*\d+\.\d+\.\d+\s*$',
    "version: $nextVersion",
    1
)
if ($updatedPubspec -eq $pubspecAfterBuild) {
    throw 'Build succeeded, but pubspec.yaml version line could not be updated.'
}
Set-Content -LiteralPath $pubspecPath -Value $updatedPubspec -Encoding UTF8

Write-Host ("Version bumped: " + $currentVersion + " -> " + $nextVersion) -ForegroundColor Green

if (-not $SkipGit) {
    Invoke-Checked -File 'git' -Arguments @('add', 'pubspec.yaml') -Step 'Stage version update'

    if (Test-Path $windowsDir) {
        Invoke-Checked -File 'git' -Arguments @('add', 'windows') -Step 'Stage Windows runner'
    }
    $metadataPath = Join-Path $projectRoot '.metadata'
    if (Test-Path $metadataPath) {
        Invoke-Checked -File 'git' -Arguments @('add', '.metadata') -Step 'Stage Flutter metadata'
    }

    Invoke-Checked -File 'git' -Arguments @('commit', '-m', "chore(release): bump version to $nextVersion") -Step 'Create release commit'
    Invoke-Checked -File 'git' -Arguments @('push', 'origin', 'HEAD') -Step 'Push release commit to origin'
}

Write-Host ([Environment]::NewLine + "Done. Built version: " + $currentVersion + "; next project version: " + $nextVersion + ".") -ForegroundColor Green
