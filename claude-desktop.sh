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
  # shellcheck disable=SC2016  # $PATH doit être développé côté hôte, pas ici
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

# --- Profil -------------------------------------------------------------------
# Dossier de données de l'appli (Electron : $XDG_CONFIG_HOME/Claude).
# CLAUDE_FLATPAK_CONFIG_HOME : profil séparé, pour les tests (CI, essais locaux).
if [ -n "${CLAUDE_FLATPAK_CONFIG_HOME:-}" ]; then
  export XDG_CONFIG_HOME="$CLAUDE_FLATPAK_CONFIG_HOME"
  # L'appli doit recevoir ce profil explicitement : le filtre de
  # tuer_instance_mourante s'appuie sur ce chemin dans la ligne de commande.
  EXTRA_FLAGS="$EXTRA_FLAGS --user-data-dir=${XDG_CONFIG_HOME}/Claude"
fi
USER_DATA="${XDG_CONFIG_HOME}/Claude"
LOG="$USER_DATA/logs/main.log"
LOCK="$USER_DATA/SingletonLock"

# --- Lancement ----------------------------------------------------------------
# Le lanceur ignore SIGHUP : fermer le terminal d'où Claude a été lancé ne doit
# arrêter ni le lanceur, ni l'appli. setsid place l'appli dans sa propre
# session (sans terminal de contrôle), hors de portée de ce signal ;
# -w attend sa fin, pour pouvoir réagir à un démarrage avorté (plus bas).
# Effet de bord : « ignorer SIGHUP » est hérité par l'appli et ses sous-processus.
trap '' HUP

lancer() {
  # zypak-wrapper : remplace le bac à sable de Chromium par celui de Flatpak.
  # shellcheck disable=SC2086
  setsid -w zypak-wrapper "$APP" $EXTRA_FLAGS "$@"
}

# --- Instance précédente en cours de fermeture --------------------------------
# Claude n'accepte qu'une instance par profil. Quand on le ferme, l'ancien
# processus range ses données en moins d'une seconde, puis peut attendre
# jusqu'à 75 s l'envoi de sa télémétrie, en gardant le verrou d'instance.
# Un lancement pendant ce délai passe la main à ce processus mourant, qui
# n'ouvre plus de fenêtre : le clic est perdu. On détecte ce cas, on termine
# l'ancien processus (3 s après le début de sa fermeture), puis on relance.

# Nombre de lignes du journal contenant $1 (0 si pas de journal)
nb() { if [ -f "$LOG" ]; then grep -c -- "$1" "$LOG" || true; else echo 0; fi; }
# Numéro de la dernière ligne du journal contenant $1 (vide si aucune)
derniere() { [ -f "$LOG" ] && grep -n -- "$1" "$LOG" | tail -n1 | cut -d: -f1; }

instance_mourante() {
  # Mourante = la dernière fermeture commencée est postérieure au dernier
  # démarrage réussi (fenêtre créée) dans le journal de ce profil.
  [ -L "$LOCK" ] || return 1
  q=$(derniere 'Starting onQuitCleanup' || true)
  p=$(derniere 'main window created' || true)
  [ -n "$q" ] && [ "$q" -gt "${p:-0}" ]
}

secondes_depuis_fermeture() {
  t=$(grep -- 'Starting onQuitCleanup' "$LOG" | tail -n1 | cut -c1-19)
  echo $(( $(date +%s) - $(date -d "$t" +%s 2>/dev/null || echo 0) ))
}

# Succès (0) = la voie est libre pour relancer ; échec (1) = on ne relance pas.
tuer_instance_mourante() {
  # Sans accès à l'hôte, on ne voit pas les autres instances : on attend que
  # le verrou disparaisse (fin normale de l'ancien processus, 90 s maximum).
  if ! flatpak-spawn --host true 2>/dev/null; then
    i=0
    while [ -L "$LOCK" ] && [ "$i" -lt 90 ]; do sleep 1; i=$((i + 1)); done
    [ ! -L "$LOCK" ]
    return
  fi
  # Laisser l'ancien processus finir son rangement (moins d'1 s en pratique).
  # Au plus 5 s : un horodatage du journal décalé (fuseau) ne doit pas bloquer.
  i=0
  while [ "$(secondes_depuis_fermeture)" -lt 3 ] && [ "$i" -lt 5 ]; do
    sleep 1; i=$((i + 1))
  done
  # Processus principal de Claude (pas ses sous-processus « --type=… »), et
  # seulement celui de CE profil : un profil de test porte --user-data-dir=<chemin>
  # (comparé en entier, pas par préfixe), le profil normal n'a pas cette option.
  pids=$(CLAUDE_PROFIL="${CLAUDE_FLATPAK_CONFIG_HOME:-}" flatpak-spawn --host ps -eo pid=,args= | APP="$APP" awk '
    BEGIN { app = ENVIRON["APP"]; profil = ENVIRON["CLAUDE_PROFIL"] }
    $2 == app && $0 !~ /--type=/ {
      special = index($0, "--user-data-dir") > 0
      if (profil == "" ? !special : index($0 " ", "--user-data-dir=" profil "/Claude ") > 0) print $1
    }')
  # Aucun processus identifié : on ne touche à rien (le verrou n'est peut-être
  # pas à nous) et on ne relance pas.
  [ -n "$pids" ] || return 1
  # shellcheck disable=SC2086
  flatpak-spawn --host kill -KILL $pids 2>/dev/null || true
  sleep 1
  # Le verrou n'est retiré que si tous les processus visés ont bien disparu.
  for pid in $pids; do
    if flatpak-spawn --host kill -0 "$pid" 2>/dev/null; then
      echo "Instance précédente impossible à arrêter : abandon." >&2
      return 1
    fi
  done
  # Verrou laissé par le processus tué : on le retire, comme le fait
  # Chromium pour un verrou abandonné.
  rm -f "$LOCK" "$USER_DATA/SingletonSocket" "$USER_DATA/SingletonCookie"
}

relais_avant=$(nb 'second-instance:')
debut=$(date +%s)
code=0
lancer "$@" || code=$?

# Démarrage avorté en quelques secondes, sans qu'une instance vivante ait pris
# le relais (elle écrit « second-instance: » dans le journal) : si une
# instance mourante bloquait, on l'arrête et on relance, une seule fois.
if [ $(( $(date +%s) - debut )) -lt 20 ]; then
  sleep 1   # laisser à l'instance vivante le temps d'écrire sa ligne de relais
  if [ "$(nb 'second-instance:')" -le "$relais_avant" ] && instance_mourante; then
    echo "Instance précédente en cours de fermeture : arrêt, puis relance." >&2
    if tuer_instance_mourante; then
      code=0
      lancer "$@" || code=$?
    fi
  fi
fi
exit "$code"
