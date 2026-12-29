# Apre "Apri MILANAC" come farebbe un doppio clic, aspetta la finestra, la misura e fotografa lo schermo.
# Con il browser chiuso, con il browser gia' aperto, da una cartella con lettere accentate, e con il solo Edge.
param([string]$Dove)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $Dove | Out-Null
try { Set-DisplayResolution -Width 1920 -Height 1080 -Force } catch { Write-Output "Schermo com'era: $_" }
Start-Sleep -Seconds 2
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public class Finestra { public string Titolo; public int Largo; public int Alto; }
public static class Finestre {
  delegate bool Giro(IntPtr h, IntPtr l);
  struct Riquadro { public int Sx, Su, Dx, Giu; }
  [DllImport("user32.dll")] static extern bool EnumWindows(Giro g, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out Riquadro r);
  public static Finestra Cerca(string testo) {
    Finestra trovata = null;
    EnumWindows((h, l) => {
      var s = new StringBuilder(300);
      GetWindowText(h, s, 300);
      if (!IsWindowVisible(h) || !s.ToString().Contains(testo)) return true;
      Riquadro r; GetWindowRect(h, out r);
      trovata = new Finestra { Titolo = s.ToString(), Largo = r.Dx - r.Sx, Alto = r.Giu - r.Su };
      return false;
    }, IntPtr.Zero);
    return trovata;
  }
}
'@

function Foto($nome) {
  $s = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $b = New-Object System.Drawing.Bitmap $s.Width, $s.Height
  [System.Drawing.Graphics]::FromImage($b).CopyFromScreen($s.Location, [System.Drawing.Point]::Empty, $s.Size)
  $b.Save("$Dove\$nome.png")
}
function Chiudi { Get-Process chrome, msedge -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 2 }
function DoppioClic($nome, $cartella) {
  Start-Process -FilePath (Join-Path $cartella 'Apri MILANAC.bat')
  $f = $null
  foreach ($i in 1..40) {
    Start-Sleep -Milliseconds 500
    $f = [Finestre]::Cerca('gestionale delle partite')
    if ($f) { break }
  }
  Start-Sleep -Seconds 4
  Foto $nome
  if (-not $f) { throw "$nome`: la finestra del gestionale non si e' aperta" }
  $f = [Finestre]::Cerca('gestionale delle partite')
  $schermo = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Width
  Write-Output "$nome`: $($f.Titolo), $($f.Largo) per $($f.Alto) su uno schermo largo $schermo"
  if ($f.Largo -lt 0.9 * $schermo) { throw "$nome`: la finestra e' stretta, le colonne ai lati non si vedono" }
}

Chiudi
DoppioClic '1-browser-chiuso' 'X:\'
Chiudi
Start-Process chrome -ArgumentList '--no-first-run', 'about:blank'
Start-Sleep -Seconds 5
DoppioClic '2-browser-aperto' 'X:\'
Chiudi
$accenti = "X:\Societ$([char]0xE0)"
New-Item -ItemType Directory -Force $accenti | Out-Null
Copy-Item 'X:\Apri MILANAC.bat' $accenti
Copy-Item 'X:\MILANAC' $accenti -Recurse
DoppioClic '3-cartella-con-accenti' $accenti
Chiudi
# Un PC senza Chrome: l'avvio lo cerca qui.
foreach ($k in 'HKLM:', 'HKCU:') {
  $c = "$k\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe"
  if (Test-Path $c) { Rename-Item $c 'chrome-via.exe' }
}
DoppioClic '4-solo-edge' 'X:\'
if (-not (Get-Process msedge -ErrorAction SilentlyContinue)) { throw 'non si e'' aperto Edge' }
Chiudi
DoppioClic '5-solo-edge-con-accenti' $accenti
Chiudi
