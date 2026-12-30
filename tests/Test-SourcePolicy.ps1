#requires -Version 7.7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$gate=Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/Test-SourcePolicy.ps1'
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$fixture=Join-Path $temp ('platform-policy-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($fixture)
try{
    & git -C $fixture init --quiet
    if($LASTEXITCODE -ne 0){throw 'Cannot create the policy fixture'}
    [IO.File]::WriteAllText((Join-Path $fixture 'clean.ps1'),'$null=1')
    $null=& $gate -RepositoryPath $fixture -IncludeUntracked
    [IO.File]::WriteAllText((Join-Path $fixture 'prohibited.cs'),'')
    [IO.File]::WriteAllText((Join-Path $fixture 'private.txt'),('password'+'='+('x'*24)))
    [IO.File]::WriteAllText((Join-Path $fixture 'dynamic.ps1'),('Add'+'-Type -TypeDefinition x'))
    [IO.File]::WriteAllText((Join-Path $fixture 'location.txt'),('Z'+[char]58+[char]92+'fixture'))
    [string]$failure=''
    try{$null=& $gate -RepositoryPath $fixture -IncludeUntracked}catch{$failure=$_.Exception.Message}
    if(!$failure.Contains('prohibited source extension') -or !$failure.Contains('CredentialAssignment') -or
        !$failure.Contains('prohibited PowerShell execution') -or !$failure.Contains('absolute filesystem path')){
        throw 'The policy gate did not reject all fixture findings'
    }
    'PASS source policy accepts clean input and rejects prohibited source, synthetic credentials and paths'
}finally{
    $resolved=[IO.Path]::GetFullPath($fixture)
    if([IO.Path]::GetDirectoryName($resolved) -ne $temp.TrimEnd([IO.Path]::DirectorySeparatorChar) -or ![IO.Path]::GetFileName($resolved).StartsWith('platform-policy-') -or [IO.Path]::GetFileName($resolved).Length -ne 48){throw 'Unexpected fixture directory'}
    [IO.Directory]::Delete($resolved,$true)
}
