#!/usr/bin/env bash
# dev-tmux.sh: tmux set up for long work over ssh on the VM: sessions that survive a dropped connection and a
# reboot, a fuzzy session picker (sesh), copying to the laptop's clipboard, a git screen (lazygit) in a popup.
#
# Where it runs: on the LAPTOP. It reaches the VM over ssh and copies files from config/ in this repository.
#   bash scripts/dev-tmux.sh --check "$VM"    changes nothing; one row per item; exit 0 only when every row is ok
#   bash scripts/dev-tmux.sh --apply "$VM"    installs and copies; safe to run twice; never stops a running tmux
#
# What --apply does on the VM:
#   - apt packages: git tmux fzf zoxide curl ca-certificates build-essential
#   - sesh into /usr/bin (from its .deb package), lazygit into /usr/local/bin, Rust's cargo into ~/.cargo (only to build tmux-thumbs, see below)
#   - tmux plugins under ~/.config/tmux/plugins
#   - ~/.config/tmux/tmux.conf from config/tmux.conf, ~/.config/sesh/sesh.toml from config/sesh.toml
#   - an old ~/.tmux.conf is moved aside to ~/.tmux.conf.before-oracle-vm-playbook, because tmux 3.4 loads it and then
#     ~/.config/tmux/tmux.conf: both apply, the second wins where they conflict, and the old file's other settings mix in
#   A file you already have that differs is not lost: the previous version is kept beside it as
#   <file>.before-oracle-vm-playbook (a later replacement gets a date stamp added), and the row says so.
#
# Downloads from the internet (versions pinned; these are the ones that ran on 2026-12-04):
#   - sesh 2.35.0     https://github.com/joshmedeski/sesh/releases/download/v2.35.0/sesh_2.35.0_linux_arm64.deb
#   - lazygit 0.67.0  https://github.com/jesseduffield/lazygit/releases/download/v0.67.0/lazygit_0.67.0_linux_arm64.tar.gz
#   - rustup          the install script https://sh.rustup.rs, run with `sh` (minimal profile); it fetches the Rust
#                     toolchain from https://static.rust-lang.org (about 1 GB on disk)
#   - git clones      https://github.com/tmux-plugins/tpm, https://github.com/catppuccin/tmux (tag v2.3.2), and through
#                     the plugin manager https://github.com/omerxx/tmux-floax, https://github.com/fcsonline/tmux-thumbs,
#                     https://github.com/tmux-plugins/tmux-resurrect, https://github.com/tmux-plugins/tmux-continuum
#   - crates          `cargo build` of tmux-thumbs fetches its Rust libraries from https://crates.io
#   Plus Ubuntu packages through apt. Why build tmux-thumbs: it ships ready-made programs for x86_64 only, and the VM
#   is ARM, so it is compiled on the VM (a few minutes).
#
# What it never does: kill a running tmux server (your open sessions survive a re-run), change the login shell.
set -euo pipefail

usage() { echo "usage: bash scripts/dev-tmux.sh --check|--apply <ssh-alias>"; exit 2; }
MODE=--check; HOST=""
for a in "$@"; do
  case "$a" in --check|--apply) MODE="$a" ;; -h|--help) usage ;; -*) usage ;; *) HOST="$a" ;; esac
