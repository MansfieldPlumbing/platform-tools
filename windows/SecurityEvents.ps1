# Windows SecurityEvents operations. Compile with PSC before use.

enum PscSecuritySource { Defender=1; CodeIntegrity=2 }

enum PscSecurityKind {
    DefenderDetection=1
    DefenderAction=2
    DefenderActionFailed=3
    DefenderCriticalActionFailed=4
    CodeIntegrityAudit=5
    CodeIntegrityBlock=6
    CodeIntegritySignature=7
    CodeIntegrityPolicyLoaded=8
}

class PscSecurityEvent {
    static hidden [byte[]] $TokenKey=[Security.Cryptography.RandomNumberGenerator]::GetBytes(32)
    [PscSecuritySource] $Source
    [PscSecurityKind] $Kind
    [int] $Id
    [int] $Version
    [long] $RecordId
    [DateTime] $TimeUtc
    [Guid] $ActivityId
    [Guid] $RelatedActivityId
    [Guid] $DetectionId
    [string] $MachineToken
    # -1 means absent and -2 means a present value could not be decoded.
    [long] $ThreatId=-1
    [long] $ActionId=-1
    [long] $StatusCode=-1
    [long] $ErrorCode=-1
    [long] $RequestedSigningLevel=-1
    [long] $ValidatedSigningLevel=-1
    [long] $VerificationError=-1
    [long] $Signature=-1
    [long] $TotalSignatureCount=-1
    [bool] $SensitiveIncluded
    [string] $Computer
    [string] $Path
    [string] $ProcessName
    [string] $ThreatName
    [string] $ActionName
    [string] $StatusDescription
    [string] $ErrorDescription
    static [long] Number([string]$value){
        if([string]::IsNullOrWhiteSpace($value)){return -1}
        if($value.Length -gt 32){return -2}
        $value=$value.Trim()
        try{
            if($value.StartsWith('0x',[StringComparison]::OrdinalIgnoreCase)){
                [long]$hex=[Convert]::ToInt64($value.Substring(2),16)
                if($hex -lt 0){return -2}
                return $hex
            }
            [long]$number=[long]::Parse($value,[Globalization.NumberStyles]::Integer,[Globalization.CultureInfo]::InvariantCulture)
            if($number -lt 0){return -2}
            return $number
        }catch{return -2}
    }
    static [long] Number32([string]$value){
        [long]$number=[PscSecurityEvent]::Number($value)
        if($number -eq -1 -or ($number -ge 0 -and $number -le 4294967295L)){return $number}
        if(![string]::IsNullOrWhiteSpace($value) -and $value.Length -le 32){
            try{
                [int]$signed=[int]::Parse($value,[Globalization.NumberStyles]::Integer,[Globalization.CultureInfo]::InvariantCulture)
                if($signed -lt 0){return 4294967296L+$signed}
            }catch{}
        }
        return -2
    }
    static [Guid] GuidValue([string]$value){
        if([string]::IsNullOrEmpty($value)){return [Guid]::Empty}
        if($value.Length -gt 40){throw 'Invalid event identifier'}
        return [Guid]::Parse($value)
    }
    static [string] Token([string]$computer){
        if([string]::IsNullOrWhiteSpace($computer)){return $null}
        [byte[]]$name=[Text.Encoding]::UTF8.GetBytes($computer.ToUpperInvariant())
        return [Convert]::ToHexString([Security.Cryptography.HMACSHA256]::HashData([PscSecurityEvent]::TokenKey,$name))
    }
    static [Xml.XmlElement] Element([Xml.XmlNode]$parent,[string]$name,[bool]$required){
        $nodes=$parent.SelectNodes("*[local-name()='"+$name+"']")
        if($nodes.Count -gt 1 -or ($required -and $nodes.Count -ne 1)){throw 'Invalid event element count'}
        if($nodes.Count -eq 0){return $null}
        $node=$nodes.Item(0)
        if($node.NamespaceURI -cne 'http://schemas.microsoft.com/win/2004/08/events/event'){throw 'Unexpected event element namespace'}
        return [Xml.XmlElement]$node
    }
    static [PscSecurityEvent] FromXml([string]$xml){return [PscSecurityEvent]::FromXml($xml,$false)}
    static [PscSecurityEvent] FromXml([string]$xml,[bool]$includeSensitive){
        if([string]::IsNullOrEmpty($xml) -or $xml.Length -gt 524288){throw 'Invalid event size'}
        $settings=[Xml.XmlReaderSettings]::new()
        $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
        $settings.XmlResolver=$null;$settings.CloseInput=$true;$settings.MaxCharactersInDocument=524288
        # Bound nesting before constructing the DOM or reading any element's text.
        $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xml),$settings)
        try{
            while($reader.Read()){if($reader.Depth -gt 16){throw 'Event XML nesting exceeds limit'}}
        }finally{$reader.Dispose()}
        $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($xml),$settings)
        $document=[Xml.XmlDocument]::new();$document.XmlResolver=$null
        try{$document.Load($reader)}finally{$reader.Dispose()}
        $root=$document.DocumentElement
        if($null -eq $root -or $root.LocalName -cne 'Event' -or $root.NamespaceURI -cne 'http://schemas.microsoft.com/win/2004/08/events/event'){throw 'Unexpected event document'}
        $system=[PscSecurityEvent]::Element($root,'System',$true)
        $provider=[PscSecurityEvent]::Element($system,'Provider',$true)
        $channel=[PscSecurityEvent]::Element($system,'Channel',$true)
        $number=[PscSecurityEvent]::Element($system,'EventID',$true)
        $record=[PscSecurityEvent]::Element($system,'EventRecordID',$true)
        $time=[PscSecurityEvent]::Element($system,'TimeCreated',$true)
        $item=[PscSecurityEvent]::new()
        [string]$name=$provider.GetAttribute('Name')
        if($name -ceq 'Microsoft-Windows-Windows Defender' -and $channel.InnerText -ceq 'Microsoft-Windows-Windows Defender/Operational'){$item.Source=[PscSecuritySource]::Defender}
        elseif($name -ceq 'Microsoft-Windows-CodeIntegrity' -and $channel.InnerText -ceq 'Microsoft-Windows-CodeIntegrity/Operational'){$item.Source=[PscSecuritySource]::CodeIntegrity}
        else{throw 'Unexpected event provider or channel'}
        $item.Id=[int]::Parse($number.InnerText,[Globalization.CultureInfo]::InvariantCulture)
        $item.RecordId=[long]::Parse($record.InnerText,[Globalization.CultureInfo]::InvariantCulture)
        if($item.RecordId -lt 0){throw 'Invalid event record ID'}
        $item.TimeUtc=[DateTimeOffset]::Parse($time.GetAttribute('SystemTime'),[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
        $versionNode=[PscSecurityEvent]::Element($system,'Version',$false)
        $item.Version=-1
        if($null -ne $versionNode){$item.Version=[int]::Parse($versionNode.InnerText,[Globalization.CultureInfo]::InvariantCulture)}
        if($item.Source -eq [PscSecuritySource]::Defender){
            switch($item.Id){
                1116 {$item.Kind=[PscSecurityKind]::DefenderDetection}
                1117 {$item.Kind=[PscSecurityKind]::DefenderAction}
                1118 {$item.Kind=[PscSecurityKind]::DefenderActionFailed}
                1119 {$item.Kind=[PscSecurityKind]::DefenderCriticalActionFailed}
                default {throw 'Unexpected Defender event ID'}
            }
        }else{
            switch($item.Id){
                3076 {$item.Kind=[PscSecurityKind]::CodeIntegrityAudit}
                3077 {$item.Kind=[PscSecurityKind]::CodeIntegrityBlock}
                3089 {$item.Kind=[PscSecurityKind]::CodeIntegritySignature}
                3099 {$item.Kind=[PscSecurityKind]::CodeIntegrityPolicyLoaded}
                default {throw 'Unexpected Code Integrity event ID'}
            }
        }
        $correlation=[PscSecurityEvent]::Element($system,'Correlation',$false)
        if($null -ne $correlation){
            $item.ActivityId=[PscSecurityEvent]::GuidValue($correlation.GetAttribute('ActivityID'))
            $item.RelatedActivityId=[PscSecurityEvent]::GuidValue($correlation.GetAttribute('RelatedActivityID'))
        }
        $computerNode=[PscSecurityEvent]::Element($system,'Computer',$false)
        if($null -ne $computerNode){
            $item.MachineToken=[PscSecurityEvent]::Token($computerNode.InnerText)
            if($includeSensitive){$item.Computer=$computerNode.InnerText}
        }
        $item.SensitiveIncluded=$includeSensitive
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $eventData=[PscSecurityEvent]::Element($root,'EventData',$false)
        if($null -eq $eventData){return $item}
        foreach($field in $eventData.SelectNodes("*[local-name()='Data']")){
            [Xml.XmlElement]$element=$field
            if($element.NamespaceURI -cne 'http://schemas.microsoft.com/win/2004/08/events/event'){throw 'Unexpected event data namespace'}
            if($null -ne $element.SelectSingleNode('*')){throw 'Nested event data is not supported'}
            [string]$key=$element.GetAttribute('Name')
            if($key -ieq 'ValidatedSigningLevel'){$key='Validated Signing Level'}
            if([string]::IsNullOrEmpty($key) -or !$seen.Add($key)){throw 'Duplicate or unnamed event data field'}
            [string]$value=$element.InnerText
            switch ($key){
                'Detection ID' {$item.DetectionId=[PscSecurityEvent]::GuidValue($value)}
                'Threat ID' {$item.ThreatId=[PscSecurityEvent]::Number($value)}
                'Action ID' {$item.ActionId=[PscSecurityEvent]::Number32($value)}
                'Status Code' {if($item.Source -eq [PscSecuritySource]::Defender){$item.StatusCode=[PscSecurityEvent]::Number32($value)}}
                'Status' {if($item.Source -eq [PscSecuritySource]::CodeIntegrity){$item.StatusCode=[PscSecurityEvent]::Number32($value)}}
                'Error Code' {$item.ErrorCode=[PscSecurityEvent]::Number32($value)}
                'Requested Signing Level' {$item.RequestedSigningLevel=[PscSecurityEvent]::Number32($value)}
                'Validated Signing Level' {$item.ValidatedSigningLevel=[PscSecurityEvent]::Number32($value)}
                'VerificationError' {$item.VerificationError=[PscSecurityEvent]::Number32($value)}
                'Signature' {$item.Signature=[PscSecurityEvent]::Number32($value)}
                'TotalSignatureCount' {$item.TotalSignatureCount=[PscSecurityEvent]::Number32($value)}
                'Path' {if($includeSensitive){$item.Path=$value}}
                'File Name' {if($includeSensitive){$item.Path=$value}}
                'Process Name' {if($includeSensitive){$item.ProcessName=$value}}
                'Threat Name' {if($includeSensitive){$item.ThreatName=$value}}
                'Action Name' {
                    if($includeSensitive -or $value -cin 'Allow','Clean','Quarantine','Remove','Block','No action','User defined'){$item.ActionName=$value}
                }
                'Status Description' {if($includeSensitive){$item.StatusDescription=$value}}
                'Error Description' {if($includeSensitive){$item.ErrorDescription=$value}}
            }
        }
        return $item
    }
    static [bool] Correlates([PscSecurityEvent]$left,[PscSecurityEvent]$right){
        if($null -eq $left -or $null -eq $right -or $left.Source -ne $right.Source -or [string]::IsNullOrEmpty($left.MachineToken) -or $left.MachineToken -cne $right.MachineToken){return $false}
        if($left.Source -eq [PscSecuritySource]::Defender){
            if($left.DetectionId -eq [Guid]::Empty -or $left.DetectionId -ne $right.DetectionId){return $false}
            return ($left.Id -eq 1116 -and $right.Id -in 1117,1118,1119) -or ($right.Id -eq 1116 -and $left.Id -in 1117,1118,1119)
        }
        if($left.ActivityId -eq [Guid]::Empty -or $left.ActivityId -ne $right.ActivityId){return $false}
        return ($left.Id -in 3076,3077 -and $right.Id -eq 3089) -or ($right.Id -in 3076,3077 -and $left.Id -eq 3089)
    }
}

