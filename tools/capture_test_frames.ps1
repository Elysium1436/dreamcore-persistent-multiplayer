param(
    [Parameter(Mandatory=$true)][int]$ProcessId,
    [Parameter(Mandatory=$true)][string]$OutputDirectory,
    [ValidateRange(1, 20)][int]$Count = 6,
    [ValidateRange(50, 2000)][int]$IntervalMs = 250
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class DreamcoreFrameCapture {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
}
'@
$process = Get-Process -Id $ProcessId
if ($process.ProcessName -ne 'DreamcoreClient' -or $process.MainWindowHandle -eq [IntPtr]::Zero) {
    throw 'The requested process is not a DreamcoreClient window.'
}
$handle = $process.MainWindowHandle
$rect = New-Object DreamcoreFrameCapture+RECT
if (-not [DreamcoreFrameCapture]::GetWindowRect($handle, [ref]$rect)) { throw 'Cannot read window dimensions.' }
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
for ($index = 0; $index -lt $Count; $index++) {
    $path = Join-Path $OutputDirectory ('frame-{0:D2}.png' -f $index)
    $stream = [System.IO.File]::Open($path, [System.IO.FileMode]::CreateNew)
    try {
        $bitmap = [System.Drawing.Bitmap]::new($rect.Right-$rect.Left, $rect.Bottom-$rect.Top)
        $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
        try {
            $dc = $graphics.GetHdc()
            try { $ok = [DreamcoreFrameCapture]::PrintWindow($handle, $dc, 2) }
            finally { $graphics.ReleaseHdc($dc) }
            if (-not $ok) { throw 'Target window capture failed.' }
            $bitmap.Save($stream, [System.Drawing.Imaging.ImageFormat]::Png)
        } finally { $graphics.Dispose(); $bitmap.Dispose() }
    } finally { $stream.Dispose() }
    if ($index -lt $Count-1) { Start-Sleep -Milliseconds $IntervalMs }
}
Write-Output "Captured $Count frames from PID $ProcessId."
