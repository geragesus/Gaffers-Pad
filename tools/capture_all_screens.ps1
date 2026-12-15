# Capture screenshots of EVERY tab of Gaffer's Spark into Desktop\GafferSpark-Screens
# and zip them to Desktop\GafferSpark-Screens.zip. No mouse, no focus steal:
# app runs via automation server on the second monitor (MoveWindow, no activate).
$ErrorActionPreference = 'Stop'
$exe = 'F:\GaffersPad-windows\build\windows\x64\runner\Release\gaffers_pad.exe'
$kitchen = 'F:\GaffersPad-windows\docs\examples\kitchen-example.gpd'
$desktop = [Environment]::GetFolderPath('Desktop')
$destDir = Join-Path $desktop 'GafferSpark-Screens'
# Снимаем в ASCII-temp (Dart не любит кириллические пути в JSON), потом копируем на рабочий стол.
$outDir = Join-Path $env:TEMP 'GafferSpark-Screens'
New-Item -ItemType Directory -Force $outDir | Out-Null
Get-ChildItem $outDir -Filter *.png -ErrorAction SilentlyContinue | Remove-Item -Force
$portFile = Join-Path $env:TEMP 'gafferspad_automation.json'
if (Test-Path $portFile) { Remove-Item $portFile }

$env:GAFFER_AUTOMATION = '1'
$proc = Start-Process -FilePath $exe -PassThru

try {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hgt, bool repaint);' -Name Win32Move2 -Namespace AutomationCapture
    $handle = [IntPtr]::Zero
    for ($i = 0; $i -lt 60 -and $handle -eq [IntPtr]::Zero; $i++) {
        Start-Sleep -Milliseconds 500
        $proc.Refresh()
        $handle = $proc.MainWindowHandle
    }
    if ($handle -ne [IntPtr]::Zero) {
        $screens = [System.Windows.Forms.Screen]::AllScreens
        if ($screens.Count -gt 1) {
            $t = $screens[1].WorkingArea
            $tx, $ty = $t.X, $t.Y
        } else {
            $p = $screens[0].WorkingArea
            $tx, $ty = $p.Right + 100, $p.Top
        }
        [AutomationCapture.Win32Move2]::MoveWindow($handle, $tx, $ty, 1400, 900, $true) | Out-Null
        Write-Host "window -> $tx,$ty (no-activate)"
    }

    $port = $null
    for ($i = 0; $i -lt 60 -and -not $port; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-Path $portFile) {
            try { $port = (Get-Content $portFile -Raw | ConvertFrom-Json).port } catch {}
        }
    }
    if (-not $port) { throw 'automation port file did not appear' }
    $base = "http://127.0.0.1:$port"

    function Call($name, $actionArgs) {
        $body = @{ name = $name; args = $actionArgs } | ConvertTo-Json -Depth 5
        Invoke-RestMethod -Method Post -Uri "$base/action" -ContentType 'application/json' -Body $body -TimeoutSec 300
    }

    Call 'openProject' @{ path = $kitchen } | Out-Null
    Call 'dismissOnboarding' @{} | Out-Null
    Start-Sleep -Seconds 2

    $sections = @('script', 'location', 'characters', 'mise', 'board', 'setups', 'light', 'export')
    $n = 0
    foreach ($sec in $sections) {
        $n++
        Call 'setSection' @{ section = $sec } | Out-Null
        if ($sec -in @('board', 'mise', 'light')) { Start-Sleep -Seconds 3 } else { Start-Sleep -Milliseconds 1500 }
        $name = '{0:D2}-{1}.png' -f $n, $sec
        $r = Call 'screenshot' @{ path = "$outDir\$name" }
        Write-Host "shot $name ok=$($r.ok) bytes=$($r.bytes) err=$($r.error)"
        if ($sec -eq 'board') {
            Call 'setViewMode' @{ mode = 'both' } | Out-Null
            $ready = $false
            for ($i = 0; $i -lt 60 -and -not $ready; $i++) {
                Start-Sleep -Milliseconds 500
                $st = Invoke-RestMethod -Uri "$base/status"
                $ready = $st.ready3dCapture -eq $true
            }
            Start-Sleep -Seconds 2
            $r2 = Call 'screenshot' @{ path = "$outDir\05b-board-3d.png" }
            Write-Host "shot 05b-board-3d.png ok=$($r2.ok) bytes=$($r2.bytes) err=$($r2.error)"
            Call 'setViewMode' @{ mode = 'plan' } | Out-Null
        }
    }
}
finally {
    if ($proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
    }
}

New-Item -ItemType Directory -Force $destDir | Out-Null
Copy-Item "$outDir\*" $destDir -Force
$zip = Join-Path $desktop 'GafferSpark-Screens.zip'
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path "$destDir\*" -DestinationPath $zip
Write-Host "folder: $destDir"
Write-Host "zip: $zip"
Get-ChildItem $destDir | Select-Object Name, Length
