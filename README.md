# Claude Desktop — unofficial Flatpak

Flatpak packaging of the official **Claude Desktop Linux beta**, for any Linux
distribution (Fedora, Ubuntu, Arch, NixOS, Bazzite…).

> **Unofficial.** This project is not affiliated with, endorsed by, or supported
> by Anthropic. "Claude" and the Claude logo are trademarks of Anthropic, PBC.
> Bugs in the app itself should be reported to Anthropic; bugs in the packaging
> belong here.

🇫🇷 [Résumé en français plus bas](#en-français).

## How it works — no redistribution

This repository and the published Flatpak contain **no Anthropic file** —
neither binaries nor icons. They use Flatpak's `extra-data` mechanism:

1. at install (and update) time, Flatpak downloads the official `.deb` from
   `downloads.claude.ai`, **on your machine**;
2. it checks its **SHA-256 checksum and size** against the values in the
   manifest — any mismatch aborts the installation;
3. `apply_extra.sh` unpacks the app and its icons inside the Flatpak and
   deletes the `.deb`.

A daily GitHub Actions job reads Anthropic's official APT index, updates the
version and checksum, rebuilds and republishes the repository. It follows the
same chain of trust as `apt`: the index is accepted only if its `Release`
file (`InRelease`, or `Release` + `Release.gpg`) is signed by Anthropic's APT key (fingerprint
`31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE`, copy in [`keys/`](keys/)) and
still within its `Valid-Until` date.

## Install

