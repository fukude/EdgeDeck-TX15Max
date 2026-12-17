# Walks through EdgeDeck's screens in a running EdgeTX simulator and saves a
# capture of each: not full screen, FLY, BAT, LOG, a LOG detail and back,
# the LOG filter, GPS (tapped), FLY (tapped), and the Debug Output.
#
#   powershell -File tests/sim/tour.ps1 -SimPid <pid> -Out <folder>
#
# Start from a freshly started simulator.exe showing EdgeDeck in App mode
# (see docs/TESTING.md). Each capture is also cropped to the radio's
# 480 x 320 screen (<name>_lcd.png), which is what docs/screens/ holds.
# Positions are for Windows display scaling 100 % and Companion 2.12.6.
param(
  [Parameter(Mandatory = $true)][int]$SimPid,
  [Parameter(Mandatory = $true)][string]$Out
)
Add-Type -AssemblyName System.Drawing
$tool = Join-Path $PSScriptRoot "simtool.ps1"
New-Item -ItemType Directory -Force $Out | Out-Null

# The radio screen's top-left corner, in window client coordinates and in a capture
$LCD_X, $LCD_Y = 168, 420
$CAP_X, $CAP_Y = 176, 451

function Shot([string]$name) {
  $env:SIMWIN = "Radio Simulator"; & $tool capture $SimPid "$Out\$name.png" | Out-Null
  $img = [System.Drawing.Bitmap]::FromFile("$Out\$name.png")
  $lcd = $img.Clone((New-Object System.Drawing.Rectangle $CAP_X, $CAP_Y, 480, 320), $img.PixelFormat)
  $lcd.Save("$Out\${name}_lcd.png", [System.Drawing.Imaging.ImageFormat]::Png)
  $lcd.Dispose(); $img.Dispose()
}
# a tap on the radio screen, in screen coordinates (0..479, 0..319)
function Tap([int]$x, [int]$y) {
  $env:SIMWIN = "Radio Simulator"; & $tool click $SimPid ($x + $LCD_X) ($y + $LCD_Y) | Out-Null
  Start-Sleep -Milliseconds 900
}
# a click on one of the simulator's radio buttons, in client coordinates
function Key([int]$x, [int]$y) {
  $env:SIMWIN = "Radio Simulator"; & $tool click $SimPid $x $y | Out-Null
  Start-Sleep -Milliseconds 900
}
$PAGE_NEXT = 695, 562
$RTN = 118, 616
$ENTER = "695,634"

$env:SIMWIN = "Radio Simulator"
if (-not ((& $tool list $SimPid) -match "Debug Output")) {      # its toolbar button
  & $tool click $SimPid 20 176 | Out-Null; Start-Sleep -Milliseconds 800
}
Shot "01_view"
$env:SIMWIN = "Radio Simulator"; & $tool hold $SimPid $ENTER 1500 | Out-Null; Start-Sleep -Milliseconds 1000
Shot "02_fly"                                     # full screen
Key @PAGE_NEXT; Shot "03_bat"
Key @PAGE_NEXT; Start-Sleep -Milliseconds 500; Shot "04_log"
Tap 240 110; Shot "05_detail"                     # first row
Key @RTN; Shot "06_back"
Tap 414 66; Shot "07_thisquad"                    # filter button
Tap 420 296; Start-Sleep -Milliseconds 500; Shot "08_gps"
Tap 60 296; Shot "09_fly"
$env:SIMWIN = "Debug Output"; & $tool capture $SimPid "$Out\10_debug.png" | Out-Null

# A quiet widget should leave the simulator idle
$p = Get-Process -Id $SimPid; $c1 = $p.TotalProcessorTime.TotalSeconds
Start-Sleep -Seconds 2; $p.Refresh()
"simulator CPU over 2 s: {0:N2} s" -f ($p.TotalProcessorTime.TotalSeconds - $c1)
