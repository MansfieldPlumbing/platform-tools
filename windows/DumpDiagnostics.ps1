# Windows dump diagnostics. Compile with PSC before use.

class PscDumpEvidence {
    [uint32] $ProcessId
    [long] $Bytes
    [string] $Sha256
    [string] $Path
    [bool] $HasException
    [uint32] $ExceptionThreadId
    [uint32] $ExceptionCode
    [long] $ExceptionAddress
    [long] $InstructionPointer
    [long] $StackPointer
}

class PscDumpState {
    [object] $Sync = [object]::new()
    [IO.MemoryStream] $Stream
    [int] $Limit
    [bool] $Started
    [bool] $Finished
    [string] $Failure
    [int] $Writes
    [int] $Calls
    [int] $LastKind
    [long] $Deadline
    [bool] $HasException
    [uint32] $ExceptionThreadId
    [uint32] $ExceptionCode
    [long] $ExceptionAddress
    [long] $InstructionPointer
    [long] $StackPointer
}

class PscDumpNative {
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='DebugActiveProcess',SetLastError=$true)]
    static [int] Attach([uint32]$id){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='DebugActiveProcessStop',SetLastError=$true)]
    static [int] Detach([uint32]$id){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='DebugSetProcessKillOnExit',SetLastError=$true)]
    static [int] KillOnExit([int]$value){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='WaitForDebugEvent',SetLastError=$true)]
    static [int] Next([IntPtr]$event,[uint32]$timeout){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='ContinueDebugEvent',SetLastError=$true)]
    static [int] Continue([uint32]$id,[uint32]$thread,[uint32]$status){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='OpenThread',SetLastError=$true)]
    static [IntPtr] Thread([uint32]$access,[int]$inherit,[uint32]$id){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='GetThreadContext',SetLastError=$true)]
    static [int] Context([IntPtr]$thread,[IntPtr]$context){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='IsWow64Process2',SetLastError=$true)]
    static [int] Machine([IntPtr]$process,[IntPtr]$processMachine,[IntPtr]$nativeMachine){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('dbghelp.dll',EntryPoint='MiniDumpWriteDump',SetLastError=$true)]
    static [int] Dump([IntPtr]$process,[uint32]$id,[IntPtr]$file,[int]$kind,[IntPtr]$exception,[IntPtr]$streams,[IntPtr]$callback){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('advapi32.dll',EntryPoint='ConvertStringSecurityDescriptorToSecurityDescriptorW',StringMarshalling='Utf16',SetLastError=$true)]
    static [int] Descriptor([string]$sddl,[int]$revision,[IntPtr]$result,[IntPtr]$size){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='CreateFileW',StringMarshalling='Utf16',SetLastError=$true)]
    static [IntPtr] Create([string]$path,[int]$access,[int]$share,[IntPtr]$attributes,[int]$creation,[int]$flags,[IntPtr]$template){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='WriteFile',SetLastError=$true)]
    static [int] Write([IntPtr]$file,[IntPtr]$buffer,[int]$count,[IntPtr]$written,[IntPtr]$overlapped){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='FlushFileBuffers',SetLastError=$true)]
    static [int] Flush([IntPtr]$file){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='GetFinalPathNameByHandleW',SetLastError=$true)]
    static [int] FinalPath([IntPtr]$file,[IntPtr]$buffer,[int]$length,[int]$flags){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='SetFileInformationByHandle',SetLastError=$true)]
    static [int] Disposition([IntPtr]$file,[int]$kind,[IntPtr]$data,[int]$size){throw 'Native import requires lowering'}
    [System.Runtime.InteropServices.LibraryImport('kernel32.dll',EntryPoint='LocalFree')]
    static [IntPtr] FreeLocal([IntPtr]$address){throw 'Native import requires lowering'}
    static [IntPtr] Zeroed([int]$size){
        [IntPtr]$p=[Runtime.InteropServices.Marshal]::AllocHGlobal($size)
        [Runtime.InteropServices.Marshal]::Copy([byte[]]::new($size),0,$p,$size)
        return $p
    }
}