Requires the [Flathub](https://flathub.org/setup) remote (for the runtime).

```bash
flatpak remote-add --user --if-not-exists skollforge-claude \
  https://skollforge.github.io/claude-desktop-flatpak/skollforge-claude.flatpakrepo
flatpak install --user skollforge-claude io.github.Skollforge.ClaudeDesktop
```

The repository is **GPG-signed**; its public key is in
[`skollforge-claude.gpg`](skollforge-claude.gpg) and embedded in the
`.flatpakrepo` file.

**Signing key changed (December 2026).** Installs added before this date
trust the old key, which keeps signing alongside the new one **until
31 March 2027**. After that date, they will refuse updates until they import
the new key (fingerprint `CE7C 65E5 7940 1FA0 F2C3 808E 9336 E2F4 D99A 4A91`):

```bash
curl -fsSLO https://skollforge.github.io/claude-desktop-flatpak/skollforge-claude.gpg
gpg --show-keys skollforge-claude.gpg   # check the fingerprint above
flatpak remote-modify --user --gpg-import=skollforge-claude.gpg skollforge-claude
```

Update: `flatpak update`. Uninstall:
`flatpak uninstall --delete-data io.github.Skollforge.ClaudeDesktop`.

Your data lives in `~/.var/app/io.github.Skollforge.ClaudeDesktop/`, separate
from any native install: you will need to sign in once.

## ⚠️ Security model — read this

The **Code** tab runs Claude Code, which edits files and runs shell commands.
To make it useful on your real system, this Flatpak gives it **full access**:

| Permission | Why |
|---|---|
| `--filesystem=home` | the Code tab works on projects in your home folder |
| `--talk-name=org.freedesktop.Flatpak` | **commands run on the host** via `flatpak-spawn --host` (see below) |
| `--share=network` | chat, sign-in, Remote Control |
| `--socket=wayland`, `--socket=fallback-x11`, `--share=ipc`, `--device=dri` | display and GPU |
| `--socket=pulseaudio` | speakers and microphone |
| `--talk-name=org.freedesktop.secrets`, `org.kde.kwalletd5/6` | encrypted session storage (GNOME Keyring / KWallet) |
| `--talk-name=org.freedesktop.Notifications`, `org.kde.StatusNotifierWatcher` | notifications and tray icon |
| `--system-talk-name=org.freedesktop.login1` | sleep/resume events |

**With host command execution, the sandbox is mostly symbolic.** Claude Code
can do anything your user account can do (including `sudo` if your system
allows it without a password). The benefit of this Flatpak is a stable,
distribution-independent runtime — **not** extra security.

To keep the Code tab inside the sandbox, remove host access:

```bash
flatpak override --user --no-talk-name=org.freedesktop.Flatpak io.github.Skollforge.ClaudeDesktop
```

(or use Flatseal). The launcher detects it and leaves commands in the sandbox.
A first-launch dialog with four access modes is planned (see roadmap).

### How the Code tab reaches the host

Claude Code is downloaded by the app and runs **inside** the sandbox. The
launcher sets two official Claude Code variables:

- `CLAUDE_CODE_SHELL` → a wrapper around the **host's** `bash`
  (`flatpak-spawn --host bash`), so every shell command runs on the host;
- `CLAUDE_CODE_SHELL_PREFIX` → `claude-host-shell`, which forwards MCP servers
  and hooks to the host as well;
- the host's `PATH` is appended to the app's `PATH`, so host programs are found.

## Known issues / workarounds

- **Keyring under KDE.** The app checks KWallet with a hard-coded
  `/usr/bin/busctl`, which does not exist in Flatpak runtimes; it would then
  refuse to keep your session. The launcher uses the standard Secret Service
  API instead (`--password-store=gnome-libsecret`) and hides KDE from the app
  (`XDG_CURRENT_DESKTOP=Unity`). KWallet still stores the secrets.
- **"Sign in again to verify your device"** after the first sign-in is normal:
  it is Claude's Trusted Devices check for a new device. Click *Sign in*.
- Claude Code **managed settings** in the host's `/etc/claude-code/` are not
  visible from the sandbox (its `/etc` is the runtime's). See
  [Managed settings](#managed-settings) below.

### Managed settings

Claude Code reads machine-wide *managed settings* only from
`/etc/claude-code/` (`managed-settings.json`, `managed-settings.d/`). Flatpak
cannot expose the host's `/etc` at that path, so these files are **ignored**
by the Code tab of this Flatpak. Put hooks and settings you need in your user
settings (`~/.claude/settings.json`), which the Flatpak can read.

## Roadmap

- [x] v0.1 — chat, Code tab on the host, Remote Control, daily updates
- [ ] v0.2 — first-launch dialog: *I manage permissions myself* / *Isolated
      (chat only)* / *Extended sandbox (home, no host)* / *Full access*
- [ ] **Cowork (WIP)** — needs KVM, `virtiofsd` and OVMF inside the Flatpak
- [ ] aarch64

## Build it yourself

```bash
flatpak install --user flathub org.flatpak.Builder
flatpak run org.flatpak.Builder --user --force-clean --install-deps-from=flathub \
  --disable-rofiles-fuse --repo=repo build-dir io.github.Skollforge.ClaudeDesktop.yml
flatpak remote-add --user --no-gpg-verify local-claude repo
flatpak install --user local-claude io.github.Skollforge.ClaudeDesktop
```

(`--install` straight from `org.flatpak.Builder` fails: `apply_extra` needs a
sandbox, which cannot be created inside the builder's own sandbox.)

## License

Packaging: [MIT](LICENSE). Claude Desktop: proprietary, © Anthropic.

---

## En français

Flatpak **non officiel** de Claude Desktop (bêta Linux), pour toutes les
distributions. **Aucun fichier d'Anthropic n'est redistribué** (ni logiciel,
ni icône) : le `.deb` officiel est téléchargé sur votre machine à
l'installation, depuis `downloads.claude.ai`, puis vérifié (empreinte SHA-256
+ taille). Un robot GitHub suit chaque jour la version officielle, en
vérifiant la signature de l'index APT avec la clé d'Anthropic.

⚠️ L'onglet **Code** exécute ses commandes **sur le système hôte**
(`flatpak-spawn --host`) : le bac à sable est surtout symbolique. Le gain est
un environnement stable, pas la sécurité. Pour le garder dans la bulle :
`flatpak override --user --no-talk-name=org.freedesktop.Flatpak io.github.Skollforge.ClaudeDesktop`.

Installation : voir la section *Install* ci-dessus. Cowork : en cours (WIP).

**Clé de signature changée (décembre 2026)** : les installations plus
anciennes restent servies jusqu’au **31 mars 2027** (l’ancienne clé signe aussi
d’ici là) ; ensuite, leurs mises à jour seront refusées tant que la nouvelle
clé (empreinte `CE7C 65E5 7940 1FA0 F2C3 808E 9336 E2F4 D99A 4A91`) n’est pas
importée : commandes ci-dessus.
