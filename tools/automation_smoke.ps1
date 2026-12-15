# Smoke-тест Gaffer's Pad без мыши и без захвата фокуса:
# приложение стартует с GAFFER_AUTOMATION=1, окно уезжает на второй монитор
# (MoveWindow не активирует окно), управление — HTTP к AutomationServer,
# скриншоты (RepaintBoundary) и PDF — в %TEMP%\gaffer-smoke.
# Запускать после: flutter build windows --release
# -LiveAi: живой ИИ через OpenRouter (meta/muse-ember-1.1:free); ключ читается
# из ~/.local/share/kilo/auth.json (openrouter.key) только в env процесса.
param([switch]$LiveAi)

$ErrorActionPreference = 'Stop'
$exe = 'F:\GaffersPad-windows\build\windows\x64\runner\Release\gaffers_pad.exe'
$kitchen = 'F:\GaffersPad-windows\docs\examples\kitchen-example.gpd'
$sampleTxt = 'F:\GaffersPad-windows\test\fixtures\script-sample.txt'
$outDir = Join-Path $env:TEMP 'gaffer-smoke'
New-Item -ItemType Directory -Force $outDir | Out-Null
$portFile = Join-Path $env:TEMP 'gafferspad_automation.json'
if (Test-Path $portFile) { Remove-Item $portFile }

$env:GAFFER_AUTOMATION = '1'
if ($LiveAi) {
    $auth = Get-Content (Join-Path $env:USERPROFILE '.local\share\kilo\auth.json') -Raw | ConvertFrom-Json
    $env:GP_LLM_API_KEY = $auth.openrouter.key
    $env:GP_LLM_BASE_URL = 'https://openrouter.ai/api/v1'
    $env:GP_LLM_MODEL = 'meta/muse-ember-1.1:free'
    Write-Host 'LiveAi: OpenRouter Muse Spark 1.1 (key from kilo auth.json, env only)'
}
$proc = Start-Process -FilePath $exe -PassThru
$failures = 0

function Check($name, $ok, $extra = '') {
    if ($ok) { Write-Host "PASS $name $extra" }
    else { Write-Host "FAIL $name $extra"; $script:failures++ }
}

