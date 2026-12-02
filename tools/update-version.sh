#!/usr/bin/env bash
# =============================================================================
#  update-version.sh — aligne le manifeste sur la dernière version officielle
#
#  Lit l'index APT officiel d'Anthropic, garde la version la plus récente du
#  paquet claude-desktop (amd64), et met à jour dans le manifeste :
#  l'URL du .deb, son empreinte SHA-256 et sa taille (2 blocs « VERSION »),
#  plus une entrée <release> dans le metainfo.
#
#  Sortie : « changed=true|false » et « version=… » (pour GitHub Actions).
#  Utilisable aussi à la main : ./tools/update-version.sh
# =============================================================================
set -euo pipefail

INDEX_URL="https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages"
POOL_URL="https://downloads.claude.ai/claude-desktop/apt/stable"
MANIFEST="io.github.Skollforge.ClaudeDesktop.yml"
METAINFO="io.github.Skollforge.ClaudeDesktop.metainfo.xml"

cd "$(dirname "$0")/.."

# --- 1. Lire l'index : un bloc par version, séparés par une ligne vide --------
index=$(curl -fsSL --retry 3 "$INDEX_URL")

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
url="$POOL_URL/$filename"

# --- 2. Comparer avec le manifeste ----------------------------------------------
current=$(grep -m1 -oE 'claude-desktop_[0-9.]+_amd64\.deb' "$MANIFEST" | sed -E 's/claude-desktop_([0-9.]+)_amd64\.deb/\1/')

out() { [[ -n "${GITHUB_OUTPUT:-}" ]] && echo "$1" >> "$GITHUB_OUTPUT"; echo "$1"; }

if [[ "$current" == "$version" ]]; then
  out "changed=false"
  out "version=$version"
  exit 0
fi

# --- 3. Mettre à jour (les 2 blocs VERSION partagent URL et empreinte) ----------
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
