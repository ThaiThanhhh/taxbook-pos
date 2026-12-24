param([switch]$NoBrowser, [switch]$SkipInstall)
. "$PSScriptRoot/DEMO-ENV.ps1"
if ([int]((node -p 'process.versions.node').Split('.')[0]) -lt 22) { throw 'Cần Node.js 22 trở lên.' }
function Open-DemoPage {
    if ($NoBrowser) { return }
    $chrome = Join-Path $env:ProgramFiles 'Google/Chrome/Application/chrome.exe'
    if (Test-Path -LiteralPath $chrome) { Start-Process -FilePath $chrome -ArgumentList $DemoOrigin }
    else { Start-Process $DemoOrigin }
}
if (Test-DemoWebPort) {
    if (-not (Test-Path -LiteralPath $ControlFile)) { throw 'Cổng Web Demo đang được sử dụng bởi dịch vụ khác.' }
    $current = Invoke-RestMethod -Uri "$DemoOrigin/state" -TimeoutSec 5
    if ($null -eq $current.totals.entry_count) { throw 'Cổng Web Demo không phản hồi đúng định dạng.' }
    Write-Host $DemoOrigin
    Open-DemoPage
    return
}
Start-DemoDatabase
Push-Location $Backend
try {
    if (-not $SkipInstall) { Invoke-Checked npm.cmd @('ci','--no-fund') }
    Invoke-Checked npm.cmd @('run','build')
    $env:DEMO_PORT = "$WebPort"
    $env:DEMO_CONTROL = [guid]::NewGuid().ToString('N')
    $node = (Get-Command node.exe).Source
    $log = Join-Path $Runtime 'web.log'
    $failedLog = Join-Path $Runtime 'web-error.log'
    $process = Start-Process -FilePath $node -ArgumentList 'demo-web/server.cjs' -WorkingDirectory $Backend -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError $failedLog -PassThru
    for ($attempt = 0; $attempt -lt 120; $attempt++) {
        $process.Refresh()
        if ($process.HasExited) { throw "Web Demo đã dừng. Xem $failedLog." }
        if ((Get-Content -LiteralPath $log -ErrorAction SilentlyContinue) -contains "READY $DemoOrigin") { break }
        Start-Sleep -Milliseconds 250
    }
    if ($attempt -eq 120) {
        if (-not $process.HasExited) { Stop-Process -InputObject $process }
        throw "Web Demo chưa sẵn sàng. Xem $failedLog."
    }
    Save-Secret $env:DEMO_CONTROL $ControlFile
    Write-Host $DemoOrigin
    Open-DemoPage
} finally {
    Pop-Location
    Remove-Item Env:DEMO_CONTROL,Env:TEST_DATABASE_URL -ErrorAction SilentlyContinue
}
