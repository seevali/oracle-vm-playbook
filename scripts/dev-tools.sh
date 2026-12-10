#!/usr/bin/env bash
# dev-tools.sh: an editor and command line tools on the VM: Neovim with LazyVim, ripgrep, fd, bat, eza, delta,
# btop, lazydocker, atuin, and the helper vm-edit that opens an editor layout in tmux.
#
# Where it runs: on the LAPTOP. It reaches the VM over ssh and copies config/vm-edit from this repository.
#   bash scripts/dev-tools.sh --check "$VM"                       changes nothing; one row per item; exit 0 only when every row is ok
#   bash scripts/dev-tools.sh --apply "$VM"                       installs; safe to run twice
#   bash scripts/dev-tools.sh --apply "$VM" --with-claude-code    the same, and installs Claude Code (off by default)
#
# What --apply does on the VM:
#   - apt packages: git ripgrep fd-find bat eza git-delta btop; links ~/.local/bin/fd and ~/.local/bin/bat, because
#     Ubuntu names those programs fdfind and batcat
#   - Neovim into /opt/nvim-linux-arm64, linked as /usr/local/bin/nvim (Ubuntu's own Neovim is too old for LazyVim)
#   - LazyVim's starter configuration into ~/.config/nvim, only when that folder does not exist yet (yours is kept),
#     then its plugins are downloaded once without a screen ("headless")
#   - lazydocker and atuin into /usr/local/bin; atuin imports your existing shell history once
#   - git settings, each only when you have not set it: core.pager=delta, interactive.diffFilter, delta.navigate,
#     merge.conflictStyle=zdiff3. Your git name and e-mail are not touched.
#   - ~/.local/bin/vm-edit from config/vm-edit, and the folder ~/projects that it opens
#   A vm-edit you already have that differs is kept beside it as vm-edit.before-oracle-vm-playbook.
#
# Downloads from the internet (versions pinned; these are the ones that ran on 2026-12-04):
#   - Neovim 0.12.7      https://github.com/neovim/neovim/releases/download/v0.12.7/nvim-linux-arm64.tar.gz
#   - LazyVim starter    git clone https://github.com/LazyVim/starter; the first sync then clones LazyVim's plugins
#                        from GitHub (about 30 repositories)
#   - lazydocker 0.25.2  https://github.com/jesseduffield/lazydocker/releases/download/v0.25.2/lazydocker_0.25.2_Linux_arm64.tar.gz
#   - atuin 18.26.0      https://github.com/atuinsh/atuin/releases/download/v18.26.0/atuin-aarch64-unknown-linux-gnu.tar.gz
#   - only with --with-claude-code: Claude Code, by its install script https://claude.ai/install.sh run with bash
#     (official instructions: https://docs.anthropic.com/en/docs/claude-code/setup). Signing in is a step you do
#     yourself afterwards: run `claude` on the VM and follow the link it prints.
#   Plus Ubuntu packages through apt.
#
# What it never does: replace an existing ~/.config/nvim, change git settings you have set, change the login shell.
set -euo pipefail

usage() { echo "usage: bash scripts/dev-tools.sh --check|--apply <ssh-alias> [--with-claude-code]"; exit 2; }
MODE=--check; HOST=""; CLAUDE=no
for a in "$@"; do
  case "$a" in --check|--apply) MODE="$a" ;; --with-claude-code) CLAUDE=yes ;; -h|--help) usage ;; -*) usage ;; *) HOST="$a" ;; esac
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

NVIM_V=0.12.7
LAZYDOCKER_V=0.25.2
ATUIN_V=18.26.0
PKGS=(git ripgrep fd-find bat eza git-delta btop)
GITCFG=(core.pager delta interactive.diffFilter "delta --color-only" delta.navigate true merge.conflictStyle zdiff3)

# --- read-only probes (used by both modes) ---------------------------------------------------------------
missing_pkgs() { vm 'for p in "$@"; do dpkg-query -W -f="\${Status}" "$p" 2>/dev/null | grep -q "ok installed" || printf "%s " "$p"; done; true' "${PKGS[@]}"; }
file_state() { vm_in 'f="$HOME/$1"; if [ ! -f "$f" ]; then echo absent; elif cmp -s - "$f"; then echo same; else echo differs; fi' "$2" < "$1"; }
arch()       { vm 'dpkg --print-architecture'; }
links_ok()   { vm '[ -L ~/.local/bin/fd ] && [ -L ~/.local/bin/bat ] && echo yes || echo no'; }
nvim_has()   { vm '/usr/local/bin/nvim --version 2>/dev/null | head -1 | grep -qF "v$1" && echo yes || echo no' "$NVIM_V"; }
nvim_conf()  { vm '[ -d ~/.config/nvim ] && echo yes || echo no'; }
lazy_count() { vm 'n=0; [ -d ~/.local/share/nvim/lazy ] && n="$(ls ~/.local/share/nvim/lazy | wc -l)"; echo "$n"'; }
bin_has()    { vm '"/usr/local/bin/$1" --version 2>/dev/null | grep -qF "$2" && echo yes || echo no' "$1" "$2"; }
atuin_db()   { vm '[ -f ~/.atuin/data/history.db ] || [ -f ~/.local/share/atuin/history.db ] && echo yes || echo no'; }
git_unset()  { vm 'set -- "$@"; while [ $# -ge 2 ]; do [ -n "$(git config --global --get "$1" 2>/dev/null)" ] || printf "%s " "$1"; shift 2; done; true' "${GITCFG[@]}"; }
projects()   { vm '[ -d ~/projects ] && echo yes || echo no'; }
claude_has() { vm '[ -x ~/.local/bin/claude ] || command -v claude >/dev/null && echo yes || echo no'; }

