#!/bin/sh
# =============================================================================
#  claude-host-shell — préfixe des commandes de Claude Code (CLAUDE_CODE_SHELL_PREFIX)
#
#  Claude Code appelle : claude-host-shell <programme> <arguments…>
#  On relance exactement la même chose sur l'hôte, dans le même dossier.
#    --watch-bus   : la commande s'arrête si le Flatpak se ferme
#    --directory   : même dossier de travail que dans le bac à sable
# =============================================================================
set -eu

# Journal de mise au point (preuve de concept) : désactivé par défaut.
if [ -n "${CLAUDE_HOST_SHELL_DEBUG:-}" ]; then
  printf '%s\n' "$(date -Is) cwd=$PWD argv=$*" >> "${XDG_RUNTIME_DIR}/app/${FLATPAK_ID}/host-shell.log"
fi

exec flatpak-spawn --host --watch-bus --directory="$PWD" "$@"
