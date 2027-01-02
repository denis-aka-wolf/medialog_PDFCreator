[CmdletBinding()]
param(
    [switch]$SkipAnalyze,
    [switch]$SkipTests,
    [switch]$SkipGit
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Нормализуем кодировку вывода PowerShell и дочерних процессов (dotnet/flutter).
$utf8Encoding = New-Object System.Text.UTF8Encoding -ArgumentList $false
[Console]::OutputEncoding = $utf8Encoding
[Console]::InputEncoding = $utf8Encoding
$OutputEncoding = $utf8Encoding

function Invoke-Checked {
    param([string]$File, [string[]]$Arguments, [string]$Step)
    Write-Host ([Environment]::NewLine + '==> ' + $Step) -ForegroundColor Cyan
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $commandOutput = @(& $File @Arguments 2>&1)
        $commandExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    $commandOutput | ForEach-Object { Write-Host $_ }
    if ($commandExitCode -ne 0) {
        throw ($Step + ' failed with exit code ' + $commandExitCode + '. No version bump or Git publish was performed.')
    }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $root

$pubspecPath = Join-Path $root 'pubspec.yaml'
$pubspec = Get-Content -LiteralPath $pubspecPath -Raw
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\s*$')
if (-not $versionMatch.Success) {
    throw 'pubspec.yaml must contain version MAJOR.MINOR.PATCH.'
}
$current = $versionMatch.Groups[1].Value + '.' + $versionMatch.Groups[2].Value + '.' + $versionMatch.Groups[3].Value
$next = $versionMatch.Groups[1].Value + '.' + $versionMatch.Groups[2].Value + '.' + ([int]$versionMatch.Groups[3].Value + 1)

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter was not found in PATH.'
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git was not found in PATH.'
}
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw '.NET SDK 10 is required to build the SQL Server and HighEdit ActiveX bridges.'
}

$testFile = Join-Path $root 'test\widget_test.dart'
if (Test-Path $testFile) {
    $testText = Get-Content -LiteralPath $testFile -Raw
    if ($testText -match 'package:material_ui/material_ui\.dart' -and $testText -match '\bMyApp\b') {
        Remove-Item -LiteralPath $testFile -Force
        Write-Host 'Removed incompatible default Flutter widget test.' -ForegroundColor Yellow
    }
}

if (-not $SkipGit) {
    $status = @(git status --porcelain)
    if ($LASTEXITCODE -ne 0) {
        throw 'git status failed.'
    }
    $bad = @($status | Where-Object {
        $_ -notmatch '^\?\? windows/' -and
        $_ -notmatch '^\?\? \.metadata$' -and
        $_ -notmatch '^ M analysis_options\.yaml$' -and
        -not ((-not (Test-Path $testFile)) -and ($_ -match '^ D test/widget_test\.dart$'))
    })
    if ($bad.Count -gt 0) {
        throw ('Git working tree has unrelated changes. Commit or stash them first:' + [Environment]::NewLine + ($bad -join [Environment]::NewLine))
    }
}

$out = Join-Path $root 'out'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$destination = Join-Path $out ('medialog_pdf_creator_v' + $current)
$staging = Join-Path $out ('.staging_' + $current + '_' + [guid]::NewGuid().ToString('N'))
$build = Join-Path $root 'build'
if (Test-Path $destination) {
    throw ('Output already exists: ' + $destination)
}

$windows = Join-Path $root 'windows'

