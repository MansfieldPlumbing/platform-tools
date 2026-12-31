#requires -Version 7.4
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$report = Join-Path (Split-Path -Parent $PSScriptRoot) 'Get-PlatformDiagnosticReport.ps1'
$hostReport = & $report
if ($hostReport.Platform -notin 'Windows', 'Linux', 'Other' -or
    $hostReport.LogicalProcessorCount -lt 1 -or $null -ne $hostReport.LinuxMemorySnapshot) {
    throw 'Unexpected host report.'
}

$fixture = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
try {
    [IO.File]::WriteAllLines($fixture, [string[]]@('MemTotal: 1024 kB', 'MemAvailable: 512 kB', 'SwapTotal: 64 kB'))
    $snapshot = (& $report -LinuxMemoryInfoPath $fixture).LinuxMemorySnapshot
    if ($snapshot.TotalBytes -ne 1048576 -or $snapshot.AvailableBytes -ne 524288 -or
        $snapshot.SwapTotalBytes -ne 65536 -or $null -ne $snapshot.SwapFreeBytes) {
        throw 'Unexpected Linux memory snapshot.'
    }
    [IO.File]::WriteAllLines($fixture, [string[]]@('MemTotal: 1 kB', 'MemTotal: 2 kB', 'MemAvailable: 1 kB'))
    $rejected = $false
    try { [void](& $report -LinuxMemoryInfoPath $fixture) } catch { $rejected = $true }
    if (-not $rejected) { throw 'Duplicate memory field accepted.' }
} finally {
    if ([IO.File]::Exists($fixture)) { [IO.File]::Delete($fixture) }
}

'Platform diagnostic report checks passed.'
