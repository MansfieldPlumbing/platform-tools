# Platform differential evidence. Compile this file with PSC before use.
class PscPlatformDifference {
    [string] $Path
    [string] $Kind
    [string] $Expected
    [string] $Actual
}

class PscPlatformOutcome {
    [object] $Value
    [string] $ExceptionType
    [string] $ExceptionMessage
    [double] $Milliseconds
    static [PscPlatformOutcome] Create([object]$value,[Exception]$exception,[double]$milliseconds){
        $result=[PscPlatformOutcome]::new()
        if($null -ne $exception){
            $result.ExceptionType=$exception.GetType().AssemblyQualifiedName
            $result.ExceptionMessage=$exception.Message
        }else{$result.Value=[PscPlatformDifferential]::Copy($value,0)}
        $result.Milliseconds=$milliseconds
        return $result
    }
}

class PscPlatformReproducer {
    [System.Reflection.MethodInfo] $Lowered
    [System.Reflection.MethodInfo] $Reference
    [string] $LoweredIdentity
    [string] $ReferenceIdentity
    [string] $InputText
    hidden [object[]] $Inputs
    [object[]] Arguments(){return [object[]][PscPlatformDifferential]::Copy($this.Inputs,0)}
}

class PscPlatformEvidence {
    [PscPlatformReproducer] $Reproducer
    [PscPlatformOutcome] $Lowered
    [PscPlatformOutcome] $Reference
    [string] $Relation
    [PscPlatformDifference] $Difference
    [PscPlatformDifference] $LoweredMutation
    [PscPlatformDifference] $ReferenceMutation
    [object[]] $LoweredArguments
    [object[]] $ReferenceArguments
}

