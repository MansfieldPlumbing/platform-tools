#requires -Version 7.7
[CmdletBinding()]
param([Parameter(Mandatory)][string] $PscPath)

$ErrorActionPreference = 'Stop'
$compiler = $PscPath
$client = Join-Path (Split-Path -Parent $PSScriptRoot) 'android' | Join-Path -ChildPath 'adb.ps1'
. $client -FunctionsOnly
$directory = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($directory)
$artifact = Join-Path $directory 'native.dll'
$key = Join-Path $directory 'test-key'
$unprotected = Join-Path $directory 'unprotected-test-file'
try {
    $build = & $client -BuildNative -PscPath $compiler -NativeArtifact $artifact
    $native = [UsbAdbNative]::Load($artifact, $build.SHA256)
    $methods = @($native.GetMethods([Reflection.BindingFlags]'Public,Static,DeclaredOnly'))
    if ($methods.Count -ne 9 -or @($methods | Where-Object {
        ($_.Attributes -band [Reflection.MethodAttributes]::PinvokeImpl) -eq 0
    }).Count) { throw 'Native imports were not lowered to P/Invoke.' }
    foreach ($method in $methods) {
        $import = $method.GetCustomAttributes([Runtime.InteropServices.DllImportAttribute], $false)
        if ($import.Count -ne 1 -or -not $import[0].SetLastError) {
            throw 'Native imports must preserve the Windows error code.'
        }
    }
    $rejected = $false
    try { [void][UsbAdbNative]::Load($artifact, ('0' * 64)) } catch { $rejected = $true }
    if (-not $rejected) { throw 'A mismatched native digest was accepted.' }

    if ([OperatingSystem]::IsWindows()) {
        $first = [UsbAdbCrypto]::LoadOrCreateKey($key)
        try { $public = [Convert]::ToHexString($first.ExportSubjectPublicKeyInfo()) }
        finally { $first.Dispose() }
        $second = [UsbAdbCrypto]::LoadOrCreateKey($key)
        try {
            if ([Convert]::ToHexString($second.ExportSubjectPublicKeyInfo()) -cne $public) {
                throw 'Reload changed the key identity.'
            }
        } finally { $second.Dispose() }
        $hash = (Get-FileHash -LiteralPath $key).Hash
        $rejected = $false
        try { $stream = [UsbAdbCrypto]::CreateProtectedFile($key); $stream.Dispose() }
        catch { $rejected = $true }
        if (-not $rejected -or (Get-FileHash -LiteralPath $key).Hash -cne $hash) {
            throw 'An existing key was replaced.'
        }
        [IO.File]::WriteAllText($unprotected, 'test fixture')
        $stream = [IO.File]::OpenRead($unprotected)
        try {
            $rejected = $false
            try { [UsbAdbCrypto]::CheckKeySecurity($stream) } catch { $rejected = $true }
            if (-not $rejected) { throw 'An unprotected key ACL was accepted.' }
        } finally { $stream.Dispose() }
    }
    "ADB native import and key checks passed. Artifact SHA-256 $($build.SHA256)"
} finally {
    foreach ($file in $artifact, $key, $unprotected) {
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
    [IO.Directory]::Delete($directory)
}
