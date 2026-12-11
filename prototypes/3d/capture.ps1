# Снимает окно запущенного прототипа (PrintWindow) в PNG.
param([Parameter(Mandatory=$true)][string]$Exe, [Parameter(Mandatory=$true)][string]$Out, [int]$WaitSec = 9, [string]$ExtraArgs = "", [switch]$Existing)
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class WinCap {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
$p = if ($Existing) { Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($Exe)) -ErrorAction Stop | Select-Object -First 1 } elseif ($ExtraArgs) { Start-Process -FilePath $Exe -ArgumentList $ExtraArgs -PassThru } else { Start-Process -FilePath $Exe -PassThru }
Start-Sleep -Seconds $WaitSec
$p.Refresh()
$h = $p.MainWindowHandle
if ($h -eq [IntPtr]::Zero) { Write-Output "NO_WINDOW pid=$($p.Id)"; Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; exit 2 }
$r = New-Object WinCap+RECT
[WinCap]::GetWindowRect($h, [ref]$r) | Out-Null
$w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
Write-Output "window ${w}x${ht} title=$($p.MainWindowTitle)"
$bmp = New-Object System.Drawing.Bitmap($w, $ht)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$dc = $g.GetHdc()
[WinCap]::PrintWindow($h, $dc, 2) | Out-Null
$g.ReleaseHdc($dc); $g.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "saved $Out"
if (-not $Existing) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
