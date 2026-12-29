# Apre "Apri MILANAC" come farebbe un doppio clic, aspetta la finestra e fotografa lo schermo.
param([string]$Dove)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Dove | Out-Null
Start-Process -FilePath 'X:\Apri MILANAC.bat'
$finestra = $null
foreach ($i in 1..40) {
  Start-Sleep -Milliseconds 500
  $finestra = Get-Process chrome, msedge -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like '*MILANAC*' } | Select-Object -First 1
  if ($finestra) { break }
}
Start-Sleep -Seconds 4
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$s = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$b = New-Object System.Drawing.Bitmap $s.Width, $s.Height
[System.Drawing.Graphics]::FromImage($b).CopyFromScreen($s.Location, [System.Drawing.Point]::Empty, $s.Size)
$b.Save("$Dove\schermo.png")
Get-CimInstance Win32_Process -Filter "Name='chrome.exe' OR Name='msedge.exe'" | Where-Object { $_.CommandLine -like '*--app=*' } | ForEach-Object { $_.CommandLine } | Set-Content "$Dove\comando.txt"
Get-Content "$Dove\comando.txt"
if (-not $finestra) { throw 'La finestra del gestionale non si e aperta' }
Write-Output "Finestra: $($finestra.MainWindowTitle) ($($finestra.ProcessName))"
$finestra | Stop-Process -Force
