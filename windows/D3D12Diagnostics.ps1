# Windows D3D12 diagnostic operations. Compile with PSC before use.

class PscD3D12DiagnosticOptions {
    [bool] $DebugLayer
    [bool] $GpuValidation
    [bool] $Dred
}

class PscD3D12Message {
    [int] $Category
    [int] $Severity
    [int] $Id
    [string] $Description
}

class PscD3D12DispatchIdentity {
    [string] $CommandListMarker
    [uint32] $OperationIndex
    [Guid] $DispatchId
    [string] $ShaderSha256
    [string] $SourceRevision
    [string] $Operation
    static [PscD3D12DispatchIdentity] Create([string]$marker,[uint32]$index,[Guid]$id,[string]$shader,[string]$revision,[string]$operation){
        if([string]::IsNullOrWhiteSpace($marker) -or $marker.Length -gt 1024 -or $id -eq [Guid]::Empty -or
           [string]::IsNullOrWhiteSpace($operation) -or $operation.Length -gt 256 -or
           $null -eq $shader -or $shader.Length -ne 64 -or $null -eq $revision -or $revision.Length -notin 40,64){throw 'Invalid dispatch identity'}
        try{$null=[Convert]::FromHexString($shader);$null=[Convert]::FromHexString($revision)}catch{throw 'Invalid dispatch identity digest'}
        $item=[PscD3D12DispatchIdentity]::new()
        $item.CommandListMarker=$marker;$item.OperationIndex=$index;$item.DispatchId=$id
        $item.ShaderSha256=$shader.ToUpperInvariant();$item.SourceRevision=$revision.ToUpperInvariant();$item.Operation=$operation
        return $item
    }
    [PscD3D12DispatchIdentity] Copy(){
        return [PscD3D12DispatchIdentity]::Create($this.CommandListMarker,$this.OperationIndex,$this.DispatchId,$this.ShaderSha256,$this.SourceRevision,$this.Operation)
    }
}

class PscD3D12BreadcrumbOperation {
    [uint32] $Index
    [int] $Opcode
    [bool] $CompletionKnown
    [bool] $Completed
    [PscD3D12DispatchIdentity] $CallerIdentity
}

class PscD3D12Breadcrumb {
    [string] $CommandList
    [string] $CommandQueue
    [uint32] $Count
    [uint32] $Completed
    [bool] $HasLastOperation
    [int] $LastOperation
    [bool] $HasCompletionValue
    [bool] $CompletionValid
    [bool] $HistoryOverwritten
    [bool] $HistoryTruncated
    [Collections.Generic.List[PscD3D12BreadcrumbOperation]] $History = [Collections.Generic.List[PscD3D12BreadcrumbOperation]]::new()
}

class PscD3D12Allocation {
    [string] $Name
    [int] $Type
}

class PscD3D12Evidence {
    [int] $RemovedReason
    [bool] $DebugRequested
    [bool] $DredRequested
    [string] $InfoQueueStatus = 'Not requested'
    [string] $BreadcrumbStatus = 'Not requested'
    [string] $PageFaultStatus = 'Not requested'
    [long] $StoredMessages
    [long] $RetrievableMessages
    [long] $DiscardedMessages
    [uint64] $PageFaultAddress
    [bool] $MessagesTruncated
    [bool] $BreadcrumbsTruncated
    [bool] $AllocationsTruncated
    [Collections.Generic.List[PscD3D12Message]] $Messages = [Collections.Generic.List[PscD3D12Message]]::new()
    [Collections.Generic.List[PscD3D12Breadcrumb]] $Breadcrumbs = [Collections.Generic.List[PscD3D12Breadcrumb]]::new()
    [Collections.Generic.List[PscD3D12Allocation]] $ExistingAllocations = [Collections.Generic.List[PscD3D12Allocation]]::new()
    [Collections.Generic.List[PscD3D12Allocation]] $FreedAllocations = [Collections.Generic.List[PscD3D12Allocation]]::new()
    [int] Associate([PscD3D12DispatchIdentity[]]$identities){
        if($null -eq $identities -or $identities.Length -gt 1024){throw 'Invalid dispatch identity set'}
        $copies=[Collections.Generic.List[PscD3D12DispatchIdentity]]::new()
        foreach($identity in $identities){
            if($null -eq $identity){throw 'Null dispatch identity'}
            $copy=$identity.Copy()
            foreach($prior in $copies){
                if([string]::Equals($prior.CommandListMarker,$copy.CommandListMarker,[StringComparison]::Ordinal) -and $prior.OperationIndex -eq $copy.OperationIndex){throw 'Duplicate dispatch association'}
            }
            $copies.Add($copy)
        }
        foreach($crumb in $this.Breadcrumbs){foreach($op in $crumb.History){$op.CallerIdentity=$null}}
        [int]$matched=0
        foreach($identity in $copies){
            $target=$null;[int]$matches=0
            foreach($crumb in $this.Breadcrumbs){
                if([string]::Equals($crumb.CommandList,$identity.CommandListMarker,[StringComparison]::Ordinal)){$target=$crumb;$matches++}
            }
            if($matches -ne 1){continue}
            foreach($op in $target.History){
                if($op.Index -eq $identity.OperationIndex -and $op.Opcode -in 6,34,42,47){$op.CallerIdentity=$identity.Copy();$matched++;break}
            }
        }
        return $matched
    }
}

