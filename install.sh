#!/usr/bin/env bash
# Installation de Flick sur Mac (macOS 15+) et Linux (Ubuntu 22.04+, WSL 2 compris). Une seule commande, idempotente.
#   bash install.sh [--dry-run] [--dossier DIR] [--depot URL|CHEMIN] [--serveur] [--sans-service]
# Ce lanceur installe le minimum (Node 22, git, et gh si le code doit être téléchargé), récupère le code, puis passe la main à
# outils/installer/installer.mjs (logique commune à tous les systèmes). Rien d'administrateur sauf git et les bibliothèques de Chrome
# sous Linux : tout le reste va dans ~/.flick/outils.
# Codes : 0 terminé (des clés peuvent rester à coller), 1 échec, 2 action de l'élève requise (fenêtre Apple, mot de passe, connexion GitHub).
set -euo pipefail

DRY=0; DOSSIER=""; DEPOT="${FLICK_DEPOT:-https://github.com/noeditclub/flick.git}"; ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1; ARGS+=("$1") ;;
    --dossier) DOSSIER="$2"; shift ;;
    --depot) DEPOT="$2"; shift ;;
    --serveur|--sans-service) ARGS+=("$1") ;;
    --help|-h)
      cat <<'AIDE'
Installation de Flick (Mac, Linux, Windows via WSL).

  bash install.sh [options]

Options :
  --dry-run        montre ce qui serait fait, sans rien installer
  --dossier DIR    dossier où mettre Flick (par défaut ~/Flick)
  --depot X        adresse ou chemin du code de Flick (réservé à l'équipe)
  --sans-service   n'installe pas le démarrage automatique de Retours
  --serveur        installation sur un serveur loué
  --help           affiche cette aide
AIDE
      exit 0 ;;
    *) echo "Option inconnue : $1 (essaie --help)" >&2; exit 1 ;;
  esac
  shift
done

OUTILS="$HOME/.flick/outils"
mkdir -p "$HOME/.flick"
LOG="$HOME/.flick/installation.log"
export PATH="$OUTILS/node/bin:$OUTILS/bin:$PATH"
say() { printf '%s\n' "$*"; }
fail() { say "$1"; say "Le détail est dans le journal : $LOG"; exit 1; }
user_action() { say "$1"; exit 2; }
has() { command -v "$1" >/dev/null 2>&1; }
# Un terminal où l'élève peut répondre, même lancé par `curl … | bash` (absent quand Claude lance l'installation).
terminal() { [ -t 0 ] || ( : </dev/tty ) 2>/dev/null; }
t0=$(date +%s)
printf '\n=== %s install.sh %s\n' "$(date '+%F %T')" "$*" >>"$LOG"

# Lancé par `curl … | bash` : pas de fichier sur disque, l'entrée standard n'est pas un terminal.
OS="$(uname -s)"; ARCH="$(uname -m)"
case "$ARCH" in x86_64|amd64) ARCH=x64 ;; arm64|aarch64) ARCH=arm64 ;; *) fail "Ce processeur ($ARCH) n'est pas pris en charge." ;; esac

# ---- système
if [ "$OS" = Darwin ]; then
  PLAT=darwin
  v="$(sw_vers -productVersion)"; major="${v%%.*}"
  [ "$major" -ge 15 ] || fail "Ce Mac est sous macOS $v. Flick demande macOS 15 (Sequoia) ou plus récent pour fabriquer les vidéos."