class PscDumpCallback {
    # Interning shares the lock across separately loaded faculty realizations.
    static hidden [object] $Gate = [string]::Intern('PSC.DbgHelp.MiniDumpWriteDump.8b5a7b0e')
    static hidden [PscDumpState] $Current
    [System.Runtime.InteropServices.UnmanagedCallersOnly(CallConvs=[Runtime.CompilerServices.CallConvStdcall])]
    static [int] OnDump([IntPtr]$context,[IntPtr]$input,[IntPtr]$output){
        try{
            [PscDumpState]$state=[PscDumpCallback]::Current
            if($null -eq $state){return 0}
            return [PscDumpCallback]::Apply($state,$input,$output)
        }catch{
            if($null -ne [PscDumpCallback]::Current){[PscDumpCallback]::Current.Failure=$_.Exception.Message}
            return 0
        }
    }
    static [int] Apply([PscDumpState]$state,[IntPtr]$input,[IntPtr]$output){
            if($null -eq $state -or $input -eq [IntPtr]::Zero -or $output -eq [IntPtr]::Zero){return 0}
            # minidumpapiset.h uses four-byte packing on x64.
            [int]$kind=[Runtime.InteropServices.Marshal]::ReadInt32($input,12)
            $state.Calls++
            $state.LastKind=$kind
            if($kind -eq 6){
                # Request continued cancellation callbacks from DbgHelp.
                [Runtime.InteropServices.Marshal]::WriteInt32($output,0,1)
                [Runtime.InteropServices.Marshal]::WriteInt32($output,4,0)
                if($state.Deadline -gt 0 -and [Diagnostics.Stopwatch]::GetTimestamp() -ge $state.Deadline){[Runtime.InteropServices.Marshal]::WriteInt32($output,4,1)}
                return 1
            }
            if($kind -lt 11 -or $kind -gt 13){return 1}
            [Threading.Monitor]::Enter($state.Sync)
            try{
                if($kind -eq 11){
                    $state.Started=$true
                    [Runtime.InteropServices.Marshal]::WriteInt32($output,1)
                }elseif($kind -eq 12){
                    [long]$offset=[Runtime.InteropServices.Marshal]::ReadInt64($input,24)
                    [int]$count=[Runtime.InteropServices.Marshal]::ReadInt32($input,40)
                    [IntPtr]$buffer=[Runtime.InteropServices.Marshal]::ReadIntPtr($input,32)
                    if($state.Deadline -gt 0 -and [Diagnostics.Stopwatch]::GetTimestamp() -ge $state.Deadline){
                        $state.Failure='Minidump write exceeded its time bound'
                        [Runtime.InteropServices.Marshal]::WriteInt32($output,-2147467259)
                        return 0
                    }
                    if(!$state.Started -or $state.Finished -or $offset -lt 0 -or $count -lt 0 -or $count -gt $state.Limit -or $offset -gt $state.Limit-$count -or ($count -gt 0 -and $buffer -eq [IntPtr]::Zero)){
                        $state.Failure='Minidump write exceeded its bound or had invalid input'
                        [Runtime.InteropServices.Marshal]::WriteInt32($output,-2147467259)
                        return 0
                    }
                    $state.Stream.Position=$offset
                    [byte[]]$chunk=[byte[]]::new([Math]::Min(65536,$count))
                    for([int]$at=0;$at -lt $count;){
                        [int]$n=[Math]::Min($chunk.Length,$count-$at)
                        [Runtime.InteropServices.Marshal]::Copy([IntPtr]::Add($buffer,$at),$chunk,0,$n)
                        $state.Stream.Write($chunk,0,$n)
                        $at+=$n
                    }
                    $state.Writes++
                    [Runtime.InteropServices.Marshal]::WriteInt32($output,0)
                }else{
                    $state.Finished=$true
                    [Runtime.InteropServices.Marshal]::WriteInt32($output,0)
                }
                return 1
            }finally{[Threading.Monitor]::Exit($state.Sync)}
    }
    static [void] Capture([IntPtr]$process,[uint32]$id,[PscDumpState]$state,[IntPtr]$exception){
        [Threading.Monitor]::Enter([PscDumpCallback]::Gate)
        [IntPtr]$info=[IntPtr]::Zero
        [IntPtr]$sink=[IntPtr]::new(-1)
        [bool]$owned=$false
        try{
            if($null -ne [PscDumpCallback]::Current){throw 'A minidump callback is already active'}
            [PscDumpCallback]::Current=$state
            $owned=$true
            $state.Deadline=[Diagnostics.Stopwatch]::GetTimestamp()+60L*[Diagnostics.Stopwatch]::Frequency
            $info=[PscDumpNative]::Zeroed(16)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($info,0,[PscDumpCallback].GetMethod('OnDump').MethodHandle.GetFunctionPointer())
            # DbgHelp validates the file handle before requesting callback I/O.
            # The null device prevents an unbounded file if callback I/O is refused.
            $sink=[PscDumpNative]::Create('NUL',0x40000000,3,[IntPtr]::Zero,3,0x80,[IntPtr]::Zero)
            if($sink -eq [IntPtr]::new(-1)){throw [HandleProcessWindows]::Error('CreateFileW(NUL)')}
            # MiniDumpNormal only. The callback supplies all I/O.
            if([PscDumpNative]::Dump($process,$id,$sink,0,$exception,[IntPtr]::Zero,$info) -eq 0){
                [int]$code=[Runtime.InteropServices.Marshal]::GetLastPInvokeError()
                throw [InvalidOperationException]::new('MiniDumpWriteDump failed with status '+$code+' '+$state.Failure)
            }
            if(!$state.Started -or !$state.Finished -or !$state.Writes -or $state.Failure){throw ('Minidump callback did not complete successfully, calls '+$state.Calls+', last '+$state.LastKind+', started '+$state.Started+', finished '+$state.Finished+', writes '+$state.Writes+' '+$state.Failure)}
            if($state.Stream.Length -lt 32 -or [BitConverter]::ToUInt32($state.Stream.GetBuffer(),0) -ne 0x504D444D){throw 'Minidump header is invalid'}
        }finally{
            [Exception]$cleanup=$null
            if($sink -ne [IntPtr]::new(-1) -and [HandleProcessWindows]::Close($sink) -eq 0){$cleanup=[HandleProcessWindows]::Error('CloseHandle(NUL)')}
            if($info -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($info)}
            if($owned){[PscDumpCallback]::Current=$null}
            [Threading.Monitor]::Exit([PscDumpCallback]::Gate)
            if($null -ne $cleanup){throw $cleanup}
        }
    }
}

