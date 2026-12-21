#!/usr/bin/env bash
# baseline.sh - the first things a fresh Ubuntu VM needs: current packages, a few everyday tools, automatic security
# updates, swap, the time zone and, if you ask for it, Docker. Runs ON the VM as the image's login user (it uses sudo -n,
# which Oracle's Ubuntu images allow without a password). You do not copy it to the VM: it is sent over ssh from the laptop.
# Usage (on the laptop, from the repository root, after `. ./my.env`):
#   timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/baseline.sh     (default, read-only; exit 0 only if every row is ok)
#   timeout 1800 ssh -o BatchMode=yes "$VM" "bash -s -- --apply --tz $TZ_NAME" < scripts/baseline.sh   (safe to run twice)
# Options (any mode):
#   --swap-gb N        size of the swap file /swapfile in GiB (default 4)
#   --tz <name>        time zone, a name from `timedatectl list-timezones`; without it the time zone is left as it is
#                      and shown as an info row
#   --with-docker      --apply also installs Docker Engine. Read the two warnings below first.
#                      --check checks the Docker items whenever Docker is installed, with or without this option.
#
# Items, in plain words:
#  a. Packages: the package lists are refreshed and every pending upgrade is applied (apt-get --with-new-pkgs upgrade:
#     it also installs a new package an upgrade needs, such as a kernel with a new ABI, and removes nothing), then a few tools
#     are installed: ca-certificates curl gnupg lsb-release build-essential htop jq unzip rsync unattended-upgrades.
#     An upgrade can bring a new kernel; the row "reboot required" says so, and this script never reboots.
#  b. Automatic security updates: /etc/apt/apt.conf.d/20auto-upgrades turns them on and unattended-upgrades runs.
#  c. Swap: an Always Free VM has little memory for what it may run; a swap file of --swap-gb GiB (/swapfile, mode 600,
#     in /etc/fstab) keeps a short peak from killing a process. vm.swappiness=10 (in /etc/sysctl.d/60-swappiness.conf)
#     tells the kernel to use it only when memory is really short.
#  d. Time zone, only with --tz.
#  e. Docker, only with --with-docker: Docker Engine from Docker's own apt repository (download.docker.com), the login user
#     in group docker, and log size limits (json-file, 10m x 3 per container) in /etc/docker/daemon.json, written before
#     Docker is installed so the first start already uses them; an existing daemon.json with other content is left alone.
#     Two warnings. --with-docker adds a third-party package source to apt: from then on, apt trusts packages signed by
#     Docker's key as much as Ubuntu's own. And a member of group docker can start a container that mounts / and so can
#     do anything root can: being in group docker is as good as root. The group takes effect at your next login.
# Never reboots, never restarts Docker itself (the upgrade is not stopped from upgrading Docker's packages),
# installs no language runtime, downloads nothing except through apt (and, with --with-docker, Docker's signing key from
# download.docker.com).
# No --revert: package upgrades are not taken back (apt cannot do that safely). The swap file and the time zone can be:
#   sudo swapoff /swapfile; sudo sed -i '\|^/swapfile |d' /etc/fstab; sudo rm -f /swapfile /etc/sysctl.d/60-swappiness.conf; sudo sysctl -w vm.swappiness=60
#   (each part runs even if the one before fails, for example swapoff when the swap is not on; 60 is the kernel's default)
#   sudo timedatectl set-timezone <the zone --check showed before>
set -euo pipefail

SWAPFILE="/swapfile"
SWAPPINESS_FILE="/etc/sysctl.d/60-swappiness.conf"
AUTO_FILE="/etc/apt/apt.conf.d/20auto-upgrades"
ESSENTIALS="ca-certificates curl gnupg lsb-release build-essential htop jq unzip rsync unattended-upgrades"
DOCKER_PKGS="docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin"
DOCKER_KEY="/etc/apt/keyrings/docker.asc"
DOCKER_LIST="/etc/apt/sources.list.d/docker.list"
DAEMON_JSON="/etc/docker/daemon.json"
DAEMON_WANT='{"log-driver":"json-file","log-opts":{"max-size":"10m","max-file":"3"}}'

usage() { echo "usage: $0 [--check|--apply] [--swap-gb N] [--tz <name>] [--with-docker]" >&2; exit 2; }
MODE="check"; MODE_SET=0; SWAP_GB=4; TZ_WANT=""; WITH_DOCKER=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --check|--apply) [ "$MODE_SET" = 0 ] || usage; MODE="${1#--}"; MODE_SET=1 ;;
    --swap-gb) [ "$#" -ge 2 ] || usage; SWAP_GB="$2"; shift ;;
    --tz) [ "$#" -ge 2 ] || usage; TZ_WANT="$2"; shift ;;
    --with-docker) WITH_DOCKER=1 ;;
    *) usage ;;
  esac
  shift
