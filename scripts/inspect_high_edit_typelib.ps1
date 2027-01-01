param(
    [string]$TypeLibraryPath,
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$bridgeProject = Join-Path $projectRoot 'tools\sql_server_bridge\PdfCreator.SqlBridge.csproj'
$bridgeOutput = Join-Path $projectRoot 'out\high-edit-typelib-inspector'
$defaultTypeLibraryCandidates = @(
    (Join-Path $projectRoot '..\MyMed\h5ocx32.ocx\H5OCX32.TLB'),
    (Join-Path $projectRoot '..\MyMED\h5ocx32.ocx\H5OCX32.TLB'),
    (Join-Path $projectRoot 'h5ocx32.ocx\H5OCX32.TLB'),
    (Join-Path $projectRoot 'tools\h5ocx32.ocx\H5OCX32.TLB')
)

if ([string]::IsNullOrWhiteSpace($TypeLibraryPath)) {
    foreach ($candidate in $defaultTypeLibraryCandidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $TypeLibraryPath = (Resolve-Path -LiteralPath $candidate).Path
            break
        }
    }
} elseif (Test-Path -LiteralPath $TypeLibraryPath -PathType Leaf) {
    $TypeLibraryPath = (Resolve-Path -LiteralPath $TypeLibraryPath).Path
} else {
    throw "Файл Type Library не найден: $TypeLibraryPath"
}

if ([string]::IsNullOrWhiteSpace($TypeLibraryPath)) {
    throw @"
Не удалось автоматически найти H5OCX32.TLB.
Ожидаемое расположение рядом с репозиторием:
  ..\MyMed\h5ocx32.ocx\H5OCX32.TLB

Можно указать путь явно:
  .\scripts\inspect_high_edit_typelib.ps1 -TypeLibraryPath 'C:\путь\H5OCX32.TLB'
"@
}

if (-not (Test-Path -LiteralPath $bridgeProject -PathType Leaf)) {
    throw "Проект SQL Bridge не найден: $bridgeProject"
}

Write-Host "Type Library: $TypeLibraryPath"
Write-Host "Публикация диагностического SQL Bridge..."

dotnet publish $bridgeProject -c Release -r win-x64 --self-contained true -o $bridgeOutput
if ($LASTEXITCODE -ne 0) {
    throw "Не удалось собрать SQL Bridge (код $LASTEXITCODE)."
}

$bridgeExe = Join-Path $bridgeOutput 'PdfCreator.SqlBridge.exe'
if (-not (Test-Path -LiteralPath $bridgeExe -PathType Leaf)) {
    throw "После публикации не найден файл: $bridgeExe"
}

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $myMedRoot = Split-Path -Parent $TypeLibraryPath
    $myMedRoot = Split-Path -Parent $myMedRoot
    if ((Split-Path -Leaf $myMedRoot) -ieq 'MyMed') {
        $outputDirectory = Join-Path $myMedRoot 'docs\reverse-engineering'
    } else {
        $outputDirectory = Join-Path $projectRoot 'docs\research'
    }
    $OutputPath = Join-Path $outputDirectory 'high-edit-typelib.json'
} else {
    $OutputPath = [System.IO.Path]::GetFullPath($OutputPath)
    $outputDirectory = Split-Path -Parent $OutputPath
}

New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null

$request = @{
    operation = 'inspectTypeLib'
    typeLibraryPath = $TypeLibraryPath
} | ConvertTo-Json -Compress

Write-Host "Чтение COM Type Library..."
$rawResponse = $request | & $bridgeExe
$exitCode = $LASTEXITCODE
if ($exitCode -ne 0) {
    throw "Инспектор завершился с кодом $exitCode. Подробности выше."
}

$responseText = ($rawResponse -join [Environment]::NewLine).Trim()
if ([string]::IsNullOrWhiteSpace($responseText)) {
    throw 'Инспектор вернул пустой ответ.'
}

try {
    $response = $responseText | ConvertFrom-Json
} catch {
    throw "Инспектор вернул некорректный JSON: $($_.Exception.Message)"
}

if (-not $response.ok -or -not $response.inspection) {
    throw "Инспектор не подтвердил успешное выполнение: $responseText"
}

$formattedJson = $response | ConvertTo-Json -Depth 100
[System.IO.File]::WriteAllText(
    $OutputPath,
    $formattedJson + [Environment]::NewLine,
    [System.Text.UTF8Encoding]::new($false)
)

Write-Host ''
Write-Host 'Готово.'
Write-Host "JSON: $OutputPath"
Write-Host "Типов в библиотеке: $($response.inspection.typeCount)"
Write-Host ''
Write-Host 'Добавь JSON в Git и отправь его в репозиторий MyMed:'
Write-Host "  git add docs/reverse-engineering/high-edit-typelib.json"
Write-Host "  git commit -m 'Добавлен дамп COM Type Library HighEdit'"
Write-Host '  git push'