check_rows() {
  local m n
  [ "$(arch)" = arm64 ] && row "architecture" ok arm64 || row "architecture" FAIL "this script downloads ARM (arm64) builds"
  m="$(missing_pkgs)"; [ -z "$m" ] && row "packages" ok "${PKGS[*]}" || row "packages" MISSING "$m"
  [ "$(links_ok)" = yes ] && row "fd and bat links" ok "~/.local/bin" || row "fd and bat links" MISSING
  [ "$(nvim_has)" = yes ] && row "neovim" ok "$NVIM_V" || row "neovim" MISSING "want $NVIM_V in /usr/local/bin"
  [ "$(nvim_conf)" = yes ] && row "~/.config/nvim" ok "present (kept as it is)" || row "~/.config/nvim" MISSING
  n="$(lazy_count)"; [ "$n" -ge 20 ] && row "neovim plugins" ok "$n synced" || row "neovim plugins" MISSING "$n synced, expect 20 or more"
  [ "$(bin_has lazydocker "$LAZYDOCKER_V")" = yes ] && row "lazydocker" ok "$LAZYDOCKER_V" || row "lazydocker" MISSING "want $LAZYDOCKER_V"
  [ "$(bin_has atuin "$ATUIN_V")" = yes ] && row "atuin" ok "$ATUIN_V" || row "atuin" MISSING "want $ATUIN_V"
  [ "$(atuin_db)" = yes ] && row "atuin history" ok "imported" || row "atuin history" MISSING
  m="$(git_unset)"; [ -z "$m" ] && row "git settings" ok "all four set (yours or ours)" || row "git settings" MISSING "unset: $m"
  case "$(file_state "$CFG/vm-edit" .local/bin/vm-edit)" in
    same) row "~/.local/bin/vm-edit" ok "same as config/vm-edit" ;; absent) row "~/.local/bin/vm-edit" MISSING ;; *) row "~/.local/bin/vm-edit" DIFFERS "not the same as config/vm-edit" ;;
  esac
  [ "$(projects)" = yes ] && row "~/projects" ok || row "~/projects" MISSING
  if [ "$CLAUDE" = yes ]; then
    [ "$(claude_has)" = yes ] && row "claude code" ok || row "claude code" MISSING
  else
    [ "$(claude_has)" = yes ] && row "claude code" info "installed" || row "claude code" info "not installed (optional: --with-claude-code)"
  fi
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

m="$(missing_pkgs)"
if [ -n "$m" ]; then
  vm 'sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq update >/dev/null && sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq install "$@" >/dev/null' "${PKGS[@]}" || stop "packages" "apt-get failed on the VM"
  row "packages" changed "installed: $m"
else row "packages" ok "already installed"; fi

if [ "$(links_ok)" = yes ]; then row "fd and bat links" ok "already present"
else vm 'set -e; mkdir -p ~/.local/bin; ln -sf /usr/bin/fdfind ~/.local/bin/fd; ln -sf /usr/bin/batcat ~/.local/bin/bat' || stop "fd and bat links"; row "fd and bat links" changed "~/.local/bin/fd, ~/.local/bin/bat"; fi

if [ "$(nvim_has)" = yes ]; then row "neovim" ok "already $NVIM_V"
else
  vm 'set -e; d="$(mktemp -d)"; curl -fsSL -o "$d/nvim.tgz" "https://github.com/neovim/neovim/releases/download/v$1/nvim-linux-arm64.tar.gz"
      s="$(sudo mktemp -d /opt/nvim-new.XXXXXX)"; sudo tar -C "$s" -xzf "$d/nvim.tgz" || { sudo rm -rf "$s" "$d"; exit 1; }
      sudo rm -rf /opt/nvim-linux-arm64; sudo mv "$s/nvim-linux-arm64" /opt/; sudo rm -rf "$s"
      sudo ln -sf /opt/nvim-linux-arm64/bin/nvim /usr/local/bin/nvim; rm -rf "$d"' "$NVIM_V" || stop "neovim" "download or unpack failed"
  row "neovim" changed "installed $NVIM_V into /opt/nvim-linux-arm64"
