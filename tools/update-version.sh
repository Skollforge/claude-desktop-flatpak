#!/usr/bin/env bash
# =============================================================================
#  update-version.sh — aligne le manifeste sur la dernière version officielle
#
#  Lit l'index APT officiel d'Anthropic, garde la version la plus récente du
#  paquet claude-desktop (amd64), et met à jour dans le manifeste :
#  l'URL du .deb, son empreinte SHA-256 et sa taille (bloc « VERSION »),
#  plus une entrée <release> dans le metainfo.
#
#  Chaîne de confiance (comme apt) :
#    clé officielle d'Anthropic (empreinte figée ci-dessous)
#      → signe l'index Release (InRelease, ou Release + Release.gpg ; vérifié avec gpgv, date de validité comprise)
#        → qui donne l'empreinte SHA-256 de l'index Packages (vérifiée)
#          → qui donne l'empreinte SHA-256 du .deb (vérifiée par Flatpak
#            sur la machine de l'utilisateur).
#
#  Sortie : « changed=true|false » et « version=… » (pour GitHub Actions).
#  Utilisable aussi à la main : ./tools/update-version.sh  (besoin de gpg/gpgv)
# =============================================================================
set -euo pipefail

REPO_URL="https://downloads.claude.ai/claude-desktop/apt/stable"
INDEX_PATH="main/binary-amd64/Packages"
MANIFEST="io.github.Skollforge.ClaudeDesktop.yml"
METAINFO="io.github.Skollforge.ClaudeDesktop.metainfo.xml"

# Clé de signature APT d'Anthropic : copie de https://downloads.claude.ai/claude-desktop/key.asc
# Empreinte publiée dans la documentation officielle (code.claude.com/docs/en/desktop-linux).
KEY_FILE="keys/claude-desktop-archive-keyring.asc"
KEY_FPR="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"

cd "$(dirname "$0")/.."

stop() { echo "ERREUR : $*" >&2; exit 1; }

# Dossier temporaire (et trousseau GPG jetable), effacé à la sortie
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export GNUPGHOME="$tmp/gnupg"
mkdir -m 700 "$GNUPGHOME"

# --- 1. Vérifier la clé d'Anthropic (empreinte attendue) -----------------------
fpr=$(gpg --batch --show-keys --with-colons "$KEY_FILE" | awk -F: '/^fpr:/{print $10; exit}')
[[ "$fpr" == "$KEY_FPR" ]] || stop "empreinte de la clé inattendue : $fpr"
gpg --batch --dearmor < "$KEY_FILE" > "$tmp/anthropic.gpg"   # format binaire pour gpgv

# --- 2. Vérifier la signature de l'index Release -----------------------------
# Deux formats APT standard, comme apt lui-même :
#   - InRelease : Release avec signature intégrée (préféré) ;
#   - Release + Release.gpg : signature séparée, repli si InRelease manque
#     ou est mal signé (InRelease absent du 02/12 au ~18/12/2026, puis
#     mal signé le 18/12/2026).
# gpgv --status-fd 3 : rapport lisible par la machine (ligne VALIDSIG).
verifie_release() {
  curl -fsSL --retry 3 -o "$tmp/Release"     "$REPO_URL/dists/stable/Release"
  curl -fsSL --retry 3 -o "$tmp/Release.gpg" "$REPO_URL/dists/stable/Release.gpg"
  gpgv --keyring "$tmp/anthropic.gpg" --status-fd 3 \
       "$tmp/Release.gpg" "$tmp/Release" 3>"$tmp/status" 2>/dev/null \
    || stop "signature du fichier Release invalide"
}
if curl -fsSL --retry 3 -o "$tmp/InRelease" "$REPO_URL/dists/stable/InRelease" 2>/dev/null; then
  # --output : n'écrit QUE le texte signé dans Release (rien de non signé)
  if ! gpgv --keyring "$tmp/anthropic.gpg" --status-fd 3 --output "$tmp/Release" \
       "$tmp/InRelease" 3>"$tmp/status" 2>/dev/null; then
    # InRelease mal signé (déjà vu le 18/12/2026, erreur de publication) :
    # repli sur Release + Release.gpg, qui doivent eux-mêmes être bien signés.
    echo "::warning::InRelease d'Anthropic : signature invalide, repli sur Release + Release.gpg"
    rm -f "$tmp/Release" "$tmp/status"
    verifie_release
  fi
else
  verifie_release
