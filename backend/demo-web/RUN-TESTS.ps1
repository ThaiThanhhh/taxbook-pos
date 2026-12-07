param([switch]$SkipInstall)
. "$PSScriptRoot/DEMO-ENV.ps1"
Start-DemoDatabase
Push-Location $Backend
try {
    if (-not $SkipInstall) { Invoke-Checked npm.cmd @('ci','--no-fund') }
    foreach ($task in @('build','lint','test','test:migrations','demo:ledger')) { Invoke-Checked npm.cmd @('run',$task) }
    Invoke-Checked npm.cmd @('audit','--omit=dev')
} finally {
    Pop-Location
    Remove-Item Env:TEST_DATABASE_URL -ErrorAction SilentlyContinue
}
