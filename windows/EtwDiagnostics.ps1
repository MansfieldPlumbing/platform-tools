# Windows EtwDiagnostics operations. Compile with PSC before use.

class PscEtwRecord {
    [Guid] $Activity
    [Guid] $RelatedActivity
    [int] $Kind
    [long] $Sequence
    [long] $Value
    [long] $SentTimestamp
    [long] $TraceTimestamp
    [int] $ProcessId
    [int] $ThreadId
}

class PscEtwCapture {
    [Guid] $Provider
    [long] $Frequency
    [int] $EventsLost
    [int] $BuffersLost
    [int] $Rejected
    [string] $CallbackError
    [Collections.Generic.List[PscEtwRecord]] $Records = [Collections.Generic.List[PscEtwRecord]]::new()
}

class PscEtwNative {
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='EventRegister')]
    static [int] Register([IntPtr]$provider,[IntPtr]$callback,[IntPtr]$context,[IntPtr]$handle){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='EventUnregister')]
    static [int] Unregister([long]$handle){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='EventWriteTransfer')]
    static [int] Write([long]$handle,[IntPtr]$descriptor,[IntPtr]$activity,[IntPtr]$related,[int]$count,[IntPtr]$data){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='StartTraceW')]
    static [int] Start([IntPtr]$handle,[IntPtr]$name,[IntPtr]$properties){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='EnableTraceEx2')]
    static [int] Enable([long]$handle,[IntPtr]$provider,[int]$control,[int]$level,[long]$any,[long]$all,[int]$timeout,[IntPtr]$parameters){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='ControlTraceW')]
    static [int] Stop([long]$handle,[IntPtr]$name,[IntPtr]$properties,[int]$control){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='OpenTraceW',SetLastError=$true)]
    static [long] Open([IntPtr]$logfile){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='ProcessTrace')]
    static [int] Process([IntPtr]$handles,[int]$count,[IntPtr]$start,[IntPtr]$end){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='CloseTrace')]
    static [int] Close([long]$handle){throw 'Native import requires lowering'}

    static [IntPtr] Zeroed([int]$size){
        [IntPtr]$p=[Runtime.InteropServices.Marshal]::AllocHGlobal($size)
        [Runtime.InteropServices.Marshal]::Copy([byte[]]::new($size),0,$p,$size)
        return $p
    }
    static [void] PutGuid([IntPtr]$p,[int]$offset,[Guid]$id){
        [Runtime.InteropServices.Marshal]::Copy($id.ToByteArray(),0,[IntPtr]::Add($p,$offset),16)
    }
    static [Guid] ReadGuid([IntPtr]$p,[int]$offset){
        [byte[]]$bytes=[byte[]]::new(16)
        [Runtime.InteropServices.Marshal]::Copy([IntPtr]::Add($p,$offset),$bytes,0,16)
        return [Guid]::new($bytes)
    }
    static [void] Check([int]$status,[string]$operation){
        if($status -ne 0){throw [InvalidOperationException]::new($operation+' failed with Win32 status '+$status.ToString())}
    }
    static [bool] OutputName([string]$path){
        [string]$name=[IO.Path]::GetFileName($path)
        return $name -ceq 'capture.etl' -or $name -ceq ('capture.etl_'+[Environment]::ProcessId.ToString())
    }
}

