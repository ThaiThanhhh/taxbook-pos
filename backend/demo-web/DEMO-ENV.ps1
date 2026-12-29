$ErrorActionPreference = 'Stop'
$Backend = Split-Path $PSScriptRoot
$Runtime = Join-Path $env:LOCALAPPDATA 'TaxBookMentorDemo'
$Cluster = Join-Path $Runtime 'postgres'
$PgPort = if ($env:DEMO_PG_PORT) { [int]$env:DEMO_PG_PORT } else { 55439 }
if ($PgPort -lt 1024 -or $PgPort -gt 65535) { throw 'DEMO_PG_PORT phải nằm trong khoảng 1024–65535.' }
$WebPort = if ($env:DEMO_WEB_PORT) { [int]$env:DEMO_WEB_PORT } else { 4317 }
if ($WebPort -lt 1024 -or $WebPort -gt 65535) { throw 'DEMO_WEB_PORT phải nằm trong khoảng 1024–65535.' }
$DemoOrigin = "http://127.0.0.1:$WebPort"
$PasswordFile = Join-Path $Runtime 'postgres-password.dpapi'
$ControlFile = if ($WebPort -eq 4317) { Join-Path $Runtime 'control.dpapi' } else { Join-Path $Runtime "control-$WebPort.dpapi" }

function Find-PgBin {
    if ($env:DEMO_PG_BIN -and (Test-Path (Join-Path $env:DEMO_PG_BIN 'initdb.exe'))) { return $env:DEMO_PG_BIN }
    $local = Get-Command initdb.exe -ErrorAction SilentlyContinue
    if ($local) { return (Split-Path $local.Source) }
    $candidate = Get-ChildItem "$env:ProgramFiles/PostgreSQL" -Directory -ErrorAction SilentlyContinue |
        Sort-Object { [int]$_.Name } -Descending | Where-Object { Test-Path (Join-Path $_.FullName 'bin/initdb.exe') } | Select-Object -First 1
    if ($candidate) { return (Join-Path $candidate.FullName 'bin') }
    throw 'Cần PostgreSQL local với initdb/pg_ctl. Đặt DEMO_PG_BIN nếu PostgreSQL cài ở vị trí khác.'
}
function Invoke-Checked($Executable, $Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Executable thất bại (exit $LASTEXITCODE)." }
}
function Read-SavedSecret($Path) {
    $secure = Get-Content -LiteralPath $Path | ConvertTo-SecureString
    return [System.Net.NetworkCredential]::new('', $secure).Password
}
function Save-Secret($Value, $Path) {
    ConvertTo-SecureString $Value -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $Path
}
function Start-DemoDatabase {
    $script:PgBin = Find-PgBin
    New-Item -ItemType Directory -Path $Runtime -Force | Out-Null
    if (-not (Test-Path (Join-Path $Cluster 'PG_VERSION'))) {
        $clusterCredential = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
        $temp = New-TemporaryFile
        try {
            Set-Content -LiteralPath $temp.FullName -Value $clusterCredential -Encoding ascii
            Invoke-Checked (Join-Path $PgBin 'initdb.exe') @('-D', $Cluster, '-U', 'demo_owner', '--auth=scram-sha-256', '--encoding=UTF8', '--locale=C', "--pwfile=$($temp.FullName)")
            Save-Secret $clusterCredential $PasswordFile
        } finally { Remove-Item -LiteralPath $temp.FullName -Force }
    }
    $clusterCredential = Read-SavedSecret $PasswordFile
    $status = & (Join-Path $PgBin 'pg_ctl.exe') status -D $Cluster
    if ($LASTEXITCODE -ne 0) {
        Invoke-Checked (Join-Path $PgBin 'pg_ctl.exe') @('start','-D',$Cluster,'-l',(Join-Path $Runtime 'postgres.log'),'-o',"-h 127.0.0.1 -p $PgPort",'-w')
    }
    $env:PGPASSWORD = $clusterCredential
    try {
        $psql = Join-Path $PgBin 'psql.exe'
        $common = @('-X','-h','127.0.0.1','-p',"$PgPort",'-U','demo_owner','-d','postgres','-v','ON_ERROR_STOP=1')
        $serverData = & $psql @common -Atc 'SHOW data_directory'
        if ($LASTEXITCODE -ne 0 -or [IO.Path]::GetFullPath([string]$serverData) -ne [IO.Path]::GetFullPath($Cluster)) {
            throw 'Kết nối không trỏ tới cluster PostgreSQL riêng của demo.'
        }
        $exists = & $psql @common -Atc "SELECT datname FROM pg_database WHERE datname='taxbook_sales_test'"
        if ($LASTEXITCODE -ne 0) { throw 'Không kiểm tra được database demo.' }
        if ($exists -ne 'taxbook_sales_test') { Invoke-Checked $psql ($common + @('-c','CREATE DATABASE taxbook_sales_test')) }
    } finally { Remove-Item Env:PGPASSWORD }
    $env:TEST_DATABASE_URL = "postgresql://demo_owner:${clusterCredential}@127.0.0.1:${PgPort}/taxbook_sales_test"
}
function Stop-DemoDatabase {
    if (-not (Test-Path (Join-Path $Cluster 'PG_VERSION'))) { return }
    $bin = Find-PgBin
    & (Join-Path $bin 'pg_ctl.exe') status -D $Cluster | Out-Null
    if ($LASTEXITCODE -eq 0) { Invoke-Checked (Join-Path $bin 'pg_ctl.exe') @('stop','-D',$Cluster,'-m','fast','-w') }
}

function Test-DemoWebPort {
    try { $client = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $WebPort) }
    catch { return $false }
    $client.Dispose()
    return $true
}
