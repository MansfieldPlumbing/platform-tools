#requires -Version 7.7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PscPath,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [ValidateSet('D3D12','Etw','SecurityEvents','Dump')][string]$Diagnostic='D3D12'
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
$module=switch($Diagnostic){
    'D3D12' {@{Name='D3D12Diagnostics';Classes=@('PscD3D12DiagnosticOptions','PscD3D12Message','PscD3D12DispatchIdentity','PscD3D12BreadcrumbOperation','PscD3D12Breadcrumb','PscD3D12Allocation','PscD3D12Evidence','PscD3D12Native','PscD3D12Device','PscD3D12TimestampResult','PscD3D12AdapterIdentity','PscD3D12BudgetResult','PscD3D12Timing','PscD3D12Adapters')}}
    'Etw' {@{Name='EtwDiagnostics';Classes=@('PscEtwRecord','PscEtwCapture','PscEtwNative','PscEtwCallback','PscEtwSession')}}
    'SecurityEvents' {@{Name='SecurityEvents';Classes=@('PscSecurityEvent','PscSecurityEventNative','PscSecurityEventSubscription')}}
    'Dump' {@{Name='DumpDiagnostics';Classes=@('PscDumpEvidence','PscDumpState','PscDumpNative','PscDumpCallback','PscDumpDebugWork','PscDumpDiagnostics')}}
}
$artifact=Join-Path $directory ($module.Name+'.dll')
if(Test-Path -LiteralPath $artifact){throw 'The output artifact already exists'}
[void][IO.Directory]::CreateDirectory($directory)
$source=Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'windows') ($module.Name+'.ps1')
if($Diagnostic -eq 'Dump'){
    $dependency=Join-Path $directory 'HandleTable.dll'
    if(Test-Path -LiteralPath $dependency){throw 'The PSC HandleTable artifact already exists'}
    $handleBuild=& $compiler -Mode BuildFaculty -Faculty HandleTable -RuntimeDirectory $directory
    if(!(Test-Path -LiteralPath $dependency) -or (Get-FileHash -LiteralPath $dependency).Hash -cne $handleBuild.SHA256){throw 'PSC HandleTable artifact identity differs'}
    # PowerShell resolves source type names while parsing, before PSC links the contract.
    $loaded=[Reflection.Assembly]::LoadFrom($dependency)
    if((Get-FileHash -LiteralPath $loaded.Location).Hash -cne $handleBuild.SHA256){throw 'A different HandleTable assembly is already loaded'}
    $build=& $compiler -Mode Compile -SourcePath $source -ClassNames $module.Classes -OutputPath $artifact -ContractReferences @($dependency) -Deterministic
}else{
    $build=& $compiler -Mode Compile -SourcePath $source -ClassNames $module.Classes -OutputPath $artifact -Deterministic
}
if(!(Test-Path -LiteralPath $artifact)){throw 'PSC did not emit the diagnostic artifact'}
$hash=(Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash
if($build.SHA256 -cne $hash){throw 'PSC artifact hash differs from the emitted file'}
return $build
