. "$PSScriptRoot/DEMO-ENV.ps1"
Invoke-RestMethod -Method Post -Uri "$DemoOrigin/action/reset" -Headers @{ Origin = $DemoOrigin } -ContentType application/json -Body '{}' | Select-Object -ExpandProperty result
