#requires -Version 7.4
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$client = Join-Path (Split-Path -Parent $PSScriptRoot) 'android/adb.ps1'
$tokens = $null
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($client, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw "ADB parse failed: $($parseErrors -join '; ')" }

$help = & $client help
if ($help -notmatch 'Android Debug Bridge' -or $help -notmatch 'stream') { throw 'Unexpected help output.' }
$version = & $client version -Api
if ($version.Transport -ne 'WinUSB' -or $version.Protocol -ne '0x01000001') { throw 'Unexpected version contract.' }

# Supply synthetic devices so selection cannot enumerate or open hardware.
. $client -FunctionsOnly
$devices = @(
    [pscustomobject]@{ Index = 0; FriendlyName = 'First'; InstanceId = 'first'; RedactedInstanceId = 'first' }
    [pscustomobject]@{ Index = 1; FriendlyName = 'Second'; InstanceId = 'second'; RedactedInstanceId = 'second' }
)
if ((Select-UsbAdbDevice -Selector '1' -Devices $devices).Index -ne 1) { throw 'Index selection failed.' }
if ((Select-UsbAdbDevice -Selector 'First' -Devices $devices).Index -ne 0) { throw 'Name selection failed.' }
if ((Select-UsbAdbDevice -Devices @($devices[0])).Index -ne 0) { throw 'Single-device selection failed.' }
$rejected = $false
try { [void](Select-UsbAdbDevice -Devices $devices) } catch { $rejected = $true }
if (-not $rejected) { throw 'Ambiguous selection was accepted.' }

$base = "$([char]47)$([Guid]::NewGuid().ToString('N'))"
$paths = @{}
foreach ($name in @('NullDevice', 'BootId', 'FastRpcEvents', 'TraceRoot', 'TraceInstances',
    'DmaBuffers', 'FastRpcLinksPattern', 'RemoteProc', 'RemoteProcPattern', 'DeviceFrequency',
    'DeviceFrequencyPattern', 'ThermalPattern', 'CpuFrequencyPattern', 'SimplePerf', 'Strace',
    'AdspDevicesPattern', 'CdspDevicesPattern', 'VendorRpcPattern', 'CdspTombstones', 'Tombstones',
    'Anrs', 'ProcRoot', 'MemoryInfo', 'InstallDirectory')) {
    $paths[$name] = if ($name.EndsWith('Pattern')) { "$base/*" } else { $base }
}
$script:AdbDevicePaths = $paths
if ((Get-AdbDevicePath 'InstallDirectory') -ne $base) { throw 'Path lookup failed.' }
if ((Get-AdbDevicePath 'CpuFrequencyPattern') -ne "$base/*") { throw 'Pattern lookup failed.' }
foreach ($bad in @("$base/..", "$base;id", "$base with space", '/')) {
    $rejected = $false
    try { [void](Confirm-AdbDevicePath -Path $bad) } catch { $rejected = $true }
    if (-not $rejected) { throw 'Unsafe path accepted.' }
}
$rejected = $false
try { [void](Get-AdbDevicePath 'Missing') } catch { $rejected = $true }
if (-not $rejected) { throw 'Missing path accepted.' }
$rejected = $false
try { [void](Stop-AdbTrace) } catch { $rejected = $true }
if (-not $rejected) { throw 'Global trace stop was accepted without opt-in.' }

# Capture diagnostic commands without opening a transport.
$script:capturedCommands = [Collections.Generic.List[string]]::new()
function Invoke-AdbRequest {
    param([hashtable] $Request)
    if ($Request.Op -ne 'exec-out') { throw 'Unexpected transport request in a device-free test.' }
    $script:capturedCommands.Add([string]$Request.Command)
    @{ Data = '' }
}
function Invoke-AdbShellText {
    param([string] $Device, [string] $Command)
    $script:capturedCommand = $Command
    $script:capturedCommands.Add($Command)
    @{ ExitCode = 0; Stdout = ''; Stderr = '' }
}
[void](Get-AdbDeviceCapabilities)
if ($script:capturedCommand.Contains('{{') -or -not $script:capturedCommand.Contains($base)) {
    throw 'Diagnostic path expansion failed.'
}
[void](Get-AdbMemoryState)
if ($script:capturedCommand.Contains('{{') -or -not $script:capturedCommand.Contains($base)) {
    throw 'Memory path expansion failed.'
}
[void](Get-AdbTombstone)
[void](Get-AdbDmaBuffer)
[void](Get-AdbFastRpcState)
[void](Get-AdbFrequencyState)
[void](Start-AdbTrace -Instance 'test')
[void](Stop-AdbTrace -Instance 'test')
if (@($script:capturedCommands | Where-Object { $_.Contains('{{') }).Count) {
    throw 'A diagnostic command contained an unresolved path.'
}

$previousKey = $env:PLATFORM_TOOLS_ADB_KEY
try {
    $expectedKey = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
    $env:PLATFORM_TOOLS_ADB_KEY = $expectedKey
    if ([UsbAdbCrypto]::GetDefaultKeyPath() -ne $expectedKey) { throw 'Key directory override failed.' }
    $env:PLATFORM_TOOLS_ADB_KEY = ''
    $rejected = $false
    try { [void][UsbAdbCrypto]::GetDefaultKeyPath() } catch { $rejected = $true }
    if (-not $rejected) { throw 'Missing key path was accepted.' }
} finally {
    $env:PLATFORM_TOOLS_ADB_KEY = $previousKey
}

'ADB device-free checks passed.'
