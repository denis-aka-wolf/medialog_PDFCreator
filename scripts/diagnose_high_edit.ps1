[CmdletBinding()]
param(
    [string]$MedialogDirectory = 'C:\Medialog',
    [string]$BaseFilesDirectory,
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$clsid = '{ADB3ECE0-1873-11D0-99B4-00550076453D}'
$results = [ordered]@{
    ComputerName = $env:COMPUTERNAME
    Is64BitOperatingSystem = [Environment]::Is64BitOperatingSystem
    Is64BitProcess = [Environment]::Is64BitProcess
    MedialogDirectory = $MedialogDirectory
    Files = @()
    ComRegistration = @()
    LicenseRegistryKeyNames = @()
    SearchErrors = @()
}

$roots = @(
    $MedialogDirectory,
    $BaseFilesDirectory,
    (Join-Path $env:windir 'SysWOW64'),
    (Join-Path $env:windir 'System32')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Select-Object -Unique

$wanted = @('H5OCX32.LIC','h5ocx32.ocx','H5OCX32.TLB','OC30.DLL','MFCANS32.DLL')
foreach ($root in $roots) {
    foreach ($name in $wanted) {
        try {
            $recurse = [string]::Equals($root, $MedialogDirectory, [StringComparison]::OrdinalIgnoreCase) -or
                ([string]::IsNullOrWhiteSpace($BaseFilesDirectory) -eq $false -and
                 [string]::Equals($root, $BaseFilesDirectory, [StringComparison]::OrdinalIgnoreCase))
            Get-ChildItem -LiteralPath $root -Filter $name -File -Recurse:$recurse -ErrorAction SilentlyContinue |
                ForEach-Object {
                    $version = $null
                    try { $version = $_.VersionInfo.FileVersion } catch {}
                    $results.Files += [pscustomobject]@{
                        Name = $_.Name
                        FullName = $_.FullName
                        Length = $_.Length
                        FileVersion = $version
                    }
                }
        } catch {
            $results.SearchErrors += "$root : $($_.Exception.Message)"
        }
    }
}

foreach ($view in @([Microsoft.Win32.RegistryView]::Registry32)) {
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey(
        [Microsoft.Win32.RegistryHive]::LocalMachine, $view)
    try {
        $keyPath = "SOFTWARE\Classes\CLSID\$clsid\InprocServer32"
        $key = $base.OpenSubKey($keyPath)
        if ($key) {
            $results.ComRegistration += [pscustomobject]@{
                View = 'Registry32'
                CLSID = $clsid
                InprocServer32 = $key.GetValue('')
            }
            $key.Dispose()
        }
        foreach ($licensePath in @('SOFTWARE\Classes\Licenses','SOFTWARE\Classes\WOW6432Node\Licenses')) {
            $licenseRoot = $base.OpenSubKey($licensePath)
            if ($licenseRoot) {
                foreach ($name in $licenseRoot.GetSubKeyNames()) {
                    $results.LicenseRegistryKeyNames += $name
                }
                $licenseRoot.Dispose()
            }
        }
    } finally { $base.Dispose() }
}

$results.Files = @($results.Files | Sort-Object FullName -Unique)
$results.LicenseRegistryKeyNames = @($results.LicenseRegistryKeyNames | Sort-Object -Unique)
$json = $results | ConvertTo-Json -Depth 6
if ($OutputPath) {
    $json | Set-Content -LiteralPath $OutputPath -Encoding UTF8
    Write-Host "Diagnostic report saved: $OutputPath"
} else {
    $json
}