# Purge the obsolete standalone Dart CLI from prior local builds immediately.
foreach ($legacyRelease in @(
    (Join-Path $build 'windows\x64\runner\Release'),
    (Join-Path $build 'windows\runner\Release')
)) {
    $legacyCliRuntime = Join-Path $legacyRelease 'cli_runtime'
    if (Test-Path -LiteralPath $legacyCliRuntime -PathType Container) {
        Remove-Item -LiteralPath $legacyCliRuntime -Recurse -Force
        Write-Host ('Removed obsolete directory: ' + $legacyCliRuntime) -ForegroundColor Yellow
    }
}
$reuseExistingBuild = Test-Path $destination
if ($reuseExistingBuild) {
    Write-Host ('==> Verify existing release output: ' + $destination) -ForegroundColor Cyan
    $existingExe = Join-Path $destination 'medialog_pdf_creator.exe'
    $existingDll = Join-Path $destination 'flutter_windows.dll'
    $existingAssets = Join-Path $destination 'data\flutter_assets'
    if (-not (Test-Path $existingExe -PathType Leaf)) { throw 'Existing output is missing medialog_pdf_creator.exe.' }
    if (-not (Test-Path $existingDll -PathType Leaf)) { throw 'Existing output is missing flutter_windows.dll.' }
    if (-not (Test-Path $existingAssets -PathType Container)) { throw 'Existing output is missing data\flutter_assets.' }
    Write-Host 'Existing release output is valid. Continuing with version bump and Git publication.' -ForegroundColor Green
}
else {
    if (-not (Test-Path $windows)) {
        $temp = Join-Path ([IO.Path]::GetTempPath()) ('medialog_runner_' + [guid]::NewGuid().ToString('N'))
        try {
            Invoke-Checked 'flutter' @('create', '--platforms=windows', '--project-name', 'medialog_pdf_creator', $temp) 'Generate temporary Windows runner'
            Copy-Item -LiteralPath (Join-Path $temp 'windows') -Destination $windows -Recurse
        }
        finally {
            if (Test-Path $temp) {
                Remove-Item -LiteralPath $temp -Recurse -Force
            }
        }
    }
    
    Invoke-Checked 'flutter' @('clean') 'Clean previous build artifacts'
    Invoke-Checked 'flutter' @('pub', 'get') 'Resolve dependencies'

    Invoke-Checked 'dotnet' @('publish', (Join-Path $root 'tools\sql_server_bridge\PdfCreator.SqlBridge.csproj'), '-c', 'Release', '-r', 'win-x64', '--self-contained', 'true') 'Build bundled SQL Server bridge'
    Invoke-Checked 'dotnet' @('publish', (Join-Path $root 'tools\high_edit_activex_bridge\HighEdit.ActiveXBridge.csproj'), '-c', 'Release', '-r', 'win-x86', '--self-contained', 'true') 'Build isolated HighEdit ActiveX bridge'
    
    if (-not $SkipAnalyze) {
        Write-Host ([Environment]::NewLine + '==> Run analyzer') -ForegroundColor Cyan
        $previousPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $analyzerOutput = @(& flutter analyze 2>&1)
            $analyzerExitCode = $LASTEXITCODE
        }
        finally {
            $ErrorActionPreference = $previousPreference
        }
        $analyzerText = ($analyzerOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
        $analyzerOutput | ForEach-Object { Write-Host $_ }
    
        if ($analyzerText -match '(?m)^\s*(error|warning)\s-') {
            throw 'Run analyzer reported errors or warnings. No version bump or Git publish was performed.'
        }
        if ($analyzerExitCode -ne 0 -and $analyzerText -notmatch '(?m)^\s*info\s-') {
            throw ('Run analyzer failed with exit code ' + $analyzerExitCode + '. No version bump or Git publish was performed.')
        }
    }
    
    if (-not $SkipTests) {
        Invoke-Checked 'flutter' @('test') 'Run tests'
    }
    
    # Flutter build windows does not accept --build-dir.
    Invoke-Checked 'flutter' @('build', 'windows', '--release', '--no-pub') 'Build Windows Release'
    
    $release = Join-Path $build 'windows\x64\runner\Release'
    if (-not (Test-Path $release)) {
        $release = Join-Path $build 'windows\runner\Release'
    }
    if (-not (Test-Path $release)) {
        throw ('Release output directory was not found under ' + $build)
    }

    # Place the self-contained bridge beside the Flutter executable in the same release bundle.
    $bridgeExe = Join-Path $root 'tools\sql_server_bridge\bin\Release\net10.0-windows\win-x64\publish\PdfCreator.SqlBridge.exe'
    if (-not (Test-Path $bridgeExe -PathType Leaf)) {
        throw ('SQL Server bridge publish output is missing: ' + $bridgeExe)
    }
    Copy-Item -LiteralPath $bridgeExe -Destination (Join-Path $release 'PdfCreator.SqlBridge.exe') -Force
    $highEditBridgeExe = Join-Path $root 'tools\high_edit_activex_bridge\bin\Release\net10.0-windows\win-x86\publish\HighEdit.ActiveXBridge.exe'
    if (-not (Test-Path $highEditBridgeExe -PathType Leaf)) {
        throw ('HighEdit ActiveX bridge publish output is missing: ' + $highEditBridgeExe)
    }
    Copy-Item -LiteralPath $highEditBridgeExe -Destination (Join-Path $release 'HighEdit.ActiveXBridge.exe') -Force
    # Remove leftovers from older releases: render mode is hosted by the Flutter EXE.
    $legacyCliRuntime = Join-Path $release 'cli_runtime'
    if (Test-Path -LiteralPath $legacyCliRuntime -PathType Container) {
        Remove-Item -LiteralPath $legacyCliRuntime -Recurse -Force
    }
    Copy-Item -LiteralPath (Join-Path $root 'scripts\render_pdf.ps1') -Destination (Join-Path $release 'render_pdf.ps1') -Force
    Copy-Item -LiteralPath (Join-Path $root 'scripts\diagnose_high_edit.ps1') -Destination (Join-Path $release 'diagnose_high_edit.ps1') -Force

    $expectedExe = Join-Path $release 'medialog_pdf_creator.exe'
    $runtimeDll = Join-Path $release 'flutter_windows.dll'
    $flutterAssets = Join-Path $release 'data\flutter_assets'
    if (-not (Test-Path $expectedExe -PathType Leaf)) {
        throw ('Expected executable was not produced: ' + $expectedExe)
    }
    if (-not (Test-Path $runtimeDll -PathType Leaf)) {
        throw 'Release output is missing flutter_windows.dll.'
    }
    if (-not (Test-Path $flutterAssets -PathType Container)) {
        throw 'Release output is missing data\flutter_assets.'
    }
    
    New-Item -ItemType Directory -Force -Path $staging | Out-Null
    try {
        Get-ChildItem -LiteralPath $release -Force | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination $staging -Recurse -Force
        }
        if (-not (Test-Path (Join-Path $staging 'medialog_pdf_creator.exe') -PathType Leaf)) {
            throw 'Executable copy verification failed.'
        }
        if (-not (Test-Path (Join-Path $staging 'flutter_windows.dll') -PathType Leaf)) {
            throw 'Runtime DLL copy verification failed.'
        }
        if (-not (Test-Path (Join-Path $staging 'PdfCreator.SqlBridge.exe') -PathType Leaf)) {
            throw 'SQL Server bridge copy verification failed. The release must contain both executables.'
        if (-not (Test-Path (Join-Path $staging 'HighEdit.ActiveXBridge.exe') -PathType Leaf)) {
            throw 'HighEdit ActiveX bridge copy verification failed.'
        }
        }
        if (-not (Test-Path (Join-Path $staging 'render_pdf.ps1') -PathType Leaf)) {
            throw 'PDF command wrapper copy verification failed.'
        }
        if (-not (Test-Path (Join-Path $staging 'diagnose_high_edit.ps1') -PathType Leaf)) {
            throw 'HighEdit diagnostic script copy verification failed.'
        }
        if (-not (Test-Path (Join-Path $staging 'data\flutter_assets') -PathType Container)) {
            throw 'Flutter assets copy verification failed.'
        }
        Move-Item -LiteralPath $staging -Destination $destination
    }
    finally {
        if (Test-Path $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force
        }
    }
}

$afterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updated = [regex]::Replace($afterBuild, '(?m)^version:\s*\d+\.\d+\.\d+\s*$', ('version: ' + $next), 1)
if ($updated -eq $afterBuild) {
    throw 'Could not update pubspec version after successful build.'
}
Set-Content -LiteralPath $pubspecPath -Value $updated -Encoding UTF8
$packagePath = Join-Path $out ('medialog_pdf_creator_v' + $current + '_win-x64.zip')
if (Test-Path -LiteralPath $packagePath) {
    Remove-Item -LiteralPath $packagePath -Force
}
Compress-Archive -Path (Join-Path $destination '*') -DestinationPath $packagePath -CompressionLevel Optimal
if (-not (Test-Path -LiteralPath $packagePath -PathType Leaf)) {
    throw 'Portable deployment archive was not created.'
}
Write-Host ('Build ' + $current + ' complete: ' + $destination) -ForegroundColor Green
Write-Host ('Portable server package: ' + $packagePath) -ForegroundColor Green

if (-not $SkipGit) {
    if (-not (Test-Path $testFile)) {
        $trackedTest = @(git ls-files -- 'test/widget_test.dart')
        if ($trackedTest.Count -gt 0) {
            Invoke-Checked 'git' @('add', '-u', '--', 'test/widget_test.dart') 'Stage removal of incompatible default test'
        }
        else {
            Write-Host 'The incompatible default test is not tracked by Git; no removal needs staging.' -ForegroundColor DarkGray
        }
    }
    Invoke-Checked 'git' @('add', 'pubspec.yaml') 'Stage version change'

    $analysisStatus = @(git status --porcelain -- analysis_options.yaml)
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not inspect analyzer configuration status.'
    }
    if ($analysisStatus -match '^ M analysis_options\.yaml$') {
        Invoke-Checked 'git' @('add', 'analysis_options.yaml') 'Stage analyzer configuration'
    }
    if (Test-Path $windows) {
        Invoke-Checked 'git' @('add', 'windows') 'Stage Windows runner'
    }
    $metadata = Join-Path $root '.metadata'
    if (Test-Path $metadata) {
        Invoke-Checked 'git' @('add', '.metadata') 'Stage Flutter metadata'
    }
    Invoke-Checked 'git' @('commit', '-m', ('chore(release): bump version to ' + $next)) 'Create release commit'
    Invoke-Checked 'git' @('push', 'origin', 'HEAD') 'Push release commit'
}

Write-Host ('Done. Built ' + $current + '; next version is ' + $next + '.') -ForegroundColor Green
