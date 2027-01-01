# Installation de Flick sous Windows 10 (2004+) ou 11, PC Intel ou AMD. Flick tourne dans WSL 2 (un Ubuntu fourni par Microsoft,
# intégré à Windows) : ce lanceur prépare WSL puis lance install.sh dedans. Une seule commande, à relancer après le redémarrage demandé.
#   powershell -ExecutionPolicy Bypass -File install.ps1 [-DryRun] [-Depot URL] [-SansClaude]
# Téléchargé seul (ligne à coller de la page d'installation) : il récupère install.sh à côté de lui, sur le dépôt public noeditclub/installer.
# Codes : 0 terminé, 1 échec, 2 action de l'élève requise (accepter la fenêtre d'administrateur, redémarrer, se connecter à GitHub).
param([switch]$DryRun, [string]$Depot = "", [switch]$SansClaude, [switch]$Aide)
if ($Aide -or ($args -contains "--help") -or ($args -contains "-h")) {
  Write-Host "Installation de Flick sous Windows (dans WSL, un Ubuntu intégré à Windows)."
  Write-Host ""
  Write-Host "  powershell -ExecutionPolicy Bypass -File install.ps1 [options]"
  Write-Host ""
  Write-Host "Options :"
  Write-Host "  -DryRun       montre ce qui serait fait, sans rien installer"
  Write-Host "  -SansClaude   n'installe pas Claude Code"
  Write-Host "  -Depot X      adresse du code de Flick (réservé à l'équipe)"
  Write-Host "  -Aide         affiche cette aide"
  exit 0
}
if ($args.Count -gt 0) { Write-Host "Option inconnue : $($args -join ' '). Essaie -Aide."; exit 1 }
$ErrorActionPreference = "Stop"
$Distro = "Ubuntu-24.04"
$Journal = Join-Path $env:USERPROFILE ".flick-installation.log"
function Dire($t) { Write-Host $t }
function Noter($t) { Add-Content -Path $Journal -Value ("{0} {1}" -f (Get-Date -Format s), $t) }
function Echec($t) { Dire $t; Dire "Le détail est dans le journal : $Journal"; exit 1 }
function ActionEleve($t) { Dire $t; exit 2 }
function Admin { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
# Sortie de wsl.exe en UTF-16 : on la remet en texte lisible. « Continue » le temps de l'appel : sous PowerShell 5.1, avec « Stop », la
# première ligne d'erreur d'une commande Linux (« id: no such user », attendu à la première installation) arrêterait tout le script.
function Wsl([string[]]$a) {
  $ErrorActionPreference = "Continue"
  $o = & wsl.exe @a 2>&1 | Out-String
  Noter "wsl $($a -join ' ') -> $LASTEXITCODE"
  return ($o -replace "`0", "")
}
Noter "=== install.ps1 $($args -join ' ')"

# ---- système
$build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber
if ($build -lt 19041) { Echec "Ce Windows est trop ancien (version $build). Flick demande Windows 10 version 2004 ou plus récent, ou Windows 11." }
if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { Echec "Ce PC a un processeur ARM : le moteur qui fabrique les vidéos ne tourne pas dessus. Choisis l'option « serveur loué » (voir la page d'installation)." }
$libre = [math]::Floor((Get-PSDrive C).Free / 1GB)
if ($libre -lt 30) { Echec "Il ne reste que $libre Go libres sur le disque C. Il en faut au moins 30 (installation et vidéos)." }

# ---- WSL 2 et Ubuntu
$liste = Wsl @("--list", "--quiet")
if ($liste -notmatch [regex]::Escape($Distro)) {
  if ($DryRun) { Dire "[à faire] wsl --install -d $Distro (administrateur, puis redémarrage)"; exit 0 }
  if (-not (Admin)) {
    Dire "Windows va demander l'autorisation d'installer le Linux intégré (WSL). Clique sur « Oui »."
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile -Command wsl.exe --install -d $Distro --no-launch"
    if ($p.ExitCode -ne 0) { Echec "L'installation de WSL n'a pas fonctionné. Vérifie que la virtualisation est activée dans le BIOS (voir la page d'installation)." }
  } else {
    & wsl.exe --install -d $Distro --no-launch | Out-Null
  }
  # Au premier passage sur un PC neuf, Windows active la virtualisation et demande un redémarrage SANS installer Ubuntu : il n'arrive
  # qu'au passage suivant, et là aucun redémarrage n'est nécessaire (code de WSL, WslClient.cpp, Install).
  $liste = Wsl @("--list", "--quiet")
  if ($liste -notmatch [regex]::Escape($Distro)) { ActionEleve "Windows a préparé le Linux intégré (WSL). Redémarre l'ordinateur, puis relance exactement la même commande." }
}
$st = Wsl @("--list", "--verbose")
if ($st -match "$([regex]::Escape($Distro))\s+\w+\s+1") { Wsl @("--set-version", $Distro, "2") | Out-Null }

# ---- utilisateur Linux et systemd (sans mot de passe à inventer : les étapes d'administrateur passent par « wsl -u root »)
$user = ($env:USERNAME.ToLower() -replace "[^a-z0-9_-]", "")
if (-not $user) { $user = "eleve" }
if ($DryRun) { Dire "[à faire] Utilisateur Linux $user, systemd, puis install.sh"; exit 0 }
# Virtualisation coupée ou composant manquant : Linux ne démarre pas. Sans ce contrôle, la suite échoue sans dire pourquoi.
$essai = Wsl @("-d", $Distro, "-u", "root", "--", "true")
if ($LASTEXITCODE -ne 0) {
  Noter $essai
  Dire $essai.Trim()
  Echec "Le Linux intégré à Windows ne démarre pas (message de Windows ci-dessus). Si tu n'as pas encore redémarré l'ordinateur, fais-le puis relance la même commande. Sinon, la virtualisation est sans doute coupée dans le BIOS (Intel VT-x ou AMD-V)."
}
$existe = Wsl @("-d", $Distro, "-u", "root", "--", "id", "-u", $user)
if ($LASTEXITCODE -ne 0) {
  Dire "Je prépare ton espace Linux…"
  Wsl @("-d", $Distro, "-u", "root", "--", "useradd", "-m", "-s", "/bin/bash", "-G", "sudo", $user) | Out-Null
}
$conf = "[boot]`nsystemd=true`n[user]`ndefault=$user`n"
$actuel = Wsl @("-d", $Distro, "-u", "root", "--", "cat", "/etc/wsl.conf")
if ($actuel -notmatch "default=$user" -or $actuel -notmatch "systemd=true") {
  $conf | & wsl.exe -d $Distro -u root -- sh -c "cat > /etc/wsl.conf"
  & wsl.exe --terminate $Distro | Out-Null
}

# ---- Flick dans WSL : install.sh (bibliothèques système passées en root par ce lanceur si besoin)
$src = "/tmp/flick-install.sh"
$local = if ($PSScriptRoot) { Join-Path $PSScriptRoot "install.sh" } else { "" }
if ($local -and (Test-Path $local)) { $lanceur = Get-Content -Raw $local }
else {
  try { $lanceur = Invoke-RestMethod -UseBasicParsing "https://raw.githubusercontent.com/noeditclub/installer/main/install.sh" }
  catch { Echec "Je n'arrive pas à télécharger la suite de l'installation. Vérifie la connexion internet, puis relance la même commande." }
}
# Les accents passent en UTF-8 vers WSL (PowerShell 5 envoie de l'ASCII par défaut).
$OutputEncoding = New-Object System.Text.UTF8Encoding $false
$lanceur | & wsl.exe -d $Distro -u $user -- sh -c "tr -d '\r' > $src"
$opts = @(); if ($Depot) { $opts += @("--depot", $Depot) }
for ($essai = 1; $essai -le 2; $essai++) {
  & wsl.exe -d $Distro -u $user --cd "~" -- env FLICK_ADMIN_PAR_LANCEUR=1 bash $src @opts
  $code = $LASTEXITCODE
  if ($code -ne 2) { break }
  # Code 2 : soit le mot de passe administrateur (on le fait en root, sans mot de passe), soit GitHub (l'élève le fait).
  $admin = Wsl @("-d", $Distro, "-u", $user, "--", "test", "-f", "/home/$user/.flick/admin.sh")
  if ($LASTEXITCODE -ne 0) { exit 2 }
  Dire "J'installe les bibliothèques du système…"
  & wsl.exe -d $Distro -u root -- sh "/home/$user/.flick/admin.sh"
  & wsl.exe -d $Distro -u root -- rm -f "/home/$user/.flick/admin.sh"
}
if ($code -ne 0) { exit $code }

# ---- Claude Code dans WSL (l'installeur officiel, sans droit d'administrateur)
if (-not $SansClaude) {
  & wsl.exe -d $Distro -u $user -- bash -lc "command -v claude >/dev/null || curl -fsSL https://claude.ai/install.sh | bash" | Out-Null
}
Dire ""
Dire "Flick est installé. Pour travailler : ouvre l'application « Ubuntu » (menu Démarrer), puis tape :  cd ~/Flick && claude"
exit 0