elif [ "$OS" = Linux ]; then
  PLAT=linux
  if grep -qi microsoft /proc/version 2>/dev/null; then
    [ -n "${WSL_DISTRO_NAME:-}" ] || true
    case "$(pwd)" in /mnt/*) say "Attention : tu es dans un dossier de Windows. Flick s'installera dans ton dossier Linux, beaucoup plus rapide." ;; esac
  fi
  if [ -r /etc/os-release ]; then
    . /etc/os-release
    if [ "${ID:-}" = ubuntu ] && [ "${VERSION_ID%%.*}" -lt 22 ]; then fail "Ubuntu ${VERSION_ID} est trop ancien. Flick demande Ubuntu 22.04 ou plus récent."; fi
    [ "${ID:-}" = ubuntu ] || [ "${ID:-}" = debian ] || say "Système ${PRETTY_NAME:-inconnu} : seul Ubuntu est testé, je continue quand même."
  fi
else
  fail "Ce système ($OS) n'est pas pris en charge ici. Sous Windows, lance install.ps1."
fi

# Commande d'administrateur : root direct, sudo sans mot de passe, sinon l'élève la tape lui-même (code 2).
admin() {
  if [ "$(id -u)" = 0 ]; then "$@"
  elif sudo -n true 2>/dev/null; then sudo "$@"
  elif [ -z "${FLICK_ADMIN_PAR_LANCEUR:-}" ] && terminal; then say "L'ordinateur va demander ton mot de passe (celui de ta session)."; sudo "$@" </dev/tty
  else user_action "Une étape demande le mot de passe de l'ordinateur. Tape cette commande dans ton terminal, puis relance l'installation :
  sudo $*"
  fi
}

# ---- Node 22 (dans ~/.flick/outils/node, sans droit d'administrateur)
node_ok() { has node && [ "$(node -p 'process.versions.node.split(".")[0]')" -ge 22 ]; }
if ! node_ok; then
  if [ "$DRY" = 1 ]; then say "[à faire] Installer Node 22 dans $OUTILS/node"
  else
    say "J'installe le moteur qui fait tourner Flick (Node)…"
    base=https://nodejs.org/dist/latest-v22.x
    nom="$(curl -fsSL "$base/SHASUMS256.txt" | awk -v p="$PLAT-$ARCH.tar.gz" '$2 ~ p"$" {print $2}' | head -1)"
    [ -n "$nom" ] || fail "Je n'arrive pas à joindre le site de Node. Vérifie la connexion internet."
    tmp="$(mktemp -d)"
    curl -fsSL "$base/$nom" -o "$tmp/$nom" >>"$LOG" 2>&1 || fail "Le téléchargement de Node n'a pas fonctionné."
    attendu="$(curl -fsSL "$base/SHASUMS256.txt" | awk -v n="$nom" '$2 == n {print $1}')"
    if has sha256sum; then recu="$(sha256sum "$tmp/$nom" | cut -d' ' -f1)"; else recu="$(shasum -a 256 "$tmp/$nom" | cut -d' ' -f1)"; fi
    [ "$attendu" = "$recu" ] || fail "Le fichier de Node téléchargé est abîmé (empreinte différente). Relance l'installation."
    rm -rf "$OUTILS/node"; mkdir -p "$OUTILS/node"
    tar -xzf "$tmp/$nom" -C "$OUTILS/node" --strip-components 1 >>"$LOG" 2>&1 || fail "L'installation de Node n'a pas fonctionné."
    rm -rf "$tmp"
    node_ok || fail "Node est installé mais ne démarre pas."
  fi
fi

# ---- git
if [ "$PLAT" = darwin ]; then
  if ! xcode-select -p >/dev/null 2>&1; then
    if [ "$DRY" = 1 ]; then say "[à faire] Installer les outils de développement d'Apple (xcode-select --install), puis code 2"
    else
      xcode-select --install >/dev/null 2>&1 || true
      user_action "Une fenêtre d'Apple vient de s'ouvrir : clique sur « Installer », attends la fin (5 à 15 minutes), puis relance l'installation."
    fi
  fi
elif ! has git || ! has curl; then
  if [ "$DRY" = 1 ]; then say "[à faire] apt-get install git curl"
  else
    say "J'installe git…"
    admin env DEBIAN_FRONTEND=noninteractive apt-get update -qq >>"$LOG" 2>&1 && admin env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git curl ca-certificates >>"$LOG" 2>&1 \
      || fail "L'installation de git n'a pas fonctionné."
  fi
fi

# ---- le code
ICI="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || pwd)"
if [ -z "$DOSSIER" ] && [ -f "$ICI/outils/installer/installer.mjs" ]; then DOSSIER="$ICI"; fi
DOSSIER="${DOSSIER:-$HOME/Flick}"
if [ ! -f "$DOSSIER/outils/installer/installer.mjs" ]; then
  if [ -e "$DOSSIER" ] && [ -n "$(ls -A "$DOSSIER" 2>/dev/null)" ]; then fail "Le dossier $DOSSIER existe déjà et ne contient pas Flick. Choisis un autre dossier (--dossier)."; fi
  if [ "$DRY" = 1 ]; then say "[à faire] Télécharger le code de Flick ($DEPOT) dans $DOSSIER"
  else
    if [ -d "$DEPOT" ] || [[ "$DEPOT" == *.bundle ]]; then
      say "Je copie le code de Flick…"
      git clone -q "$DEPOT" "$DOSSIER" >>"$LOG" 2>&1 || fail "La copie du code n'a pas fonctionné."
    else
      # Dépôt privé : l'accès passe par le compte GitHub de l'élève (outil gh, sans droit d'administrateur).
      if ! has gh; then
        say "J'installe l'outil de connexion à GitHub…"
        v="$(curl -fsSL https://api.github.com/repos/cli/cli/releases/latest | sed -n 's/.*"tag_name": *"v\([^"]*\)".*/\1/p' | head -1)"
        [ -n "$v" ] || fail "Je n'arrive pas à joindre GitHub. Vérifie la connexion internet."
        tmp="$(mktemp -d)"
        if [ "$PLAT" = darwin ]; then a="gh_${v}_macOS_$( [ "$ARCH" = arm64 ] && echo arm64 || echo amd64).zip"
          curl -fsSL "https://github.com/cli/cli/releases/download/v$v/$a" -o "$tmp/$a" && (cd "$tmp" && unzip -q "$a") >>"$LOG" 2>&1 || fail "L'installation de l'outil GitHub n'a pas fonctionné."
        else a="gh_${v}_linux_$( [ "$ARCH" = arm64 ] && echo arm64 || echo amd64).tar.gz"
          curl -fsSL "https://github.com/cli/cli/releases/download/v$v/$a" -o "$tmp/$a" && tar -xzf "$tmp/$a" -C "$tmp" >>"$LOG" 2>&1 || fail "L'installation de l'outil GitHub n'a pas fonctionné."
        fi
        mkdir -p "$OUTILS/bin"; cp "$tmp"/gh_*/bin/gh "$OUTILS/bin/gh"; rm -rf "$tmp"
      fi
      if ! gh auth status >/dev/null 2>&1 && terminal; then
        say "Relie ton compte GitHub (celui que tu as donné à l'inscription). Appuie sur Entrée pour ouvrir la page GitHub, puis recopie dessus le code de 8 caractères affiché ici."
        # gh devient l'aide de connexion de git avant la connexion : il ne pose plus sa question en anglais sur les jetons qui expirent.
        gh auth setup-git --hostname github.com --force >>"$LOG" 2>&1 || true
        gh auth login --web --git-protocol https --clipboard=false </dev/tty || true
      fi
      if ! gh auth status >/dev/null 2>&1; then
        user_action "Il faut relier ton compte GitHub (celui que tu as donné à l'inscription). Tape dans ton terminal :
  $(command -v gh) auth login --web --git-protocol https
puis suis les indications (un code à recopier sur une page GitHub). Relance ensuite l'installation."
      fi
      gh auth setup-git >>"$LOG" 2>&1 || true
      say "Je télécharge le code de Flick…"
      git clone -q "$DEPOT" "$DOSSIER" >>"$LOG" 2>&1 \
        || fail "Le téléchargement du code n'a pas fonctionné. Ton compte GitHub a-t-il bien accepté l'invitation du bootcamp ?"
    fi
  fi
fi
printf 'lanceur %s s\n' "$(( $(date +%s) - t0 ))" >>"$LOG"

if [ "$DRY" = 1 ] && [ ! -f "$DOSSIER/outils/installer/installer.mjs" ]; then say "[à faire] node outils/installer/installer.mjs ${ARGS[*]:-}"; exit 0; fi
cd "$DOSSIER"
exec node outils/installer/installer.mjs ${ARGS[@]+"${ARGS[@]}"}