class PscD3D12Native {
    [System.Runtime.InteropServices.LibraryImport('d3d12.dll',EntryPoint='D3D12GetDebugInterface')]
    static [int] DebugInterface([IntPtr]$iid,[IntPtr]$result){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('d3d12.dll',EntryPoint='D3D12CreateDevice')]
    static [int] CreateDevice([IntPtr]$adapter,[int]$level,[IntPtr]$iid,[IntPtr]$result){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Query([IntPtr]$fn,[IntPtr]$self,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [uint32] Release([IntPtr]$fn,[IntPtr]$self){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] Enable([IntPtr]$fn,[IntPtr]$self){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] Set([IntPtr]$fn,[IntPtr]$self,[int]$value){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [long] Count([IntPtr]$fn,[IntPtr]$self){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Reason([IntPtr]$fn,[IntPtr]$self){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Output([IntPtr]$fn,[IntPtr]$self,[IntPtr]$output){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Message([IntPtr]$fn,[IntPtr]$self,[long]$index,[IntPtr]$message,[IntPtr]$size){throw 'Native call requires lowering'}

    static [IntPtr] Slot([IntPtr]$self,[int]$slot){
        if($self -eq [IntPtr]::Zero -or $slot -lt 0){throw [ArgumentException]::new('Invalid COM interface or slot')}
        return [Runtime.InteropServices.Marshal]::ReadIntPtr([Runtime.InteropServices.Marshal]::ReadIntPtr($self),$slot*[IntPtr]::Size)
    }
    static [IntPtr] Memory([int]$size){
        [IntPtr]$p=[Runtime.InteropServices.Marshal]::AllocHGlobal($size)
        for([int]$i=0;$i -lt $size;$i++){[Runtime.InteropServices.Marshal]::WriteByte($p,$i,0)}
        return $p
    }
    static [IntPtr] Iid([string]$id){
        [IntPtr]$p=[Runtime.InteropServices.Marshal]::AllocHGlobal(16)
        [Runtime.InteropServices.Marshal]::Copy([Guid]::new($id).ToByteArray(),0,$p,16)
        return $p
    }
    static [string] Hex([int]$hr){return '0x{0:X8}' -f [BitConverter]::ToUInt32([BitConverter]::GetBytes($hr),0)}
    static [void] Check([int]$hr,[string]$operation){
        if($hr -lt 0){throw [InvalidOperationException]::new($operation+' failed: '+[PscD3D12Native]::Hex($hr))}
    }
    static [void] Drop([IntPtr]$self){
        if($self -ne [IntPtr]::Zero){$null=[PscD3D12Native]::Release([PscD3D12Native]::Slot($self,2),$self)}
    }
    static [int] QueryId([IntPtr]$self,[string]$id,[IntPtr]$output){
        [IntPtr]$iid=[PscD3D12Native]::Iid($id)
        try{
            [Runtime.InteropServices.Marshal]::WriteIntPtr($output,[IntPtr]::Zero)
            return [PscD3D12Native]::Query([PscD3D12Native]::Slot($self,0),$self,$iid,$output)
        }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
    }
    static [string] Name([IntPtr]$wide,[IntPtr]$ansi){
        [IntPtr]$p=$wide -ne [IntPtr]::Zero ? $wide : $ansi
        if($p -eq [IntPtr]::Zero){return ''}
        [int]$n=0
        while($n -lt 1024){
            [int]$c=$wide -ne [IntPtr]::Zero ? [Runtime.InteropServices.Marshal]::ReadInt16($p,2*$n) : [Runtime.InteropServices.Marshal]::ReadByte($p,$n)
            if($c -eq 0){break}
            $n++
        }
        return $wide -ne [IntPtr]::Zero ? [Runtime.InteropServices.Marshal]::PtrToStringUni($p,$n) : [Runtime.InteropServices.Marshal]::PtrToStringAnsi($p,$n)
    }
}

class PscD3D12Device {
    static hidden [object] $Gate = [object]::new()
    static hidden [bool] $Started
    static hidden [bool] $Faulted
    static hidden [int] $Mode
    hidden [IntPtr] $Device
    hidden [int] $Requested
    hidden [object] $Sync = [object]::new()

    static [int] Options([PscD3D12DiagnosticOptions]$options){
        if($null -eq $options){return 0}
        if($options.GpuValidation -and !$options.DebugLayer){throw [ArgumentException]::new('GPU validation requires the debug layer')}
        return ([int]$options.DebugLayer) -bor (([int]$options.GpuValidation) -shl 1) -bor (([int]$options.Dred) -shl 2)
    }
    static hidden [void] Configure([int]$mode){
        [Threading.Monitor]::Enter([PscD3D12Device]::Gate)
        try{
            if([PscD3D12Device]::Faulted){throw 'D3D12 diagnostic configuration failed. Start a fresh process.'}
            if([PscD3D12Device]::Started){
                if([PscD3D12Device]::Mode -ne $mode){throw 'D3D12 diagnostic settings cannot change after device creation. Start a fresh process.'}
                return
            }
            [IntPtr]$out=[PscD3D12Native]::Memory(8)
            [IntPtr]$debug=[IntPtr]::Zero
            [IntPtr]$dred=[IntPtr]::Zero
            try{
                if(($mode -band 1) -ne 0){
                    [IntPtr]$iid=[PscD3D12Native]::Iid(($mode -band 2) ? 'affaa4ca-63fe-4d8e-b8ad-159000af4304' : '344488b7-6846-474b-b989-f027448245e0')
                    try{[PscD3D12Native]::Check([PscD3D12Native]::DebugInterface($iid,$out),'D3D12GetDebugInterface(debug)')}
                    finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
                    $debug=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
                    if($debug -eq [IntPtr]::Zero){throw 'D3D12 debug interface is null'}
                }
                if(($mode -band 4) -ne 0){
                    [IntPtr]$iid=[PscD3D12Native]::Iid('82bc481c-6b9b-4030-aedb-7ee3d1df1e63')
                    try{[PscD3D12Native]::Check([PscD3D12Native]::DebugInterface($iid,$out),'D3D12GetDebugInterface(DRED settings)')}
                    finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
                    $dred=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
                    if($dred -eq [IntPtr]::Zero){throw 'DRED settings interface is null'}
                }
                [PscD3D12Device]::Faulted=$true
                if($debug -ne [IntPtr]::Zero){
                    [PscD3D12Native]::Enable([PscD3D12Native]::Slot($debug,3),$debug)
                    if(($mode -band 2) -ne 0){[PscD3D12Native]::Set([PscD3D12Native]::Slot($debug,4),$debug,1)}
                }
                if($dred -ne [IntPtr]::Zero){
                    [PscD3D12Native]::Set([PscD3D12Native]::Slot($dred,3),$dred,2)
                    [PscD3D12Native]::Set([PscD3D12Native]::Slot($dred,4),$dred,2)
                }
                [PscD3D12Device]::Mode=$mode
                [PscD3D12Device]::Started=$true
                [PscD3D12Device]::Faulted=$false
            }finally{
                [PscD3D12Native]::Drop($dred)
                [PscD3D12Native]::Drop($debug)
                [Runtime.InteropServices.Marshal]::FreeHGlobal($out)
            }
        }finally{[Threading.Monitor]::Exit([PscD3D12Device]::Gate)}
    }
    static [PscD3D12Device] Open([IntPtr]$adapter,[int]$level,[PscD3D12DiagnosticOptions]$options){
        if(![OperatingSystem]::IsWindows() -or [IntPtr]::Size -ne 8){throw [PlatformNotSupportedException]::new('D3D12 diagnostics require Windows x64')}
        [int]$requestedMode=[PscD3D12Device]::Options($options)
        [PscD3D12Device]::Configure($requestedMode)
        [IntPtr]$out=[PscD3D12Native]::Memory(8)
        [IntPtr]$iid=[PscD3D12Native]::Iid('189819f1-1db6-4b57-be54-1821339b85f7')
        try{
            [PscD3D12Native]::Check([PscD3D12Native]::CreateDevice($adapter,$level,$iid,$out),'D3D12CreateDevice')
            [IntPtr]$nativeDevice=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            if($nativeDevice -eq [IntPtr]::Zero){throw 'D3D12 device is null'}
            $result=[PscD3D12Device]::new()
            $result.Device=$nativeDevice
            $result.Requested=$requestedMode
            return $result
        }finally{
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($out)
        }
    }
    # The pointer is borrowed until Dispose. The caller must retain this owner while using it.
    [IntPtr] DeviceAddress(){
        if($this.Device -eq [IntPtr]::Zero){throw [ObjectDisposedException]::new('PscD3D12Device')}
        return $this.Device
    }

    # D3D12_MESSAGE on Windows x64 has a pointer at 16 and a SIZE_T at 24.
    static [PscD3D12Message] DecodeMessage([IntPtr]$buffer,[long]$length){
        if($length -lt 32 -or $length -gt 1048576){throw 'Invalid D3D12 message length'}
        [IntPtr]$description=[Runtime.InteropServices.Marshal]::ReadIntPtr($buffer,16)
        [long]$bytes=[Runtime.InteropServices.Marshal]::ReadInt64($buffer,24)
        [long]$offset=$description.ToInt64()-$buffer.ToInt64()
        if($bytes -lt 0 -or $bytes -gt $length -or $offset -lt 32){throw 'Invalid D3D12 message description'}
        if($offset -gt ($length-$bytes)){throw 'Invalid D3D12 message description'}
        $result=[PscD3D12Message]::new()
        $result.Category=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,0)
        $result.Severity=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,4)
        $result.Id=[Runtime.InteropServices.Marshal]::ReadInt32($buffer,8)
        $n=[int]$bytes
        if($n -gt 0 -and [Runtime.InteropServices.Marshal]::ReadByte($description,$n-1) -eq 0){$n--}
        $result.Description=[Runtime.InteropServices.Marshal]::PtrToStringAnsi($description,$n)
        return $result
    }
    static hidden [void] ReadMessages([IntPtr]$queue,[IntPtr]$scratch,[int]$maximum,[PscD3D12Evidence]$e){
        [long]$stored=[PscD3D12Native]::Count([PscD3D12Native]::Slot($queue,8),$queue)
        [long]$visible=[PscD3D12Native]::Count([PscD3D12Native]::Slot($queue,9),$queue)
        $e.DiscardedMessages=[PscD3D12Native]::Count([PscD3D12Native]::Slot($queue,10),$queue)
        [long]$first=[PscD3D12Device]::MessageWindow($stored,$visible,$maximum,$e)
        [long]$total=$e.RetrievableMessages
        for([long]$i=$first;$i -lt $total;$i++){
            [Runtime.InteropServices.Marshal]::WriteInt64($scratch,0)
            [PscD3D12Native]::Check([PscD3D12Native]::Message([PscD3D12Native]::Slot($queue,5),$queue,$i,[IntPtr]::Zero,$scratch),'ID3D12InfoQueue::GetMessage(size)')
            [long]$size=[Runtime.InteropServices.Marshal]::ReadInt64($scratch)
            if($size -lt 32 -or $size -gt 1048576){throw 'Invalid D3D12 message size'}
            [IntPtr]$buffer=[PscD3D12Native]::Memory([int]$size)
            try{
                [PscD3D12Native]::Check([PscD3D12Native]::Message([PscD3D12Native]::Slot($queue,5),$queue,$i,$buffer,$scratch),'ID3D12InfoQueue::GetMessage')
                $e.Messages.Add([PscD3D12Device]::DecodeMessage($buffer,$size))
            }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($buffer)}
        }
    }
    static hidden [long] MessageWindow([long]$stored,[long]$visible,[int]$maximum,[PscD3D12Evidence]$e){
        if($stored -lt 0 -or $visible -lt 0 -or $visible -gt $stored -or $maximum -lt 1 -or $maximum -gt 4096){throw 'Invalid D3D12 message counts'}
        $e.StoredMessages=$stored;$e.RetrievableMessages=$visible
        $e.MessagesTruncated=($visible -gt $maximum)
        if($e.MessagesTruncated){return $visible-$maximum}
        return 0
    }
    static hidden [void] ReadAllocations([IntPtr]$node,[Collections.Generic.List[PscD3D12Allocation]]$items,[PscD3D12Evidence]$e){
        $seen=[Collections.Generic.HashSet[IntPtr]]::new()
        while($node -ne [IntPtr]::Zero){
            if($items.Count -ge 128 -or !$seen.Add($node)){$e.AllocationsTruncated=$true;break}
            $item=[PscD3D12Allocation]::new()
            $item.Name=[PscD3D12Native]::Name([Runtime.InteropServices.Marshal]::ReadIntPtr($node,8),[Runtime.InteropServices.Marshal]::ReadIntPtr($node,0))
            $item.Type=[Runtime.InteropServices.Marshal]::ReadInt32($node,16)
            $items.Add($item)
            $node=[Runtime.InteropServices.Marshal]::ReadIntPtr($node,24)
        }
    }
    static hidden [void] ReadBreadcrumbs([IntPtr]$node,[PscD3D12Evidence]$e){
        $seen=[Collections.Generic.HashSet[IntPtr]]::new()
        while($node -ne [IntPtr]::Zero){
            if($e.Breadcrumbs.Count -ge 128 -or !$seen.Add($node)){$e.BreadcrumbsTruncated=$true;break}
            $item=[PscD3D12Breadcrumb]::new()
            $item.CommandList=[PscD3D12Native]::Name([Runtime.InteropServices.Marshal]::ReadIntPtr($node,8),[Runtime.InteropServices.Marshal]::ReadIntPtr($node,0))
            $item.CommandQueue=[PscD3D12Native]::Name([Runtime.InteropServices.Marshal]::ReadIntPtr($node,24),[Runtime.InteropServices.Marshal]::ReadIntPtr($node,16))
            $item.Count=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($node,48)),0)
            [IntPtr]$last=[Runtime.InteropServices.Marshal]::ReadIntPtr($node,56)
            [IntPtr]$history=[Runtime.InteropServices.Marshal]::ReadIntPtr($node,64)
            [long]$count=$item.Count
            [long]$retained=[Math]::Max(0L,$count-65536L)
            $item.HistoryOverwritten=($retained -gt 0)
            if($last -ne [IntPtr]::Zero){
                $item.HasCompletionValue=$true
                $item.Completed=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($last)),0)
                $item.CompletionValid=([long]$item.Completed -le $count)
            }
            [long]$anchor=$count
            if($item.CompletionValid){$anchor=[long]$item.Completed}
            [long]$start=[Math]::Max($retained,[Math]::Min([Math]::Max($retained,$count-64L),[Math]::Max($retained,$anchor-32L)))
            [long]$end=[Math]::Min($count,$start+64L)
            if($history -ne [IntPtr]::Zero){
                for([long]$i=$start;$i -lt $end;$i++){
                    $op=[PscD3D12BreadcrumbOperation]::new()
                    $op.Index=[uint32]$i
                    $op.Opcode=[Runtime.InteropServices.Marshal]::ReadInt32($history,[int](4*($i % 65536L)))
                    $op.CompletionKnown=$item.CompletionValid
                    $op.Completed=($op.CompletionKnown -and $i -lt [long]$item.Completed)
                    $item.History.Add($op)
                    if($item.CompletionValid -and $i -eq ([long]$item.Completed-1L)){
                        $item.HasLastOperation=$true;$item.LastOperation=$op.Opcode
                    }
                }
            }
            $item.HistoryTruncated=($count -gt $item.History.Count)
            $e.Breadcrumbs.Add($item)
            $node=[Runtime.InteropServices.Marshal]::ReadIntPtr($node,72)
        }
    }
    [PscD3D12Evidence] Capture([int]$maximumMessages){
        if($maximumMessages -lt 1 -or $maximumMessages -gt 4096){throw [ArgumentOutOfRangeException]::new('maximumMessages')}
        [Threading.Monitor]::Enter($this.Sync)
        try{
            [IntPtr]$nativeDevice=$this.DeviceAddress()
            $e=[PscD3D12Evidence]::new()
            $e.DebugRequested=($this.Requested -band 1) -ne 0
            $e.DredRequested=($this.Requested -band 4) -ne 0
            $e.RemovedReason=[PscD3D12Native]::Reason([PscD3D12Native]::Slot($nativeDevice,37),$nativeDevice)
            [IntPtr]$scratch=[PscD3D12Native]::Memory(24)
            [IntPtr]$queue=[IntPtr]::Zero
            [IntPtr]$dred=[IntPtr]::Zero
            try{
                if($e.DebugRequested){
                    try{
                        [PscD3D12Native]::Check([PscD3D12Native]::QueryId($nativeDevice,'0742a90b-c387-483f-b946-30a7e4e61458',$scratch),'Query ID3D12InfoQueue')
                        $queue=[Runtime.InteropServices.Marshal]::ReadIntPtr($scratch)
                        if($queue -eq [IntPtr]::Zero){throw 'ID3D12InfoQueue is null'}
                        [PscD3D12Device]::ReadMessages($queue,$scratch,$maximumMessages,$e)
                        $e.InfoQueueStatus='Available'
                    }catch{$e.InfoQueueStatus=$_.Exception.Message}
                }
                if($e.DredRequested){
                    if($e.RemovedReason -ge 0){$e.BreadcrumbStatus='Device not removed';$e.PageFaultStatus='Device not removed'}
                    else{
                        try{
                            [PscD3D12Native]::Check([PscD3D12Native]::QueryId($nativeDevice,'98931d33-5ae8-4791-aa3c-1a73a2934e71',$scratch),'Query DRED')
                            $dred=[Runtime.InteropServices.Marshal]::ReadIntPtr($scratch)
                            if($dred -eq [IntPtr]::Zero){throw 'DRED interface is null'}
                            try{
                                [Runtime.InteropServices.Marshal]::WriteIntPtr($scratch,[IntPtr]::Zero)
                                [PscD3D12Native]::Check([PscD3D12Native]::Output([PscD3D12Native]::Slot($dred,3),$dred,$scratch),'GetAutoBreadcrumbsOutput')
                                [PscD3D12Device]::ReadBreadcrumbs([Runtime.InteropServices.Marshal]::ReadIntPtr($scratch),$e)
                                $e.BreadcrumbStatus='Available'
                            }catch{$e.BreadcrumbStatus=$_.Exception.Message}
                            try{
                                [Runtime.InteropServices.Marshal]::Copy([byte[]]::new(24),0,$scratch,24)
                                [PscD3D12Native]::Check([PscD3D12Native]::Output([PscD3D12Native]::Slot($dred,4),$dred,$scratch),'GetPageFaultAllocationOutput')
                                $e.PageFaultAddress=[BitConverter]::ToUInt64([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt64($scratch)),0)
                                [PscD3D12Device]::ReadAllocations([Runtime.InteropServices.Marshal]::ReadIntPtr($scratch,8),$e.ExistingAllocations,$e)
                                [PscD3D12Device]::ReadAllocations([Runtime.InteropServices.Marshal]::ReadIntPtr($scratch,16),$e.FreedAllocations,$e)
                                $e.PageFaultStatus='Available'
                            }catch{$e.PageFaultStatus=$_.Exception.Message}
                        }catch{$e.BreadcrumbStatus=$_.Exception.Message;$e.PageFaultStatus=$_.Exception.Message}
                    }
                }
                return $e
            }finally{
                [PscD3D12Native]::Drop($dred)
                [PscD3D12Native]::Drop($queue)
                [Runtime.InteropServices.Marshal]::FreeHGlobal($scratch)
            }
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    [void] Dispose(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            [IntPtr]$nativeDevice=$this.Device
            $this.Device=[IntPtr]::Zero
            [PscD3D12Native]::Drop($nativeDevice)
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
}
