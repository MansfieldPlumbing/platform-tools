#requires -Version 7.7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PscPath,
    [Parameter(Mandatory)][string]$OutputDirectory
)

$ErrorActionPreference='Stop'
$compiler=(Resolve-Path -LiteralPath $PscPath).ProviderPath
if([IO.Path]::GetFileName($compiler) -cne 'PSC.ps1'){throw 'PscPath must identify PSC.ps1'}
$root=Split-Path -Parent $compiler
$revision=& git -C $root rev-parse HEAD
if($LASTEXITCODE -ne 0 -or $revision -cne '5ea5576b13ea06cfe6b144a235272882b127af0e'){throw 'PSC revision differs from the pinned compiler'}
$changes=@(& git -C $root status --porcelain=v1 --untracked-files=no -- PSC.ps1)
if($LASTEXITCODE -ne 0 -or $changes.Count -ne 0){throw 'The pinned PSC compiler has local changes'}
$directory=[IO.Path]::GetFullPath($OutputDirectory)
$artifact=Join-Path $directory 'D3D12Diagnostics.dll'
if(Test-Path -LiteralPath $artifact){throw 'The output artifact already exists'}
[void][IO.Directory]::CreateDirectory($directory)
$source=Join-Path (Split-Path -Parent $PSScriptRoot) 'windows/D3D12Diagnostics.ps1'
$classes=@('PscD3D12DiagnosticOptions','PscD3D12Message','PscD3D12DispatchIdentity','PscD3D12BreadcrumbOperation','PscD3D12Breadcrumb','PscD3D12Allocation','PscD3D12Evidence','PscD3D12Native','PscD3D12Device')
$build=& $compiler -Mode Compile -SourcePath $source -ClassNames $classes -OutputPath $artifact -Deterministic
if(!(Test-Path -LiteralPath $artifact)){throw 'PSC did not emit the diagnostic artifact'}
$hash=(Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash
if($build.SHA256 -cne $hash){throw 'PSC artifact hash differs from the emitted file'}
return $build