fi

if [ "$(nvim_conf)" = yes ]; then row "~/.config/nvim" ok "present, kept as it is"
else vm 'set -e; git clone -q https://github.com/LazyVim/starter ~/.config/nvim; rm -rf ~/.config/nvim/.git' || stop "~/.config/nvim" "git clone of the LazyVim starter failed"; row "~/.config/nvim" changed "LazyVim starter copied; it is your configuration now"; fi

n="$(lazy_count)"
if [ "$n" -ge 20 ]; then row "neovim plugins" ok "$n already synced"
else
  T=1200 vm '/usr/local/bin/nvim --headless "+Lazy! sync" +qa >/dev/null 2>&1 || true'
  n="$(lazy_count)"; [ "$n" -ge 20 ] && row "neovim plugins" changed "$n synced" || row "neovim plugins" FAIL "only $n after the sync; start nvim once and watch :Lazy"
fi

if [ "$(bin_has lazydocker "$LAZYDOCKER_V")" = yes ]; then row "lazydocker" ok "already $LAZYDOCKER_V"
else
  vm 'set -e; d="$(mktemp -d)"; curl -fsSL -o "$d/ld.tgz" "https://github.com/jesseduffield/lazydocker/releases/download/v$1/lazydocker_$1_Linux_arm64.tar.gz"
      tar -C "$d" -xzf "$d/ld.tgz" lazydocker; sudo install -m 755 "$d/lazydocker" /usr/local/bin/lazydocker; rm -rf "$d"' "$LAZYDOCKER_V" || stop "lazydocker" "download or install failed"
  row "lazydocker" changed "installed $LAZYDOCKER_V"
fi

if [ "$(bin_has atuin "$ATUIN_V")" = yes ]; then row "atuin" ok "already $ATUIN_V"
else
  vm 'set -e; d="$(mktemp -d)"; curl -fsSL -o "$d/a.tgz" "https://github.com/atuinsh/atuin/releases/download/v$1/atuin-aarch64-unknown-linux-gnu.tar.gz"
      tar -C "$d" -xzf "$d/a.tgz"; b="$(find "$d" -name atuin -type f | head -1)"; sudo install -m 755 "$b" /usr/local/bin/atuin; rm -rf "$d"' "$ATUIN_V" || stop "atuin" "download or install failed"
  row "atuin" changed "installed $ATUIN_V"
fi
if [ "$(atuin_db)" = yes ]; then row "atuin history" ok "already imported"
else T=600 vm '/usr/local/bin/atuin import auto >/dev/null 2>&1 || true'; [ "$(atuin_db)" = yes ] && row "atuin history" changed "existing history imported" || row "atuin history" FAIL "atuin import auto made no database"; fi

m="$(git_unset)"
if [ -z "$m" ]; then row "git settings" ok "already set"
else vm 'set -e; while [ $# -ge 2 ]; do [ -n "$(git config --global --get "$1" 2>/dev/null)" ] || git config --global "$1" "$2"; shift 2; done' "${GITCFG[@]}" || stop "git settings"; row "git settings" changed "set: $m"; fi

r="$(vm_in 'set -e; f="$HOME/.local/bin/vm-edit"; t="$(mktemp)"; cat > "$t"; mkdir -p ~/.local/bin ~/projects
  if [ -f "$f" ] && cmp -s "$t" "$f"; then rm -f "$t"; echo same; exit 0; fi
  if [ -e "$f" ]; then b="$f.before-oracle-vm-playbook"; [ -e "$b" ] && b="$b.$(date +%Y%m%d-%H%M%S)"; cp -p "$f" "$b"; echo "replaced; your previous file is kept as ${b#"$HOME"/}"; else echo written; fi
  install -m 755 "$t" "$f"; rm -f "$t"' < "$CFG/vm-edit")" || stop "~/.local/bin/vm-edit" "could not write it"
[ "$r" = same ] && row "~/.local/bin/vm-edit" ok "already the same" || row "~/.local/bin/vm-edit" changed "$r"
row "~/projects" ok "present"

if [ "$CLAUDE" = yes ]; then
  if [ "$(claude_has)" = yes ]; then row "claude code" ok "already installed"
  else T=600 vm 'set -e; curl -fsSL https://claude.ai/install.sh | bash >/dev/null 2>&1' || true
    [ "$(claude_has)" = yes ] && row "claude code" changed "installed; sign in by running claude on the VM" || row "claude code" FAIL "the installer did not leave ~/.local/bin/claude"
  fi
else row "claude code" info "skipped (add --with-claude-code to install it)"; fi
exit "$fail"
