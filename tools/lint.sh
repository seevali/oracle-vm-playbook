#!/usr/bin/env bash
# The check before every commit. Changes nothing. Exit 0 only when every row is ok.
# Run from anywhere:  bash tools/lint.sh
# What it looks for (see CONVENTIONS.md, last section):
#   1. private markers: fixed strings the maintainer never wants in this repository. They live OUTSIDE the repository,
#      one per line, in the file named by PLAYBOOK_PRIVATE_MARKERS (default ~/.config/oracle-vm-playbook/private-markers.txt).
#      Without that file the row prints "info: no marker file" and does not fail.
#   2. public IPv4 addresses that are not documentation addresses, IPv6 addresses other than 2001:db8::/32,
#      link-local and loopback (written with at least three groups, so terminal codes like 4:: pass), e-mail addresses outside example.com/.org/.net and users.noreply.github.com
#      (whatever the part before the @), long identifiers (UUIDs, 32 hex characters, in either case; OCIDs of
#      any realm), tunnel tokens (eyJ...), private-key blocks, Cloudflare Access team names
#      (<team>.cloudflareaccess.com), home folders of a named person (/home, /Users, /mnt/c/Users).
#   3. chapters: front matter present; every `sh` cell has a name starting laptop- or vm-; names unique.
#   4. scripts: bash -n.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MARKERS="${PLAYBOOK_PRIVATE_MARKERS:-$HOME/.config/oracle-vm-playbook/private-markers.txt}"
fail=0
row() { printf '%-34s %-8s %s\n' "$1" "$2" "${3:-}"; [ "$2" = FAIL ] && fail=1; return 0; }

FILES=()  # filled without mapfile, which the bash 3.2 of macOS does not have
while IFS= read -r f; do FILES+=("$f"); done < <(git -C "$ROOT" ls-files --cached --others --exclude-standard | grep -v '^tools/lint\.sh$')
cd "$ROOT" || exit 2
[ "${#FILES[@]}" -gt 0 ] || { row "files" FAIL "no files found"; exit 1; }

# 1. private markers
if [ -r "$MARKERS" ]; then
  hits="$(grep -n -I -i -F -f <(grep -v '^\s*$' "$MARKERS") -- "${FILES[@]}" 2>/dev/null | cut -d: -f1,2 | head -20)"
  if [ -n "$hits" ]; then row "private markers" FAIL "$(echo "$hits" | wc -l) line(s):"; echo "$hits" | sed 's/^/    /'; else row "private markers" ok; fi
else
  row "private markers" info "no marker file at $MARKERS"
fi

# 2. generic patterns
ips2="$(grep -n -I -o -E '\b([0-9]{1,3}\.){3}[0-9]{1,3}\b' -- "${FILES[@]}" 2>/dev/null \
  | grep -v -E ':[0-9]+:(127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|169\.254\.|0\.0\.0\.0|255\.|192\.0\.2\.|198\.51\.100\.|203\.0\.113\.)' | head -10)"
[ -z "$ips2" ] && row "public IP addresses" ok || { row "public IP addresses" FAIL; echo "$ips2" | sed 's/^/    /'; }
ips6="$(grep -n -I -o -i -E '\b[0-9a-f]{1,4}(:[0-9a-f]{1,4}){7}\b|\b([0-9a-f]{1,4}:){2,6}:([0-9a-f]{1,4})?|\b[0-9a-f]{1,4}::[0-9a-f]{1,4}:[0-9a-f]{1,4}\b' -- "${FILES[@]}" 2>/dev/null \
  | grep -v -i -E ':[0-9]+:(2001:0?db8:|fe[89ab][0-9a-f]:)' | head -10)"
[ -z "$ips6" ] && row "public IPv6 addresses" ok || { row "public IPv6 addresses" FAIL; echo "$ips6" | sed 's/^/    /'; }
mails="$(grep -n -I -o -i -E '[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}' -- "${FILES[@]}" 2>/dev/null \
  | grep -v -i -E '@(example\.(com|org|net)|users\.noreply\.github\.com)$' | head -10)"
[ -z "$mails" ] && row "e-mail addresses" ok || { row "e-mail addresses" FAIL; echo "$mails" | sed 's/^/    /'; }
ids="$(grep -n -I -o -i -E '\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b|\b[0-9a-f]{32}\b|ocid1\.[a-z0-9]+\.oc[0-9]+\.[a-z0-9.-]*\.[a-z0-9]{20,}|eyJ[A-Za-z0-9_-]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----|[a-z0-9-]+\.cloudflareaccess\.com' -- "${FILES[@]}" 2>/dev/null | head -10)"
[ -z "$ids" ] && row "account identifiers" ok || { row "account identifiers" FAIL; echo "$ids" | sed 's/^/    /'; }
homes="$(grep -n -I -o -E '(/home|/Users|/mnt/[a-z]/Users)/[A-Za-z0-9._-]+' -- "${FILES[@]}" 2>/dev/null | grep -v -E '/(home|Users)/(ubuntu|opc|user|you|USER)$' | head -10)"
[ -z "$homes" ] && row "named home folders" ok || { row "named home folders" FAIL; echo "$homes" | sed 's/^/    /'; }

# 3. chapters
shopt -s nullglob
chapters=(playbook/*.md)
if [ "${#chapters[@]}" -eq 0 ]; then row "chapters" info "none yet"; else
  bad=""
  for f in "${chapters[@]}"; do
    [ "$(head -1 "$f")" = "---" ] && sed -n '2,6p' "$f" | grep -q '^cwd: \.\.$' || bad="$bad $f"
  done
  [ -z "$bad" ] && row "chapter front matter" ok "${#chapters[@]} chapter(s)" || row "chapter front matter" FAIL "missing or without 'cwd: ..':$bad"
  # sh fences: opening line starts with ```sh ; must carry "name":"laptop-..." or "name":"vm-..."
  unnamed="$(grep -n -E '^```(sh|bash|shell)\b' "${chapters[@]}" | grep -v -E '"name":"(laptop|vm)-[a-z0-9-]+"' | head -10)"
  [ -z "$unnamed" ] && row "cell names" ok || { row "cell names" FAIL "sh cell without a laptop-/vm- name:"; echo "$unnamed" | sed 's/^/    /'; }
  dups="$(grep -h -o -E '"name":"[a-z0-9-]+"' "${chapters[@]}" | sort | uniq -d | head -10)"
  [ -z "$dups" ] && row "cell names unique" ok "$(grep -h -o -E '"name":"[a-z0-9-]+"' "${chapters[@]}" | wc -l) cell(s)" || { row "cell names unique" FAIL; echo "$dups" | sed 's/^/    /'; }
fi

# 4. scripts
bad=""
for s in scripts/*.sh tools/*.sh; do bash -n "$s" 2>/dev/null || bad="$bad $s"; done
[ -z "$bad" ] && row "scripts parse (bash -n)" ok || row "scripts parse (bash -n)" FAIL "$bad"

[ "$fail" -eq 0 ] && echo "RESULT: ok" || echo "RESULT: FAIL"
exit "$fail"
