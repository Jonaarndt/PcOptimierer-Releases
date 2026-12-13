# Richtet einen weiteren PC zum Weiterentwickeln des PC-Optimierers ein (z. B. den Büro-PC).
#
# Start ohne Ausführungsrichtlinie und ohne Download-Sperre – diese Zeile in PowerShell einfügen:
#   powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/Jonaarndt/PcOptimierer-Releases/main/setup-dev.ps1 | iex"
#
# Das Skript fragt vor jedem Schritt nach. Es installiert nur, was fehlt:
#   Git, GitHub CLI, .NET SDK, Inno Setup  (per winget)
# danach GitHub-Anmeldung, Projekt herunterladen (git clone), Windows Sandbox einschalten.
# Es löscht nichts. Der Quellcode bleibt im privaten Repo, kein OneDrive.

$ErrorActionPreference = 'Stop'
$Repo = 'Jonaarndt/PcOptimierer'
$GitMail = '368579260+Jonaarndt@users.noreply.github.com'

function Frage([string]$text) {
    $a = Read-Host "$text [J/n]"
    return ($a -eq '' -or $a -match '^[jJyY]')
}
function Schritt([string]$text) { Write-Host "`n== $text" -ForegroundColor Cyan }
function Pfad-Neu {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}
function Hat([string]$cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

Write-Host 'PC-Optimierer – Einrichtung für einen weiteren PC' -ForegroundColor Green

# ---------- 1. Programme ----------
Schritt '1/5 Programme prüfen'
if (-not (Hat winget)) {
    Write-Host 'winget fehlt. Bitte im Microsoft Store „App-Installer“ installieren und das Skript neu starten.' -ForegroundColor Red
    return
}
$isccDa = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
            "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ }
$sdkDa = $false
if (Hat dotnet) { $sdkDa = [bool](dotnet --list-sdks 2>$null | Where-Object { $_ -match '^(\d+)\.' -and [int]$Matches[1] -ge 8 }) }

$pakete = @(
    @{ Name = 'Git';         Id = 'Git.Git';                 Da = (Hat git) -or (Test-Path "$env:ProgramFiles\Git\cmd\git.exe") },
    @{ Name = 'GitHub CLI';  Id = 'GitHub.cli';              Da = (Hat gh) -or (Test-Path "$env:ProgramFiles\GitHub CLI\gh.exe") },
    @{ Name = '.NET 8 SDK';  Id = 'Microsoft.DotNet.SDK.8';  Da = $sdkDa },
    @{ Name = 'Inno Setup';  Id = 'JRSoftware.InnoSetup';    Da = [bool]$isccDa }
)
foreach ($p in $pakete) {
    if ($p.Da) { Write-Host "  ✓ $($p.Name) ist schon da"; continue }
    if (Frage "  $($p.Name) fehlt. Jetzt kostenlos installieren (winget $($p.Id))?") {
        winget install --id $p.Id -e --accept-package-agreements --accept-source-agreements
    } else { Write-Host "  – $($p.Name) übersprungen" -ForegroundColor Yellow }
}
Pfad-Neu
$git = if (Hat git) { 'git' } else { "$env:ProgramFiles\Git\cmd\git.exe" }
$gh  = if (Hat gh)  { 'gh' }  else { "$env:ProgramFiles\GitHub CLI\gh.exe" }

# ---------- 2. GitHub-Anmeldung ----------
Schritt '2/5 GitHub-Anmeldung'
& $gh auth status *> $null
if ($LASTEXITCODE -eq 0) { Write-Host '  ✓ Schon bei GitHub angemeldet' }
elseif (Frage '  Jetzt bei GitHub anmelden? (Es öffnet sich der Browser, dort den angezeigten Code eingeben.)') {
    & $gh auth login --hostname github.com --git-protocol https --web
}
& $gh auth setup-git *> $null

# ---------- 3. Projekt herunterladen ----------
Schritt '3/5 Projekt herunterladen'
$basis = if (Test-Path 'D:\') { 'D:\Claude Code' } else { 'C:\Claude Code' }
$ziel = Join-Path $basis 'PcOptimierer'
$eingabe = Read-Host "  Zielordner [$ziel]"
if ($eingabe) { $ziel = $eingabe }
if (Test-Path (Join-Path $ziel '.git')) {
    Write-Host '  Projekt ist schon da, hole den neuesten Stand (git pull) …'
    & $git -C $ziel pull --ff-only
} elseif (Frage "  Projekt nach $ziel herunterladen?") {
    New-Item -ItemType Directory -Force (Split-Path $ziel) | Out-Null
    & $git clone "https://github.com/$Repo.git" $ziel
}
if (Test-Path (Join-Path $ziel '.git')) {
    & $git -C $ziel config user.name 'Jonaarndt'
    & $git -C $ziel config user.email $GitMail
    Write-Host "  ✓ Projekt liegt in $ziel"
}

# ---------- 4. Windows Sandbox ----------
Schritt '4/5 Windows Sandbox (zum sicheren Testen)'
$edition = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
if ($edition -like 'Core*') {
    Write-Host "  Windows Home ($edition) hat keine Windows Sandbox. Testen geht dann nur an einem PC mit Windows Pro." -ForegroundColor Yellow
} elseif (Test-Path "$env:windir\System32\WindowsSandbox.exe") {
    Write-Host '  ✓ Windows Sandbox ist eingeschaltet'
} elseif (Frage '  Windows Sandbox ist aus. Jetzt einschalten? (Fragt nach Admin-Rechten, danach ist ein Neustart nötig.)') {
    $pr = Start-Process dism.exe -Verb RunAs -Wait -PassThru -ArgumentList '/online /enable-feature /featurename:Containers-DisposableClientVM /all /norestart'
    if ($pr.ExitCode -in 0, 3010) { Write-Host '  ✓ Eingeschaltet. Bitte den PC nach diesem Skript neu starten.' -ForegroundColor Green }
    else { Write-Host "  Einschalten hat nicht geklappt (Code $($pr.ExitCode)). Oft ist die Virtualisierung im BIOS aus." -ForegroundColor Red }
}

# ---------- 5. Claude ----------
Schritt '5/5 Claude Desktop-App'
Write-Host @"
  Damit Claude auf diesem PC arbeiten kann, einmal in der Claude Desktop-App:
    Einstellungen → Claude Code → „Let your phone and claude.ai start sessions here“ einschalten
    und den Ordner  $ziel  freigeben.
  Danach im Projekt-Chat schreiben: „Büro-PC eingerichtet“.
"@
Write-Host "`nFertig." -ForegroundColor Green