class PscSecurityEventNative {
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='CreateEventW',SetLastError=$true)]
    static [IntPtr] Signal([IntPtr]$attributes,[int]$manual,[int]$initial,[IntPtr]$name){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='ResetEvent',SetLastError=$true)]
    static [int] Reset([IntPtr]$signal){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='WaitForSingleObject',SetLastError=$true)]
    static [uint32] Wait([IntPtr]$signal,[uint32]$milliseconds){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='CloseHandle',SetLastError=$true)]
    static [int] CloseSignal([IntPtr]$signal){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('wevtapi.dll',EntryPoint='EvtSubscribe',StringMarshalling=[System.Runtime.InteropServices.StringMarshalling]::Utf16,SetLastError=$true)]
    static [IntPtr] Subscribe([IntPtr]$session,[IntPtr]$signal,[string]$channel,[string]$query,[IntPtr]$bookmark,[IntPtr]$context,[IntPtr]$callback,[uint32]$flags){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('wevtapi.dll',EntryPoint='EvtNext',SetLastError=$true)]
    static [int] Next([IntPtr]$subscription,[uint32]$capacity,[IntPtr]$events,[uint32]$timeout,[uint32]$flags,[IntPtr]$returned){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('wevtapi.dll',EntryPoint='EvtRender',SetLastError=$true)]
    static [int] Render([IntPtr]$context,[IntPtr]$eventHandle,[uint32]$flags,[uint32]$size,[IntPtr]$buffer,[IntPtr]$used,[IntPtr]$count){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('wevtapi.dll',EntryPoint='EvtClose',SetLastError=$true)]
    static [int] CloseEvent([IntPtr]$handle){throw 'Native import requires lowering'}
    static [Exception] Error([string]$operation){
        [int]$code=[Runtime.InteropServices.Marshal]::GetLastPInvokeError()
        return [InvalidOperationException]::new($operation+' failed; Win32 error '+$code.ToString())
    }
    static [PscSecurityEvent] Decode([IntPtr]$eventHandle,[bool]$sensitive){
        [IntPtr]$numbers=[Runtime.InteropServices.Marshal]::AllocHGlobal(8)
        [IntPtr]$buffer=[IntPtr]::Zero
        try{
            [IntPtr]$count=[IntPtr]::Add($numbers,4)
            [int]$ok=[PscSecurityEventNative]::Render([IntPtr]::Zero,$eventHandle,1,0,[IntPtr]::Zero,$numbers,$count)
            [int]$code=[Runtime.InteropServices.Marshal]::GetLastPInvokeError()
            if($ok -ne 0 -or $code -ne 122){throw 'EvtRender size discovery failed'}
            [int]$size=[Runtime.InteropServices.Marshal]::ReadInt32($numbers)
            if($size -lt 2 -or $size -gt 1048576 -or ($size % 2) -ne 0){throw 'Invalid EvtRender size'}
            $buffer=[Runtime.InteropServices.Marshal]::AllocHGlobal($size)
            if([PscSecurityEventNative]::Render([IntPtr]::Zero,$eventHandle,1,[uint32]$size,$buffer,$numbers,$count) -eq 0){throw [PscSecurityEventNative]::Error('EvtRender')}
            [int]$used=[Runtime.InteropServices.Marshal]::ReadInt32($numbers)
            if($used -lt 2 -or $used -gt $size -or ($used % 2) -ne 0 -or [Runtime.InteropServices.Marshal]::ReadInt16($buffer,$used-2) -ne 0){throw 'Invalid rendered event extent'}
            [string]$xml=[Runtime.InteropServices.Marshal]::PtrToStringUni($buffer,($used -shr 1)-1)
            return [PscSecurityEvent]::FromXml($xml,$sensitive)
        }finally{
            if($buffer -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($buffer)}
            [Runtime.InteropServices.Marshal]::FreeHGlobal($numbers)
        }
    }
}

