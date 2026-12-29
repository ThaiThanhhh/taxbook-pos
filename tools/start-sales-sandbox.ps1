param(
    [string]$FirebaseDefines,
    [switch]$BackendOnly,
    [string]$Device = 'emulator-5554',
    [switch]$ApiOnly
)

$ErrorActionPreference = 'Stop'
if ($ApiOnly -and ($BackendOnly -or $PSBoundParameters.ContainsKey('FirebaseDefines') -or
        $PSBoundParameters.ContainsKey('Device'))) {
    throw '-ApiOnly cannot be combined with -BackendOnly, -FirebaseDefines, or -Device.'
}
$repo = Split-Path -Parent $PSScriptRoot
$backend = Join-Path $repo 'backend'
$mobile = Join-Path $repo 'mobile'
if (!$BackendOnly -and !$ApiOnly) {
    if (!$FirebaseDefines) { throw 'Pass -FirebaseDefines or use -BackendOnly or -ApiOnly.' }
    $defines = (Resolve-Path -LiteralPath $FirebaseDefines).Path
}
$secretDirectory = 'D:\TaxBookSecrets'
$env:JWT_SECRET = [IO.File]::ReadAllText((Join-Path $secretDirectory 'taxbook-6a5-jwt-secret.txt')).Trim()
if ($env:JWT_SECRET -notmatch '^[0-9a-fA-F]{64}$') {
    throw 'Expected a 32-byte hex signing key in the local sandbox JWT file.'
}
$env:AUTH_PIN_PEPPER = [IO.File]::ReadAllText((Join-Path $secretDirectory 'taxbook-6a5-auth-pin-pepper.txt')).Trim()
$env:GOOGLE_APPLICATION_CREDENTIALS = Join-Path $secretDirectory 'firebase-admin.json'
$env:FIREBASE_PROJECT_ID = 'taxbook-pos-dev'
$firebaseAdmin = Get-Content -Raw -LiteralPath $env:GOOGLE_APPLICATION_CREDENTIALS | ConvertFrom-Json
if ($firebaseAdmin.project_id -ne $env:FIREBASE_PROJECT_ID) {
    throw 'The Firebase Admin file does not match the sandbox Firebase project.'
}
$container = 'taxbook-emulator-6a5'
$publishedPort = docker port $container '5432/tcp'
if ($LASTEXITCODE -ne 0 -or @($publishedPort).Count -ne 1 -or $publishedPort -ne '127.0.0.1:55434') {
    throw 'Expected the existing sandbox container on 127.0.0.1:55434.'
}
$containerEnvJson = docker inspect --format '{{json .Config.Env}}' $container
if ($LASTEXITCODE -ne 0) { throw 'Could not read existing sandbox configuration.' }
$containerEnv = @{}
foreach ($entry in ($containerEnvJson | ConvertFrom-Json)) {
    $name, $value = $entry -split '=', 2
    $containerEnv[$name] = $value
}
if ($containerEnv.POSTGRES_DB -ne 'taxbook_sales_test' -or !$containerEnv.POSTGRES_USER -or !$containerEnv.POSTGRES_PASSWORD) {
    throw 'The existing container does not match the expected sandbox database configuration.'
}
$dbUser = [Uri]::EscapeDataString($containerEnv.POSTGRES_USER)
$dbPassword = [Uri]::EscapeDataString($containerEnv.POSTGRES_PASSWORD)
$env:DATABASE_URL = "postgresql://${dbUser}:${dbPassword}@127.0.0.1:55434/taxbook_sales_test"
$database = [Uri]$env:DATABASE_URL
if ($database.Scheme -notin @('postgres', 'postgresql') -or
    $database.Host -ne '127.0.0.1' -or $database.Port -ne 55434 -or
    $database.AbsolutePath -ne '/taxbook_sales_test') {
    throw 'DATABASE_URL must target the existing loopback PostgreSQL sandbox on port 55434.'
}
if ($env:AUTH_PIN_PEPPER -notmatch '^[0-9a-fA-F]{64}$') {
    throw 'Load the existing sandbox AUTH_PIN_PEPPER before starting the authentication backend.'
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
    if (!$ApiOnly) {
        $worker = Start-Process $node 'dist/modules/invoice/invoice-worker.cli.js --watch' -WorkingDirectory $backend -PassThru -WindowStyle Hidden
    }
    $listening = $false
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        if ($api.HasExited) { throw 'Backend exited.' }
        if ($worker -and $worker.HasExited) { throw 'Invoice Worker exited.' }
        if (Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue |
            Where-Object OwningProcess -eq $api.Id) { $listening = $true; break }
        Start-Sleep -Seconds 1
    }
    if (!$listening) { throw 'Backend did not listen on port 3000.' }
    if ($ApiOnly) {
        Write-Host "Backend API ready (PID $($api.Id)); API-only mode."
        Wait-Process -InputObject $api
        throw 'Backend API exited.'
    }
    if ($BackendOnly) {
        Write-Host "Backend ready (PID $($api.Id)); Invoice Worker PID $($worker.Id)."
        while (!$api.HasExited -and !$worker.HasExited) { Start-Sleep -Seconds 1 }
        throw 'Backend or Invoice Worker exited.'
    }
    Set-Location $mobile
    flutter run -d $Device "--dart-define-from-file=$defines" `
        --dart-define=API_BASE_URL=http://10.0.2.2:3000/api/v1 `
        --dart-define=ENABLE_FAKE_AUTH=false `
        --dart-define=ENABLE_FAKE_SYNC=false `
        --dart-define=PAUSE_OFFLINE_REPLAY=true `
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