class PscDumpDebugWork {
    [IntPtr] $Process
    [uint32] $Id
    [int] $Timeout
    [PscDumpState] $State
    [Exception] $Failure
    # The debug API requires attach, wait, continue and detach on one OS thread.
    hidden [void] CaptureException([IntPtr]$event,[uint32]$threadId){
        [IntPtr]$thread=[IntPtr]::new(-1)
        [IntPtr]$raw=[IntPtr]::Zero
        [IntPtr]$record=[IntPtr]::Zero
        [IntPtr]$pointers=[IntPtr]::Zero
        [IntPtr]$info=[IntPtr]::Zero
        try{
            [int]$parameters=[Runtime.InteropServices.Marshal]::ReadInt32($event,40)
            if($parameters -lt 0 -or $parameters -gt 15){throw 'Invalid exception parameter count'}
            $thread=[PscDumpNative]::Thread([uint32]0x48,0,$threadId)
            if($thread -eq [IntPtr]::Zero){$thread=[IntPtr]::new(-1);throw [HandleProcessWindows]::Error('OpenThread')}
            $raw=[PscDumpNative]::Zeroed(1248)
            [IntPtr]$context=[IntPtr]::new((($raw.ToInt64()+15L) -band (-16L)))
            # AMD64 CONTEXT is 16-byte aligned and has ContextFlags at 48.
            [Runtime.InteropServices.Marshal]::WriteInt32($context,48,0x10000B)
            if([PscDumpNative]::Context($thread,$context) -eq 0){throw [HandleProcessWindows]::Error('GetThreadContext')}
            $record=[PscDumpNative]::Zeroed(152)
            [byte[]]$bytes=[byte[]]::new(152)
            [Runtime.InteropServices.Marshal]::Copy([IntPtr]::Add($event,16),$bytes,0,152)
            [Runtime.InteropServices.Marshal]::Copy($bytes,0,$record,152)
            # Nested records belong to the target address space.
            [Runtime.InteropServices.Marshal]::WriteIntPtr($record,8,[IntPtr]::Zero)
            $pointers=[PscDumpNative]::Zeroed(16)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($pointers,0,$record)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($pointers,8,$context)
            $info=[PscDumpNative]::Zeroed(16)
            [Runtime.InteropServices.Marshal]::WriteInt32($info,0,[int]$threadId)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($info,4,$pointers)
            # ClientPointers is FALSE because both records are local.
            $this.State.ExceptionThreadId=$threadId
            $this.State.ExceptionCode=[BitConverter]::ToUInt32($bytes,0)
            $this.State.ExceptionAddress=[Runtime.InteropServices.Marshal]::ReadInt64($record,16)
            $this.State.InstructionPointer=[Runtime.InteropServices.Marshal]::ReadInt64($context,248)
            $this.State.StackPointer=[Runtime.InteropServices.Marshal]::ReadInt64($context,152)
            [PscDumpCallback]::Capture($this.Process,$this.Id,$this.State,$info)
            $this.State.HasException=$true
        }finally{
            if($info -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($info)}
            if($pointers -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($pointers)}
            if($record -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($record)}
            if($raw -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($raw)}
            if($thread -ne [IntPtr]::new(-1) -and [HandleProcessWindows]::Close($thread) -eq 0){throw [HandleProcessWindows]::Error('CloseHandle(thread)')}
        }
    }
    hidden [void] Execute(){
        [IntPtr]$event=[IntPtr]::Zero
        [IntPtr]$machines=[IntPtr]::Zero
        [bool]$attached=$false
        [bool]$initial=$true
        try{
            if([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw 'Crash capture requires an x64 host'}
            $machines=[PscDumpNative]::Zeroed(4)
            if([PscDumpNative]::Machine($this.Process,$machines,[IntPtr]::Add($machines,2)) -eq 0){throw [HandleProcessWindows]::Error('IsWow64Process2')}
            if([Runtime.InteropServices.Marshal]::ReadInt16($machines,0) -ne 0 -or ([Runtime.InteropServices.Marshal]::ReadInt16($machines,2) -band 65535) -ne 0x8664){throw 'Crash capture requires a native x64 target'}
            $event=[PscDumpNative]::Zeroed(176)
            if([PscDumpNative]::Attach($this.Id) -eq 0){throw [HandleProcessWindows]::Error('DebugActiveProcess')}
            $attached=$true
            # This dedicated thread debugs only the owned target.
            if([PscDumpNative]::KillOnExit(0) -eq 0){throw [HandleProcessWindows]::Error('DebugSetProcessKillOnExit')}
            $clock=[Diagnostics.Stopwatch]::StartNew()
            [Diagnostics.Stopwatch]$waitClock=$null
            for([int]$count=0;$count -lt 16384;$count++){
                if(($initial -and $clock.ElapsedMilliseconds -ge 10000) -or (!$initial -and $waitClock.ElapsedMilliseconds -ge $this.Timeout)){break}
                if([PscDumpNative]::Next($event,[uint32]100) -eq 0){
                    [int]$errorCode=[Runtime.InteropServices.Marshal]::GetLastPInvokeError()
                    if($errorCode -eq 121){continue}
                    throw [HandleProcessWindows]::Error('WaitForDebugEvent')
                }
                [int]$kind=[Runtime.InteropServices.Marshal]::ReadInt32($event,0)
                [uint32]$eventId=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($event,4)),0)
                [uint32]$threadId=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($event,8)),0)
                [uint32]$status=65538
                try{
                    if($eventId -ne $this.Id){throw 'Unexpected debug process'}
                    if($kind -eq 3 -or $kind -eq 6){
                        [IntPtr]$file=[Runtime.InteropServices.Marshal]::ReadIntPtr($event,16)
                        if($file -ne [IntPtr]::Zero -and $file -ne [IntPtr]::new(-1) -and [HandleProcessWindows]::Close($file) -eq 0){throw [HandleProcessWindows]::Error('CloseHandle(debug image)')}
                    }
                    if($kind -eq 1){
                        [uint32]$code=[BitConverter]::ToUInt32([BitConverter]::GetBytes([Runtime.InteropServices.Marshal]::ReadInt32($event,16)),0)
                        [bool]$first=[Runtime.InteropServices.Marshal]::ReadInt32($event,168) -ne 0
                        if($initial -and $first -and $code -eq [uint32]2147483651){$initial=$false;$waitClock=[Diagnostics.Stopwatch]::StartNew()}
                        else{
                            $status=[uint32]2147549185
                            if(!$first -and !$this.State.HasException){
                                try{$this.CaptureException($event,$threadId)}finally{
                                    # The unhandled exception already terminates the owned target.
                                    # Terminate while stopped to avoid starting an error-reporting UI.
                                    if([HandleProcessWindows]::Terminate($this.Process,$code) -eq 0){throw [HandleProcessWindows]::Error('TerminateProcess(owned crash)')}
                                    $status=[uint32]65538
                                }
                            }
                        }
                    }
                }finally{
                    if([PscDumpNative]::Continue($eventId,$threadId,$status) -eq 0){throw [HandleProcessWindows]::Error('ContinueDebugEvent')}
                    if($kind -eq 5){$attached=$false}
                }
                if($kind -eq 5){
                    if(!$this.State.HasException){throw 'Owned process exited without an unhandled exception'}
                    return
                }
            }
            throw [TimeoutException]::new('Owned crash capture exceeded its time or event bound')
        }finally{
            [Exception]$cleanup=$null
            if($attached -and [PscDumpNative]::Detach($this.Id) -eq 0){$cleanup=[HandleProcessWindows]::Error('DebugActiveProcessStop')}
            if($event -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($event)}
            if($machines -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($machines)}
            if($null -ne $cleanup){throw $cleanup}
        }
    }
    [void] Run(){
        try{$this.Execute()}catch{$this.Failure=$_.Exception}
    }
    static [void] WaitAndCapture([IntPtr]$process,[uint32]$id,[PscDumpState]$state,[int]$timeout){
        $work=[PscDumpDebugWork]::new()
        $work.Process=$process;$work.Id=$id;$work.State=$state;$work.Timeout=$timeout
        [Threading.ThreadStart]$start=[Threading.ThreadStart][PscDumpDebugWork].GetMethod('Run').CreateDelegate([Threading.ThreadStart],$work)
        [Threading.Thread]$thread=[Threading.Thread]::new($start)
        $thread.Start()
        # Keep the process lease alive even if the waiting thread is interrupted.
        [Exception]$interruption=$null
        while($thread.IsAlive){
            try{$thread.Join()}catch [Threading.ThreadInterruptedException]{$interruption=$_.Exception}
        }
        if($null -ne $interruption){throw $interruption}
        if($null -ne $work.Failure){throw $work.Failure}
    }
}

