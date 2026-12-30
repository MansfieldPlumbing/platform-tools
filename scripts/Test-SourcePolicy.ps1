#requires -Version 7.7
[CmdletBinding()]
param([string]$RepositoryPath, [switch]$IncludeUntracked)

$ErrorActionPreference='Stop'
$root=if($RepositoryPath){(Resolve-Path -LiteralPath $RepositoryPath).ProviderPath}else{Split-Path -Parent $PSScriptRoot}
$files=@(& git -C $root ls-files --cached)
if($LASTEXITCODE -ne 0){throw 'Cannot enumerate tracked files'}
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
    AwsKey='AKIA[0-9A-Z]{16}'
    Jwt='eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}'
    CredentialUrl='https?://[^/\s:@]+:[^/\s@]+@'
    CredentialAssignment='(?i)(?:api[_-]?key|password|access[_-]?token)\s*[:=]\s*[''\x22]?[A-Za-z0-9_./+-]{16,}'
    SshKey='ssh-(?:rsa|ed25519)\s+[A-Za-z0-9+/]{24,}'
}
$findings=[Collections.Generic.List[string]]::new()
foreach($file in $files){
    $extension=[IO.Path]::GetExtension($file).ToLowerInvariant()
    if($extension -in $prohibited){$findings.Add($file+': prohibited source extension');continue}
    if($extension -notin $text){continue}
    $path=Join-Path $root $file
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw ('Missing source file: '+$file)}
    $content=[IO.File]::ReadAllText($path)
    foreach($category in $patterns.Keys){
        if([Text.RegularExpressions.Regex]::IsMatch($content,$patterns[$category])){$findings.Add($file+': '+$category)}
    }
    $withoutUrls=[Text.RegularExpressions.Regex]::Replace($content,'https?://[^\s)]+','')
    $absolutePath='(?i)(?<![a-z0-9])[a-z]:[\\/]|(?<![a-z0-9_.$}])/(?:[a-z0-9._-]+/)+[a-z0-9._-]+|\\\\[a-z0-9_.-]+\\'
    if([Text.RegularExpressions.Regex]::IsMatch($withoutUrls,$absolutePath)){$findings.Add($file+': absolute filesystem path')}
    if($extension -in '.ps1','.psm1','.psd1'){
        $tokens=$null
        $errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
        if($errors.Count){$findings.Add($file+': PowerShell parse errors');continue}
        $nodes=$ast.FindAll({param($node)
            $node -is [Management.Automation.Language.CommandAst] -or
            $node -is [Management.Automation.Language.InvokeMemberExpressionAst]
        },$true)
        foreach($node in $nodes){
            if($node -is [Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -in 'Add-Type','Invoke-Expression','iex'){
                $findings.Add($file+': prohibited PowerShell execution')
                break
            }
            if($node -is [Management.Automation.Language.InvokeMemberExpressionAst] -and
                $node.Member.Value -in 'DefineDynamicAssembly','DefinePInvokeMethod'){
                $findings.Add($file+': dynamic native emitter')
                break
            }
        }
    }
}
if($findings.Count){throw ('Source policy findings: '+($findings -join '; '))}
"PASS source policy for $($files.Count) files"