class PscSecurityEventSubscription {
    hidden [object] $Gate=[object]::new()
    hidden [IntPtr] $Signal
    hidden [IntPtr] $Subscription
    hidden [IntPtr] $OwnedEvent
    hidden [PscSecuritySource] $Source
    hidden [bool] $Sensitive
    hidden [bool] $Pending
    static [PscSecurityEventSubscription] Open([PscSecuritySource]$source,[bool]$includeExisting){
        return [PscSecurityEventSubscription]::Open($source,$includeExisting,$false)
    }
    static [PscSecurityEventSubscription] Open([PscSecuritySource]$source,[bool]$includeExisting,[bool]$includeSensitive){
        if(![OperatingSystem]::IsWindows() -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw [PlatformNotSupportedException]::new('Windows x64 event subscription required')}
        [string]$channel='';[string]$query=''
        if($source -eq [PscSecuritySource]::Defender){
            $channel='Microsoft-Windows-Windows Defender/Operational'
            $query='*[System[(EventID=1116 or EventID=1117 or EventID=1118 or EventID=1119)]]'
        }elseif($source -eq [PscSecuritySource]::CodeIntegrity){
            $channel='Microsoft-Windows-CodeIntegrity/Operational'
            $query='*[System[(EventID=3076 or EventID=3077 or EventID=3089 or EventID=3099)]]'
        }else{throw 'Unexpected security event source'}
        $stream=[PscSecurityEventSubscription]::new()
        $stream.Source=$source;$stream.Sensitive=$includeSensitive
        $stream.Signal=[PscSecurityEventNative]::Signal([IntPtr]::Zero,1,0,[IntPtr]::Zero)
        if($stream.Signal -eq [IntPtr]::Zero){throw [PscSecurityEventNative]::Error('CreateEventW')}
        try{
            [uint32]$flags=1
            if($includeExisting){$flags=2}
            $stream.Subscription=[PscSecurityEventNative]::Subscribe([IntPtr]::Zero,$stream.Signal,$channel,$query,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero,$flags)
            if($stream.Subscription -eq [IntPtr]::Zero){throw [PscSecurityEventNative]::Error('EvtSubscribe')}
            return $stream
        }catch{
            if([PscSecurityEventNative]::CloseSignal($stream.Signal) -eq 0){throw [PscSecurityEventNative]::Error('CloseHandle(signal) after subscription failure')}
            $stream.Signal=[IntPtr]::Zero
            throw
        }
    }
    [bool] Wait([uint32]$milliseconds){
        if($milliseconds -gt 5000){throw [ArgumentOutOfRangeException]::new('milliseconds')}
        [Threading.Monitor]::Enter($this.Gate)
        try{
            if($this.Signal -eq [IntPtr]::Zero -or $this.Subscription -eq [IntPtr]::Zero){throw 'Security event subscription is closed'}
            $this.ReleaseEvent()
            # A successful read can leave further records queued after a signal reset.
            if($this.Pending){return $true}
            [uint32]$result=[PscSecurityEventNative]::Wait($this.Signal,$milliseconds)
            if($result -eq 0){return $true}
            if($result -eq 258){return $false}
            throw [PscSecurityEventNative]::Error('WaitForSingleObject')
        }finally{[Threading.Monitor]::Exit($this.Gate)}
    }
    hidden [void] ReleaseEvent(){
        if($this.OwnedEvent -ne [IntPtr]::Zero){
            if([PscSecurityEventNative]::CloseEvent($this.OwnedEvent) -eq 0){throw [PscSecurityEventNative]::Error('EvtClose(event)')}
            $this.OwnedEvent=[IntPtr]::Zero
        }
    }
    [PscSecurityEvent] Read(){
        [Threading.Monitor]::Enter($this.Gate)
        [IntPtr]$room=[IntPtr]::Zero
        [IntPtr]$eventHandle=[IntPtr]::Zero
        try{
            if($this.Subscription -eq [IntPtr]::Zero){throw 'Security event subscription is closed'}
            $this.ReleaseEvent()
            $room=[Runtime.InteropServices.Marshal]::AllocHGlobal(16)
            [IntPtr]$returned=[IntPtr]::Add($room,8)
            for([int]$attempt=0;$attempt -lt 2;$attempt++){
                [Runtime.InteropServices.Marshal]::WriteIntPtr($room,[IntPtr]::Zero)
                [Runtime.InteropServices.Marshal]::WriteInt32($returned,0)
                [int]$ok=[PscSecurityEventNative]::Next($this.Subscription,1,$room,0,0,$returned)
                [int]$code=[Runtime.InteropServices.Marshal]::GetLastPInvokeError()
                if($ok -ne 0){
                    $eventHandle=[Runtime.InteropServices.Marshal]::ReadIntPtr($room)
                    $this.OwnedEvent=$eventHandle
                    $this.Pending=$true
                    if($eventHandle -eq [IntPtr]::Zero -or [Runtime.InteropServices.Marshal]::ReadInt32($returned) -ne 1){throw 'Invalid EvtNext result'}
                    $item=[PscSecurityEventNative]::Decode($eventHandle,$this.Sensitive)
                    if($item.Source -ne $this.Source){throw 'Unexpected subscription source'}
                    return $item
                }
                if($code -ne 259 -and $code -ne 1460){throw [InvalidOperationException]::new('EvtNext failed; Win32 error '+$code.ToString())}
                if($attempt -eq 0 -and [PscSecurityEventNative]::Reset($this.Signal) -eq 0){throw [PscSecurityEventNative]::Error('ResetEvent')}
            }
            $this.Pending=$false
            return $null
        }finally{
            try{if($eventHandle -ne [IntPtr]::Zero){$this.ReleaseEvent()}}
            finally{
                if($room -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($room)}
                [Threading.Monitor]::Exit($this.Gate)
            }
        }
    }
    [void] Close(){
        [Threading.Monitor]::Enter($this.Gate)
        try{
            # Keep each handle until its close succeeds. The signal must outlive
            # the subscription, including when EvtClose reports a failure.
            $this.ReleaseEvent()
            if($this.Subscription -ne [IntPtr]::Zero){
                if([PscSecurityEventNative]::CloseEvent($this.Subscription) -eq 0){throw [PscSecurityEventNative]::Error('EvtClose(subscription)')}
                $this.Subscription=[IntPtr]::Zero
            }
            if($this.Signal -ne [IntPtr]::Zero){
                if([PscSecurityEventNative]::CloseSignal($this.Signal) -eq 0){throw [PscSecurityEventNative]::Error('CloseHandle(signal)')}
                $this.Signal=[IntPtr]::Zero
            }
            $this.Pending=$false
        }finally{[Threading.Monitor]::Exit($this.Gate)}
    }
}
