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

    Write-Host ([Environment]::NewLine + "==> $Step") -ForegroundColor Cyan
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Step завершился с кодом $LASTEXITCODE. Версия не увеличена, commit/push не выполнялись."
    }
}

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Set-Location $projectRoot

$pubspecPath = Join-Path $projectRoot 'pubspec.yaml'
$pubspec = Get-Content -LiteralPath $pubspecPath -Raw
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*(\d+)\.(\d+)\.(\d+)\s*$')
if (-not $versionMatch.Success) {
    throw 'Не удалось прочитать version: ожидается формат MAJOR.MINOR.PATCH в pubspec.yaml.'
}

$major = [int]$versionMatch.Groups[1].Value
$minor = [int]$versionMatch.Groups[2].Value
$patch = [int]$versionMatch.Groups[3].Value
$currentVersion = "$major.$minor.$patch"
$nextVersion = "$major.$minor.$($patch + 1)"

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter SDK не найден в PATH.'
}
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw 'Git не найден в PATH.'
}

if (-not $SkipGit) {
    $status = git status --porcelain
    if ($LASTEXITCODE -ne 0) { throw 'Не удалось проверить git status.' }
    if ($status) {
        throw ("Рабочее дерево Git не чистое. Сначала закоммить или убери локальные изменения:" +
            [Environment]::NewLine + ($status -join [Environment]::NewLine))
    }
}

$outRoot = Join-Path $projectRoot 'out'
New-Item -ItemType Directory -Force -Path $outRoot | Out-Null
$outputDir = Join-Path $outRoot "medialog_pdf_creator_v$currentVersion"
$buildDir = Join-Path $outRoot ".build_$currentVersion"

if (Test-Path $outputDir) {
    throw "Каталог результата уже существует: $outputDir. Удали или переименуй его перед повторной сборкой."
}
if (Test-Path $buildDir) {
    Remove-Item -LiteralPath $buildDir -Recurse -Force
}

$windowsDir = Join-Path $projectRoot 'windows'
if (-not (Test-Path $windowsDir)) {
    Invoke-Checked -File 'flutter' -Arguments @('create', '--platforms=windows', '.') -Step 'Создание Windows runner'
}

Invoke-Checked -File 'flutter' -Arguments @('pub', 'get') -Step 'Получение зависимостей'

if (-not $SkipAnalyze) {
    Invoke-Checked -File 'flutter' -Arguments @('analyze') -Step 'Статический анализ'
}
if (-not $SkipTests) {
    Invoke-Checked -File 'flutter' -Arguments @('test') -Step 'Модульные тесты'
}

Invoke-Checked -File 'flutter' -Arguments @('build', 'windows', '--release', '--build-dir', $buildDir, '--no-pub') -Step 'Release-сборка Windows'

$releaseDir = Join-Path $buildDir 'windows\x64\runner\Release'
if (-not (Test-Path $releaseDir)) {
    $releaseDir = Join-Path $buildDir 'windows\runner\Release'
}
if (-not (Test-Path $releaseDir)) {
    throw "Flutter завершил build, но каталог Release не найден. Ожидался путь внутри $buildDir."
}
if (-not (Get-ChildItem -LiteralPath $releaseDir -Filter '*.exe' -File -Recurse | Select-Object -First 1)) {
    throw "В каталоге Release не найден EXE: $releaseDir"
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
Copy-Item -Path (Join-Path $releaseDir '*') -Destination $outputDir -Recurse -Force
Remove-Item -LiteralPath $buildDir -Recurse -Force

Write-Host ([Environment]::NewLine + "Сборка $currentVersion успешно завершена.") -ForegroundColor Green
Write-Host "Результат: $outputDir" -ForegroundColor Green

$pubspecAfterBuild = Get-Content -LiteralPath $pubspecPath -Raw
$updatedPubspec = [regex]::Replace(
    $pubspecAfterBuild,
    '(?m)^version:\s*\d+\.\d+\.\d+\s*$',
    "version: $nextVersion",
    1
)
Set-Content -LiteralPath $pubspecPath -Value $updatedPubspec -Encoding utf8

Write-Host "Версия в pubspec.yaml увеличена: $currentVersion -> $nextVersion" -ForegroundColor Green

if (-not $SkipGit) {
    Invoke-Checked -File 'git' -Arguments @('add', 'pubspec.yaml') -Step 'Подготовка версии к commit'

    if (Test-Path $windowsDir) {
        Invoke-Checked -File 'git' -Arguments @('add', 'windows') -Step 'Добавление Windows runner'
    }
    $metadataPath = Join-Path $projectRoot '.metadata'
    if (Test-Path $metadataPath) {
        Invoke-Checked -File 'git' -Arguments @('add', '.metadata') -Step 'Добавление Flutter metadata'
    }

    Invoke-Checked -File 'git' -Arguments @('commit', '-m', "chore(release): bump version to $nextVersion") -Step 'Создание release commit'
    Invoke-Checked -File 'git' -Arguments @('push', 'origin', 'HEAD') -Step 'Отправка commit в origin'
}

Write-Host ([Environment]::NewLine + "Готово. Собранная версия: $currentVersion; следующая версия проекта: $nextVersion.") -ForegroundColor Green
