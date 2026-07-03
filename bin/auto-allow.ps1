param(
  [int]$Seconds = 60,
  [switch]$Once,
  [switch]$Stay,
  [int]$PollMs = 400,
  [string]$Log = "$env:TEMP\opencode\auto-allow.log"
)
if (-not $Stay) { $Once = $true }
if (-not (Test-Path -LiteralPath (Split-Path $Log))) { New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null }
function L($m) { $line = "$(Get-Date -Format 'HH:mm:ss.fff') $m"; Add-Content -Path $Log -Value $line -Encoding UTF8; Write-Host $line }

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$dll = Join-Path $PSScriptRoot 'autoallow.dll'
if (-not (Test-Path -LiteralPath $dll)) {
  throw "autoallow.dll not found at $dll — run csc to compile it from auto-allow.cs"
}
Add-Type -Path $dll


L "Auto-Allow watcher started (Once=$Once Stay=$Stay Seconds=$Seconds PollMs=$PollMs)"
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$tried = @{}
while ($sw.Elapsed.TotalSeconds -lt $Seconds) {
  Start-Sleep -Milliseconds $PollMs
  try {
    $hwnds = [AutoAllow]::GetPopupHwnds()
    L "poll: found $($hwnds.Count) popup hwnds"
    foreach ($h64 in $hwnds) {
      $key = [int64]$h64
      if ($tried.ContainsKey($key)) { continue }
      $ret = [AutoAllow]::FindAndClickAllow($key)
      L "  hwnd=$key ret=$ret"
      if ($ret -eq 1) {
        L "CLICKED Allow on HWND=$key (window disappeared)"
        if ($Once) { L "Once mode — exiting"; return }
        Start-Sleep -Milliseconds 1500
        $tried[$key] = $true
      } elseif ($ret -eq 2) {
        L "clicked but HWND=$key still visible — physical click did not close dialog"
      } elseif ($ret -eq -200) {
        L "HWND=$key not match (no 'Web' in text)"
      } elseif ($ret -eq -201) {
        L "HWND=$key not match (no 'allow' btn)"
      } elseif ($ret -eq -202) {
        L "HWND=$key not match (no 'cancel' btn)"
      } elseif ($ret -eq -1) {
        L "HWND=$key matched but Invoke failed"
      }
    }
  } catch {
    L "ERROR: $($_.Exception.Message)"
  }
}
L "Timeout $Seconds (s) reached"