done
[ -n "$HOST" ] || usage
CFG="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/config"
T=300
fail=0
row() { printf '%-26s %-8s %s\n' "$1" "$2" "${3:-}"; case "$2" in ok|info|changed) ;; *) fail=1 ;; esac; return 0; }
stop() { row "$1" FAIL "${2:-failed on the VM; the lines above say why}"; exit 1; }
q() { local c; c="bash -c $(printf '%q' "$1") vm"; shift; [ $# -gt 0 ] && c="$c$(printf ' %q' "$@")"; printf '%s' "$c"; }
vm()    { local c; c="$(q "$@")"; timeout "$T" ssh -n -o BatchMode=yes "$HOST" "$c"; }
vm_in() { local c; c="$(q "$@")"; timeout "$T" ssh -o BatchMode=yes "$HOST" "$c"; }

SESH_V=2.35.0
LAZYGIT_V=0.67.0
CATPPUCCIN_TAG=v2.3.2
PKGS=(git tmux fzf zoxide curl ca-certificates build-essential)
PLUGINS=(tmux-floax tmux-thumbs tmux-resurrect tmux-continuum)

# --- read-only probes (used by both modes) ---------------------------------------------------------------
missing_pkgs() { vm 'for p in "$@"; do dpkg-query -W -f="\${Status}" "$p" 2>/dev/null | grep -q "ok installed" || printf "%s " "$p"; done; true' "${PKGS[@]}"; }
file_state() { vm_in 'f="$HOME/$1"; if [ ! -f "$f" ]; then echo absent; elif cmp -s - "$f"; then echo same; else echo differs; fi' "$2" < "$1"; }
arch()        { vm 'dpkg --print-architecture'; }
sesh_v()      { vm 'v="$(sesh --version 2>/dev/null | awk "{print \$NF}")"; echo "${v#v}"'; }
lazygit_has() { vm 'lazygit --version 2>/dev/null | grep -qF "$1" && echo yes || echo no' "$LAZYGIT_V"; }
# sesh_ok: the installed sesh is at least the pinned version (a newer one is kept, never downgraded). The versions are
# compared on the VM, because the sort of older macOS has no -V.
sesh_ok()     { local v; v="$(sesh_v)"; [ -n "$v" ] && [ "$(vm 'printf "%s\n%s\n" "$1" "$2" | sort -V | head -1' "$v" "$SESH_V")" = "$SESH_V" ]; }
cargo_has()   { vm '[ -x ~/.cargo/bin/cargo ] && echo yes || echo no'; }
dir_has()     { vm '[ -d "$HOME/$1" ] && echo yes || echo no' "$1"; }
plugins_missing() { vm 'for p in "$@"; do [ -d ~/.config/tmux/plugins/"$p" ] || printf "%s " "$p"; done; true' "${PLUGINS[@]}"; }
thumbs_has()  { vm '[ -x ~/.config/tmux/plugins/tmux-thumbs/target/release/thumbs ] && echo yes || echo no'; }
old_conf()    { vm '[ -e ~/.tmux.conf ] && echo present || echo absent'; }

cfg_row() { # NAME LOCAL PATH-UNDER-HOME
  case "$(file_state "$2" "$3")" in
    same) row "$1" ok "same as config/${2##*/}" ;; absent) row "$1" MISSING ;; *) row "$1" DIFFERS "not the same as config/${2##*/}" ;;
  esac; }

check_rows() {
  local m v
  [ "$(arch)" = arm64 ] && row "architecture" ok arm64 || row "architecture" FAIL "this script downloads ARM (arm64) builds"
  m="$(missing_pkgs)"; [ -z "$m" ] && row "packages" ok "${PKGS[*]}" || row "packages" MISSING "$m"
  v="$(sesh_v)"; sesh_ok && row "sesh" ok "$v" || row "sesh" MISSING "have '${v:-none}', want $SESH_V or newer"
  [ "$(lazygit_has)" = yes ] && row "lazygit" ok "$LAZYGIT_V" || row "lazygit" MISSING "want $LAZYGIT_V"
  if [ "$(cargo_has)" = yes ]; then row "cargo (for tmux-thumbs)" ok "~/.cargo/bin/cargo"
  elif [ "$(thumbs_has)" = yes ]; then row "cargo (for tmux-thumbs)" ok "not needed: tmux-thumbs is already built"
  else row "cargo (for tmux-thumbs)" MISSING; fi
  [ "$(dir_has .config/tmux/plugins/tpm)" = yes ] && row "plugin manager (tpm)" ok || row "plugin manager (tpm)" MISSING
  [ "$(dir_has .config/tmux/plugins/catppuccin/tmux)" = yes ] && row "theme (catppuccin)" ok || row "theme (catppuccin)" MISSING
  cfg_row "~/.config/tmux/tmux.conf" "$CFG/tmux.conf" .config/tmux/tmux.conf
  [ "$(old_conf)" = absent ] && row "no ~/.tmux.conf" ok "nothing mixes into the file above" || row "no ~/.tmux.conf" FAIL "present; tmux loads it too, its settings mix in (--apply moves it aside)"
  cfg_row "~/.config/sesh/sesh.toml" "$CFG/sesh.toml" .config/sesh/sesh.toml
  m="$(plugins_missing)"; [ -z "$m" ] && row "plugins" ok "${PLUGINS[*]}" || row "plugins" MISSING "$m"
  [ "$(thumbs_has)" = yes ] && row "tmux-thumbs built" ok || row "tmux-thumbs built" MISSING
}