try {
    # --- Окно на второй монитор (или за край главного), без активации ---
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hgt, bool repaint);' -Name Win32Move -Namespace AutomationSmoke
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
        [AutomationSmoke.Win32Move]::MoveWindow($handle, $tx, $ty, 1400, 900, $true) | Out-Null
        Write-Host "window -> $tx,$ty (no-activate)"
    } else {
        Write-Host 'WARN: window not found in 30s, continuing without positioning'
    }

    # --- Ждём порт автоматизации ---
    $port = $null
    for ($i = 0; $i -lt 60 -and -not $port; $i++) {
        Start-Sleep -Milliseconds 500
        if (Test-Path $portFile) {
            try { $port = (Get-Content $portFile -Raw | ConvertFrom-Json).port } catch {}
        }
    }
    if (-not $port) { throw 'automation port file did not appear' }
    $base = "http://127.0.0.1:$port"
    Write-Host "automation server: $base (pid $($proc.Id))"

    function Call($name, $actionArgs) {
        $body = @{ name = $name; args = $actionArgs } | ConvertTo-Json -Depth 5
        Invoke-RestMethod -Method Post -Uri "$base/action" -ContentType 'application/json' -Body $body -TimeoutSec 600
    }

    $status = Invoke-RestMethod -Uri "$base/status"
    Check 'status' ($status.ok -eq $true) "section=$($status.section)"

    Start-Sleep -Seconds 3
    $opened = Call 'openProject' @{ path = $kitchen }
    Check 'openProject kitchen' ($opened.ok -eq $true -and $opened.shotsTotal -eq 3) "shots=$($opened.shotsTotal) error=$($opened.error)"

    Call 'setSection' @{ section = 'board' } | Out-Null
    Start-Sleep -Milliseconds 1500
    $shot1 = Call 'screenshot' @{ path = "$outDir\board.png" }
    Check 'screenshot board' ((Test-Path "$outDir\board.png") -and (Get-Item "$outDir\board.png").Length -gt 10000) "$($shot1.bytes) bytes error=$($shot1.error)"

    # Живой захват кадра из 3D (аниматик-цепочка): режим «Оба» -> готовность -> captureFrame
    Call 'setViewMode' @{ mode = 'both' } | Out-Null
    $ready3d = $false
    for ($i = 0; $i -lt 80 -and -not $ready3d; $i++) {
        Start-Sleep -Milliseconds 500
        $st = Invoke-RestMethod -Uri "$base/status"
        $ready3d = $st.ready3dCapture -eq $true
    }
    Check '3d capture ready' $ready3d
    Start-Sleep -Seconds 3
    Call 'screenshot' @{ path = "$outDir\board3d.png" } | Out-Null
    if ($ready3d) {
        $frame = Call 'captureFrame' @{ shotId = $opened.currentShotId; time = 0.0; width = 320; height = 180; path = "$outDir\frame3d.png" }
        Check 'captureFrame 3d' ((Test-Path "$outDir\frame3d.png") -and (Get-Item "$outDir\frame3d.png").Length -gt 5000) "$($frame.bytes) bytes error=$($frame.error)"
    }

    # GLB каталога в чистой сцене кухни (до импорта: захват со штатной камерой кадра)
    $placed = Call 'placeCatalog' @{ stem = '03_fresnel'; x = 2.56; y = 2.86 }
    Check 'placeCatalog fresnel' ($placed.ok -eq $true -and $placed.placed -eq '03_fresnel') "error=$($placed.error)"
    Start-Sleep -Seconds 6
    $frame2 = Call 'captureFrame' @{ shotId = $opened.currentShotId; time = 1.0; width = 640; height = 360; path = "$outDir\catalog3d.png" }
    Check 'captureFrame catalog GLB' ((Test-Path "$outDir\catalog3d.png") -and (Get-Item "$outDir\catalog3d.png").Length -gt 5000) "$($frame2.bytes) bytes error=$($frame2.error)"

    Call 'setSection' @{ section = 'script' } | Out-Null
    $imported = Call 'importScript' @{ path = $sampleTxt }
    Check 'importScript txt' ($imported.ok -eq $true -and $imported.scenesImported -eq 2) "scenes=$($imported.scenesImported) error=$($imported.error)"

    $assembled = Call 'assembleCurrent' @{}
    Check 'assembleCurrent' ($assembled.ok -eq $true -and $assembled.newShots -ge 1) "newShots=$($assembled.newShots) error=$($assembled.error)"

    # Ферма руками через автоматизацию: башни+балки+клампы на плане
    Call 'setViewMode' @{ mode = 'plan' } | Out-Null
    $truss = Call 'buildTruss' @{ x = 0.5; y = -1.2; height = 3.0; length = 6.0 }
    Check 'buildTruss' ($truss.ok -eq $true -and $truss.towers -eq 4) "towers=$($truss.towers) stands=$($truss.stands) furniture=$($truss.furniture) error=$($truss.error)"
    Call 'setSection' @{ section = 'board' } | Out-Null
    Start-Sleep -Milliseconds 1200
    Call 'screenshot' @{ path = "$outDir\truss-plan.png" } | Out-Null
    Check 'screenshot truss plan' ((Test-Path "$outDir\truss-plan.png") -and (Get-Item "$outDir\truss-plan.png").Length -gt 10000)

    $kitsp = Call 'importScript' @{ path = 'F:\GaffersPad-windows\test\fixtures\script-sample.kitsp' }
    Check 'importScript kitsp' ($kitsp.ok -eq $true -and $kitsp.scenesImported -eq 2) "scenes=$($kitsp.scenesImported) error=$($kitsp.error)"

    $pdf = Call 'exportDirectorPdf' @{ path = "$outDir\director-smoke.pdf" }
    Check 'exportDirectorPdf' ((Test-Path "$outDir\director-smoke.pdf") -and (Get-Item "$outDir\director-smoke.pdf").Length -gt 5000) "$($pdf.bytes) bytes, rows=$($pdf.rows) error=$($pdf.error)"

    Call 'setSection' @{ section = 'export' } | Out-Null
    Start-Sleep -Milliseconds 800
    Call 'screenshot' @{ path = "$outDir\export.png" } | Out-Null
    Check 'screenshot export' ((Test-Path "$outDir\export.png") -and (Get-Item "$outDir\export.png").Length -gt 10000)

    if ($LiveAi) {
        # Аниматик агентом: нужен живой 3D-захват (раздел Раскадровка, вид Оба)
        Call 'setSection' @{ section = 'board' } | Out-Null
        Call 'setViewMode' @{ mode = 'both' } | Out-Null
        $readyAi = $false
        for ($i = 0; $i -lt 80 -and -not $readyAi; $i++) {
            Start-Sleep -Milliseconds 500
            $stAi = Invoke-RestMethod -Uri "$base/status"
            $readyAi = $stAi.ready3dCapture -eq $true
        }
        Start-Sleep -Seconds 2
        $ai0 = Call 'aiChat' @{ text = "Export animatic of the current shot to $outDir\ai-animatic.mp4 using export_animatic."; allowMutating = $true }
        $animFile = Test-Path "$outDir\ai-animatic.mp4"
        $animFrames = Test-Path "$outDir\ai-animatic_frames"
        Check 'aiChat animatic export live' ($ai0.ok -eq $true -and ($animFile -or $animFrames)) "reply=$($ai0.reply) error=$($ai0.error)"

        $ai1 = Call 'aiChat' @{ text = 'Give a short project summary by calling get_project_summary.'; allowMutating = $false }
        Check 'aiChat summary live' ($ai1.ok -eq $true -and $ai1.reply.Length -gt 10) "reply=$($ai1.reply) error=$($ai1.error)"
        $ai2 = Call 'aiChat' @{ text = 'Build the prompt for the current shot with build_shot_prompt and show it fully.'; allowMutating = $false }
        Check 'aiChat prompt live' ($ai2.ok -eq $true -and $ai2.reply.Length -gt 10) "reply=$($ai2.reply) error=$($ai2.error)"
        $ai3 = Call 'aiChat' @{ text = 'Build a 6m truss at (0.5,-1.2), height 3m, using build_truss.'; allowMutating = $true }
        Check 'aiChat truss live' ($ai3.ok -eq $true -and $ai3.reply.Length -gt 10) "reply=$($ai3.reply) error=$($ai3.error)"
    }

    $final = Invoke-RestMethod -Uri "$base/status"
    Write-Host "final: scenes=$($final.scenes) shotsTotal=$($final.shotsTotal) fixtures=$($final.fixtures) cards=$($final.characterCards)"
    Write-Host "artifacts: $outDir"
}
finally {
    if ($proc -and -not $proc.HasExited) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        Write-Host "process $( $proc.Id ) stopped"
    }
}
Write-Host "FAILURES: $failures"
exit $failures
