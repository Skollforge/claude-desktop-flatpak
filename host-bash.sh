#!/bin/sh
# =============================================================================
#  host-bash — le bash de l'HÔTE, vu depuis le bac à sable (CLAUDE_CODE_SHELL)
#
#  Installé sous le nom « bash » (/app/libexec/host-shell/bash) pour que Claude
#  Code le reconnaisse comme un bash. Il sert surtout à la « photo » de
#  l'environnement (shell snapshot) : prise sur l'hôte, elle contient le PATH
#  du vrai système au lieu de celui du runtime Flatpak (/app/bin:/usr/bin).
# =============================================================================
set -eu
exec flatpak-spawn --host --watch-bus --directory="$PWD" bash "$@"