command -v timeout >/dev/null || { echo "timeout is not installed on this laptop; this script needs it for every ssh call (see chapter 00, the tool check)"; exit 2; }
vm true || { echo "cannot reach '$HOST' over ssh (if it printed a Cloudflare login URL: open it, sign in, run again)"; exit 2; }

if [ "$MODE" = --check ]; then
  # A probe whose ssh fails ends the script (set -e); say so instead of ending without a row.
  trap 'rc=$?; case "$rc" in 124|255) row "ssh to $HOST" FAIL "the connection was lost or timed out (exit $rc); rows just above may come from the lost connection, the rest were not checked; run --check again" ;; esac' EXIT
  check_rows
  exit "$fail"
fi

# --- --apply -----------------------------------------------------------------------------------------------
[ "$(arch)" = arm64 ] || { row "architecture" FAIL "the VM is not arm64; this script downloads ARM builds"; exit 1; }
put() { vm_in 'set -e; f="$HOME/$1"; t="$(mktemp)"; cat > "$t"
  if [ -f "$f" ] && cmp -s "$t" "$f"; then rm -f "$t"; echo "same"; exit 0; fi
  mkdir -p "$(dirname "$f")"
  if [ -e "$f" ]; then b="$f.before-oracle-vm-playbook"; [ -e "$b" ] && b="$b.$(date +%Y%m%d-%H%M%S)"; cp -p "$f" "$b"; echo "replaced; your previous file is kept as ${b#"$HOME"/}"
  else echo "written"; fi
  install -m "$2" "$t" "$f"; rm -f "$t"' "$2" "$3" < "$1"; }

m="$(missing_pkgs)"
if [ -n "$m" ]; then
  vm 'sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq update >/dev/null && sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq install "$@" >/dev/null' "${PKGS[@]}" || stop "packages" "apt-get failed on the VM"
  row "packages" changed "installed: $m"
else row "packages" ok "already installed"; fi

if sesh_ok; then row "sesh" ok "already $(sesh_v)"
else
  vm 'set -e; d="$(mktemp -d)"; curl -fsSL -o "$d/sesh.deb" "https://github.com/joshmedeski/sesh/releases/download/v$1/sesh_$1_linux_arm64.deb"
      sudo dpkg -i "$d/sesh.deb" >/dev/null; rm -rf "$d"' "$SESH_V" || stop "sesh" "download or install failed"
  row "sesh" changed "installed $SESH_V"
fi

if [ "$(lazygit_has)" = yes ]; then row "lazygit" ok "already $LAZYGIT_V"
else
  vm 'set -e; d="$(mktemp -d)"; curl -fsSL -o "$d/lg.tgz" "https://github.com/jesseduffield/lazygit/releases/download/v$1/lazygit_$1_linux_arm64.tar.gz"
      tar -xzf "$d/lg.tgz" -C "$d" lazygit; sudo install -m 755 "$d/lazygit" /usr/local/bin/lazygit; rm -rf "$d"' "$LAZYGIT_V" || stop "lazygit" "download or install failed"
  row "lazygit" changed "installed $LAZYGIT_V into /usr/local/bin"
fi

if [ "$(cargo_has)" = yes ]; then row "cargo (for tmux-thumbs)" ok "already present"
elif [ "$(thumbs_has)" = yes ]; then row "cargo (for tmux-thumbs)" ok "not needed: tmux-thumbs is already built"
else
  vm 'set -eo pipefail; curl --proto "=https" --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path >/dev/null 2>&1' \
    || stop "cargo (for tmux-thumbs)" "the rustup download or install failed"
  row "cargo (for tmux-thumbs)" changed "rustup installed the minimal toolchain into ~/.cargo and ~/.rustup"
fi

vm 'set -e; mkdir -p ~/.config/tmux/plugins/catppuccin ~/.config/sesh
  if [ -d ~/.config/tmux/plugins/tpm ]; then echo "tpm present"; else git clone -q https://github.com/tmux-plugins/tpm ~/.config/tmux/plugins/tpm; echo "tpm cloned"; fi
  if [ -d ~/.config/tmux/plugins/catppuccin/tmux ]; then echo "catppuccin present"; else git clone -q -b "$1" --depth 1 https://github.com/catppuccin/tmux.git ~/.config/tmux/plugins/catppuccin/tmux; echo "catppuccin cloned"; fi' "$CATPPUCCIN_TAG" \
  | while read -r l; do case "$l" in *present) row "${l% present}" ok "already present" ;; *) row "${l% cloned}" changed "cloned" ;; esac; done \
  || stop "tpm and theme" "git clone failed"

