#!/bin/sh
# =============================================================================
#  Lanceur de Claude Desktop dans le Flatpak
# =============================================================================
set -eu

APP=/app/extra/claude-desktop/claude-desktop

if [ ! -x "$APP" ]; then
  echo "Claude Desktop n'est pas encore installé (téléchargement extra-data manquant)." >&2
  echo "Réessayer : flatpak repair --user, ou réinstaller le Flatpak." >&2
  exit 1
fi

# Fichiers temporaires dans le dossier runtime propre à l'appli (partagé
# avec les sous-processus, effacé à la fermeture de session).
export TMPDIR="${XDG_RUNTIME_DIR}/app/${FLATPAK_ID}"

# --- Onglet Code : exécution des commandes sur l'hôte ------------------------
# Claude Code (téléchargé par l'appli) tourne DANS le bac à sable, mais chaque
# commande shell qu'il lance passe par ce préfixe officiel, qui la renvoie
# vers le vrai système via flatpak-spawn --host. Si l'autorisation
# org.freedesktop.Flatpak a été retirée (override), on reste dans la bulle.
if flatpak-spawn --host true 2>/dev/null; then
  export CLAUDE_CODE_SHELL_PREFIX=/app/bin/claude-host-shell
fi

# --- Trousseau ----------------------------------------------------------------
# Sous KDE, Electron ne détecte pas toujours KWallet tout seul.
EXTRA_FLAGS=""
case "${XDG_CURRENT_DESKTOP:-}" in
  *KDE*) EXTRA_FLAGS="--password-store=kwallet6" ;;
esac

# Wayland natif quand il est disponible, X11 sinon.
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-auto}"

# zypak-wrapper : remplace le bac à sable de Chromium par celui de Flatpak.
# shellcheck disable=SC2086
exec zypak-wrapper "$APP" $EXTRA_FLAGS "$@"
