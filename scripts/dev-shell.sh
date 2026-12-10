#!/usr/bin/env bash
# dev-shell.sh: zsh with suggestions, syntax colours and fuzzy history, as the shell inside tmux on the VM.
#
# Where it runs: on the LAPTOP. It reaches the VM over ssh and copies files from config/ in this repository.
#   bash scripts/dev-shell.sh --check "$VM"    changes nothing; one row per item; exit 0 only when every row is ok
#   bash scripts/dev-shell.sh --apply "$VM"    installs and copies; safe to run twice
#
# What --apply does on the VM:
#   - apt packages: zsh zsh-autosuggestions zsh-syntax-highlighting bash-completion fzf zoxide
#   - /etc/dpkg/dpkg.cfg.d/fzf-zsh: Ubuntu Minimal leaves out /usr/share/doc, where fzf keeps its zsh key bindings;
#     this one-line file lets them in, and fzf is reinstalled once so they appear
#   - ~/.zshrc from config/zshrc
#   - a marked block at the end of ~/.bashrc from config/bashrc.dev-shell.sh (replaced on every run; when its
#     start or end marker line is missing, doubled or out of order, nothing is changed and the row says FAIL)
#   A file you already have that differs is not lost: the previous version is kept beside it as
#   <file>.before-oracle-vm-playbook (a later replacement gets a date stamp added), and the row says so.
#
# Downloads: only Ubuntu packages, through apt from the archive the VM is already configured for.
#
# What it never does: change the login shell. It stays bash, because the playbook's cells send bash
# commands over ssh (`ssh "$VM" '...'`) and a zsh login shell would run them under zsh. zsh is started by tmux
# (default-shell in config/tmux.conf) and by the ssh session entries of chapter 06.
set -euo pipefail

usage() { echo "usage: bash scripts/dev-shell.sh --check|--apply <ssh-alias>"; exit 2; }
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
# vm CODE [ARGS...]: run a bash snippet on the VM, ARGS become $1.. there. vm_in: the same, with this script's stdin.
q() { local c; c="bash -c $(printf '%q' "$1") vm"; shift; [ $# -gt 0 ] && c="$c$(printf ' %q' "$@")"; printf '%s' "$c"; }
vm()    { local c; c="$(q "$@")"; timeout "$T" ssh -n -o BatchMode=yes "$HOST" "$c"; }
vm_in() { local c; c="$(q "$@")"; timeout "$T" ssh -o BatchMode=yes "$HOST" "$c"; }

# --- read-only probes (used by both modes) ---------------------------------------------------------------
PKGS=(zsh zsh-autosuggestions zsh-syntax-highlighting bash-completion fzf zoxide)
missing_pkgs() { vm 'for p in "$@"; do dpkg-query -W -f="\${Status}" "$p" 2>/dev/null | grep -q "ok installed" || printf "%s " "$p"; done; true' "${PKGS[@]}"; }
# file_state LOCAL PATH-UNDER-HOME -> absent | same | differs
file_state() { vm_in 'f="$HOME/$1"; if [ ! -f "$f" ]; then echo absent; elif cmp -s - "$f"; then echo same; else echo differs; fi' "$2" < "$1"; }
block_state() { vm_in 'want="$(cat)"; [ -f ~/.bashrc ] || { echo absent; exit 0; }
  st="^# >>> oracle-vm-playbook dev-shell >>>"; en="^# <<< oracle-vm-playbook dev-shell <<<"
  ns="$(grep -c "$st" ~/.bashrc || true)"; ne="$(grep -c "$en" ~/.bashrc || true)"
  s="$(grep -n "$st" ~/.bashrc | cut -d: -f1 | tr "\n" " ")"; e="$(grep -n "$en" ~/.bashrc | cut -d: -f1 | tr "\n" " ")"; s="${s% }"; e="${e% }"
  if [ "$ns$ne" != 00 ] && { [ "$ns$ne" != 11 ] || [ "$s" -ge "$e" ]; }; then
    echo "broken markers in ~/.bashrc (start line(s): ${s:-none}; end line(s): ${e:-none}); fix them by hand, nothing changed"; exit 0; fi
  have="$(sed -n "/^# >>> oracle-vm-playbook dev-shell >>>/,/^# <<< oracle-vm-playbook dev-shell <<</p" ~/.bashrc)"
  if [ -z "$have" ]; then echo absent; elif [ "$have" = "$want" ]; then echo same; else echo differs; fi' < "$CFG/bashrc.dev-shell.sh"; }
fzf_state() { vm 'if [ -f /usr/share/doc/fzf/examples/key-bindings.zsh ]; then echo present; else echo absent; fi'; }
login_shell() { vm 'getent passwd "$(id -un)" | cut -d: -f7'; }

check_rows() {
  local m s
  m="$(missing_pkgs)"; [ -z "$m" ] && row "packages" ok "${PKGS[*]}" || row "packages" MISSING "$m"
  [ "$(fzf_state)" = present ] && row "fzf zsh key bindings" ok || row "fzf zsh key bindings" MISSING "/usr/share/doc/fzf/examples/key-bindings.zsh"
  s="$(file_state "$CFG/zshrc" .zshrc)"
  case "$s" in same) row "~/.zshrc" ok "same as config/zshrc" ;; absent) row "~/.zshrc" MISSING ;; *) row "~/.zshrc" DIFFERS "not the same as config/zshrc" ;; esac
  s="$(block_state)"
  case "$s" in same) row "~/.bashrc block" ok "same as config/bashrc.dev-shell.sh" ;; absent) row "~/.bashrc block" MISSING ;; broken*) row "~/.bashrc block" FAIL "$s" ;; *) row "~/.bashrc block" DIFFERS ;; esac
  if vm 'command -v zsh >/dev/null && [ -f ~/.zshrc ]' ; then
    vm 'zsh -n ~/.zshrc' >/dev/null 2>&1 && row "~/.zshrc syntax" ok "zsh -n" || row "~/.zshrc syntax" FAIL "zsh -n ~/.zshrc reports an error"
  fi
  s="$(login_shell)"
  case "$s" in */bash) row "login shell" ok "$s (kept on purpose)" ;; *) row "login shell" info "$s; the playbook's ssh commands expect bash, see chapter 06" ;; esac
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
# put LOCAL PATH-UNDER-HOME MODE: write the file; keep a differing previous version beside it.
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

