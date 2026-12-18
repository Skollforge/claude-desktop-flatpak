# Maintenance

Notes pour reprendre ce dépôt à froid (humain ou assistant).

## Fichiers

| Fichier | Rôle |
|---|---|
| `io.github.Skollforge.ClaudeDesktop.yml` | Manifeste. Bloc `VERSION` (url, sha256, size du `.deb`) mis à jour par le robot. |
| `apply_extra.sh` | Lancé **chez l'utilisateur** après le téléchargement du `.deb` : extrait `usr/lib/claude-desktop` et les icônes vers `/app/extra/`. |
| `claude-desktop.sh` | Lanceur : trousseau (Secret Service), onglet Code sur l'hôte, `zypak-wrapper`. |
| `claude-host-shell.sh`, `host-bash.sh` | Passerelles `flatpak-spawn --host` pour l'onglet Code. |
| `tools/update-version.sh` | Lit l'index APT signé d'Anthropic, met à jour le manifeste et le metainfo. |
| `keys/claude-desktop-archive-keyring.asc` | Clé APT publique d'Anthropic (empreinte figée dans le script). |
| `skollforge-claude.gpg`, `site/` | Clé publique du dépôt Flatpak et fichiers `.flatpakrepo` publiés sur Pages. |
| `.github/workflows/build.yml` | Robot : vérification quotidienne (05:17 UTC), build, signature, publication. |

## Cycle normal (rien à faire)

1. Le job `check` lance `tools/update-version.sh`. Si une nouvelle version existe : commit
   « Claude Desktop X.Y.Z » sur `main`.
2. Le job `build` construit avec `org.flatpak.Builder`, **puis** importe la clé (secret
   `GPG_PRIVATE_KEY`) et signe (`build-sign` + `build-update-repo`).
3. Le job `deploy` publie `public/` sur GitHub Pages.
4. Côté utilisateur, `flatpak update` télécharge le nouveau `.deb` et relance `apply_extra`.

Relancer à la main : `gh workflow run "Build & publish" -R Skollforge/claude-desktop-flatpak`.

## Quand le robot échoue

- **Index APT** : `tools/update-version.sh` s'arrête (`ERREUR : …`) dès qu'un maillon de la
  chaîne de confiance manque. Le tester en local (besoin de `gpg`/`gpgv`) sur une **copie**,
  car il modifie le manifeste. Formats déjà rencontrés : `InRelease` (jusqu'au 02/12/2026),
  puis `Release` + `Release.gpg`.
- **Changement de clé d'Anthropic** : ne jamais remplacer la clé sans vérifier la nouvelle
  empreinte dans la documentation officielle (`code.claude.com/docs/en/desktop-linux`).
- **Structure du `.deb`** : si `apply_extra.sh` échoue chez l'utilisateur, comparer
  l'arborescence (`bsdtar -Oxf x.deb 'data.tar.*' | bsdtar -tf -`) avec les chemins
  attendus (`./usr/lib/claude-desktop/claude-desktop`, icônes `hicolor/*/apps/claude-desktop.png`).
- **Nouvelles dépendances** : lire le `Depends:` du `.deb` (`control.tar.*` → `control`).
  Ce qui manque au runtime `org.freedesktop.Platform` / `Electron2.BaseApp` doit être
  ajouté au manifeste comme module.
- **Build CI** : `dbus-run-session` est nécessaire (pas de bus D-Bus sur le runner) ;
  le sysctl AppArmor est nécessaire pour bubblewrap sur Ubuntu 24.04.
- **Runtime** : passer `runtime-version` / `base-version` à la branche suivante quand
  Flathub publie un nouveau runtime (`26.08` → …), puis tester en local.

## Points de vigilance

- Le dépôt publié ne doit contenir **aucun fichier d'Anthropic** (ni binaire, ni icône) :
  tout passe par `extra-data` + `apply_extra.sh`.
- Clé de signature du dépôt Flatpak : la privée n'existe qu'en secret GitHub et chez le
  mainteneur. Si elle change, mettre à jour `skollforge-claude.gpg` **et** la clé intégrée
  dans `site/*.flatpakrepo` (les installations existantes devront réimporter la clé).
- Changement de clé (12/2026) : le robot signe avec **deux** clés (ancienne `OLD_KEY`, secret
  `GPG_PRIVATE_KEY` ; nouvelle Skollforge `NEW_KEY`, sous-clé de signature seule en secret
  `GPG_SIGNING_SUBKEY` + `GPG_SIGNING_PASSPHRASE`). Fin de transition : retirer `OLD_KEY` et
  `--gpg-sign=$OLD_KEY` du workflow, puis supprimer le secret `GPG_PRIVATE_KEY`.
- Flathub : soumission impossible (politique sur le code généré par IA, marque
  « Claude », exception `flatpak-spawn --host`).
