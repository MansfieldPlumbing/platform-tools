# Windows platform diagnostics

Platform-tools owns the ETW, security-event and dump operations in `windows/`. PSC compiles their typed PowerShell source. See [Windows D3D12 diagnostics](windows-d3d12-diagnostics.md) for the compiler pin and D3D12 contracts.

```powershell
./scripts/Build-WindowsDiagnostics.ps1 -Diagnostic Etw -PscPath <path-to-PSC.ps1> -OutputDirectory <new-directory>
./scripts/Build-WindowsDiagnostics.ps1 -Diagnostic SecurityEvents -PscPath <path-to-PSC.ps1> -OutputDirectory <new-directory>
./scripts/Build-WindowsDiagnostics.ps1 -Diagnostic Dump -PscPath <path-to-PSC.ps1> -OutputDirectory <new-directory>
```

The dump build also emits PSC's `HandleTable.dll` dependency. Load it before `DumpDiagnostics.dll`. Output directories must not already contain the artifacts. The build verifies the pinned PSC revision, its clean compiler file and the emitted hashes.

## ETW

`PscEtwSession.Open()` creates a unique private in-process logger and provider. Use `Emit(kind, value, activity, related)` for bounded numeric events, `Finish()` to stop and read the trace, and `Dispose()` in a finally block. Check rejected events and loss counters before interpreting records. A stop failure preserves the session name and output for diagnosis. The session does not enable kernel tracing or change tracing permissions. Windows x64 and permission to create a private logger are required.

`./tests/windows/Test-EtwDiagnostics.ps1 -PscPath <path-to-PSC.ps1>` checks synthetic records. Add `-Capture` for a private provider round trip on Windows.

## Security events

`PscSecurityEventSubscription.Open(source, includeExisting)` opens read-only local Defender or Code Integrity Operational channels. Drain `Read()` through null before calling `Wait(milliseconds)`, then close in a finally block. The three-argument overload explicitly admits sensitive fields. Default records omit paths, computer names, process names and free-form descriptions. Numeric status fields and recognized English action names remain visible. Treat evidence as sensitive.

`PscSecurityEvent.Correlates` requires matching source and machine tokens plus a Defender detection ID or a Code Integrity activity ID and an appropriate event pair. Tokens are scoped to the loaded faculty. Correlation does not establish that a particular platform-tools operation caused the event. Missing records do not establish absence of an action. The reader does not change security settings or elevate privileges.

`./tests/windows/Test-SecurityEvents.ps1 -PscPath <path-to-PSC.ps1>` checks synthetic XML, redaction and correlation. Add `-Live` to sample up to five existing records per channel, subject to access policy.

## Owned process dumps

`PscDumpDiagnostics.CaptureOwned(table, handle, path, limit)` accepts a live process handle managed by PSC's `HandleTable`. It pins the existing process owner and writes a bounded normal minidump to a new local file with a protected DACL. The caller owns retention and deletion. Dumps can contain sensitive process data. `CaptureCrashOwned` explicitly attaches to the owned process and terminates it after capturing an unhandled second-chance exception. It can also terminate the owned target if exception capture fails. The timeout does not bound every native call. Coordinate DbgHelp with other users in the same process.

`./tests/windows/Test-DumpDiagnostics.ps1 -PscPath <path-to-PSC.ps1>` checks callback bounds and builds a PSC-linked fixture. Add `-Capture` only when an isolated owned child and its intentional crash are acceptable. The test cleans up the owned job and temporary files. PSC linker code-range receipts remain a separate generic compiler capability and are not supplied by this platform-tools port.

The initial platform implementations came from the reviewed PSC ETW `aa7b71a`, dump `022591b` and preserved security-events worktree. The native calls and layouts were checked against Windows SDK 10.0.26100.0. Host checks run in CI without opening a device, starting a live trace, reading live security logs or capturing a process.
