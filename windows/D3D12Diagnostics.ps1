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
    [System.Runtime.InteropServices.LibraryImport('dxgi.dll',EntryPoint='CreateDXGIFactory1')]
    static [int] Factory([IntPtr]$iid,[IntPtr]$result){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] WithInt([IntPtr]$fn,[IntPtr]$self,[int]$value,[IntPtr]$a,[IntPtr]$b){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] IndexOutput([IntPtr]$fn,[IntPtr]$self,[int]$index,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] CreateDesc([IntPtr]$fn,[IntPtr]$self,[IntPtr]$desc,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] ByLuid([IntPtr]$fn,[IntPtr]$self,[long]$luid,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] MakeList([IntPtr]$fn,[IntPtr]$self,[int]$node,[int]$kind,[IntPtr]$allocator,[IntPtr]$pipeline,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] MakeResource([IntPtr]$fn,[IntPtr]$self,[IntPtr]$heap,[int]$flags,[IntPtr]$desc,[int]$state,[IntPtr]$clear,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] MakeFence([IntPtr]$fn,[IntPtr]$self,[long]$initial,[int]$flags,[IntPtr]$iid,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] EndTimestamp([IntPtr]$fn,[IntPtr]$self,[IntPtr]$heap,[int]$kind,[int]$index){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] Resolve([IntPtr]$fn,[IntPtr]$self,[IntPtr]$heap,[int]$kind,[int]$first,[int]$count,[IntPtr]$destination,[long]$offset){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] Execute([IntPtr]$fn,[IntPtr]$self,[int]$count,[IntPtr]$lists){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Signal([IntPtr]$fn,[IntPtr]$self,[IntPtr]$fence,[long]$value){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] Unmap([IntPtr]$fn,[IntPtr]$self,[int]$subresource,[IntPtr]$range){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] Budget([IntPtr]$fn,[IntPtr]$self,[int]$node,[int]$segment,[IntPtr]$data){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [IntPtr] AdapterLuid([IntPtr]$fn,[IntPtr]$self,[IntPtr]$result){throw 'Native call requires lowering'}
    [System.Runtime.InteropServices.UnmanagedCallConv(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [uint32] NodeCount([IntPtr]$fn,[IntPtr]$self){throw 'Native call requires lowering'}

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
        if(![OperatingSystem]::IsWindows() -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw [PlatformNotSupportedException]::new('D3D12 diagnostics require Windows x64')}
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
[IntPtr] RetainDevice(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            [IntPtr]$nativeDevice=$this.DeviceAddress()
            # Slot 1 is AddRef. Its signature matches the Release call stub.
            $null=[PscD3D12Native]::Release([PscD3D12Native]::Slot($nativeDevice,1),$nativeDevice)
            return $nativeDevice
        }finally{[Threading.Monitor]::Exit($this.Sync)}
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

class PscD3D12TimestampResult {
    [int] $Node
    [uint64] $Start
    [uint64] $End
    [uint64] $Frequency
    [uint64] $CalibrationGpu
    [uint64] $CalibrationCpu
    [double] $Seconds
}

class PscD3D12AdapterIdentity {
    [string] $Description
    [uint32] $VendorId
    [uint32] $DeviceId
    [uint32] $SubsystemId
    [uint32] $Revision
    [long] $Luid
    [uint64] $DedicatedVideoMemory
    [uint32] $Flags
}

class PscD3D12BudgetResult {
    [int] $Node
    [int] $Segment
    [PscD3D12AdapterIdentity] $Adapter
    [uint64] $Budget
    [uint64] $CurrentUsage
    [uint64] $AvailableForReservation
    [uint64] $CurrentReservation
}

class PscD3D12Timing {
    hidden [IntPtr] $Device
    hidden [IntPtr] $Queue
    hidden [IntPtr] $Allocator
    hidden [IntPtr] $List
    hidden [IntPtr] $Heap
    hidden [IntPtr] $Readback
    hidden [IntPtr] $Fence
    hidden [int] $State
    hidden [long] $Frequency
    hidden [long] $CalibrationGpu
    hidden [long] $CalibrationCpu
    hidden [int] $Node
    hidden [object] $Sync = [object]::new()

    static hidden [uint64] Unsigned([long]$value){
        return [BitConverter]::ToUInt64([BitConverter]::GetBytes($value),0)
    }
    static hidden [IntPtr] Create([IntPtr]$device,[int]$slot,[IntPtr]$desc,[string]$id){
        [IntPtr]$iid=[PscD3D12Native]::Iid($id)
        [IntPtr]$out=[PscD3D12Native]::Memory(8)
        try{
            [PscD3D12Native]::Check([PscD3D12Native]::CreateDesc([PscD3D12Native]::Slot($device,$slot),$device,$desc,$iid,$out),'Create D3D12 object')
            [IntPtr]$result=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            if($result -eq [IntPtr]::Zero){throw 'D3D12 object is null'}
            return $result
        }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($out);[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
    }
    static hidden [void] Write32([IntPtr]$p,[int]$offset,[int]$value){
        [Runtime.InteropServices.Marshal]::WriteInt32($p,$offset,$value)
    }
    static hidden [void] Write64([IntPtr]$p,[int]$offset,[long]$value){
        [Runtime.InteropServices.Marshal]::WriteInt64($p,$offset,$value)
    }
    static hidden [long] Read64([IntPtr]$p,[int]$offset){
        return [Runtime.InteropServices.Marshal]::ReadInt64($p,$offset)
    }
    static [int] NodeMask([uint32]$count,[int]$node){
        if($count -lt 1 -or $count -gt 32 -or $node -lt 0 -or $node -ge $count){throw [ArgumentOutOfRangeException]::new('node')}
        if($count -eq 1){return 0}
        return 1 -shl $node
    }
    static [bool] MayRelease([int]$state,[long]$completed,[bool]$removed){
        if($state -eq 4){return $removed}
        if($state -eq 2){return $removed -or $completed -eq 1L}
        return $true
    }
    static [PscD3D12Timing] Open([PscD3D12Device]$owner){
        return [PscD3D12Timing]::OpenNode($owner,0)
    }
    static [PscD3D12Timing] OpenNode([PscD3D12Device]$owner,[int]$node){
        if($null -eq $owner){throw [ArgumentNullException]::new('owner')}
        [PscD3D12Timing]$t=[PscD3D12Timing]::new()
        [IntPtr]$desc=[PscD3D12Native]::Memory(64)
        [IntPtr]$out=[PscD3D12Native]::Memory(16)
        [IntPtr]$iid=[IntPtr]::Zero
        try{
            $t.Device=$owner.RetainDevice()
            [uint32]$count=[PscD3D12Native]::NodeCount([PscD3D12Native]::Slot($t.Device,7),$t.Device)
            [int]$mask=[PscD3D12Timing]::NodeMask($count,$node)
            $t.Node=$node
            # D3D12_COMMAND_QUEUE_DESC, DIRECT, default priority.
            [PscD3D12Timing]::Write32($desc,12,$mask)
            $t.Queue=[PscD3D12Timing]::Create($t.Device,8,$desc,'0ec870a6-5d7e-4c22-8cfc-5baae07616ed')
            [PscD3D12Native]::Check([PscD3D12Native]::Output([PscD3D12Native]::Slot($t.Queue,16),$t.Queue,$out),'GetTimestampFrequency')
            $t.Frequency=[PscD3D12Timing]::Read64($out,0)
            if($t.Frequency -le 0){throw 'Invalid D3D12 timestamp frequency'}
            # GetClockCalibration has the same pointer-argument ABI as QueryInterface.
            [PscD3D12Native]::Check([PscD3D12Native]::Query([PscD3D12Native]::Slot($t.Queue,17),$t.Queue,$out,[IntPtr]::Add($out,8)), 'GetClockCalibration')
            $t.CalibrationGpu=[PscD3D12Timing]::Read64($out,0)
            $t.CalibrationCpu=[PscD3D12Timing]::Read64($out,8)
            [PscD3D12Timing]::Write32($desc,0,1)
            [PscD3D12Timing]::Write32($desc,4,2)
            [PscD3D12Timing]::Write32($desc,8,$mask)
            $t.Heap=[PscD3D12Timing]::Create($t.Device,39,$desc,'0d9658ae-ed45-469e-a61d-970ec583cab4')
            $iid=[PscD3D12Native]::Iid('6102dee4-af59-4b09-b999-b44d73f09b24')
            [PscD3D12Native]::Check([PscD3D12Native]::WithInt([PscD3D12Native]::Slot($t.Device,9),$t.Device,0,$iid,$out),'CreateCommandAllocator')
            $t.Allocator=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid);$iid=[IntPtr]::Zero
            $iid=[PscD3D12Native]::Iid('5b160d0f-ac1b-4185-8ba8-b3ae42a5a455')
            [PscD3D12Native]::Check([PscD3D12Native]::MakeList([PscD3D12Native]::Slot($t.Device,12),$t.Device,$mask,0,$t.Allocator,[IntPtr]::Zero,$iid,$out),'CreateCommandList')
            $t.List=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid);$iid=[IntPtr]::Zero
            $iid=[PscD3D12Native]::Iid('0a753dcf-c4d8-4b91-adf6-be5a60d95a76')
            [PscD3D12Native]::Check([PscD3D12Native]::MakeFence([PscD3D12Native]::Slot($t.Device,36),$t.Device,0L,0,$iid,$out),'CreateFence')
            $t.Fence=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid);$iid=[IntPtr]::Zero
            # Readback heap properties and buffer resource description.
            [Runtime.InteropServices.Marshal]::Copy([byte[]]::new(64),0,$desc,64)
            [PscD3D12Timing]::Write32($desc,0,3)
            [int]$resourceMask=1
            if($count -gt 1){$resourceMask=$mask}
            [PscD3D12Timing]::Write32($desc,12,$resourceMask)
            [PscD3D12Timing]::Write32($desc,16,$resourceMask)
            [IntPtr]$resource=[PscD3D12Native]::Memory(56)
            try{
                [PscD3D12Timing]::Write32($resource,0,1)
                [PscD3D12Timing]::Write64($resource,16,16L)
                [PscD3D12Timing]::Write32($resource,24,1)
                [PscD3D12Timing]::Write32($resource,28,65537)
                [PscD3D12Timing]::Write32($resource,36,1)
                [PscD3D12Timing]::Write32($resource,44,1)
                $iid=[PscD3D12Native]::Iid('696442be-a72e-4059-bc79-5b5c98040fad')
                [PscD3D12Native]::Check([PscD3D12Native]::MakeResource([PscD3D12Native]::Slot($t.Device,27),$t.Device,$desc,0,$resource,1024,[IntPtr]::Zero,$iid,$out),'CreateCommittedResource(readback)')
                $t.Readback=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($resource)}
            [PscD3D12Native]::EndTimestamp([PscD3D12Native]::Slot($t.List,53),$t.List,$t.Heap,2,0)
            $t.State=1
            return $t
        }catch{$t.Dispose();throw}
        finally{
            if($iid -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
            [Runtime.InteropServices.Marshal]::FreeHGlobal($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($desc)
        }
    }
    # Borrowed until Submit or Dispose. The caller coordinates recording and disposal.
    [IntPtr] CommandListAddress(){
        if($this.State -ne 1){throw 'Timestamp command list is not recording'}
        return $this.List
    }
    [void] Submit(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -ne 1){throw 'Timestamp session is not recording'}
            $this.State=3
            [PscD3D12Native]::EndTimestamp([PscD3D12Native]::Slot($this.List,53),$this.List,$this.Heap,2,1)
            [PscD3D12Native]::Resolve([PscD3D12Native]::Slot($this.List,54),$this.List,$this.Heap,2,0,2,$this.Readback,0L)
            [PscD3D12Native]::Check([PscD3D12Native]::Reason([PscD3D12Native]::Slot($this.List,9),$this.List),'Close command list')
            [IntPtr]$listPtr=[PscD3D12Native]::Memory(8)
            try{
                [Runtime.InteropServices.Marshal]::WriteIntPtr($listPtr,$this.List)
                # If Signal fails after Execute, retain resources until device removal.
                $this.State=4
                [PscD3D12Native]::Execute([PscD3D12Native]::Slot($this.Queue,10),$this.Queue,1,$listPtr)
                [PscD3D12Native]::Check([PscD3D12Native]::Signal([PscD3D12Native]::Slot($this.Queue,14),$this.Queue,$this.Fence,1L),'Signal timestamp fence')
                $this.State=2
            }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($listPtr)}
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    [PscD3D12TimestampResult] TryRead(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -ne 2){throw 'Timestamp session has not been submitted'}
            [long]$done=[PscD3D12Native]::Count([PscD3D12Native]::Slot($this.Fence,8),$this.Fence)
            if($done -eq -1L){throw 'D3D12 device removed before timestamp readback'}
            if($done -eq 0L){return $null}
            [IntPtr]$range=[PscD3D12Native]::Memory(16)
            [IntPtr]$out=[PscD3D12Native]::Memory(8)
            try{
                [PscD3D12Timing]::Write64($range,8,16L)
                [PscD3D12Native]::Check([PscD3D12Native]::WithInt([PscD3D12Native]::Slot($this.Readback,8),$this.Readback,0,$range,$out),'Map timestamp readback')
                [IntPtr]$data=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
                if($data -eq [IntPtr]::Zero){throw 'Timestamp readback is null'}
                try{
                    $result=[PscD3D12TimestampResult]::new()
                    $result.Node=$this.Node
                    $result.Start=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($data,0))
                    $result.End=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($data,8))
                    $result.Frequency=[PscD3D12Timing]::Unsigned($this.Frequency)
                    $result.CalibrationGpu=[PscD3D12Timing]::Unsigned($this.CalibrationGpu)
                    $result.CalibrationCpu=[PscD3D12Timing]::Unsigned($this.CalibrationCpu)
                    if($result.End -lt $result.Start){throw 'D3D12 timestamp order is invalid'}
                    $result.Seconds=[double]($result.End-$result.Start)/[double]$result.Frequency
                    return $result
                }finally{
                    [Runtime.InteropServices.Marshal]::WriteInt64($range,8,0L)
                    [PscD3D12Native]::Unmap([PscD3D12Native]::Slot($this.Readback,9),$this.Readback,0,$range)
                }
            }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($out);[Runtime.InteropServices.Marshal]::FreeHGlobal($range)}
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    [void] Dispose(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -eq 2 -or $this.State -eq 4){
                [long]$done=0L
                if($this.State -eq 2){$done=[PscD3D12Native]::Count([PscD3D12Native]::Slot($this.Fence,8),$this.Fence)}
                [bool]$removed=$false
                if($this.State -eq 4 -or $done -ne 1L){
                    $removed=[PscD3D12Native]::Reason([PscD3D12Native]::Slot($this.Device,37),$this.Device) -lt 0
                }
                if(![PscD3D12Timing]::MayRelease($this.State,$done,$removed)){
                    throw 'Timestamp work is still in flight; poll before disposal'
                }
            }
            $this.State=0
            [PscD3D12Native]::Drop($this.Fence);$this.Fence=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.Readback);$this.Readback=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.List);$this.List=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.Allocator);$this.Allocator=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.Heap);$this.Heap=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.Queue);$this.Queue=[IntPtr]::Zero
            [PscD3D12Native]::Drop($this.Device);$this.Device=[IntPtr]::Zero
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    static [PscD3D12AdapterIdentity] DecodeAdapter([IntPtr]$desc,[long]$expectedLuid){
        if($desc -eq [IntPtr]::Zero){throw 'DXGI adapter description is null'}
        [long]$luid=[Runtime.InteropServices.Marshal]::ReadInt64($desc,296)
        if($luid -ne $expectedLuid){throw 'DXGI adapter LUID differs from the device'}
        [int]$length=0
        while($length -lt 128 -and [Runtime.InteropServices.Marshal]::ReadInt16($desc,2*$length) -ne 0){$length++}
        $id=[PscD3D12AdapterIdentity]::new()
        $id.Description=[Runtime.InteropServices.Marshal]::PtrToStringUni($desc,$length)
        $id.VendorId=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($desc,256)),0)
        $id.DeviceId=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($desc,260)),0)
        $id.SubsystemId=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($desc,264)),0)
        $id.Revision=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($desc,268)),0)
        $id.DedicatedVideoMemory=[BitConverter]::ToUInt64([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt64($desc,272)),0)
        $id.Luid=$luid
        $id.Flags=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($desc,304)),0)
        return $id
    }
    static [PscD3D12BudgetResult] ReadBudget([PscD3D12Device]$owner,[int]$node,[int]$segment){
        if($null -eq $owner -or $node -lt 0 -or $segment -lt 0 -or $segment -gt 1){throw [ArgumentException]::new('Invalid budget request')}
        [IntPtr]$nativeDevice=$owner.RetainDevice()
        [IntPtr]$factory=[IntPtr]::Zero
        [IntPtr]$adapter=[IntPtr]::Zero
        [IntPtr]$iid=[IntPtr]::Zero
        [IntPtr]$out=[IntPtr]::Zero
        try{
            [uint32]$count=[PscD3D12Native]::NodeCount([PscD3D12Native]::Slot($nativeDevice,7),$nativeDevice)
            $null=[PscD3D12Timing]::NodeMask($count,$node)
            $out=[PscD3D12Native]::Memory(32)
            $iid=[PscD3D12Native]::Iid('1bc6ea02-ef36-464f-bf0c-21ca39e5168a')
            [PscD3D12Native]::Check([PscD3D12Native]::Factory($iid,$out),'CreateDXGIFactory1')
            $factory=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid);$iid=[IntPtr]::Zero
            $iid=[PscD3D12Native]::Iid('645967a4-1392-4310-a798-8053ce3e93fd')
            # On Windows the COM method returns the LUID through a hidden result pointer.
            $null=[PscD3D12Native]::AdapterLuid([PscD3D12Native]::Slot($nativeDevice,43),$nativeDevice,$out)
            [long]$luid=[PscD3D12Timing]::Read64($out,0)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($out,[IntPtr]::Zero)
            [PscD3D12Native]::Check([PscD3D12Native]::ByLuid([PscD3D12Native]::Slot($factory,26),$factory,$luid,$iid,$out),'EnumAdapterByLuid')
            $adapter=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            if($adapter -eq [IntPtr]::Zero){throw 'DXGI adapter is null'}
            [PscD3D12Native]::Check([PscD3D12Native]::Budget([PscD3D12Native]::Slot($adapter,14),$adapter,$node,$segment,$out),'QueryVideoMemoryInfo')
            $result=[PscD3D12BudgetResult]::new()
            $result.Node=$node;$result.Segment=$segment
            $result.Budget=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($out,0))
            $result.CurrentUsage=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($out,8))
            $result.AvailableForReservation=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($out,16))
            $result.CurrentReservation=[PscD3D12Timing]::Unsigned([PscD3D12Timing]::Read64($out,24))
            [IntPtr]$desc=[PscD3D12Native]::Memory(312)
            try{
                [PscD3D12Native]::Check([PscD3D12Native]::Output([PscD3D12Native]::Slot($adapter,10),$adapter,$desc),'GetDesc1')
                $result.Adapter=[PscD3D12Timing]::DecodeAdapter($desc,$luid)
            }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($desc)}
            return $result
        }finally{
            [PscD3D12Native]::Drop($adapter)
            [PscD3D12Native]::Drop($factory)
            [PscD3D12Native]::Drop($nativeDevice)
            if($iid -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
            if($out -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($out)}
        }
    }
}

