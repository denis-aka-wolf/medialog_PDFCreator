[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 2147483647)]
    [int]$TemplateId,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath,

    [string]$AppPath,
    [string]$MedialogDirectory,
    [string]$BaseFilesDirectory,
    [string]$ConfigDirectory
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Resolve-ApplicationPath {
    param([string]$ExplicitPath)

    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        $candidate = [IO.Path]::GetFullPath($ExplicitPath)
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "Application executable was not found: $candidate"
        }
        return $candidate
    }

    $candidates = @(
        (Join-Path $PSScriptRoot 'medialog_pdf_creator.exe'),
        (Join-Path (Split-Path -Parent $PSScriptRoot) 'medialog_pdf_creator.exe')
    )

    $outDirectory = Join-Path (Split-Path -Parent $PSScriptRoot) 'out'
    if (Test-Path -LiteralPath $outDirectory -PathType Container) {
        $releases = @(Get-ChildItem -LiteralPath $outDirectory -Directory |
            Where-Object { $_.Name -match '^medialog_pdf_creator_v\d+\.\d+\.\d+$' } |
            Sort-Object { [version]($_.Name -replace '^medialog_pdf_creator_v', '') } -Descending)
        foreach ($release in $releases) {
            $candidates += Join-Path $release.FullName 'medialog_pdf_creator.exe'
        }
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    throw 'medialog_pdf_creator.exe was not found. Pass -AppPath with the full executable path.'
}

$app = Resolve-ApplicationPath -ExplicitPath $AppPath
$output = [IO.Path]::GetFullPath($OutputPath)
$outputDirectory = Split-Path -Parent $output
if ([string]::IsNullOrWhiteSpace($outputDirectory)) {
    throw 'OutputPath must contain a directory.'
}
New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null

$arguments = @(
    'render',
    '--source-type', 'TEMPLATE',
    '--source-id', $TemplateId.ToString(),
    '--output', $output
)
if (-not [string]::IsNullOrWhiteSpace($MedialogDirectory)) {
    $arguments += @('--medialog-dir', [IO.Path]::GetFullPath($MedialogDirectory))
}
if (-not [string]::IsNullOrWhiteSpace($BaseFilesDirectory)) {
    $arguments += @('--basefiles-dir', [IO.Path]::GetFullPath($BaseFilesDirectory))
}
if (-not [string]::IsNullOrWhiteSpace($ConfigDirectory)) {
    $arguments += @('--config-dir', [IO.Path]::GetFullPath($ConfigDirectory))
}

$logPath = "$output.log"
if (Test-Path -LiteralPath $output) {
    Remove-Item -LiteralPath $output -Force
}

Write-Host "Generating TEMPLATE:$TemplateId"
Write-Host "Application: $app"
Write-Host "Output: $output"

$previousErrorActionPreference = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    & $app @arguments
    $appExitCode = $LASTEXITCODE
}
finally {
    $ErrorActionPreference = $previousErrorActionPreference
}

if ($appExitCode -ne 0) {
    Write-Host "PDF generation failed (exit code $appExitCode). Log: $logPath" -ForegroundColor Red
    if (Test-Path -LiteralPath $logPath -PathType Leaf) {
        Get-Content -LiteralPath $logPath -Tail 40 | Write-Host
    }
    exit $appExitCode
}

if (-not (Test-Path -LiteralPath $output -PathType Leaf)) {
    Write-Host "The generator returned success but the PDF file was not created. Log: $logPath" -ForegroundColor Red
    if (Test-Path -LiteralPath $logPath -PathType Leaf) {
        Get-Content -LiteralPath $logPath -Tail 40 | Write-Host
    }
    exit 1
}

$stream = [IO.File]::OpenRead($output)
try {
    $signature = New-Object byte[] 5
    $read = $stream.Read($signature, 0, 5)
}
finally {
    $stream.Dispose()
}
if ($read -ne 5 -or [Text.Encoding]::ASCII.GetString($signature) -ne '%PDF-') {
    Remove-Item -LiteralPath $output -Force
    throw 'The output file does not have a valid PDF signature. The invalid file was removed.'
}

$file = Get-Item -LiteralPath $output
Write-Host "PDF_CREATED=$($file.FullName)"
Write-Host "PDF_SIZE=$($file.Length)"
