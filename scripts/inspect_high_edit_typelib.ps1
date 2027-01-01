param(
    [string]$TypeLibraryPath,
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'

$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$bridgeProject = Join-Path $projectRoot 'tools\sql_server_bridge\PdfCreator.SqlBridge.csproj'
$bridgeOutput = Join-Path $projectRoot 'out\high-edit-typelib-inspector-x86'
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
    throw "Type library file not found: $TypeLibraryPath"
}

if ([string]::IsNullOrWhiteSpace($TypeLibraryPath)) {
    throw @"
Could not locate H5OCX32.TLB automatically.
Expected location next to this repository:
  ..\MyMed\h5ocx32.ocx\H5OCX32.TLB

You can specify the path explicitly:
  .\scripts\inspect_high_edit_typelib.ps1 -TypeLibraryPath 'C:\path\H5OCX32.TLB'
"@
}

if (-not (Test-Path -LiteralPath $bridgeProject -PathType Leaf)) {
    throw "SQL Bridge project not found: $bridgeProject"
}

Write-Host "Type Library: $TypeLibraryPath"
Write-Host "Publishing x86 diagnostic SQL Bridge for the legacy SLTG type library..."

dotnet publish $bridgeProject -c Release -r win-x86 --self-contained true -o $bridgeOutput
if ($LASTEXITCODE -ne 0) {
    throw "x86 SQL Bridge publish failed with exit code $LASTEXITCODE."
}

$bridgeExe = Join-Path $bridgeOutput 'PdfCreator.SqlBridge.exe'
if (-not (Test-Path -LiteralPath $bridgeExe -PathType Leaf)) {
    throw "Bridge executable was not created: $bridgeExe"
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

Write-Host "Inspecting COM Type Library..."
$rawResponse = $request | & $bridgeExe
$exitCode = $LASTEXITCODE
if ($exitCode -ne 0) {
    throw "Inspector failed with exit code $exitCode. See diagnostic output above."
}

$responseText = ($rawResponse -join [Environment]::NewLine).Trim()
if ([string]::IsNullOrWhiteSpace($responseText)) {
    throw 'Inspector returned an empty response.'
}

try {
    $response = $responseText | ConvertFrom-Json
} catch {
    throw "Inspector returned invalid JSON: $($_.Exception.Message)"
}

if (-not $response.ok -or -not $response.inspection) {
    throw "Inspector did not report success: $responseText"
}

$formattedJson = $response | ConvertTo-Json -Depth 100
[System.IO.File]::WriteAllText(
    $OutputPath,
    $formattedJson + [Environment]::NewLine,
    [System.Text.UTF8Encoding]::new($false)
)

Write-Host ''
Write-Host 'Completed.'
Write-Host "JSON: $OutputPath"
Write-Host "Types in library: $($response.inspection.typeCount)"
Write-Host ''
Write-Host 'Commit the JSON file to the MyMed repository:'
Write-Host '  git add docs/reverse-engineering/high-edit-typelib.json'
Write-Host "  git commit -m 'Add HighEdit COM Type Library dump'"
Write-Host '  git push'