# DXGI identities are local to this Windows session. Selection always rejects
# software and remote adapters, and never substitutes another adapter.
class PscD3D12Adapters {
    static [PscD3D12AdapterIdentity] SelectLuid([PscD3D12AdapterIdentity[]]$adapters,[long]$luid){
        if($null -eq $adapters){throw [ArgumentNullException]::new('adapters')}
        [PscD3D12AdapterIdentity]$selected=$null
        foreach($adapter in $adapters){
            if($null -ne $adapter -and $adapter.Luid -eq $luid){
                if($null -ne $selected){throw 'The adapter LUID is ambiguous'}
                $selected=$adapter
            }
        }
        if($null -eq $selected){throw 'The requested adapter LUID was not found'}
        if(($selected.Flags -band 3) -ne 0){throw 'The requested adapter is software or remote'}
        return $selected
    }

    static [PscD3D12AdapterIdentity] SelectDescription([PscD3D12AdapterIdentity[]]$adapters,[string]$description){
        if($null -eq $adapters -or [string]::IsNullOrWhiteSpace($description)){throw [ArgumentException]::new('An exact adapter description is required')}
        [PscD3D12AdapterIdentity]$selected=$null
        foreach($adapter in $adapters){
            if($null -ne $adapter -and [string]::Equals($adapter.Description,$description,[StringComparison]::OrdinalIgnoreCase)){
                if($null -ne $selected){throw 'The adapter description is ambiguous; select by LUID'}
                $selected=$adapter
            }
        }
        if($null -eq $selected){throw 'The requested adapter description was not found'}
        return [PscD3D12Adapters]::SelectLuid($adapters,$selected.Luid)
    }

