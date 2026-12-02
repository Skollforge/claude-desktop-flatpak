#!/bin/sh
# =============================================================================
#  apply_extra — exécuté UNE fois sur la machine de l'utilisateur, juste après
#  le téléchargement du .deb officiel (déjà vérifié par Flatpak : SHA-256 +
#  taille). Dossier courant : /app/extra (seul endroit modifiable à ce moment).
# =============================================================================
set -eu

# Langue neutre : la locale de l'utilisateur n'existe pas forcément ici
# (évite l'avertissement « bsdtar: Failed to set default locale »).
export LC_ALL=C.UTF-8

# Un .deb = une archive « ar » contenant data.tar.* (les fichiers à installer).
# bsdtar sait lire les deux niveaux : on extrait seulement usr/lib/claude-desktop,
# en retirant les 3 premiers niveaux du chemin (./usr/lib/) → ./claude-desktop/
bsdtar -Oxf claude-desktop.deb 'data.tar.*' \
  | bsdtar -xf - --strip-components=3 './usr/lib/claude-desktop'

# Le bac à sable setuid de Chromium ne sert à rien ici (zypak le remplace).
rm -f claude-desktop/chrome-sandbox

# Le .deb n'est plus utile : on libère ~190 Mo.
rm -f claude-desktop.deb
