# Build autoallow.dll from auto-allow.cs using csc.exe.
# Pre-requisite: refs\*.dll must exist. Run restore-refs.ps1 first if missing.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location $root
try {
  $csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  if (-not (Test-Path $csc)) { throw "csc.exe not found at $csc" }
  if (-not (Test-Path 'refs\UIAutomationClient.dll')) { throw "refs\*.dll missing — run restore-refs.ps1 first" }
  & $csc /nologo /target:library /utf8output `
    /reference:refs\UIAutomationClient.dll `
    /reference:refs\UIAutomationTypes.dll `
    /reference:refs\WindowsBase.dll `
    /out:autoallow.dll auto-allow.cs
  if ($LASTEXITCODE -ne 0) { throw "csc build failed (exit $LASTEXITCODE)" }
  Write-Host "built autoallow.dll"
} finally { Pop-Location }
