# Restore refs\*.dll from local GAC (Windows .NET framework assemblies).
# Pulls UIAutomationClient / UIAutomationTypes / WindowsBase from
# C:\Windows\Microsoft.NET\assembly\GAC_MSIL\* so they can be referenced
# by csc.exe when recompiling autoallow.dll.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$refsDir = Join-Path $root 'refs'
if (-not (Test-Path $refsDir)) { New-Item -ItemType Directory -Path $refsDir -Force | Out-Null }
$gac = "$env:SystemRoot\Microsoft.NET\assembly\GAC_MSIL"
$needed = @('UIAutomationClient','UIAutomationTypes','WindowsBase')
foreach ($name in $needed) {
  $dll = Get-ChildItem "$gac\$name" -Recurse -Filter "$name.dll" -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $dll) { throw "$name.dll not found in GAC at $gac\$name" }
  $dest = Join-Path $refsDir "$name.dll"
  Copy-Item -LiteralPath $dll.FullName -Destination $dest -Force
  Write-Host "restored $name.dll ($($dll.Length) bytes)"
}
Write-Host "all refs restored to $refsDir"
