#requires -Version 7.4
[CmdletBinding()]
param([string] $LinuxMemoryInfoPath)

$ErrorActionPreference = 'Stop'

function Read-LinuxMemoryInfo {
    param([Parameter(Mandatory)][string] $Path)
    $file = Get-Item -LiteralPath $Path
    if ($file -isnot [IO.FileInfo] -or $file.Length -gt 1048576) {
        throw 'Linux memory input must be a file of at most one MiB.'
    }
    $values = @{}
    $lines = @(Get-Content -LiteralPath $file.FullName -TotalCount 513)
    if ($lines.Count -gt 512) { throw 'Linux memory input exceeds the line limit.' }
    foreach ($line in $lines) {
        $parts = $line -split ':', 2
        if ($parts.Count -ne 2 -or $parts[0] -notin 'MemTotal', 'MemAvailable', 'SwapTotal', 'SwapFree') { continue }
        if ($values.ContainsKey($parts[0]) -or $parts[1] -notmatch '^\s*([0-9]+)\s+kB\s*$') {
            throw "Invalid Linux memory field $($parts[0])."
        }
        $number = 0L
        if (-not [long]::TryParse($Matches[1], [ref]$number) -or $number -gt [long]::MaxValue / 1024) {
            throw "Linux memory field $($parts[0]) is out of range."
        }
        $values[$parts[0]] = $number * 1024L
    }
    if (-not $values.ContainsKey('MemTotal') -or -not $values.ContainsKey('MemAvailable')) {
        throw 'Linux memory input must include MemTotal and MemAvailable.'
    }
    [pscustomobject]@{
        TotalBytes = $values.MemTotal
        AvailableBytes = $values.MemAvailable
        SwapTotalBytes = $values.SwapTotal
        SwapFreeBytes = $values.SwapFree
    }
}

$platform = if ([OperatingSystem]::IsWindows()) { 'Windows' }
    elseif ([OperatingSystem]::IsLinux()) { 'Linux' }
    else { 'Other' }
$memory = if ($LinuxMemoryInfoPath) { Read-LinuxMemoryInfo -Path $LinuxMemoryInfoPath } else { $null }
[pscustomobject]@{
    Platform = $platform
    OSDescription = [Runtime.InteropServices.RuntimeInformation]::OSDescription
    OSArchitecture = [Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    ProcessArchitecture = [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture.ToString()
    PowerShellVersion = $PSVersionTable.PSVersion.ToString()
    LogicalProcessorCount = [Environment]::ProcessorCount
    LinuxMemorySnapshot = $memory
}