fi
# La signature doit venir de la clé principale attendue (dernier champ de VALIDSIG)
awk -v k="$KEY_FPR" '$2 == "VALIDSIG" && $NF == k { ok = 1 } END { exit !ok }' "$tmp/status" \
  || stop "index Release signé par une autre clé"

# Date limite : protège contre le rejeu d'un ancien index (toujours signé, mais périmé)
valid_until=$(sed -n 's/^Valid-Until: //p' "$tmp/Release")
[[ -n "$valid_until" ]] || stop "champ Valid-Until absent"
(( $(date -d "$valid_until" +%s) > $(date +%s) )) || stop "index APT périmé (Valid-Until : $valid_until)"

# --- 3. Télécharger l'index Packages et vérifier son empreinte ---------------
# Empreinte attendue : section SHA256 du fichier Release (lignes indentées)
expected=$(awk -v p="$INDEX_PATH" '
  /^SHA256:/ { in_sha = 1; next }
  /^[^ ]/    { in_sha = 0 }
  in_sha && $3 == p { print $1 }' "$tmp/Release")
[[ "$expected" =~ ^[0-9a-f]{64}$ ]] || stop "empreinte de $INDEX_PATH introuvable dans Release"
curl -fsSL --retry 3 -o "$tmp/Packages" "$REPO_URL/dists/stable/$INDEX_PATH"
actual=$(sha256sum "$tmp/Packages" | cut -d' ' -f1)
[[ "$actual" == "$expected" ]] || stop "empreinte de l'index Packages incorrecte"

# --- 4. Lire l'index : un bloc par version, séparés par une ligne vide --------
index=$(<"$tmp/Packages")

# Pour chaque bloc du paquet claude-desktop : « version filename sha256 size »
entries=$(awk -v RS= '
  /(^|\n)Package: claude-desktop(\n|$)/ {
    v=f=s=z=""
    n=split($0, lines, "\n")
    for (i=1; i<=n; i++) {
      if (lines[i] ~ /^Version: /)  v=substr(lines[i], 10)
      if (lines[i] ~ /^Filename: /) f=substr(lines[i], 11)
      if (lines[i] ~ /^SHA256: /)   s=substr(lines[i], 9)
      if (lines[i] ~ /^Size: /)     z=substr(lines[i], 7)
    }
    if (v && f && s && z) print v, f, s, z
  }' <<<"$index")

# Version la plus récente (tri « naturel » des numéros de version)
latest=$(sort -V -k1,1 <<<"$entries" | tail -n1)
read -r version filename sha256 size <<<"$latest"

# Garde-fous : formats attendus, sinon on s'arrête sans rien toucher
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "Version inattendue : $version" >&2; exit 1; }
[[ "$sha256"  =~ ^[0-9a-f]{64}$ ]]      || { echo "SHA-256 inattendu : $sha256" >&2; exit 1; }
[[ "$size"    =~ ^[0-9]+$ ]]            || { echo "Taille inattendue : $size" >&2; exit 1; }
# Le nom du fichier doit être exactement celui attendu pour cette version
# (il est recopié dans le manifeste : rien d'autre ne doit pouvoir s'y glisser).
[[ "$filename" == "pool/main/c/claude-desktop/claude-desktop_${version}_amd64.deb" ]] \
  || { echo "Nom de fichier inattendu : $filename" >&2; exit 1; }
url="$REPO_URL/$filename"

# --- 5. Comparer avec le manifeste ----------------------------------------------
current=$(grep -m1 -oE 'claude-desktop_[0-9.]+_amd64\.deb' "$MANIFEST" | sed -E 's/claude-desktop_([0-9.]+)_amd64\.deb/\1/')

out() { [[ -n "${GITHUB_OUTPUT:-}" ]] && echo "$1" >> "$GITHUB_OUTPUT"; echo "$1"; }

if [[ "$current" == "$version" ]]; then
  out "changed=false"
  out "version=$version"
  exit 0
fi

# --- 6. Mettre à jour le bloc VERSION du manifeste --------------------------------
sed -i -E \
  -e "s#url: https://downloads\.claude\.ai/.*claude-desktop_[0-9.]+_amd64\.deb#url: $url#" \
  -e "s#sha256: [0-9a-f]{64}#sha256: $sha256#" \
  -e "s#size: [0-9]+#size: $size#" \
  "$MANIFEST"

# Nouvelle entrée en tête de <releases>
today=$(date -u +%F)
sed -i "s#<releases>#<releases>\n    <release version=\"$version\" date=\"$today\"/>#" "$METAINFO"

out "changed=true"
out "version=$version"
echo "Mise à jour : $current → $version" >&2
