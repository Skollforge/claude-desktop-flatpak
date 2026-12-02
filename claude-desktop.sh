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
  # Le préfixe doit exister aux deux endroits (bac à sable ET hôte) : copie
  # dans le dossier de données de l'appli, visible des deux côtés.
  HOST_SHELL="${XDG_DATA_HOME}/host-shell/claude-host-shell"
  install -Dm755 /app/bin/claude-host-shell "$HOST_SHELL"
  export CLAUDE_CODE_SHELL_PREFIX="$HOST_SHELL"
  # Shell de référence = bash de l'hôte : la photo de l'environnement (PATH…)
  # est prise sur le vrai système, pas dans le runtime Flatpak.
  export CLAUDE_CODE_SHELL=/app/libexec/host-shell/bash
  # La photo recopie le PATH du processus Claude Code (celui du bac à sable).
  # On y ajoute le PATH réel de l'hôte (lu via un shell de connexion) : les
  # dossiers de l'hôte n'existent pas dans le bac à sable (sans effet ici),
  # mais les commandes lancées sur l'hôte trouvent leurs programmes.
  HOST_PATH=$(flatpak-spawn --host sh -lc 'printf %s "$PATH"' 2>/dev/null || true)
  [ -n "$HOST_PATH" ] && export PATH="${PATH}:${HOST_PATH}"
fi

# --- Trousseau ----------------------------------------------------------------
# On passe par le standard « Secret Service » (org.freedesktop.secrets), fourni
# par GNOME Keyring comme par KWallet : même méthode sur tous les bureaux.
# Sous KDE, l'appli vérifierait KWallet avec /usr/bin/busctl, absent du runtime
# Flatpak : elle conclurait « aucun trousseau » et ne garderait pas la session.
# On masque donc KDE à l'appli (le vrai bureau reste noté dans une variable).
EXTRA_FLAGS="--password-store=gnome-libsecret"
case "${XDG_CURRENT_DESKTOP:-}" in
  *KDE*)
    export CLAUDE_FLATPAK_REAL_DESKTOP="$XDG_CURRENT_DESKTOP"
    export XDG_CURRENT_DESKTOP=Unity   # bureau « neutre » connu de Chromium
    unset KDE_FULL_SESSION KDE_SESSION_VERSION
    ;;
esac

# Wayland natif quand il est disponible, X11 sinon.
export ELECTRON_OZONE_PLATFORM_HINT="${ELECTRON_OZONE_PLATFORM_HINT:-auto}"

# zypak-wrapper : remplace le bac à sable de Chromium par celui de Flatpak.
# shellcheck disable=SC2086
exec zypak-wrapper "$APP" $EXTRA_FLAGS "$@"
