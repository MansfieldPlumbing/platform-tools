# Windows D3D12 diagnostics

Platform-tools owns the Windows D3D12 debug configuration, InfoQueue capture, DRED decoding and caller-provided dispatch associations. PSC supplies the compiler and native import lowering. The implementation is in `windows/D3D12Diagnostics.ps1` and requires compilation before its native calls can run.

## Build and verify

Use PowerShell 7.7 and a clean checkout of [PSC](https://github.com/MansfieldPlumbing/PSC/tree/5ea5576b13ea06cfe6b144a235272882b127af0e) at commit `5ea5576b13ea06cfe6b144a235272882b127af0e`. The build checks that revision and the compiler file's working-tree status. Choose an output directory without an existing `D3D12Diagnostics.dll`.

```powershell
./scripts/Build-WindowsDiagnostics.ps1 -Diagnostic D3D12 -PscPath <path-to-PSC.ps1> -OutputDirectory <output-directory>
./tests/windows/Test-D3D12Diagnostics.ps1 -PscPath <path-to-PSC.ps1>
```

The build uses PSC's deterministic file-backed compile interface and checks the emitted SHA-256. The host test compiles and loads the output and checks message windows, bounded breadcrumb history, ring overwrite, dispatch association, allocation decoding, adapter selection and lifecycle. It does not create a D3D12 device. On Windows x64, an operator may explicitly run the optional `-Device` check in a fresh process. `-GpuValidation` also requires `-Device` and Windows Graphics Tools. Without `-AdapterLuid`, this legacy smoke test requests the default adapter. It does not execute a workload.

## Explicit hardware selection

`PscD3D12Adapters.List()` enumerates DXGI adapter descriptions and session-local LUIDs. `SelectDescription(adapters, description)` requires one exact, case-insensitive description. `SelectLuid(adapters, luid)` requires one matching LUID. Both reject software and remote adapters. Duplicate descriptions require selection by LUID. `OpenLuid(luid, level, options)` resolves the hardware adapter again, checks its identity and verifies the created device's LUID. It never falls back to the default adapter. The caller owns and must dispose the returned device.

Use `./tests/windows/Test-D3D12Diagnostics.ps1 -PscPath <path-to-PSC.ps1> -ListAdapters` for read-only enumeration. Use `-Device -AdapterLuid <session-local-LUID>` to test a selected device in a fresh process. Supply `-Timing` for an empty-list timestamp check. Multiple LUIDs may be supplied as an array. Enumeration and an empty device smoke test do not establish model parity or throughput. LUIDs can change between Windows sessions, so record the actual description and vendor/device IDs with workload evidence.

## Evidence and ownership

Configure debug and DRED options before creating any device. GPU validation requires the debug layer. `PscD3D12Device.Open` takes an adapter pointer and feature level. A null pointer requests the default adapter. The returned owner holds the device reference and must be disposed. Its `DeviceAddress()` is borrowed and valid only while the owner remains alive. Other libraries must coordinate process-wide settings and device creation with the caller.

`Capture(maximumMessages)` returns typed evidence. The limit is 1–4096. `StoredMessages` is the stored count and `RetrievableMessages` is the count allowed by the current retrieval filter. Message indices use the latter count. Counts and retrieval are not atomic when another caller changes the queue. Status fields distinguish unavailable DRED data from a device that has not been removed. Capture does not force removal.

Each breadcrumb copies up to 64 chronological operations around the completion point. The DRED ring retains the last 65,536 operations. Overwritten entries are never attributed to a last completed operation. The history and completion flags distinguish missing, invalid and truncated data. `Completed` on an operation is meaningful only when `CompletionKnown` is true.

`PscD3D12DispatchIdentity.Create` accepts a command-list debug name, logical operation index, dispatch GUID, shader SHA-256, source revision digest and originating PSC operation name. `evidence.Associate(identities)` associates a unique command-list name and an included dispatch opcode and index with the caller's mapping. Duplicate mappings are rejected and ambiguous names remain unassociated. The caller must set unique command-list names and preserve the mapping when recording. The mapping does not independently authenticate shader, source or dispatch identity, or distinguish command-list reuse. PowerML workload instrumentation remains a separate integration.

## Timing and adapter budgets

`PscD3D12Timing.Open(owner)` retains the device and owns a direct queue, command list, timestamp queries, readback buffer and fence. Record work through the borrowed `CommandListAddress()`, then call `Submit()` and poll `TryRead()` until it returns a result. Keep all referenced resources alive until the fence completes. Dispose the session after completion. A failed signal after execution leaves resources retained until device removal because completion cannot be established.

The result contains GPU ticks, queue frequency, elapsed seconds and a GPU/CPU calibration pair. The CPU value is a QPC tick. Calibration can drift while the GPU is idle. This queue measures only its own recorded work and excludes host setup and transfer costs.

`PscD3D12Timing.ReadBudget(owner, node, segment)` resolves the device's adapter by LUID and reads the selected local or nonlocal budget. Its typed adapter identity includes the DXGI description, vendor, device, subsystem, revision, flags, dedicated memory and session-local LUID. LUIDs distinguish adapters within a Windows session and are not persistent hardware serials. Budget values can change between reads.

Run `./tests/windows/Test-D3D12Timing.ps1 -PscPath <path-to-PSC.ps1>` for host checks. Add `-Device` for an empty-list timestamp and budget smoke test on the default adapter. This does not qualify a model workload or any named physical adapter.

See Microsoft's [DRED guidance](https://learn.microsoft.com/en-us/windows/win32/direct3d12/use-dred) and [InfoQueue interface](https://learn.microsoft.com/en-us/windows/win32/api/d3d12sdklayers/nn-d3d12sdklayers-id3d12infoqueue). Real device removal, per-adapter qualification and automatic workload evidence remain unverified by the host tests.

The initial implementation was transferred from the reviewed PSC diagnostic candidate at `3fe7f81e415c827c02cbc03e2aed49224a1bb4a7`. Before timing was added, its deterministic compiled artifact had SHA-256 `DFB13AB7182278B5E2A62D00907C914F5593975FEE7657681DC4FA1CCCF6278E`, matching the PSC faculty build on the development host. Timing and adapter identity extend that artifact.
