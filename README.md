# Platform Tools

PowerShell tools for platform diagnostics and device interaction. The current ADB client is [android/adb.ps1](android/adb.ps1), a Windows USB host client for Android Debug Bridge.

PSC owns reusable compilation and native primitives. Subsystem owns host and runspace integration. PowerML owns model-specific integration. Platform Tools owns platform diagnostic operations and their orchestration.

## Host diagnostics

The platform diagnostic report returns the host OS and process architectures, PowerShell version and logical processor count. It runs on Windows and Linux without elevation. On Linux, supply the path of a memory-information file to include a read-only memory snapshot. A captured file can also be inspected on another host. Missing optional swap fields remain unavailable.

```powershell
$report = Read-Host 'Path to the platform diagnostic report script'
& $report
$memoryInfo = Read-Host 'Path to a Linux memory-information file'
& $report -LinuxMemoryInfoPath $memoryInfo
```

## Requirements

- PowerShell 7.4 or later on Windows for the USB client.
- An Android device with USB debugging enabled, a WinUSB-compatible ADB interface and driver, and an authorized host key.
- The Windows PnP commands used for discovery, including `Get-PnpDevice`.
- Exclusive access to the selected USB interface. Close competing ADB clients before using the tool. The script does not stop another application's server.

The client uses .NET cryptography and PSC-compiled, file-backed WinUSB imports. It does not require `adb.exe` or the standard TCP port 5037 server. Build the native imports with PowerShell 7.7 and [PSC at the pinned revision](https://github.com/MansfieldPlumbing/PSC/tree/5ea5576b13ea06cfe6b144a235272882b127af0e).

```powershell
$adb = Read-Host 'Path to the ADB script'
$psc = Read-Host 'Path to the pinned PSC compiler'
$native = Read-Host 'Full path for a new native artifact'
$build = & $adb -BuildNative -PscPath $psc -NativeArtifact $native
$digest = $build.SHA256
```

The build checks the PSC revision and compiler file status, refuses to overwrite an artifact, and reports its SHA-256. Retain that digest with the artifact. Runtime loading verifies the digest before loading the compiled assembly.

## Configuration

Supply `-RegistryRoot` for device operations. It identifies the Windows registry key containing the ADB device-class interface key. The client appends the ADB interface GUID. Obtain the root from the approved configuration for the host. The client does not guess a registry location.

Set `PLATFORM_TOOLS_ADB_KEY` to the full path of the authorized private key. The parent directory must already exist. The client creates a new private key with a protected owner-only Windows ACL and never overwrites an existing key. Existing keys must have a protected owner-only ACL or loading is refused. The private key is stored as unencrypted PEM, so protect the directory and storage. The public key is derived from the private key on request. The connection holder inherits the environment when it starts. Stop this tool's holder before changing the key setting.

Supply `-DevicePaths` for diagnostics and installation. Its keys identify paths on the Android device, and its values must be absolute paths from the device's approved layout. Path values may contain letters, digits, periods, underscores, hyphens and separators. Keys ending in `Pattern` also accept glob characters `*`, `[` and `]`. Relative segments, whitespace and shell metacharacters are rejected. The null sink must identify the device's null device. The client cannot establish that a supplied path has the intended meaning without device access.

| Keys | Use |
| --- | --- |
| `InstallDirectory` | Writable staging directory for APK installation. |
| `NullDevice` | Null sink for diagnostic command errors. |
| `Tombstones`, `Anrs`, `CdspTombstones` | Android and vendor crash evidence directories. |
| `BootId`, `MemoryInfo`, `ProcRoot` | Kernel boot identity, memory information and process data. |
| `TraceRoot`, `TraceInstances`, `FastRpcEvents` | Trace filesystem root, instance directory and FastRPC event directory. |
| `DmaBuffers`, `FastRpcLinksPattern`, `RemoteProc`, `RemoteProcPattern` | DMA-BUF and FastRPC inspection. |
| `DeviceFrequency`, `DeviceFrequencyPattern`, `ThermalPattern`, `CpuFrequencyPattern` | Frequency and thermal inspection. |
| `SimplePerf`, `Strace`, `AdspDevicesPattern`, `CdspDevicesPattern`, `VendorRpcPattern` | Tool and vendor capability discovery. |

Only supply keys used by the requested operation. For example, `caps` requires the capability discovery keys, while `shell` does not require device paths. Keep approved settings outside the repository when they contain private information.

## Usage

Inspect local help and version without connecting to a device.

```powershell
$adb = Read-Host 'Path to the ADB script'
& $adb help
& $adb version -Api
```

The following commands connect to an authorized device. Supply the registry root and key path from the host configuration. Select a device by zero-based index or unique name when several are attached.

```powershell
$registry = Read-Host 'Windows device-class registry root'
$env:PLATFORM_TOOLS_ADB_KEY = Read-Host 'Full path to the authorized ADB key'
& $adb devices -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest
& $adb shell -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest -Device 0 -Api 'id'
```

To run capability discovery, supply the device paths from the approved layout.

```powershell
$paths = @{}
foreach ($name in @('NullDevice', 'BootId', 'FastRpcEvents', 'TraceRoot',
    'TraceInstances', 'DmaBuffers', 'FastRpcLinksPattern', 'RemoteProc',
    'DeviceFrequency', 'ThermalPattern', 'SimplePerf', 'Strace',
    'AdspDevicesPattern', 'CdspDevicesPattern', 'VendorRpcPattern', 'CdspTombstones')) {
    $paths[$name] = Read-Host "Device path for $name"
}
& $adb caps -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest -Device 0 -DevicePaths $paths -Api
```

Commands include `shell` with stdout, stderr and exit status, binary `exec-out`, `push`, `pull`, and `install`. The `-Api` switch returns objects where supported. `exec-out -Api` returns a byte array. The `stream` command returns an owned .NET stream for a device service such as `tcp:<port>` or `localabstract:<name>`. Dispose the stream when finished.

The connection holder starts on demand and keeps a connection per device. Requests and streams are synchronous and must not be used concurrently. `start-server` and `kill-server` manage this tool's holder and require its matching registry root. They do not manage the standard ADB server. Do not run other clients against the same USB interface at the same time.

## Network devices (adb over TCP)

The same protocol and key over a socket, for a phone whose USB port should stay free for a wall charger. Switch the phone once over USB, then connect to its address.

```powershell
& $adb tcpip 5555 -Device 0 -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest
& $adb connect <phone address>:5555 -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest
```

A connected network device appears in `devices` and takes the same commands. The connection lasts until `disconnect` or `kill-server`. A holder started before this feature must be stopped with `kill-server` first.

To put the phone back to USB only, run `usb` against it (over either transport), or restart the phone.

```powershell
& $adb usb -Device 0 -RegistryRoot $registry -NativeArtifact $native -NativeSha256 $digest
```

While in TCP mode the phone listens on every network it joins. Hosts still need an authorized key, and the traffic is not encrypted. Wireless debugging (pairing and TLS) is a different mode and is not implemented.
## Diagnostics and safety

`caps`, `dmesg`, `tombstones`, `dmabuf`, `fastrpc`, `mem`, `freq`, `trace-start`, `trace-stop`, `bundle`, and `experiment` expose device diagnostics. Availability depends on the device, kernel, permissions and build. Some operations require root or a debuggable build. Inspect availability and errors before interpreting measurements. Unavailable counters are not measurements.

Device shell commands execute with the privileges granted by the device. Install, file transfers, root/unroot, tracing and baseline clearing can change device state. Baseline clearing deletes files in the configured tombstone and ANR directories and clears logcat buffers. Trace setup uses a dedicated instance. Global tracing requires explicit `-AllowGlobalTrace` and can disrupt other users. For `trace-stop`, supply the instance returned by `trace-start -Api` through `-TraceInstance`. Obtain authorization and coordinate with other device users before running these operations.

Diagnostic bundles, command output and keys can contain private data. Store them securely and review them before sharing. Device paths are supplied explicitly because Android and vendor layouts vary. Tracefs and procfs operations still use the kernel's defined interface names beneath the supplied roots.

Wireless debugging pairing, Android USB-host transport, Linux host transport and concurrent streams are not implemented. `derive-pairing-key` exposes only HKDF derivation and does not perform pairing. This client does not claim complete compatibility with the official ADB CLI.

## Verification and provenance

Run the device-free checks using the path to the test script.

```powershell
$test = Read-Host 'Path to the device-free ADB test script'
& $test
$reportTest = Read-Host 'Path to the platform report test script'
& $reportTest
$nativeTest = Read-Host 'Path to the ADB native test script'
& $nativeTest -PscPath $psc
```

The initial client was extracted from [PSC](https://github.com/MansfieldPlumbing/PSC/blob/5ea5576b13ea06cfe6b144a235272882b127af0e/scripts/adb.ps1) at commit `5ea5576b13ea06cfe6b144a235272882b127af0e`, with source SHA-256 `4572136E555FA74B20C9001784C4714F63A0A559D36E042D0ADB5427D66D7D9F`. The extraction makes host and device paths explicit, changes the holder name to avoid mixing with legacy copies, and resolves the source revision from the client checkout when available. The WinUSB imports are compiled through PSC. Existing pinned consumers retain their copies until explicitly migrated and verified.

The checks cover parsing, local help and version, synthetic device selection, path validation, generated diagnostic commands with a mocked transport, PSC import lowering, and protected key creation and rejection on Windows. The native test compiles the imports and creates a temporary synthetic key. The checks do not establish real-device transport, permissions or diagnostic parity. Historical device receipts remain in the consuming projects and apply to their pinned revisions.
