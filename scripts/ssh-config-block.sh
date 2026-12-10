#!/usr/bin/env bash
# ssh-config-block.sh: adds, replaces, shows or removes one named block of text in your ssh config.
#
# Where it runs: on the laptop. It never connects anywhere.
#
# Usage (from the repository root):
#   bash scripts/ssh-config-block.sh set <block-name> < block.txt   insert the block, or replace the block of that name
#   bash scripts/ssh-config-block.sh show <block-name>              print the block (exit 1 if it is not there)
#   bash scripts/ssh-config-block.sh remove <block-name>            delete the block (nothing to do if it is not there)
#
# The file it edits is $SSH_CONFIG_FILE if that is set, otherwise ~/.ssh/config.
# A block sits between two marker lines, so the script can find it again:
#   # >>> oracle-vm-playbook <block-name> >>>
#   ...the text you gave it...
#   # <<< oracle-vm-playbook <block-name> <<<
# A new block goes at the end of the file. A block that is already there is replaced where it stands.
# Block names used by the playbook: "direct" (the <VM>-direct entry), "main" (the <VM> entry) and
#   "sessions" (the session entries of chapter 06).
#
# What it does besides that:
#   - creates the file (and the folder ~/.ssh) with access for you only (mode 600, folder 700) if it is missing;
#   - before its first change to an existing file, keeps one copy of it next to it as
#     config.before-oracle-vm-playbook (the copy is never overwritten later);
#   - refuses an empty block, a block name other than lower-case letters, digits and "-",
#     and a file whose markers for that name are broken (one missing, doubled, or in the wrong order).
# What it never does: change a line outside its own markers. The one exception is a file whose last
#   line has no line ending: when the block is appended after that line, a line ending is added to it.
set -euo pipefail

CONFIG="${SSH_CONFIG_FILE:-$HOME/.ssh/config}"
BACKUP="$CONFIG.before-oracle-vm-playbook"

usage() { sed -n '6,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
row() { printf '%-28s %-8s %s\n' "$1" "$2" "${3:-}"; }

[ "$#" -eq 2 ] || usage
action="$1"; name="$2"
case "$action" in set|show|remove) ;; *) usage ;; esac
case "$name" in ''|*[!a-z0-9-]*) echo "block name must be lower-case letters, digits and '-': '$name'" >&2; exit 2 ;; esac

BEGIN="# >>> oracle-vm-playbook $name >>>"
END="# <<< oracle-vm-playbook $name <<<"
label="ssh config block $name"

# Where the markers are: "absent", "present", or a reason why they are broken.
marker_state() {
  [ -f "$CONFIG" ] || { echo absent; return; }
  local b e
  b="$(grep -n -x -F -- "$BEGIN" "$CONFIG" | cut -d: -f1 | tr '\n' ' ' || true)"
  e="$(grep -n -x -F -- "$END" "$CONFIG" | cut -d: -f1 | tr '\n' ' ' || true)"
  b="${b% }"; e="${e% }"
  if [ -z "$b" ] && [ -z "$e" ]; then echo absent
  elif [ -n "$b" ] && [ -n "$e" ] && [ "$b" = "${b%% *}" ] && [ "$e" = "${e%% *}" ] && [ "$b" -lt "$e" ]; then echo present
  else echo "broken markers in $CONFIG (start line(s): ${b:-none}; end line(s): ${e:-none}); fix them by hand"
  fi
}

state="$(marker_state)"
case "$state" in absent|present) ;; *) row "$label" FAIL "$state"; exit 1 ;; esac

if [ "$action" = show ]; then
  if [ "$state" = absent ]; then row "$label" MISSING "not in $CONFIG"; exit 1; fi
  awk -v b="$BEGIN" -v e="$END" '$0==b{inb=1} inb{print} $0==e{inb=0}' "$CONFIG"
  exit 0
fi

if [ "$action" = remove ] && [ "$state" = absent ]; then
  row "$label" ok "not in $CONFIG, nothing to remove"; exit 0
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/ssh-config-block.XXXXXX")"
trap 'rm -rf "$work"' EXIT
blockfile="$work/block"; newfile="$work/new"
: > "$blockfile"

if [ "$action" = set ]; then
  text="$(cat)"
  stripped="$(printf '%s' "$text" | tr -d '[:space:]')"
  if [ -z "$stripped" ]; then row "$label" FAIL "the block on standard input is empty; nothing changed"; exit 1; fi
  if printf '%s\n' "$text" | grep -q -E '^# (>>>|<<<) oracle-vm-playbook '; then
    row "$label" FAIL "the block on standard input contains a marker line; give only the text inside"; exit 1
  fi
  printf '%s\n%s\n%s\n' "$BEGIN" "$text" "$END" > "$blockfile"
fi

# Does the file end with a line ending? (An empty or missing file counts as yes.)
hadnl=1
if [ -s "$CONFIG" ] && [ -n "$(tail -c 1 "$CONFIG")" ]; then hadnl=0; fi

# Build the new file. Lines outside the markers are copied as they are; the block is replaced where it
# stands, or appended at the end. The last line keeps or lacks its line ending as before, unless it is ours.
src="$CONFIG"; [ -f "$CONFIG" ] || src=/dev/null
awk -v b="$BEGIN" -v e="$END" -v blk="$blockfile" -v mode="$action" -v hadnl="$hadnl" '
  function emit(s, own) { n++; out[n] = s; mine[n] = own }
  function emit_block(   l) { while ((getline l < blk) > 0) emit(l, 1); close(blk) }
  $0 == b { inb = 1; found = 1; if (mode == "set") emit_block(); next }
  inb && $0 == e { inb = 0; next }
  inb { next }
  { emit($0, 0) }
  END {
    if (mode == "set" && !found) emit_block()
    for (i = 1; i <= n; i++) { printf "%s", out[i]; if (i < n || hadnl || mine[i]) printf "\n" }
  }' "$src" > "$newfile"

if [ -f "$CONFIG" ] && cmp -s "$CONFIG" "$newfile"; then
  row "$label" ok "already as given in $CONFIG, nothing changed"; exit 0
fi

if [ -f "$CONFIG" ]; then
  if [ ! -e "$BACKUP" ]; then
    cp -p "$CONFIG" "$BACKUP"
    row "ssh config backup" changed "copy of the file before this change: $BACKUP"
  fi
  # Write through the existing file, so its permissions (and a symbolic link, if it is one) stay as they are.
  cat "$newfile" > "$CONFIG" || { row "$label" FAIL "could not write $CONFIG; nothing changed"; exit 1; }
else
  dir="$(dirname "$CONFIG")"
  if [ ! -d "$dir" ]; then mkdir -p "$dir"; chmod 700 "$dir"; fi
  (umask 077; cat "$newfile" > "$CONFIG")
  chmod 600 "$CONFIG"
  row "ssh config file" changed "created $CONFIG (mode 600)"
fi

case "$action:$state" in
  set:absent)    row "$label" changed "added at the end of $CONFIG" ;;
  set:present)   row "$label" changed "replaced in $CONFIG" ;;
  remove:present) row "$label" changed "removed from $CONFIG" ;;
esac
