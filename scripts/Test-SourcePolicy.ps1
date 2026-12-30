#requires -Version 7.7
[CmdletBinding()]
param([string]$RepositoryPath, [switch]$IncludeUntracked)

$ErrorActionPreference='Stop'
$root=if($RepositoryPath){(Resolve-Path -LiteralPath $RepositoryPath).ProviderPath}else{Split-Path -Parent $PSScriptRoot}
$files=@(& git -C $root ls-files --cached)
if($LASTEXITCODE -ne 0){throw 'Cannot enumerate tracked files'}
$deleted=@(& git -C $root ls-files --deleted)
if($LASTEXITCODE -ne 0){throw 'Cannot enumerate deleted files'}
if($IncludeUntracked){
    $extra=@(& git -C $root ls-files --others --exclude-standard)
    if($LASTEXITCODE -ne 0){throw 'Cannot enumerate untracked files'}
    $files+=$extra
}
$prohibited=@('.c','.cc','.cpp','.cxx','.h','.hpp','.cs','.fs','.fsx','.py','.js','.ts','.rs','.go','.java')
$text=@('.ps1','.psm1','.psd1','.md','.yml','.yaml','.json','.txt')
$patterns=@{
    PrivateKey='-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----'
    GitHubToken='(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}'
    CredentialUrl='https?://[^/\s:@]+:[^/\s@]+@'
    CredentialAssignment='(?i)(?:api[_-]?key|password|access[_-]?token)\s*[:=]\s*[''\x22]?[A-Za-z0-9_./+-]{16,}'
    PrivatePath='(?i)[A-Z]:\\Users\\[^\\\s]+\\'
    SshKey='ssh-(?:rsa|ed25519)\s+[A-Za-z0-9+/]{24,}'
}
$findings=[Collections.Generic.List[string]]::new()
foreach($file in $files){
    if($file -in $deleted){continue}
    $extension=[IO.Path]::GetExtension($file).ToLowerInvariant()
    if($extension -in $prohibited){$findings.Add($file+': prohibited source extension');continue}
    if($extension -notin $text){continue}
    $path=Join-Path $root $file
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw ('Missing source file: '+$file)}
    $content=[IO.File]::ReadAllText($path)
    if($extension -in '.ps1','.psm1','.psd1'){
        $tokens=$null;$parseErrors=$null
        $tree=[Management.Automation.Language.Parser]::ParseInput($content,[ref]$tokens,[ref]$parseErrors)
        # Dump source is parsed again by the build with PSC's HandleTable contract loaded.
        $contracts=@('HandleTable','HandleTableLease','HandleProcess','HandleProcessWindows')
        $invalid=@($parseErrors | Where-Object {
            $file -cne 'windows/DumpDiagnostics.ps1' -or $_.ErrorId -ne 'TypeNotFound' -or $_.Extent.Text -notin $contracts
        })
        if($invalid.Count){$findings.Add($file+': PowerShell parse error');continue}
        $nodes=$tree.FindAll({param($node)
            if($node -is [Management.Automation.Language.CommandAst]){return $node.GetCommandName() -ieq 'Add-Type'}
            if($node -is [Management.Automation.Language.InvokeMemberExpressionAst]){
                return $node.Member.Value -in 'DefineDynamicAssembly','DefinePInvokeMethod','CompileAssemblyFromSource'
            }
            if($node -is [Management.Automation.Language.TypeExpressionAst]){
                return $node.TypeName.FullName.Contains('Reflection.Emit') -or $node.TypeName.FullName.Contains('CSharpCodeProvider') -or $node.TypeName.FullName.Contains('CSharpCompilation')
            }
            return $false
        },$true)
        if(@($nodes).Count){$findings.Add($file+': prohibited compiler or dynamic native emission')}
    }
    foreach($category in $patterns.Keys){
        if([Text.RegularExpressions.Regex]::IsMatch($content,$patterns[$category])){$findings.Add($file+': '+$category)}
    }
}
if($findings.Count){throw ('Source policy findings: '+($findings -join '; '))}
"PASS source policy for $($files.Count) files"
