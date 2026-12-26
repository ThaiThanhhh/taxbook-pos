param([switch]$SkipInstall)
. "$PSScriptRoot/DEMO-ENV.ps1"

$previousDatabaseUrl = $env:DATABASE_URL
$previousTestUrl = $env:TEST_DATABASE_URL
$previousPgPassword = $env:PGPASSWORD
Start-DemoDatabase
$name = 'taxbook_test_' + [guid]::NewGuid().ToString('N')
$url = [UriBuilder]::new($env:TEST_DATABASE_URL)
$url.Path = "/$name"
$psql = Join-Path (Find-PgBin) 'psql.exe'
$common = @('-X','-h','127.0.0.1','-p',"$PgPort",'-U','demo_owner','-d','postgres','-v','ON_ERROR_STOP=1')
$created = $false
Push-Location $Backend
try {
    Set-Item Env:PGPASSWORD -Value (Read-SavedSecret $PasswordFile)
    Invoke-Checked $psql ($common + @('-c',"CREATE DATABASE $name TEMPLATE template0"))
    $created = $true
    $env:PGPASSWORD = $previousPgPassword
    $env:DATABASE_URL = $null
    $env:TEST_DATABASE_URL = $url.Uri.AbsoluteUri
    if (-not $SkipInstall) { Invoke-Checked npm.cmd @('ci','--no-fund') }
    foreach ($task in @('build','lint','test','test:migrations','demo:ledger')) { Invoke-Checked npm.cmd @('run',$task) }
    Invoke-Checked npm.cmd @('audit','--omit=dev')
} finally {
    try {
        if ($created) {
            Set-Item Env:PGPASSWORD -Value (Read-SavedSecret $PasswordFile)
            Invoke-Checked $psql ($common + @('-c',"DROP DATABASE $name WITH (FORCE)"))
        }
    } finally {
        Pop-Location
        $env:PGPASSWORD = $previousPgPassword
        $env:DATABASE_URL = $previousDatabaseUrl
        $env:TEST_DATABASE_URL = $previousTestUrl
    }
}
