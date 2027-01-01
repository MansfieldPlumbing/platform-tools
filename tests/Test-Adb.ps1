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

# Network transport against a stand-in daemon on the loopback address: token signature, then one stream of 3 MiB.
$endpoint = ConvertTo-AdbEndpoint 'phone.example'
if ($endpoint.Port -ne 5555 -or $endpoint.Text -ne 'phone.example:5555') { throw 'Default port failed.' }
if ((ConvertTo-AdbEndpoint '[::1]:37000').Text -ne '[::1]:37000') { throw 'IPv6 endpoint failed.' }
foreach ($bad in 'a b', 'host:0', 'host:70000', 'host:1:2') {
    $rejected = $false
    try { [void](ConvertTo-AdbEndpoint $bad) } catch { $rejected = $true }
    if (-not $rejected) { throw "Endpoint '$bad' was accepted." }
}
$merged = @(Add-AdbNetworkDevice -UsbDevices @() -Endpoints @('127.0.0.1:5555'))
if ($merged.Count -ne 1 -or $merged[0].Index -ne 0 -or $merged[0].Door -ne 'tcp:127.0.0.1:5555') { throw 'Network device listing failed.' }

$rsa = [System.Security.Cryptography.RSA]::Create(2048)
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$daemon = Start-ThreadJob -ArgumentList $listener, $rsa -ScriptBlock {
    param($listener, $rsa)
    $socket = $listener.AcceptTcpClient()
    $wire = $socket.GetStream()
    $receive = {
        $header = [byte[]]::new(24); $wire.ReadExactly($header, 0, 24)
        $data = [byte[]]::new([BitConverter]::ToUInt32($header, 12))
        if ($data.Length) { $wire.ReadExactly($data, 0, $data.Length) }
        [pscustomobject]@{ Command = [BitConverter]::ToUInt32($header, 0); Arg0 = [BitConverter]::ToUInt32($header, 4); Arg1 = [BitConverter]::ToUInt32($header, 8); Data = $data }
    }
    $send = {
        param([uint32]$command, [uint32]$arg0, [uint32]$arg1, [byte[]]$data = [byte[]]::new(0))
        $header = [byte[]]::new(24); $i = 0
        foreach ($word in $command, $arg0, $arg1, ([uint32]$data.Length), ([uint32]0), ([uint32]($command -bxor 0xFFFFFFFF))) {
            [BitConverter]::GetBytes([uint32]$word).CopyTo($header, $i); $i += 4
        }
        $wire.Write($header, 0, 24)
        if ($data.Length) { $wire.Write($data, 0, $data.Length) }
    }
    $null = & $receive                                             # CNXN
    $token = [byte[]](1..20)
    & $send 0x48545541 1 0 $token                                  # AUTH TOKEN
    $answer = & $receive
    $signed = $rsa.VerifyHash($token, $answer.Data, [System.Security.Cryptography.HashAlgorithmName]::SHA1, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    & $send 0x4e584e43 0x01000001 1048576 ([Text.Encoding]::ASCII.GetBytes('device::ro.product.model=Stand-in;'))
    $open = & $receive
    $local = $open.Arg0
    & $send 0x59414b4f 7 $local                                    # OKAY
    foreach ($part in 1..3) {
        $chunk = [byte[]]::new(1048576); [Array]::Fill($chunk, [byte]$part)
        & $send 0x45545257 7 $local $chunk                         # WRTE
        do { $reply = & $receive } until ($reply.Command -eq 0x59414b4f)
    }
    & $send 0x45534c43 7 $local                                    # CLSE
    try { while ($true) { $null = & $receive } } catch { }
    $socket.Dispose()
    [pscustomobject]@{ Signed = $signed; Service = [Text.Encoding]::UTF8.GetString($open.Data).TrimEnd([char]0) }
}
try {
    $info = @(Add-AdbNetworkDevice -Endpoints @("127.0.0.1:$port"))[0]
    $network = [UsbAdbClient]::new($info, $rsa, $null)
    try {
        $network.Connect()
        if ($network.GetDeviceProperties()['ro.product.model'] -ne 'Stand-in') { throw 'Network banner failed.' }
        $stream = [AdbStream]::new($network, 'exec:stand-in')
        $memory = [IO.MemoryStream]::new()
        try { $stream.CopyTo($memory) } finally { $stream.Dispose() }
        $bytes = $memory.ToArray()
        if ($bytes.Length -ne 3145728 -or $bytes[0] -ne 1 -or $bytes[1048576] -ne 2 -or $bytes[3145727] -ne 3) { throw "Network stream failed: $($bytes.Length) bytes." }
    } finally { $network.Dispose() }
    $served = $daemon | Wait-Job -Timeout 30 | Receive-Job
    if (-not $served.Signed -or $served.Service -ne 'exec:stand-in') { throw 'The stand-in daemon saw a bad session.' }
} finally {
    $listener.Stop()
    $daemon | Remove-Job -Force
}

'ADB device-free checks passed.'
