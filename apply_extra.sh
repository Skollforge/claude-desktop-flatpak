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
# bsdtar sait lire les deux niveaux : on extrait l'appli et ses icônes, en
# retirant les 3 premiers niveaux du chemin (./usr/lib/ et ./usr/share/) :
#   ./usr/lib/claude-desktop → ./claude-desktop/
#   ./usr/share/icons        → ./icons/
bsdtar -Oxf claude-desktop.deb 'data.tar.*' \
  | bsdtar -xf - --strip-components=3 './usr/lib/claude-desktop' './usr/share/icons'

# Le bac à sable setuid de Chromium ne sert à rien ici (zypak le remplace).
rm -f claude-desktop/chrome-sandbox

# Icônes : copiées ici, sur la machine de l'utilisateur, et non pendant la
# construction. Le dépôt Flatpak publié ne contient ainsi aucun fichier
# d'Anthropic. Flatpak recopie le contenu de /app/extra/export dans les
# exports de l'appli (visibles par le bureau) ; les noms de fichiers doivent
# commencer par l'identifiant de l'appli.
for png in icons/hicolor/*/apps/claude-desktop.png; do
  [ -f "$png" ] || continue
  taille=$(basename "$(dirname "$(dirname "$png")")")   # ex. 256x256
  install -Dm644 "$png" \
    "export/share/icons/hicolor/$taille/apps/io.github.Skollforge.ClaudeDesktop.png"
done
rm -rf icons

# Le .deb n'est plus utile : on libère ~190 Mo.
rm -f claude-desktop.deb
