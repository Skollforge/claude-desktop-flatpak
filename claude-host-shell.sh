#!/bin/sh
# =============================================================================
#  claude-host-shell — préfixe des commandes de Claude Code (CLAUDE_CODE_SHELL_PREFIX)
#
#  Copié par le lanceur dans le dossier de données de l'appli (dans le home),
#  car Claude Code peut l'appeler depuis DEUX endroits :
#    - depuis le bac à sable (serveurs MCP, hooks…) → on passe la main à l'hôte ;
#    - depuis le bash de l'hôte (commandes shell)   → on exécute directement.
#
#  Et de deux façons :
#    - UN argument      : tout le texte d'une commande → bash -c "…"
#    - plusieurs arguments : programme + options        → exécutés tels quels
#
#  Options de flatpak-spawn :
#    --host        : exécuter sur le vrai système, hors du bac à sable
#    --watch-bus   : la commande s'arrête si le Flatpak se ferme
#    --directory   : même dossier de travail que dans le bac à sable
# =============================================================================
set -eu

# Journal de mise au point : activé seulement si CLAUDE_HOST_SHELL_DEBUG est défini.
if [ -n "${CLAUDE_HOST_SHELL_DEBUG:-}" ]; then
  where=$([ -f /.flatpak-info ] && echo boite || echo hote)
  printf '%s\n' "$(date -Is) [$where] cwd=$PWD argc=$# argv=$*" \
    >> "${XDG_RUNTIME_DIR}/app/io.github.Skollforge.ClaudeDesktop/host-shell.log"
fi

if [ -f /.flatpak-info ]; then
  # --- Dans le bac à sable : on renvoie vers l'hôte -------------------------
  if [ "$#" -eq 1 ]; then
    exec flatpak-spawn --host --watch-bus --directory="$PWD" bash -c "$1"
  else
    exec flatpak-spawn --host --watch-bus --directory="$PWD" "$@"
  fi
else
  # --- Déjà sur l'hôte : exécution directe ------------------------------------
  if [ "$#" -eq 1 ]; then
    exec bash -c "$1"
  else
    exec "$@"
  fi
fi
