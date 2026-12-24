. "$PSScriptRoot/DEMO-ENV.ps1"
if (Test-DemoWebPort) {
    if (-not (Test-Path $ControlFile)) { throw 'Thiếu quyền điều khiển phiên Web đang chạy.' }
    $control = Read-SavedSecret $ControlFile
    Invoke-RestMethod -Method Post -Uri "$DemoOrigin/control/stop" -Headers @{ 'X-Demo-Control' = $control } -TimeoutSec 30 | Out-Null
}
if (Test-Path $ControlFile) { Remove-Item -LiteralPath $ControlFile }
Stop-DemoDatabase
