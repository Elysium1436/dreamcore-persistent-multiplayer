param(
    [Parameter(Mandatory=$true)][int]$ProcessId,
    [ValidateRange(100, 5000)][int]$DurationMs = 1200,
    [switch]$Sprint,
    [int]$CaptureProcessId = 0,
    [string]$CapturePath = ''
)

# Target only the named test client's window. Do not change focus or inject
# system-wide keyboard input. Always release the keys even if capture fails.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class DreamcoreTestWindow {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr key, IntPtr detail);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
}
'@

function Get-TestWindow([int]$Id) {
    $p = Get-Process -Id $Id
    if ($p.ProcessName -ne 'DreamcoreClient' -or $p.MainWindowHandle -eq [IntPtr]::Zero) {
        throw "PID $Id is not a DreamcoreClient window."
    }
    return $p.MainWindowHandle
}

function Send-TestKey([IntPtr]$Handle, [int]$Key, [int]$Scan, [bool]$Down) {
    $message = if ($Down) { 0x100 } else { 0x101 }
    $detail = 1 -bor ($Scan -shl 16)
    if (-not $Down) { $detail = $detail -bor [int]::MinValue -bor 0x40000000 }
    if (-not [DreamcoreTestWindow]::PostMessage($Handle, $message, [IntPtr]$Key, [IntPtr]$detail)) {
        throw "Could not post a key to the test window."
    }
}

function Save-TestWindow([IntPtr]$Handle, [string]$Path) {
    $rect = New-Object DreamcoreTestWindow+RECT
    if (-not [DreamcoreTestWindow]::GetWindowRect($Handle, [ref]$rect)) { throw 'Could not read capture window size.' }
    $bitmap = [System.Drawing.Bitmap]::new($rect.Right - $rect.Left, $rect.Bottom - $rect.Top)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $dc = $graphics.GetHdc()
        try { $ok = [DreamcoreTestWindow]::PrintWindow($Handle, $dc, 2) }
        finally { $graphics.ReleaseHdc($dc) }
        if (-not $ok) { throw 'Target window capture failed.' }
        $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
}

$target = Get-TestWindow $ProcessId
$capture = if ($CaptureProcessId -ne 0 -and $CapturePath) { Get-TestWindow $CaptureProcessId } else { [IntPtr]::Zero }
try {
    if ($Sprint) { Send-TestKey $target 0xA0 0x2A $true; Start-Sleep -Milliseconds 200 }
    Send-TestKey $target 0x57 0x11 $true
    if ($capture -ne [IntPtr]::Zero) {
        Start-Sleep -Milliseconds ([int]($DurationMs / 2))
        Save-TestWindow $capture $CapturePath
        Start-Sleep -Milliseconds ([int]($DurationMs / 2))
    } else { Start-Sleep -Milliseconds $DurationMs }
} finally {
    Send-TestKey $target 0x57 0x11 $false
    if ($Sprint) { Send-TestKey $target 0xA0 0x2A $false }
}
