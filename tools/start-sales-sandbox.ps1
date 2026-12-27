param(
    [Parameter(Mandatory)]
    [string]$FirebaseDefines,
    [string]$Device = 'emulator-5554'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$backend = Join-Path $repo 'backend'
$mobile = Join-Path $repo 'mobile'
$defines = (Resolve-Path -LiteralPath $FirebaseDefines).Path
$database = [Uri]$env:DATABASE_URL
if ($database.Scheme -notin @('postgres', 'postgresql') -or
    $database.Host -ne '127.0.0.1' -or $database.Port -ne 55434 -or
    $database.AbsolutePath -ne '/taxbook_sales_test') {
    throw 'DATABASE_URL must target the existing loopback PostgreSQL sandbox on port 55434.'
}
if (!$env:FIREBASE_PROJECT_ID -or !$env:JWT_SECRET -or !$env:GOOGLE_APPLICATION_CREDENTIALS) {
    throw 'Load the existing sandbox FIREBASE_PROJECT_ID, JWT_SECRET and GOOGLE_APPLICATION_CREDENTIALS first.'
}
if (!(Test-Path -LiteralPath $env:GOOGLE_APPLICATION_CREDENTIALS -PathType Leaf) -or
    $env:FIREBASE_AUTH_EMULATOR_HOST) {
    throw 'Use the existing Firebase Admin credential file without Firebase Auth Emulator.'
}
if (Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue) {
    throw 'Port 3000 is occupied. Stop the existing sandbox launcher before restarting.'
}

docker start taxbook-emulator-6a5
if ($LASTEXITCODE -ne 0) { throw 'Could not start the existing PostgreSQL container.' }
$ready = $false
for ($attempt = 0; $attempt -lt 20; $attempt++) {
    docker exec taxbook-emulator-6a5 pg_isready -q -d taxbook_sales_test
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
    Start-Sleep -Seconds 1
}
if (!$ready) { throw 'PostgreSQL sandbox did not become ready.' }

$env:NODE_ENV = 'development'
$env:HOST = '127.0.0.1'
$env:PORT = '3000'
$env:INVOICE_MOCK_MODE = 'SUCCESS'
$env:REPORTS_MODE = 'DEMO'
$env:SALES_POSTING_V2 = 'false'
$env:SALES_REFUND_SANDBOX = 'true'
$env:SALES_REFUND_MOCK_PAYOUT = 'CONFIRMED'
$api = $null
$worker = $null
Push-Location $backend
try {
    npm.cmd run build
    if ($LASTEXITCODE -ne 0) { throw 'Backend build failed.' }
    $node = (Get-Command node.exe).Source
    $api = Start-Process $node 'dist/main.js' -WorkingDirectory $backend -PassThru -WindowStyle Hidden
    $worker = Start-Process $node 'dist/modules/invoice/invoice-worker.cli.js --watch' -WorkingDirectory $backend -PassThru -WindowStyle Hidden
    $listening = $false
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        if ($api.HasExited -or $worker.HasExited) { throw 'Backend or Invoice worker exited.' }
        if (Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue |
            Where-Object OwningProcess -eq $api.Id) { $listening = $true; break }
        Start-Sleep -Seconds 1
    }
    if (!$listening) { throw 'Backend did not listen on port 3000.' }
    Set-Location $mobile
    flutter run -d $Device "--dart-define-from-file=$defines" `
        --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1 `
        --dart-define=ENABLE_FAKE_AUTH=false `
        --dart-define=ENABLE_FAKE_SYNC=false `
        --dart-define=ENABLE_BACKEND_CATALOG_READ=true `
        --dart-define=ENABLE_BACKEND_CATALOG_WRITE=true `
        --dart-define=ENABLE_BACKEND_SALES_SYNC=true
    if ($LASTEXITCODE -ne 0) { throw 'Flutter could not start the sandbox app.' }
} finally {
    foreach ($process in @($worker, $api)) {
        if ($process -and !$process.HasExited) { Stop-Process -InputObject $process }
    }
    Pop-Location
}
