# Starts the Web API and the Blazor Web App for local development.
#   API : http://localhost:5080   (OpenAPI doc at /openapi/v1.json)
#   Web : http://localhost:5090   (open this in a browser)
# The Blazor app reads ApiBaseUrl = http://localhost:5080 from its appsettings.json.

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

Write-Host "Starting API on http://localhost:5080 ..." -ForegroundColor Cyan
$api = Start-Process dotnet -ArgumentList 'run','--project','src/IncentiveEngine.Api','--urls','http://localhost:5080' -PassThru

Start-Sleep -Seconds 6
Write-Host "Starting Blazor Web on http://localhost:5090 ..." -ForegroundColor Cyan
$web = Start-Process dotnet -ArgumentList 'run','--project','src/IncentiveEngine.Web','--urls','http://localhost:5090' -PassThru

Write-Host ""
Write-Host "Open  http://localhost:5090  in your browser." -ForegroundColor Green
Write-Host "Stop with:  Stop-Process -Id $($api.Id),$($web.Id)" -ForegroundColor DarkGray