done
[[ "$SWAP_GB" =~ ^[1-9][0-9]?$ ]] || { echo "--swap-gb: '$SWAP_GB' is not a whole number from 1 to 99" >&2; exit 2; }
SWAP_BYTES=$((SWAP_GB * 1024 * 1024 * 1024))
ME=$(id -un)
APT=(sudo -n DEBIAN_FRONTEND=noninteractive apt-get -y -qq -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confold)

BAD=0
row() { printf '  %-38s %s\n' "$1" "$2"; }
hdr() { printf '\n== %s\n' "$*"; }
# item NAME CHECKFN APPLYFN : --check prints ok / MISSING <reason>; --apply prints ok / changed / FAILED <reason>
item() {
  local name="$1" chk="$2" app="$3" why
  if why=$("$chk" 2>&1); then row "$name" ok; return 0; fi
  if [ "$MODE" = check ]; then row "$name" "MISSING${why:+ $(printf '%s' "$why" | tail -1)}"; BAD=$((BAD + 1)); return 0; fi
  if why=$("$app" 2>&1 </dev/null); then
    if why=$("$chk" 2>&1); then row "$name" changed; return 0; fi
    why="(not in place after apply) $why"
  fi
  row "$name" "FAILED $(printf '%s' "$why" | tail -3 | tr '\n' ' ')"; BAD=$((BAD + 1))
}
installed() { local p; for p in "$@"; do dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' || { echo "$p not installed"; return 1; }; done; }

# ---- a. packages ---------------------------------------------------------------------------------
lists_age() { # the last refresh of the package lists, as far as a stamp shows it
  local t; t=$(stat -c %Y /var/lib/apt/periodic/update-success-stamp 2>/dev/null || stat -c %Y /var/cache/apt/pkgcache.bin 2>/dev/null) || { echo "last refresh unknown (no stamp)"; return 0; }
  echo "refreshed $(( ($(date +%s) - t) / 3600 )) h ago"
}
lists_state() { find /var/lib/apt/lists -maxdepth 1 -type f ! -name lock -printf '%f %s %T@\n' 2>/dev/null | sort || true; }
upd_app() { "${APT[@]}" update; }
upg_ok() {
  # simulates the same command as upg_app, so an upgrade that needs a new package is counted, not kept back silently
  local n; n=$(apt-get -s --with-new-pkgs upgrade 2>/dev/null | grep -c '^Inst ' || true)
  [ "$n" = 0 ] || { echo "$n package(s) to upgrade"; return 1; }
}
upg_app() { "${APT[@]}" --with-new-pkgs upgrade; }   # the lists were refreshed just before
ess_ok()  { installed $ESSENTIALS; }
ess_app() { "${APT[@]}" install $ESSENTIALS; }

# ---- b. automatic security updates -----------------------------------------------------------------
AUTO_WANT=$(printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";')
auto_ok()  { [ "$(cat "$AUTO_FILE" 2>/dev/null || true)" = "$AUTO_WANT" ] || { echo "$AUTO_FILE not as wanted"; return 1; }; }
auto_app() { # the .bak is the file as it was before the first change; never overwritten
  if [ -e "$AUTO_FILE" ] && [ ! -e "$AUTO_FILE.bak" ]; then
    sudo -n cp -p "$AUTO_FILE" "$AUTO_FILE.bak" || { echo "could not copy $AUTO_FILE to $AUTO_FILE.bak; not changed"; return 1; }
  fi
  printf '%s\n' "$AUTO_WANT" | sudo -n tee "$AUTO_FILE" >/dev/null
}
uu_ok()  { [ "$(systemctl is-enabled unattended-upgrades 2>/dev/null || true)" = enabled ] && systemctl is-active --quiet unattended-upgrades || { echo "not enabled and active"; return 1; }; }
uu_app() { sudo -n systemctl enable --now unattended-upgrades; }

# ---- c. swap -------------------------------------------------------------------------------------
swapfile_ok() {
  [ "$(sudo -n stat -c '%s %a' "$SWAPFILE" 2>/dev/null || true)" = "$SWAP_BYTES 600" ] || { echo "$SWAPFILE missing, or not $SWAP_GB GiB and mode 600"; return 1; }
  swapon --noheadings --show=NAME | grep -qx "$SWAPFILE" || { echo "$SWAPFILE not in use"; return 1; }
}
swapfile_app() {
  if [ -e "$SWAPFILE" ] && [ "$(sudo -n stat -c %s "$SWAPFILE")" != "$SWAP_BYTES" ]; then
    echo "$SWAPFILE exists with another size; take it out by hand first (header of this script), then run again"; return 1
  fi
  [ -e "$SWAPFILE" ] || sudo -n fallocate -l "${SWAP_GB}G" "$SWAPFILE"
  sudo -n chmod 600 "$SWAPFILE"
  sudo -n blkid -p "$SWAPFILE" 2>/dev/null | grep -q 'TYPE="swap"' || sudo -n mkswap "$SWAPFILE" >/dev/null
  swapon --noheadings --show=NAME | grep -qx "$SWAPFILE" || sudo -n swapon "$SWAPFILE"
}
fstab_ok()  { grep -Eq "^$SWAPFILE[[:space:]]+none[[:space:]]+swap[[:space:]]" /etc/fstab || { echo "not in /etc/fstab"; return 1; }; }
fstab_app() { printf '%s none swap sw 0 0\n' "$SWAPFILE" | sudo -n tee -a /etc/fstab >/dev/null; }
swappiness_ok() { # any file under /etc/sysctl.d that sets it counts, and the live value
  grep -qsx 'vm.swappiness *= *10' /etc/sysctl.d/*.conf || { echo "no file in /etc/sysctl.d sets vm.swappiness=10"; return 1; }
  [ "$(sysctl -n vm.swappiness)" = 10 ] || { echo "live value is $(sysctl -n vm.swappiness)"; return 1; }
}
swappiness_app() { printf 'vm.swappiness=10\n' | sudo -n tee "$SWAPPINESS_FILE" >/dev/null; sudo -n sysctl -q -p "$SWAPPINESS_FILE"; }

# ---- d. time zone --------------------------------------------------------------------------------
tz_now() { timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo unknown; }
tz_ok()  { [ "$(tz_now)" = "$TZ_WANT" ] || { echo "is $(tz_now)"; return 1; }; }
tz_app() { sudo -n timedatectl set-timezone "$TZ_WANT"; }
tz_known() { # timedatectl's list; when timedatectl cannot answer, the zone file
  local l
  if l=$(timedatectl list-timezones 2>/dev/null); then grep -qxF "$TZ_WANT" <<< "$l"; else [ -f "/usr/share/zoneinfo/$TZ_WANT" ]; fi
}

# ---- e. docker -----------------------------------------------------------------------------------
dj_content_ok() { sudo -n test -s "$DAEMON_JSON" && sudo -n cat "$DAEMON_JSON" | jq -e '.["log-driver"]=="json-file" and .["log-opts"]["max-size"]=="10m" and .["log-opts"]["max-file"]=="3"' >/dev/null 2>&1; }
dj_ok() {
  dj_content_ok || { echo "$DAEMON_JSON has no log limits"; return 1; }
  if command -v dockerd >/dev/null 2>&1; then sudo -n dockerd --validate --config-file "$DAEMON_JSON" >/dev/null 2>&1 || { echo "dockerd --validate refuses $DAEMON_JSON"; return 1; }; fi
}
dj_app() {
  if sudo -n test -s "$DAEMON_JSON" && ! dj_content_ok; then echo "existing $DAEMON_JSON has other content; left unchanged"; return 1; fi
  sudo -n install -d -m 755 /etc/docker
  printf '%s\n' "$DAEMON_WANT" | sudo -n tee "$DAEMON_JSON" >/dev/null
}
repo_ok() { [ -s "$DOCKER_KEY" ] && grep -qs 'download.docker.com/linux/ubuntu' "$DOCKER_LIST" || { echo "Docker's apt source not set up"; return 1; }; }
repo_app() {
  sudo -n install -m 0755 -d /etc/apt/keyrings
  sudo -n curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$DOCKER_KEY"
  sudo -n chmod a+r "$DOCKER_KEY"
  echo "deb [arch=$(dpkg --print-architecture) signed-by=$DOCKER_KEY] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo -n tee "$DOCKER_LIST" >/dev/null
  "${APT[@]}" update
}
dpkgs_ok()  { installed $DOCKER_PKGS; }
dpkgs_app() { "${APT[@]}" install $DOCKER_PKGS; }
dsvc_ok()  { [ "$(systemctl is-enabled docker 2>/dev/null || true)" = enabled ] && systemctl is-active --quiet docker || { echo "docker not enabled and active"; return 1; }; }
dsvc_app() { sudo -n systemctl enable --now docker; }
dgrp_ok()  { id -nG "$ME" | tr ' ' '\n' | grep -qx docker || { echo "$ME not in group docker"; return 1; }; }
dgrp_app() { sudo -n usermod -aG docker "$ME"; }
docker_uses_limits() {
  local started mt
  started=$(date -d "$(systemctl show docker -p ActiveEnterTimestamp --value)" +%s 2>/dev/null || echo 0)
  mt=$(sudo -n stat -c %Y "$DAEMON_JSON" 2>/dev/null || echo 0)
  if [ "$mt" -gt 0 ] && [ "$started" -gt "$mt" ]; then echo "info: yes (Docker started after the file was written)"
  else echo "info: no, from the next Docker start (not restarted here)"; fi
}

# ---- run -----------------------------------------------------------------------------------------
sudo -n true 2>/dev/null || { echo "sudo -n true fails: this script needs sudo without a password" >&2; exit 1; }
printf '\n== baseline (%s)   %s, %s, user %s\n' "$MODE" "$(. /etc/os-release && echo "$PRETTY_NAME")" "$(uname -m)" "$ME"

hdr "a. packages"
if [ "$MODE" = apply ]; then
  # an earlier package run that was cut off (dpkg --audit lists its packages) is finished before anything else
  if [ -z "$(dpkg --audit 2>/dev/null)" ]; then row "interrupted package run" ok
  elif why=$(sudo -n DEBIAN_FRONTEND=noninteractive dpkg --force-confold --configure -a 2>&1 </dev/null); then row "interrupted package run" changed
  else
    case "$why" in *lock*) why="dpkg is busy, probably the automatic updates; run again in a few minutes" ;; esac
    row "interrupted package run" "FAILED $(printf '%s' "$why" | tail -2 | tr '\n' ' ')"; BAD=$((BAD + 1))
  fi
  lists_before=$(lists_state)
  if why=$(upd_app 2>&1 </dev/null); then
    if [ "$(lists_state)" = "$lists_before" ]; then row "package lists" ok; else row "package lists" changed; fi
  else row "package lists" "FAILED $(printf '%s' "$why" | tail -2 | tr '\n' ' ')"; BAD=$((BAD + 1)); fi
else
  row "package lists" "info: $(lists_age) (--check uses them as they are)"
fi
item "upgrades applied" upg_ok upg_app
item "essentials installed" ess_ok ess_app
row "reboot required" "info: $([ -e /var/run/reboot-required ] && echo yes || echo no)"

hdr "b. automatic security updates"
item "$AUTO_FILE" auto_ok auto_app
item "unattended-upgrades enabled, active" uu_ok uu_app

hdr "c. swap"
item "$SWAPFILE ${SWAP_GB} GiB, mode 600, in use" swapfile_ok swapfile_app
# the fstab line only for a swap file that came on (or a line that is already there)
if [ "$MODE" = check ] || swapfile_ok >/dev/null 2>&1 || fstab_ok >/dev/null 2>&1; then item "$SWAPFILE in /etc/fstab" fstab_ok fstab_app
else row "$SWAPFILE in /etc/fstab" "FAILED not added: the swap file is not in use (row above)"; BAD=$((BAD + 1)); fi
item "vm.swappiness=10 (file and live)" swappiness_ok swappiness_app

hdr "d. time zone"
if [ -n "$TZ_WANT" ]; then
  if tz_known; then item "time zone $TZ_WANT" tz_ok tz_app
  else row "time zone $TZ_WANT" "FAILED not a known time zone (timedatectl list-timezones, or /usr/share/zoneinfo)"; BAD=$((BAD + 1)); fi
else
  row "time zone" "info: $(tz_now) (left as is; --tz <name> sets it)"
fi

hdr "e. docker"
if [ "$WITH_DOCKER" = 1 ] || { [ "$MODE" = check ] && installed docker-ce >/dev/null 2>&1; }; then
  item "log limits in $DAEMON_JSON" dj_ok dj_app
  item "Docker's apt source" repo_ok repo_app
  item "Docker packages installed" dpkgs_ok dpkgs_app
  item "docker enabled, active" dsvc_ok dsvc_app
  item "$ME in group docker" dgrp_ok dgrp_app
  row "running Docker uses the limits" "$(docker_uses_limits)"
elif installed docker-ce >/dev/null 2>&1; then
  row "docker" "info: installed; --apply changes Docker items only with --with-docker"
else
  row "docker" "info: not installed (--with-docker installs it)"
fi

[ "$BAD" = 0 ] || { echo "$BAD row(s) not ok" >&2; exit 1; }
