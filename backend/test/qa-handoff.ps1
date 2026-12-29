param(
    [Parameter(Mandatory = $true)][string]$PgBin,
    [int]$Port = 55492,
    [string]$Python = 'python',
    [switch]$SkipInstall
)

$ErrorActionPreference = 'Stop'

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command exited with code $LASTEXITCODE" }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$backend = Join-Path $root 'backend'
$bin = (Resolve-Path $PgBin).Path
$qa = Join-Path ([IO.Path]::GetTempPath()) ("taxbook-qa-" + [guid]::NewGuid().ToString('N'))
$data = Join-Path $qa 'pgdata'
$fixture = Join-Path $qa 'seed'
$seedSha = '9bc532c625203db13e8a6a4fc18e2751011bdaa4'
$expectedHashes = @{
    'sao_ke.csv' = '8454c6ddef24450b3eecf106bb09b576077875c5a3016ef2b03ce2f78ad2dae0'
    'giao_dich.csv' = 'dea6ee0e528cab52eb2c76e27b5b05404ceb99432004199b0ba9b8a0718b2f94'
}
$started = $false
$env:NODE_ENV = 'test'
$env:QA_PYTHON = $Python
$env:DATABASE_URL = "postgresql://dt13@127.0.0.1:$Port/taxbook_sales_test"
$env:TEST_DATABASE_URL = "postgresql://dt13@127.0.0.1:$Port/taxbook_ledger_test"
New-Item -ItemType Directory -Path $qa | Out-Null

Push-Location $root
try {
    Invoke-Checked 'git' @('worktree','add','--detach',$fixture,$seedSha)
    $generator = Join-Path $fixture 'tools/seed/sinh_du_lieu.py'
    Invoke-Checked $Python @($generator)
    $output = Join-Path $fixture 'tools/seed/out'
    foreach ($name in $expectedHashes.Keys) {
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $output $name)).Hash
        if ($hash -ne $expectedHashes[$name]) { throw "Unexpected SHA-256 for $name" }
        Write-Output "$name SHA-256 $($hash.ToLowerInvariant())"
    }

    Invoke-Checked (Join-Path $bin 'initdb.exe') @('-D',$data,'-U','dt13','--auth=trust','--encoding=UTF8','--no-locale')
    Invoke-Checked (Join-Path $bin 'pg_ctl.exe') @('-D',$data,'-l',(Join-Path $qa 'postgres.log'),'-o',"-h 127.0.0.1 -p $Port",'-w','start')
    $started = $true
    foreach ($db in 'taxbook_sales_test','taxbook_ledger_test') {
        Invoke-Checked (Join-Path $bin 'createdb.exe') @('-h','127.0.0.1','-p',"$Port",'-U','dt13',$db)
    }

    $migrations = Select-String -Path '.github/workflows/backend-sales.yml' -Pattern '^ +((?:migrations|src)/.+\.sql)$'
    if (!$migrations) { throw 'Sales CI migration plan not found' }
    Set-Location $backend
    foreach ($file in $migrations) {
        $sql = $file.Matches[0].Groups[1].Value
        Invoke-Checked (Join-Path $bin 'psql.exe') @($env:DATABASE_URL,'-v','ON_ERROR_STOP=1','-q','-f',$sql)
    }
    if (!$SkipInstall) { Invoke-Checked 'npm.cmd' @('ci','--no-fund') }
    Invoke-Checked 'npm.cmd' @('run','build')
    Invoke-Checked 'node' @('--test','test/sql/qa104-local.cjs')
    Invoke-Checked 'npm.cmd' @('run','test:unit','--','--runTestsByPath','src/modules/tax/ba-review.integration.spec.ts','src/modules/sync/sync-changes.integration.spec.ts')
    Invoke-Checked 'node' @('--test','dist/modules/tax/tax-engine-v2.test.js','dist/modules/reports/reports.postgres.test.js')
    Invoke-Checked 'node' @('--test','dist/rehearsal/migrations.test.js')

    $uatFailures = @()
    foreach ($variant in 'original','shift-one-day') {
        $arguments = @('dist/rehearsal/bank-qa-benchmark.js',$output)
        if ($variant -eq 'shift-one-day') { $arguments += '--shift-one-day' }
        $result = & node @arguments
        if ($LASTEXITCODE -ne 0) { throw "Benchmark $variant failed" }
        $report = Join-Path $qa "uat09-$variant.json"
        [IO.File]::WriteAllText($report, ($result -join "`n") + "`n")
        $result
        $metrics = ($result -join "`n") | ConvertFrom-Json
        if ($metrics.correct_over_all_rows -lt 0.8 -or $metrics.false_positive -ne 0 -or $metrics.auto_confirmed -ne 0) {
            $uatFailures += $variant
        }
    }
    if ($uatFailures) { throw "UAT-09 threshold not met for $($uatFailures -join ', ')" }
} finally {
    Pop-Location
    try {
        if ($started) { Invoke-Checked (Join-Path $bin 'pg_ctl.exe') @('-D',$data,'-m','fast','-w','stop') }
    } finally {
        Write-Output "QA output directory: $qa"
    }
}