if [ "$(old_conf)" = present ]; then
  vm 'set -e; b=~/.tmux.conf.before-oracle-vm-playbook; [ -e "$b" ] && b="$b.$(date +%Y%m%d-%H%M%S)"; mv ~/.tmux.conf "$b"; echo "${b#"$HOME"/}"' \
    | { read -r b || exit 1; row "no ~/.tmux.conf" changed "your old ~/.tmux.conf is now ~/$b (tmux loaded it as well as the new file)"; } \
    || stop "no ~/.tmux.conf" "could not move it aside"
else row "no ~/.tmux.conf" ok; fi

r="$(put "$CFG/tmux.conf" .config/tmux/tmux.conf 644)" || stop "~/.config/tmux/tmux.conf" "could not write it"; [ "$r" = same ] && row "~/.config/tmux/tmux.conf" ok "already the same" || row "~/.config/tmux/tmux.conf" changed "$r"
r="$(put "$CFG/sesh.toml" .config/sesh/sesh.toml 644)" || stop "~/.config/sesh/sesh.toml" "could not write it"; [ "$r" = same ] && row "~/.config/sesh/sesh.toml" ok "already the same" || row "~/.config/sesh/sesh.toml" changed "$r"

# Plugins: the plugin manager needs a tmux server. Use the running one (reload the config into it) or a
# short-lived detached one. A running server is never killed: open sessions must survive a re-run.
m="$(plugins_missing)"
vm 'set -e; if tmux ls >/dev/null 2>&1; then tmux source-file ~/.config/tmux/tmux.conf; ~/.config/tmux/plugins/tpm/bin/install_plugins >/dev/null; echo "reloaded the config into the running tmux"
  else tmux -f ~/.config/tmux/tmux.conf new-session -d -s playbook-install; ~/.config/tmux/plugins/tpm/bin/install_plugins >/dev/null; tmux kill-session -t playbook-install; echo "no tmux was running"; fi' \
  | { read -r l || exit 1; [ -n "$m" ] && row "plugins" changed "installed: $m; $l" || row "plugins" ok "$l"; } \
  || stop "plugins" "the plugin manager failed"

if [ "$(thumbs_has)" = yes ]; then row "tmux-thumbs built" ok "already built"
else
  T=1500 vm 'set -e; cd ~/.config/tmux/plugins/tmux-thumbs && ~/.cargo/bin/cargo build --release >/dev/null 2>&1' || true
  [ "$(thumbs_has)" = yes ] && row "tmux-thumbs built" changed "compiled on the VM" || row "tmux-thumbs built" FAIL "cargo build failed or did not produce target/release/thumbs"
fi

exit "$fail"