    static hidden [void] CheckHost(){
        if(![OperatingSystem]::IsWindows() -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw [PlatformNotSupportedException]::new('DXGI adapters require Windows x64')}
    }

    static hidden [PscD3D12AdapterIdentity] Describe([IntPtr]$adapter,[IntPtr]$desc){
        if($adapter -eq [IntPtr]::Zero){throw 'DXGI adapter is null'}
        [PscD3D12Native]::Check([PscD3D12Native]::Output([PscD3D12Native]::Slot($adapter,10),$adapter,$desc),'GetDesc1')
        [long]$luid=[Runtime.InteropServices.Marshal]::ReadInt64($desc,296)
        return [PscD3D12Timing]::DecodeAdapter($desc,$luid)
    }

    static [PscD3D12AdapterIdentity[]] List(){
        [PscD3D12Adapters]::CheckHost()
        [IntPtr]$factory=[IntPtr]::Zero
        [IntPtr]$adapter=[IntPtr]::Zero
        [IntPtr]$iid=[PscD3D12Native]::Iid('1bc6ea02-ef36-464f-bf0c-21ca39e5168a')
        [IntPtr]$out=[PscD3D12Native]::Memory(8)
        [IntPtr]$desc=[PscD3D12Native]::Memory(312)
        $found=[Collections.Generic.List[PscD3D12AdapterIdentity]]::new()
        try{
            [PscD3D12Native]::Check([PscD3D12Native]::Factory($iid,$out),'CreateDXGIFactory1')
            $factory=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            if($factory -eq [IntPtr]::Zero){throw 'DXGI factory is null'}
            for([int]$index=0;$index -lt 256;$index++){
                [Runtime.InteropServices.Marshal]::WriteIntPtr($out,[IntPtr]::Zero)
                [int]$hr=[PscD3D12Native]::IndexOutput([PscD3D12Native]::Slot($factory,12),$factory,$index,$out)
                if([PscD3D12Native]::Hex($hr) -ceq '0x887A0002'){return $found.ToArray()}
                [PscD3D12Native]::Check($hr,'EnumAdapters1')
                $adapter=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
                try{$found.Add([PscD3D12Adapters]::Describe($adapter,$desc))}
                finally{[PscD3D12Native]::Drop($adapter);$adapter=[IntPtr]::Zero}
            }
            throw 'DXGI adapter enumeration exceeded the safety bound'
        }finally{
            [PscD3D12Native]::Drop($adapter)
            [PscD3D12Native]::Drop($factory)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($desc)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($out)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid)
        }
    }

    static [PscD3D12Device] OpenLuid([long]$luid,[int]$level,[PscD3D12DiagnosticOptions]$options){
        [PscD3D12Adapters]::CheckHost()
        [PscD3D12AdapterIdentity]$selected=[PscD3D12Adapters]::SelectLuid([PscD3D12Adapters]::List(),$luid)
        [IntPtr]$factory=[IntPtr]::Zero
        [IntPtr]$adapter=[IntPtr]::Zero
        [IntPtr]$iid=[PscD3D12Native]::Iid('1bc6ea02-ef36-464f-bf0c-21ca39e5168a')
        [IntPtr]$out=[PscD3D12Native]::Memory(8)
        [IntPtr]$desc=[PscD3D12Native]::Memory(312)
        [PscD3D12Device]$device=$null
        try{
            [PscD3D12Native]::Check([PscD3D12Native]::Factory($iid,$out),'CreateDXGIFactory1')
            $factory=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            if($factory -eq [IntPtr]::Zero){throw 'DXGI factory is null'}
            [Runtime.InteropServices.Marshal]::FreeHGlobal($iid);$iid=[IntPtr]::Zero
            $iid=[PscD3D12Native]::Iid('29038f61-3839-4626-91fd-086879011a05')
            [Runtime.InteropServices.Marshal]::WriteIntPtr($out,[IntPtr]::Zero)
            [PscD3D12Native]::Check([PscD3D12Native]::ByLuid([PscD3D12Native]::Slot($factory,26),$factory,$luid,$iid,$out),'EnumAdapterByLuid')
            $adapter=[Runtime.InteropServices.Marshal]::ReadIntPtr($out)
            [PscD3D12AdapterIdentity]$now=[PscD3D12Adapters]::Describe($adapter,$desc)
            if($now.Luid -ne $selected.Luid -or $now.VendorId -ne $selected.VendorId -or $now.DeviceId -ne $selected.DeviceId -or $now.SubsystemId -ne $selected.SubsystemId -or $now.Revision -ne $selected.Revision -or ($now.Flags -band 3) -ne 0){throw 'The selected hardware adapter changed'}
            $device=[PscD3D12Device]::Open($adapter,$level,$options)
            [IntPtr]$native=$device.DeviceAddress()
            $null=[PscD3D12Native]::AdapterLuid([PscD3D12Native]::Slot($native,43),$native,$out)
            if([Runtime.InteropServices.Marshal]::ReadInt64($out) -ne $luid){throw 'The created D3D12 device uses a different adapter'}
            [PscD3D12Device]$result=$device
            $device=$null
            return $result
        }finally{
            if($null -ne $device){$device.Dispose()}
            [PscD3D12Native]::Drop($adapter)
            [PscD3D12Native]::Drop($factory)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($desc)
            [Runtime.InteropServices.Marshal]::FreeHGlobal($out)
            if($iid -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($iid)}
        }
    }
}