class PscEtwCallback {
    static hidden [object] $Gate = [object]::new()
    static hidden [PscEtwCapture] $Current
    [System.Runtime.InteropServices.UnmanagedCallersOnly(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [void] OnEvent([IntPtr]$record){
        try{
            if($null -ne [PscEtwCallback]::Current){[PscEtwCallback]::Accept($record,[PscEtwCallback]::Current)}
        }catch{
            if($null -ne [PscEtwCallback]::Current){[PscEtwCallback]::Current.CallbackError=$_.Exception.Message}
        }
    }
    static [void] Accept([IntPtr]$record,[PscEtwCapture]$capture){
        # EVENT_RECORD, EVENT_HEADER and EVENT_HEADER_EXTENDED_DATA_ITEM on Windows x64.
        if($record -eq [IntPtr]::Zero){throw 'Null ETW event record'}
        if([PscEtwNative]::ReadGuid($record,24) -ne $capture.Provider){return}
        if([Runtime.InteropServices.Marshal]::ReadInt16($record,40) -ne 1 -or [Runtime.InteropServices.Marshal]::ReadInt16($record,86) -ne 32){$capture.Rejected++;return}
        [IntPtr]$payload=[Runtime.InteropServices.Marshal]::ReadIntPtr($record,96)
        if($payload -eq [IntPtr]::Zero -or $capture.Records.Count -ge 4096){$capture.Rejected++;return}
        $item=[PscEtwRecord]::new()
        $item.Activity=[PscEtwNative]::ReadGuid($record,64)
        $item.TraceTimestamp=[Runtime.InteropServices.Marshal]::ReadInt64($record,16)
        $item.ProcessId=[Runtime.InteropServices.Marshal]::ReadInt32($record,12)
        $item.ThreadId=[Runtime.InteropServices.Marshal]::ReadInt32($record,8)
        $item.Sequence=[Runtime.InteropServices.Marshal]::ReadInt64($payload,0)
        $item.SentTimestamp=[Runtime.InteropServices.Marshal]::ReadInt64($payload,8)
        $item.Value=[Runtime.InteropServices.Marshal]::ReadInt64($payload,16)
        $item.Kind=[Runtime.InteropServices.Marshal]::ReadInt32($payload,24)
        [int]$extended=[BitConverter]::ToUInt16([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt16($record,84)),0)
        if($extended -gt 64){throw 'ETW extended data count exceeds limit'}
        [IntPtr]$items=[Runtime.InteropServices.Marshal]::ReadIntPtr($record,88)
        if($extended -gt 0 -and $items -eq [IntPtr]::Zero){throw 'Missing ETW extended data'}
        for([int]$i=0;$i -lt $extended;$i++){
            [IntPtr]$entry=[IntPtr]::Add($items,16*$i)
            if([Runtime.InteropServices.Marshal]::ReadInt16($entry,2) -eq 1){
                if([Runtime.InteropServices.Marshal]::ReadInt16($entry,6) -ne 16){throw 'Invalid related activity size'}
                [IntPtr]$related=[Runtime.InteropServices.Marshal]::ReadIntPtr($entry,8)
                if($related -eq [IntPtr]::Zero){throw 'Missing related activity'}
                $item.RelatedActivity=[PscEtwNative]::ReadGuid($related,0)
            }
        }
        $capture.Records.Add($item)
    }
    static [void] ReadFile([string]$path,[PscEtwCapture]$capture){
        [Threading.Monitor]::Enter([PscEtwCallback]::Gate)
        [IntPtr]$file=[IntPtr]::Zero
        [IntPtr]$log=[IntPtr]::Zero
        [IntPtr]$handles=[IntPtr]::Zero
        [long]$trace=-1
        try{
            if($null -ne [PscEtwCallback]::Current){throw 'An ETW callback is already active'}
            [PscEtwCallback]::Current=$capture
            $file=[Runtime.InteropServices.Marshal]::StringToHGlobalUni($path)
            # EVENT_TRACE_LOGFILEW on Windows x64 is 448 bytes.
            $log=[PscEtwNative]::Zeroed(448)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($log,0,$file)
            [Runtime.InteropServices.Marshal]::WriteInt32($log,28,0x10001000)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($log,424,[PscEtwCallback].GetMethod('OnEvent').MethodHandle.GetFunctionPointer())
            $trace=[PscEtwNative]::Open($log)
            if($trace -eq -1){throw [InvalidOperationException]::new('OpenTraceW failed with Win32 status '+[Runtime.InteropServices.Marshal]::GetLastPInvokeError())}
            $handles=[PscEtwNative]::Zeroed(8)
            [Runtime.InteropServices.Marshal]::WriteInt64($handles,$trace)
            [PscEtwNative]::Check([PscEtwNative]::Process($handles,1,[IntPtr]::Zero,[IntPtr]::Zero),'ProcessTrace')
            if($capture.CallbackError){throw [InvalidOperationException]::new('ETW callback failed: '+$capture.CallbackError)}
        }finally{
            [int]$close=0
            if($trace -ne -1){$close=[PscEtwNative]::Close($trace)}
            if($handles -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($handles)}
            if($log -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($log)}
            if($file -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($file)}
            [PscEtwCallback]::Current=$null
            [Threading.Monitor]::Exit([PscEtwCallback]::Gate)
            [PscEtwNative]::Check($close,'CloseTrace')
        }
    }
}

class PscEtwSession {
    hidden [object] $Sync = [object]::new()
    hidden [Guid] $Provider
    hidden [long] $Registration
    hidden [long] $Session
    hidden [IntPtr] $Properties
    hidden [string] $Directory
    hidden [string] $Name
    hidden [int] $State
    hidden [long] $Sequence
    static [PscEtwSession] Open(){
        if(![OperatingSystem]::IsWindows() -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw [PlatformNotSupportedException]::new('ETW diagnostics require Windows x64')}
        $s=[PscEtwSession]::new()
        try{$s.Begin();return $s}catch{$s.Dispose();throw}
    }
    hidden [void] Begin(){
        $this.Provider=[Guid]::NewGuid()
        $this.Name='PSC-ETW-'+[Guid]::NewGuid().ToString('N')
        $this.Directory=[IO.Directory]::CreateTempSubdirectory('PSC-ETW-').FullName
        [string]$path=[IO.Path]::Combine($this.Directory,'capture.etl')
        [byte[]]$nameBytes=[Text.Encoding]::Unicode.GetBytes($this.Name+"`0")
        [byte[]]$file=[Text.Encoding]::Unicode.GetBytes($path+"`0")
        [int]$fileOffset=120+$nameBytes.Length
        $this.Properties=[PscEtwNative]::Zeroed($fileOffset+$file.Length)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,0,$fileOffset+$file.Length)
        [PscEtwNative]::PutGuid($this.Properties,24,$this.Provider)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,40,1)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,44,0x20000)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,48,64)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,52,2)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,56,4)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,60,4)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,64,0x20801)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,112,$fileOffset)
        [Runtime.InteropServices.Marshal]::WriteInt32($this.Properties,116,120)
        [Runtime.InteropServices.Marshal]::Copy($nameBytes,0,[IntPtr]::Add($this.Properties,120),$nameBytes.Length)
        [Runtime.InteropServices.Marshal]::Copy($file,0,[IntPtr]::Add($this.Properties,$fileOffset),$file.Length)
        [IntPtr]$id=[IntPtr]::Zero
        [IntPtr]$handle=[IntPtr]::Zero
        [IntPtr]$namePtr=[IntPtr]::Zero
        try{
            $id=[PscEtwNative]::Zeroed(16)
            $handle=[PscEtwNative]::Zeroed(8)
            $namePtr=[Runtime.InteropServices.Marshal]::StringToHGlobalUni($this.Name)
            [PscEtwNative]::PutGuid($id,0,$this.Provider)
            [PscEtwNative]::Check([PscEtwNative]::Register($id,[IntPtr]::Zero,[IntPtr]::Zero,$handle),'EventRegister')
            $this.Registration=[Runtime.InteropServices.Marshal]::ReadInt64($handle)
            [Runtime.InteropServices.Marshal]::WriteInt64($handle,0)
            [PscEtwNative]::Check([PscEtwNative]::Start($handle,$namePtr,$this.Properties),'StartTraceW(private in-process)')
            $this.Session=[Runtime.InteropServices.Marshal]::ReadInt64($handle)
            $this.State=1
            [PscEtwNative]::Check([PscEtwNative]::Enable($this.Session,$id,1,4,1,0,0,[IntPtr]::Zero),'EnableTraceEx2')
        }finally{
            if($namePtr -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($namePtr)}
            if($handle -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($handle)}
            if($id -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($id)}
        }
    }
    [void] Emit([int]$kind,[long]$value,[Guid]$activity,[Guid]$related){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -ne 1){throw 'ETW session is not active'}
            if($this.Sequence -ge 4096 -or $kind -lt 1){throw 'ETW event limit or kind is invalid'}
            [IntPtr]$data=[PscEtwNative]::Zeroed(96)
            try{
                [IntPtr]$descriptor=[IntPtr]::Add($data,32)
                [IntPtr]$parts=[IntPtr]::Add($data,48)
                [IntPtr]$a=[IntPtr]::Add($data,64)
                [IntPtr]$r=[IntPtr]::Add($data,80)
                [Runtime.InteropServices.Marshal]::WriteInt64($data,0,$this.Sequence)
                [Runtime.InteropServices.Marshal]::WriteInt64($data,8,[Diagnostics.Stopwatch]::GetTimestamp())
                [Runtime.InteropServices.Marshal]::WriteInt64($data,16,$value)
                [Runtime.InteropServices.Marshal]::WriteInt32($data,24,$kind)
                [Runtime.InteropServices.Marshal]::WriteInt16($descriptor,0,1)
                [Runtime.InteropServices.Marshal]::WriteByte($descriptor,4,4)
                [Runtime.InteropServices.Marshal]::WriteInt64($descriptor,8,1)
                [Runtime.InteropServices.Marshal]::WriteIntPtr($parts,0,$data)
                [Runtime.InteropServices.Marshal]::WriteInt32($parts,8,32)
                [PscEtwNative]::PutGuid($a,0,$activity)
                [PscEtwNative]::PutGuid($r,0,$related)
                [IntPtr]$parent=$related -eq [Guid]::Empty ? [IntPtr]::Zero : $r
                [PscEtwNative]::Check([PscEtwNative]::Write($this.Registration,$descriptor,$a,$parent,1,$parts),'EventWriteTransfer')
                $this.Sequence++
            }finally{
                [Runtime.InteropServices.Marshal]::FreeHGlobal($data)
            }
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    hidden [void] Stop(){
        if($this.State -ne 1){return}
        [int]$status=[PscEtwNative]::Stop($this.Session,[IntPtr]::Zero,$this.Properties,1)
        if($status -ne 0){throw [InvalidOperationException]::new('ControlTraceW failed for owned session '+$this.Name+' with Win32 status '+$status)}
        $this.Session=0
        $this.State=2
    }
    [PscEtwCapture] Finish(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -ne 1){throw 'ETW session is not active'}
            $this.Stop()
            $capture=[PscEtwCapture]::new()
            $capture.Provider=$this.Provider
            $capture.Frequency=[Diagnostics.Stopwatch]::Frequency
            $capture.EventsLost=[Runtime.InteropServices.Marshal]::ReadInt32($this.Properties,88)
            $capture.BuffersLost=[Runtime.InteropServices.Marshal]::ReadInt32($this.Properties,96)
            [string[]]$files=[IO.Directory]::GetFiles($this.Directory)
            if($files.Length -ne 1 -or ![PscEtwNative]::OutputName($files[0])){throw 'Unexpected private ETL output'}
            [PscEtwCallback]::ReadFile($files[0],$capture)
            return $capture
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
    [void] Dispose(){
        [Threading.Monitor]::Enter($this.Sync)
        try{
            if($this.State -eq 3){return}
            $this.Stop()
            if($this.Registration -ne 0){
                [int]$status=[PscEtwNative]::Unregister($this.Registration)
                if($status -ne 0){[PscEtwNative]::Check($status,'EventUnregister')}
                $this.Registration=0
            }
            if($this.Properties -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($this.Properties);$this.Properties=[IntPtr]::Zero}
            if($this.Directory){
                foreach($file in [IO.Directory]::GetFiles($this.Directory)){
                    if(![PscEtwNative]::OutputName($file) -or ([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint)){throw 'Unexpected ETW cleanup file'}
                    [IO.File]::Delete($file)
                }
                [IO.Directory]::Delete($this.Directory,$false)
                $this.Directory=''
            }
            $this.State=3
        }finally{[Threading.Monitor]::Exit($this.Sync)}
    }
}