class PscDumpDiagnostics {
    static hidden [string] OutputPath([string]$path){
        if([string]::IsNullOrEmpty($path) -or ![IO.Path]::IsPathFullyQualified($path) -or $path.IndexOf([char]0) -ge 0){throw 'An absolute local output path is required'}
        [string]$full=[IO.Path]::GetFullPath($path)
        [string]$root=[IO.Path]::GetPathRoot($full)
        if($root.StartsWith('\\') -or [IO.DriveInfo]::new($root).DriveType -ne [IO.DriveType]::Fixed){throw 'A local fixed drive is required'}
        if($full.Substring($root.Length).IndexOf([char]':') -ge 0){throw 'Alternate data streams are not admitted'}
        [IO.DirectoryInfo]$directory=[IO.DirectoryInfo]::new([IO.Path]::GetDirectoryName($full))
        if(!$directory.Exists){throw 'Output directory does not exist'}
        while($null -ne $directory){
            if(([int]$directory.Attributes -band [int][IO.FileAttributes]::ReparsePoint) -ne 0){throw 'Reparse directories are not admitted'}
            $directory=$directory.Parent
        }
        return $full
    }
    static hidden [void] CloseOutput([IntPtr]$file,[bool]$complete){
        [IntPtr]$disposition=[IntPtr]::Zero
        [Exception]$cleanup=$null
        try{
            if(!$complete){
                $disposition=[PscDumpNative]::Zeroed(1)
                [Runtime.InteropServices.Marshal]::WriteByte($disposition,1)
                if([PscDumpNative]::Disposition($file,4,$disposition,1) -eq 0){$cleanup=[HandleProcessWindows]::Error('SetFileInformationByHandle(delete partial dump)')}
            }
        }finally{
            if([HandleProcessWindows]::Close($file) -eq 0){$cleanup=[HandleProcessWindows]::Error('CloseHandle(dump)')}
            if($disposition -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($disposition)}
        }
        if($null -ne $cleanup){throw $cleanup}
    }
    static hidden [IntPtr] CreateOutput([string]$path){
        [IntPtr]$slot=[IntPtr]::Zero
        [IntPtr]$descriptor=[IntPtr]::Zero
        [IntPtr]$attributes=[IntPtr]::Zero
        [IntPtr]$scratch=[IntPtr]::Zero
        [IntPtr]$file=[IntPtr]::new(-1)
        [bool]$transferred=$false
        try{
            $slot=[PscDumpNative]::Zeroed(8)
            if([PscDumpNative]::Descriptor('D:P(A;;FA;;;SY)(A;;FA;;;OW)',1,$slot,[IntPtr]::Zero) -eq 0){throw [HandleProcessWindows]::Error('ConvertStringSecurityDescriptorToSecurityDescriptorW')}
            $descriptor=[Runtime.InteropServices.Marshal]::ReadIntPtr($slot)
            $attributes=[PscDumpNative]::Zeroed(24)
            [Runtime.InteropServices.Marshal]::WriteInt32($attributes,0,24)
            [Runtime.InteropServices.Marshal]::WriteIntPtr($attributes,8,$descriptor)
            # CREATE_NEW, no sharing, protected DACL for the owner and SYSTEM.
            $file=[PscDumpNative]::Create($path,0x40010000,0,$attributes,1,0x80,[IntPtr]::Zero)
            if($file -eq [IntPtr]::new(-1)){throw [HandleProcessWindows]::Error('CreateFileW(CREATE_NEW)')}
            $scratch=[PscDumpNative]::Zeroed(65536+8)
            [int]$chars=[PscDumpNative]::FinalPath($file,$scratch,32768,0)
            if($chars -le 0 -or $chars -ge 32768){throw [HandleProcessWindows]::Error('GetFinalPathNameByHandleW')}
            [string]$resolved=[Runtime.InteropServices.Marshal]::PtrToStringUni($scratch,$chars)
            if(!$resolved.StartsWith('\\?\',[StringComparison]::Ordinal) -or ![string]::Equals($resolved.Substring(4),$path,[StringComparison]::OrdinalIgnoreCase)){throw 'Resolved dump path differs from the requested local path'}
            $transferred=$true
            return $file
        }finally{
            try{if($file -ne [IntPtr]::new(-1) -and !$transferred){[PscDumpDiagnostics]::CloseOutput($file,$false)}}
            finally{
                if($scratch -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($scratch)}
                if($attributes -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($attributes)}
                if($descriptor -ne [IntPtr]::Zero){$null=[PscDumpNative]::FreeLocal($descriptor)}
                if($slot -ne [IntPtr]::Zero){[Runtime.InteropServices.Marshal]::FreeHGlobal($slot)}
            }
        }
    }
    static hidden [void] WriteOutput([IntPtr]$file,[IO.MemoryStream]$stream){
        [IntPtr]$scratch=[PscDumpNative]::Zeroed(65536+8)
        try{
            [byte[]]$bytes=$stream.GetBuffer()
            for([long]$at=0;$at -lt $stream.Length;){
                [int]$n=[int][Math]::Min(65536L,$stream.Length-$at)
                [Runtime.InteropServices.Marshal]::Copy($bytes,[int]$at,$scratch,$n)
                [IntPtr]$written=[IntPtr]::Add($scratch,65536)
                [Runtime.InteropServices.Marshal]::WriteInt32($written,0)
                if([PscDumpNative]::Write($file,$scratch,$n,$written,[IntPtr]::Zero) -eq 0 -or [Runtime.InteropServices.Marshal]::ReadInt32($written) -ne $n){throw [HandleProcessWindows]::Error('WriteFile')}
                $at+=$n
            }
            if([PscDumpNative]::Flush($file) -eq 0){throw [HandleProcessWindows]::Error('FlushFileBuffers')}
        }finally{[Runtime.InteropServices.Marshal]::FreeHGlobal($scratch)}
    }
    static hidden [PscDumpEvidence] CaptureCore([HandleTable]$table,[uint64]$handle,[string]$path,[int]$limit,[int]$timeout){
        if(![OperatingSystem]::IsWindows() -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne [Runtime.InteropServices.Architecture]::X64){throw [PlatformNotSupportedException]::new('Windows x64 dump capture required')}
        [HandleProcessWindows]::RequirePlatform()
        if($limit -lt 65536 -or $limit -gt 67108864){throw [ArgumentOutOfRangeException]::new('limit')}
        [string]$output=[PscDumpDiagnostics]::OutputPath($path)
        [HandleTableLease]$lease=[HandleTable]::Open($table,$handle,[HandleProcess])
        try{
            [HandleProcess]$resource=[HandleProcess]$lease.Value
            [Threading.Monitor]::Enter($resource.Gate)
            try{
                if(!$resource.Ready -or $resource.Process -eq [IntPtr]::Zero -or [HandleProcessWindows]::Wait($resource.Process,0) -ne 258){throw 'Owned process is not running'}
                $state=[PscDumpState]::new()
                $state.Limit=$limit
                $state.Stream=[IO.MemoryStream]::new($limit)
                [IntPtr]$file=[IntPtr]::new(-1)
                [bool]$complete=$false
                try{
                    # Reserve the private output before attaching to the target.
                    $file=[PscDumpDiagnostics]::CreateOutput($output)
                    if($timeout -eq 0){[PscDumpCallback]::Capture($resource.Process,$resource.Id,$state,[IntPtr]::Zero)}
                    else{[PscDumpDebugWork]::WaitAndCapture($resource.Process,$resource.Id,$state,$timeout)}
                    $state.Stream.Position=0
                    $result=[PscDumpEvidence]::new()
                    $result.ProcessId=$resource.Id
                    $result.Bytes=$state.Stream.Length
                    $result.HasException=$state.HasException
                    $result.ExceptionThreadId=$state.ExceptionThreadId
                    $result.ExceptionCode=$state.ExceptionCode
                    $result.ExceptionAddress=$state.ExceptionAddress
                    $result.InstructionPointer=$state.InstructionPointer
                    $result.StackPointer=$state.StackPointer
                    $result.Sha256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($state.Stream))
                    [PscDumpDiagnostics]::WriteOutput($file,$state.Stream)
                    $complete=$true
                    $result.Path=$output
                    return $result
                }finally{
                    try{if($file -ne [IntPtr]::new(-1)){[PscDumpDiagnostics]::CloseOutput($file,$complete)}}
                    finally{$state.Stream.Dispose()}
                }
            }finally{[Threading.Monitor]::Exit($resource.Gate)}
        }finally{[HandleTable]::Close($table,$lease)}
    }
    static [PscDumpEvidence] CaptureOwned([HandleTable]$table,[uint64]$handle,[string]$path,[int]$limit){
        return [PscDumpDiagnostics]::CaptureCore($table,$handle,$path,$limit,0)
    }
    static [PscDumpEvidence] CaptureCrashOwned([HandleTable]$table,[uint64]$handle,[string]$path,[int]$limit,[int]$timeout){
        if($timeout -lt 100 -or $timeout -gt 60000){throw [ArgumentOutOfRangeException]::new('timeout')}
        return [PscDumpDiagnostics]::CaptureCore($table,$handle,$path,$limit,$timeout)
    }
}