if [ "$(fzf_state)" = present ]; then row "fzf zsh key bindings" ok "already present"
else
  vm 'set -e; echo "path-include=/usr/share/doc/fzf/*" | sudo tee /etc/dpkg/dpkg.cfg.d/fzf-zsh >/dev/null
      sudo DEBIAN_FRONTEND=noninteractive apt-get -y -qq install --reinstall fzf >/dev/null' || stop "fzf zsh key bindings"
  row "fzf zsh key bindings" changed "wrote /etc/dpkg/dpkg.cfg.d/fzf-zsh, reinstalled fzf"
fi

vm 'mkdir -p ~/.cache/zsh' || stop "~/.zshrc" "could not create ~/.cache/zsh"
r="$(put "$CFG/zshrc" .zshrc 644)" || stop "~/.zshrc" "could not write it"
[ "$r" = same ] && row "~/.zshrc" ok "already the same" || row "~/.zshrc" changed "$r"

if [ "$(block_state)" = same ]; then row "~/.bashrc block" ok "already the same"
else
  # The old block is removed only when exactly one start and one end marker are there, in that order.
  r="$(vm_in 'set -e; touch ~/.bashrc; st="^# >>> oracle-vm-playbook dev-shell >>>"; en="^# <<< oracle-vm-playbook dev-shell <<<"
    ns="$(grep -c "$st" ~/.bashrc || true)"; ne="$(grep -c "$en" ~/.bashrc || true)"
    s="$(grep -n "$st" ~/.bashrc | cut -d: -f1 | tr "\n" " ")"; e="$(grep -n "$en" ~/.bashrc | cut -d: -f1 | tr "\n" " ")"; s="${s% }"; e="${e% }"
    if [ "$ns$ne" != 00 ] && { [ "$ns$ne" != 11 ] || [ "$s" -ge "$e" ]; }; then
      echo "broken markers in ~/.bashrc (start line(s): ${s:-none}; end line(s): ${e:-none}); fix them by hand, nothing changed"; exit 3; fi
    b=~/.bashrc.before-oracle-vm-playbook; [ -e "$b" ] && b="$b.$(date +%Y%m%d-%H%M%S)"; cp -p ~/.bashrc "$b"; echo "${b#"$HOME"/}"
    [ "$ns" = 0 ] || sed -i "${s},${e}d" ~/.bashrc
    cat >> ~/.bashrc' < "$CFG/bashrc.dev-shell.sh")" && rc=0 || rc=$?
  # The VM prints the name of the copy as soon as it is made, so a failure after it can name it.
  case "$rc:$r" in
    0:*) row "~/.bashrc block" changed "block written at the end; copy of the file before this change: ~/$r" ;;
    *"broken markers"*) row "~/.bashrc block" FAIL "$r"; exit 1 ;;
    124:*|255:*) row "~/.bashrc block" UNKNOWN "the connection to the VM ended or timed out; run --check to see whether the block was written${r:+ (copy of the file before this change: ~/$r)}"; exit 1 ;;
    *) row "~/.bashrc block" FAIL "could not write ~/.bashrc${r:+; your file before this change is ~/$r}"; exit 1 ;;
  esac
fi

# Load test: an interactive zsh must load the plugins. Runs here, not in --check, because loading ~/.zshrc writes caches.
out="$(vm 'zsh -ic "typeset -f _zsh_autosuggest_start >/dev/null && echo autosuggest-ok; typeset -f _zsh_highlight >/dev/null && echo highlight-ok; whence compdef >/dev/null && echo compinit-ok; whence fzf-file-widget >/dev/null && echo fzf-ok" 2>/dev/null' || true)"
n="$(printf '%s\n' "$out" | grep -c -- '-ok$' || true)"
[ "$n" -eq 4 ] && row "zsh loads plugins" ok "suggestions, highlighting, completion, fzf" || row "zsh loads plugins" FAIL "$(printf '%s' "$out" | tr '\n' ' ')"
s="$(login_shell)"; row "login shell" info "$s (not changed by this script)"
exit "$fail"
