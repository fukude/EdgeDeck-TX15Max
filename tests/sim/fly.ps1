# Plays a telemetry CSV (default: flight_4s.csv) through a running EdgeTX
# simulator and snapshots the radio screen and /LOGS/EdgeDeck along the way.
#
#   powershell -File tests/sim/fly.ps1 -SimPid <pid> -Sd <sd folder> -Out <folder>
#
# Start from a fresh simulator.exe (Telemetry Simulator not yet opened in
# that process): the script opens it, picks the CRSF / ELRS provider
# and ticks Battery Monitoring, GPS and Flight Controller. Those are toggles,
# so a second run in the same process would untick them.
# Click positions are for Windows display scaling 100 % and Companion 2.12.6.
# The model needs its sensors discovered once (see docs/TESTING.md).
param(
  [Parameter(Mandatory = $true)][int]$SimPid,
  [Parameter(Mandatory = $true)][string]$Sd,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Csv = "",
  [int]$Seconds = 116
)
$tool = Join-Path $PSScriptRoot "simtool.ps1"
if (-not $Csv) { $Csv = Join-Path $PSScriptRoot "flight_4s.csv" }
$Csv = (Resolve-Path $Csv).Path
New-Item -ItemType Directory -Force $Out | Out-Null
function Sim([string]$win) { $env:SIMWIN = $win }

# 1. Telemetry Simulator and Debug Output, by their toolbar buttons (the F4 and
#    F6 shortcuts need the window to have the focus)
Sim "Radio Simulator"; & $tool click $SimPid 20 100 | Out-Null; Start-Sleep -Milliseconds 1200
& $tool click $SimPid 20 176 | Out-Null; Start-Sleep -Milliseconds 1200
Sim "Telemetry Simulator"
& $tool resize $SimPid 760 1400 | Out-Null; Start-Sleep -Milliseconds 500

# 2. CRSF / ELRS provider on the internal module, frames switched on
& $tool click $SimPid 282 132 | Out-Null; Start-Sleep -Milliseconds 700     # provider list
Sim "EdgeTX Simulator"; & $tool click $SimPid 50 30 | Out-Null               # "CRSF / ELRS"
Start-Sleep -Milliseconds 800
Sim "Telemetry Simulator"
foreach ($y in 559, 705, 1005) {                                              # battery, GPS, FC
  & $tool click $SimPid 87 $y | Out-Null; Start-Sleep -Milliseconds 300
}

# 3. Load the CSV through the file dialog
& $tool click $SimPid 257 46 | Out-Null; Start-Sleep -Milliseconds 1500       # Load
Sim "Log File"; & $tool filedlg $SimPid $Csv | Out-Null; Start-Sleep -Milliseconds 1500
Sim "Telemetry Simulator"; & $tool capture $SimPid "$Out\telemetry_loaded.png" | Out-Null

# 4. Play; GPS Sim moves the position at the logged ground speed
& $tool click $SimPid 187 733 | Out-Null; Start-Sleep -Milliseconds 200       # GPS Sim: Run
& $tool click $SimPid 643 36 | Out-Null                                       # replay: play
$t0 = Get-Date
"play at $($t0.ToString('HH:mm:ss.fff'))" | Out-File "$Out\run.log"

$plan = @(@(4, "a_off"), @(12, "b_plugged"), @(25, "c_armed"), @(45, "d_far"),
          @(56, "e_linklost"), @(62, "f_back"), @(82, "g_disarmed"),
          @(96, "h_unplugged"), @(112, "i_closed"))
foreach ($p in $plan) {
  if ($p[0] -ge $Seconds) { break }
  $wait = ($t0.AddSeconds($p[0]) - (Get-Date)).TotalMilliseconds
  if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
  Sim "Radio Simulator"; & $tool capture $SimPid "$Out\$($p[1]).png" | Out-Null
  $snap = "$Out\$($p[1])_logs"; New-Item -ItemType Directory -Force $snap | Out-Null
  Copy-Item "$Sd\LOGS\EdgeDeck\*" $snap -ErrorAction SilentlyContinue
  "{0,5:N1}s {1}" -f ((Get-Date) - $t0).TotalSeconds, $p[1] | Out-File -Append "$Out\run.log"
}

# 5. Stop before the replay loops back to its first row
$wait = ($t0.AddSeconds($Seconds) - (Get-Date)).TotalMilliseconds
if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
Sim "Telemetry Simulator"
& $tool click $SimPid 711 36 | Out-Null                                       # replay: stop
& $tool click $SimPid 187 733 | Out-Null                                      # GPS Sim: stop
Sim "Debug Output"; & $tool capture $SimPid "$Out\debug_output.png" | Out-Null
"{0,5:N1}s stopped" -f ((Get-Date) - $t0).TotalSeconds | Out-File -Append "$Out\run.log"
Get-Content "$Out\run.log"