class PscPlatformDifferential {
    static [object] Copy([object]$value,[int]$depth){
        $seen=[Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
        return [PscPlatformDifferential]::CopyGraph($value,$depth,$seen)
    }
    static hidden [object] CopyGraph([object]$value,[int]$depth,[Collections.Generic.HashSet[object]]$seen){
        if($depth -gt 32){throw [NotSupportedException]::new('Differential value exceeds 32 levels')}
        if($null -eq $value){return $null}
        [type]$type=$value.GetType()
        if($value -is [Array]){
            [Array]$array=$value
            if(!$seen.Add($array)){throw [NotSupportedException]::new('Aliased or cyclic differential arrays are unsupported')}
            if(!$type.IsSZArray -or $array.Length -gt 4096){throw [NotSupportedException]::new('Differential arrays must be zero-based vectors of at most 4096 elements')}
            [Array]$copy=[Array]::CreateInstance($type.GetElementType(),$array.Length)
            for([int]$i=0;$i -lt $array.Length;$i++){$copy.SetValue([PscPlatformDifferential]::CopyGraph($array.GetValue($i),$depth+1,$seen),$i)}
            return $copy
        }
        if($value -is [IntPtr] -or $value -is [UIntPtr]){throw [NotSupportedException]::new('Pointer values cannot be reproduced')}
        if($type.IsPrimitive -or $type.IsEnum -or $value -is [string] -or $value -is [decimal]){return $value}
        throw [NotSupportedException]::new('Unsupported differential value '+$type.FullName)
    }
    static hidden [string] DescribeOwned([object]$value){
        if($null -eq $value){return 'null'}
        [type]$type=$value.GetType();[string]$name=$type.AssemblyQualifiedName
        if($value -is [Array]){
            $parts=[Collections.Generic.List[string]]::new()
            foreach($item in [Array]$value){$parts.Add([PscPlatformDifferential]::DescribeOwned($item))}
            return $name+'['+[string]::Join(',',$parts)+']'
        }
        if($value -is [double]){return $name+':0x'+[BitConverter]::DoubleToInt64Bits([double]$value).ToString('X16',[Globalization.CultureInfo]::InvariantCulture)}
        if($value -is [float]){return $name+':0x'+[BitConverter]::SingleToInt32Bits([float]$value).ToString('X8',[Globalization.CultureInfo]::InvariantCulture)}
        if($value -is [decimal]){
            $parts=[Collections.Generic.List[string]]::new()
            foreach($word in [decimal]::GetBits([decimal]$value)){$parts.Add($word.ToString('X8',[Globalization.CultureInfo]::InvariantCulture))}
            return $name+':0x'+[string]::Join('',$parts)
        }
        if($value -is [string]){
            $text=[Text.StringBuilder]::new()
            foreach($unit in ([string]$value).ToCharArray()){$null=$text.Append(([int]$unit).ToString('X4',[Globalization.CultureInfo]::InvariantCulture))}
            return $name+':0x'+$text.ToString()
        }
        if($value -is [char]){return $name+':0x'+([int][char]$value).ToString('X4',[Globalization.CultureInfo]::InvariantCulture)}
        if($type.IsEnum){return $name+':'+[Enum]::Format($type,$value,'D')}
        return $name+':'+[Convert]::ToString($value,[Globalization.CultureInfo]::InvariantCulture)
    }
    static [string] Describe([object]$value){return [PscPlatformDifferential]::DescribeOwned([PscPlatformDifferential]::Copy($value,0))}
    static hidden [PscPlatformDifference] Difference([string]$path,[string]$kind,[string]$expected,[string]$actual){
        $result=[PscPlatformDifference]::new()
        $result.Path=$path;$result.Kind=$kind;$result.Expected=$expected;$result.Actual=$actual
        return $result
    }
    static hidden [PscPlatformDifference] CompareOwned([object]$expected,[object]$actual,[string]$path){
        if($null -eq $expected -or $null -eq $actual){
            if($null -eq $expected -and $null -eq $actual){return $null}
            return [PscPlatformDifferential]::Difference($path,'Null',[PscPlatformDifferential]::DescribeOwned($expected),[PscPlatformDifferential]::DescribeOwned($actual))
        }
        if($expected.GetType() -ne $actual.GetType()){
            return [PscPlatformDifferential]::Difference($path,'Type',$expected.GetType().AssemblyQualifiedName,$actual.GetType().AssemblyQualifiedName)
        }
        if($expected -is [Array]){
            [Array]$left=$expected;[Array]$right=$actual
            if($left.Length -ne $right.Length){return [PscPlatformDifferential]::Difference($path,'Length',[string]$left.Length,[string]$right.Length)}
            for([int]$i=0;$i -lt $left.Length;$i++){
                [string]$next=$path+'['+$i.ToString([Globalization.CultureInfo]::InvariantCulture)+']'
                $difference=[PscPlatformDifferential]::CompareOwned($left.GetValue($i),$right.GetValue($i),$next)
                if($null -ne $difference){return $difference}
            }
            return $null
        }
        [string]$a=[PscPlatformDifferential]::DescribeOwned($expected)
        [string]$b=[PscPlatformDifferential]::DescribeOwned($actual)
        if(![string]::Equals($a,$b,[StringComparison]::Ordinal)){return [PscPlatformDifferential]::Difference($path,'Value',$a,$b)}
        return $null
    }
    static [PscPlatformDifference] FirstDifference([object]$expected,[object]$actual,[string]$path){
        return [PscPlatformDifferential]::CompareOwned([PscPlatformDifferential]::Copy($expected,0),[PscPlatformDifferential]::Copy($actual,0),$path)
    }
    static hidden [string] MethodIdentity([System.Reflection.MethodInfo]$method){
        return $method.Module.ModuleVersionId.ToString('D')+':'+$method.MetadataToken.ToString('X8',[Globalization.CultureInfo]::InvariantCulture)+':'+$method.DeclaringType.FullName+'.'+$method.ToString()
    }
    static [PscPlatformReproducer] Prepare([System.Reflection.MethodInfo]$lowered,[System.Reflection.MethodInfo]$reference,[object[]]$arguments){
        if($null -eq $lowered -or $null -eq $reference -or !$lowered.IsStatic -or !$reference.IsStatic -or $lowered.ContainsGenericParameters -or $reference.ContainsGenericParameters){throw [ArgumentException]::new('Two closed static methods are required')}
        if($null -eq $arguments){$arguments=[object[]]@()}
        $left=$lowered.GetParameters();$right=$reference.GetParameters()
        if($left.Length -ne $right.Length -or $left.Length -ne $arguments.Length){throw [ArgumentException]::new('Method and argument counts must agree')}
        for([int]$i=0;$i -lt $left.Length;$i++){
            if($left[$i].ParameterType -ne $right[$i].ParameterType){throw [ArgumentException]::new('Method parameter types must agree')}
        }
        $reproducer=[PscPlatformReproducer]::new()
        $reproducer.Lowered=$lowered;$reproducer.Reference=$reference
        $reproducer.LoweredIdentity=[PscPlatformDifferential]::MethodIdentity($lowered)
        $reproducer.ReferenceIdentity=[PscPlatformDifferential]::MethodIdentity($reference)
        $reproducer.Inputs=[object[]][PscPlatformDifferential]::Copy($arguments,0)
        $reproducer.InputText=[PscPlatformDifferential]::DescribeOwned($reproducer.Inputs)
        return $reproducer
    }
    static [void] Validate([PscPlatformReproducer]$reproducer){
        if($null -eq $reproducer){throw [ArgumentNullException]::new('reproducer')}
        if([PscPlatformDifferential]::MethodIdentity($reproducer.Lowered) -cne $reproducer.LoweredIdentity -or
           [PscPlatformDifferential]::MethodIdentity($reproducer.Reference) -cne $reproducer.ReferenceIdentity){throw 'Reproducer method identity changed'}
        if(![string]::Equals([PscPlatformDifferential]::Describe($reproducer.Arguments()),$reproducer.InputText,[StringComparison]::Ordinal)){throw 'Reproducer input changed'}
    }
    static [PscPlatformEvidence] Complete([PscPlatformReproducer]$reproducer,[PscPlatformOutcome]$lowered,[PscPlatformOutcome]$reference,[object[]]$loweredArgs,[object[]]$referenceArgs,[string]$relation){
        $result=[PscPlatformEvidence]::new()
        $result.Reproducer=$reproducer;$result.Lowered=$lowered;$result.Reference=$reference;$result.Relation=$relation
        $result.LoweredArguments=[object[]][PscPlatformDifferential]::Copy($loweredArgs,0)
        $result.ReferenceArguments=[object[]][PscPlatformDifferential]::Copy($referenceArgs,0)
        $original=$reproducer.Arguments()
        $result.LoweredMutation=[PscPlatformDifferential]::CompareOwned($original,$result.LoweredArguments,'arguments')
        $result.ReferenceMutation=[PscPlatformDifferential]::CompareOwned($original,$result.ReferenceArguments,'arguments')
        if($reference.ExceptionType -cne $lowered.ExceptionType){
            $result.Difference=[PscPlatformDifferential]::Difference('exception','Type',$reference.ExceptionType,$lowered.ExceptionType)
        }elseif($reference.ExceptionType){
            if($reference.ExceptionMessage -cne $lowered.ExceptionMessage){$result.Difference=[PscPlatformDifferential]::Difference('exception','Message',$reference.ExceptionMessage,$lowered.ExceptionMessage)}
        }else{$result.Difference=[PscPlatformDifferential]::CompareOwned($reference.Value,$lowered.Value,'result')}
        if($null -eq $result.Difference){$result.Difference=[PscPlatformDifferential]::CompareOwned($result.ReferenceArguments,$result.LoweredArguments,'arguments')}
        return $result
    }
}
