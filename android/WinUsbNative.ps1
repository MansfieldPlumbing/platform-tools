#requires -Version 7.7
# File-backed native imports for the Windows ADB transport. Compile with PSC.
class UsbAdbNativeImports {
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_Initialize', SetLastError=$true)]
    static [int] WinUsb_Initialize([IntPtr] $handle, [IntPtr] $result) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_Free', SetLastError=$true)]
    static [int] WinUsb_Free([IntPtr] $handle) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_QueryInterfaceSettings', SetLastError=$true)]
    static [int] WinUsb_QueryInterfaceSettings([IntPtr] $handle, [byte] $alternate, [IntPtr] $settings) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_QueryPipe', SetLastError=$true)]
    static [int] WinUsb_QueryPipe([IntPtr] $handle, [byte] $alternate, [byte] $index, [IntPtr] $pipe) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_SetPipePolicy', SetLastError=$true)]
    static [int] WinUsb_SetPipePolicy([IntPtr] $handle, [byte] $pipe, [uint32] $policy, [uint32] $length, [IntPtr] $value) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_ReadPipe', SetLastError=$true)]
    static [int] WinUsb_ReadPipe([IntPtr] $handle, [byte] $pipe, [IntPtr] $buffer, [uint32] $length, [IntPtr] $read, [IntPtr] $overlapped) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_WritePipe', SetLastError=$true)]
    static [int] WinUsb_WritePipe([IntPtr] $handle, [byte] $pipe, [IntPtr] $buffer, [uint32] $length, [IntPtr] $written, [IntPtr] $overlapped) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_ResetPipe', SetLastError=$true)]
    static [int] WinUsb_ResetPipe([IntPtr] $handle, [byte] $pipe) { throw 'Native import requires lowering' }
    [System.Runtime.InteropServices.LibraryImport('winusb.dll', EntryPoint='WinUsb_AbortPipe', SetLastError=$true)]
    static [int] WinUsb_AbortPipe([IntPtr] $handle, [byte] $pipe) { throw 'Native import requires lowering' }
}
