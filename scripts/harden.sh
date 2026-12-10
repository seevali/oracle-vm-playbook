#!/usr/bin/env bash
# harden.sh - closes the doors a fresh cloud VM leaves open. Runs ON the VM as the image's login user (it uses sudo -n, which
# Oracle's Ubuntu images allow without a password). You do not copy it to the VM: it is sent over ssh from the laptop.
# Usage (on the laptop, from the repository root, after `. ./my.env`):
#   timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check'  < scripts/harden.sh   (default, read-only; exit 0 only if every row is ok)
#   timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --apply'  < scripts/harden.sh   (safe to run twice; a row already in place prints ok)
#   timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --revert' < scripts/harden.sh   (removes exactly what --apply added;
#                 when every row is ok, the before-folder is renamed to /root/harden-vm-before-<UTC>-reverted-<UTC>, so the
#                 next --apply records a fresh starting state)
#   The SSH daemon item (4) has its own modes and is NOT part of --apply, because a mistake there locks everyone out:
#   --apply-ssh   then, from the laptop, a FRESH login (ssh -o ControlMaster=no -o ControlPath=none) as every allowed user,
#   --confirm-ssh within 3 minutes, else a timer undoes the change by itself;   --revert-ssh   removes the item.
# Options (any mode): --ssh-users "<name> [<name>...]"  the users SSH lets in (default: the user running this script).
#                       Give the same list to --check and to --apply-ssh.
#                     --expect-listen "<port>[,<port>...]"  ports your own services listen on publicly; --check accepts them.
#
# What this is for, in plain words. Oracle's cloud-side filter (the security list) is the first wall: it decides what reaches
# the VM from the internet. These items are a second wall on the VM itself, in case that filter is ever wrong, against a
# neighbour in the cloud network, and against a misbehaving container:
#  1. Only with Docker installed. Docker's published ports skip the VM's own inbound rules. Docker leaves one chain,
#     DOCKER-USER, empty for the administrator. A chain of ours, VM-GUARD, is jumped to from the top of it and DROPS every
#     packet that arrives on the public network interface (taken from the default route) unless it belongs to a connection
#     the VM started. Containers still reach each other and the host over Docker's own bridge, which this does not touch.
#  2. Only with Docker installed. Containers must not reach Oracle's instance-metadata service (169.254.169.254: facts about
#     the instance and, if the instance ever gets cloud permissions, tokens for them). VM-GUARD drops all container traffic
#     to 169.254.0.0/16 except the name server (Oracle's resolver lives in the same range, port 53), so name resolution keeps
#     working. Because nothing saves our chain across a boot, a system unit (vm-guard.service) re-applies it each time Docker
#     starts or restarts; the rule code lives once, in the helper /usr/local/sbin/vm-guard-rules.sh, used by this script
#     and by the unit. If Docker starts at boot before the VM has a default route, the helper stops ("no default route")
#     and the guard is missing until Docker starts again or --apply runs; only --check shows it. Without Docker, items 1
#     and 2 print one info row and are skipped.
#  3. The same inbound policy for IPv6 as Oracle's image has for IPv4: replies, ICMPv6, loopback, ssh (tcp 22) and
#     DHCPv6 replies (from fe80::/10, udp 547 to 546; they are not replies for connection tracking) are accepted,
#     everything else is refused with an explicit REJECT rule (the chain policy stays ACCEPT, so a flush can never
#     lock anyone out). A VM without a public IPv6 address loses nothing; the day one appears, the gap is already closed.
#     It is written to /etc/iptables/rules.v6 so netfilter-persistent restores it at boot, and only when the live chain
#     holds exactly these rules. Without /etc/iptables or netfilter-persistent, item 3 changes nothing and its row names
#     the package to install, iptables-persistent.
#     This item has never been run on a VM with an IPv6 address.
#  4. SSH daemon (own file /etc/ssh/sshd_config.d/10-vm-hardening.conf; the name sorts before the cloud image's 60-... file
#     because sshd keeps the FIRST value it reads): no root login, only the users of --ssh-users, no X11 forwarding, 30
#     seconds to log in. Not set on purpose: MaxAuthTries (a client offering several keys would be refused), TCP and agent
#     forwarding (you may want to reach a web page on the VM through a forward, or develop on the VM), the listen address.
#     The way back is armed before the file is put in place: transient timer vm-sshd-wayback puts back the file that was
#     there before (a copy, 10-vm-hardening.conf.before-apply-ssh) or removes the file when there was none, and reloads
#     sshd, after 180 s unless --confirm-ssh stops it. If a later part of --apply-ssh fails, the script does that itself.
#  5. Services nothing on a cloud VM uses are disabled: rpcbind (service and socket, port 111; for NFS), ModemManager (for
#     mobile modems; both masked), and every enabled apport unit plus enabled=0 in /etc/default/apport (crash reports can
#     carry the memory of a process that holds secrets). The state before is recorded in the before-folder
#     (services-before.txt); --revert restores exactly that.
#  6. Kernel settings in /etc/sysctl.d/61-vm-hardening.conf, loaded with `sysctl -p <that file>` only: no sending of ICMP
#     redirects, no accepting of IPv6 redirects, no core dumps of privileged programs. net.ipv4.ip_forward is not touched
#     (Docker needs it).
#  7. Drift rows, shown by --check and never changing anything: password login off, every non-loopback listening socket is
#     expected (sshd on its port, the DHCP client on udp 68 and the DHCPv6 client on udp 546, cloudflared on udp, and
#     the ports of --expect-listen),
#     unattended-upgrades runs; two information rows (reboot pending, pending security updates) that never fail the check.
# Files are compared without their comment lines (and a unit's Description line), so wording never fails a check.
# Never restarts Docker, never reboots, never restarts sshd (reload only), never runs netfilter-persistent save, never touches
# the IPv4 INPUT chain, any key file or any chain or rule it did not create. Before its first change --apply saves the
# starting state to /root/harden-vm-before-<UTC>/.
set -euo pipefail

HELPER="/usr/local/sbin/vm-guard-rules.sh"
UNIT_NAME="vm-guard.service"
UNIT_FILE="/etc/systemd/system/$UNIT_NAME"
V6_FILE="/etc/iptables/rules.v6"
V6_MARK="# managed by harden.sh (IPv6 inbound, item 3)"
V6_MARK_MATCH="# managed by harden"   # also matches the mark of an earlier version of this script
BEFORE_GLOB="harden-vm-before-*"
SSH_CONF="/etc/ssh/sshd_config.d/10-vm-hardening.conf"
SSH_PREV="$SSH_CONF.before-apply-ssh"   # not *.conf, so sshd never reads it
WAYBACK="vm-sshd-wayback"
SYSCTL_FILE="/etc/sysctl.d/61-vm-hardening.conf"
APPORT_DEFAULT="/etc/default/apport"
SERVICES_BEFORE="services-before.txt"
SYSCTL_BEFORE="sysctl-before.txt"

usage() {
  echo "usage: $0 [--check|--apply|--revert|--apply-ssh|--confirm-ssh|--revert-ssh] [--ssh-users \"<name> ...\"] [--expect-listen \"<port>,...\"]" >&2
  exit 2
}
MODE="check"; MODE_SET=0; SSH_USERS=""; EXPECT_PORTS=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --check|--apply|--revert|--apply-ssh|--confirm-ssh|--revert-ssh)
      [ "$MODE_SET" = 0 ] || usage; MODE="${1#--}"; MODE_SET=1 ;;
    --ssh-users) [ "$#" -ge 2 ] || usage; SSH_USERS="$2"; shift ;;
    --expect-listen) [ "$#" -ge 2 ] || usage; EXPECT_PORTS="$2"; shift ;;
    *) usage ;;
  esac
  shift
done
[ -n "$SSH_USERS" ] || SSH_USERS=$(id -un)
for u in $SSH_USERS; do
  [[ "$u" =~ ^[a-z_][a-z0-9_-]*$ ]] || { echo "--ssh-users: '$u' is not a valid user name" >&2; exit 2; }
done
SSH_USERS_SORTED=$(printf '%s\n' $SSH_USERS | sort -u | tr '\n' ' ' | sed 's/ $//')
EXPECT_PORTS=$(printf '%s' "$EXPECT_PORTS" | tr ',' ' ')
for p in $EXPECT_PORTS; do
  [[ "$p" =~ ^[0-9]+$ ]] || { echo "--expect-listen: '$p' is not a port number" >&2; exit 2; }
done
HAVE_DOCKER=0
if command -v docker >/dev/null 2>&1; then HAVE_DOCKER=1; fi

# ---- the one source of the guard rules: this text is installed as $HELPER and also run by --check ---------------------
HELPER_TEXT=$(cat <<'HELPER_EOF'
#!/bin/bash
# vm-guard-rules.sh - installed by harden.sh (items 1-2); run by vm-guard.service whenever Docker starts.
# --apply : (re)build chain VM-GUARD in the IPv4 filter table in one atomic step and make sure DOCKER-USER has exactly one
#           jump to it, at the top. --print : the chain's wanted rules, as `iptables -S` shows them. --remove : jump and chain out.
set -euo pipefail
CHAIN="VM-GUARD"
want_rules() {
  local pub ns p
  pub=$(ip -4 route show default | awk '{for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit }}')
  [ -n "$pub" ] || { echo "no default route" >&2; return 1; }
  # (i) anything arriving on the public interface that is not part of a connection the VM started
  echo "-A $CHAIN -i $pub -m conntrack ! --ctstate RELATED,ESTABLISHED -j DROP"
  # (ii) the name server, only where it lies in the link-local range
  for ns in $(awk '$1 == "nameserver" { print $2 }' /run/systemd/resolve/resolv.conf 2>/dev/null); do
    case "$ns" in 169.254.*)
      for p in udp tcp; do echo "-A $CHAIN -d $ns/32 -p $p -m $p --dport 53 -j RETURN"; done ;;
    esac
  done
  # (iii) everything else to the link-local range (instance metadata)
  echo "-A $CHAIN -d 169.254.0.0/16 -j DROP"
  # (iv)
  echo "-A $CHAIN -j RETURN"
}
jumps() { iptables -S DOCKER-USER | grep -c -e "-j $CHAIN\$" || true; }
case "${1:-}" in
  --print) want_rules ;;
  --apply)
    rules=$(want_rules)
    iptables -S DOCKER-USER >/dev/null   # Docker creates DOCKER-USER; fail loudly if it is not there
    # one transaction: declaring the chain with --noflush empties only that chain, then the rules go in
    { echo "*filter"; echo ":$CHAIN - [0:0]"; echo "$rules"; echo "COMMIT"; } | iptables-restore --noflush
    if [ "$(jumps)" != 1 ] || [ "$(iptables -S DOCKER-USER | sed -n '2p')" != "-A DOCKER-USER -j $CHAIN" ]; then
      while iptables -D DOCKER-USER -j "$CHAIN" 2>/dev/null; do :; done
      iptables -I DOCKER-USER 1 -j "$CHAIN"
    fi ;;
  --remove)
    while iptables -D DOCKER-USER -j "$CHAIN" 2>/dev/null; do :; done
    if iptables -S "$CHAIN" >/dev/null 2>&1; then iptables -F "$CHAIN"; iptables -X "$CHAIN"; fi ;;
  *) echo "usage: $0 --apply|--print|--remove" >&2; exit 2 ;;
esac
HELPER_EOF
)

UNIT_TEXT=$(cat <<'UNIT_EOF'
[Unit]
Description=VM guard: firewall rules for container traffic (harden.sh, items 1-2)
After=docker.service
PartOf=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/vm-guard-rules.sh --apply

[Install]
WantedBy=docker.service
UNIT_EOF
)

V6_WANT=$(cat <<'V6_EOF'
-A INPUT -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
-A INPUT -p ipv6-icmp -j ACCEPT
-A INPUT -i lo -j ACCEPT
-A INPUT -p tcp -m tcp --dport 22 -m conntrack --ctstate NEW -j ACCEPT
-A INPUT -s fe80::/10 -p udp -m udp --sport 547 --dport 546 -j ACCEPT
-A INPUT -j REJECT --reject-with icmp6-adm-prohibited
V6_EOF
)
V6_FILE_TEXT="$V6_MARK
*filter
:INPUT ACCEPT [0:0]
:FORWARD ACCEPT [0:0]
:OUTPUT ACCEPT [0:0]
$V6_WANT
COMMIT"

SSH_MARK="# managed by harden.sh (item 4). Sorts before 60-cloudimg-settings.conf: sshd keeps the first value it reads."
SSH_TEXT="$SSH_MARK
PermitRootLogin no
AllowUsers $SSH_USERS
X11Forwarding no
LoginGraceTime 30"

SYSCTL_TEXT=$(cat <<'SYSCTL_EOF'
# managed by harden.sh (item 6)
net.ipv4.conf.all.send_redirects=0
net.ipv4.conf.default.send_redirects=0
net.ipv6.conf.all.accept_redirects=0
net.ipv6.conf.default.accept_redirects=0
fs.suid_dumpable=0
SYSCTL_EOF
)
SYSCTL_KEYS="net.ipv4.conf.all.send_redirects net.ipv4.conf.default.send_redirects net.ipv6.conf.all.accept_redirects net.ipv6.conf.default.accept_redirects fs.suid_dumpable"

BAD=0
# row NAME RESULT: prints one row
row() { printf '  %-24s %s\n' "$1" "$(printf '%s' "$2" | tr '\n' ' ')"; }
# same_text A B: equal once comment lines and a unit's Description line are left out (comment wording is not behaviour)
strip_comments() { printf '%s\n' "$1" | grep -v -e '^#' -e '^Description=' || true; }
same_text() { [ "$(strip_comments "$1")" = "$(strip_comments "$2")" ]; }

# Each check function prints the reason on stdout when it fails and returns non-zero.
before_dir() { sudo -n find /root -maxdepth 1 -type d -name "$BEFORE_GLOB" ! -name '*-reverted-*' | sort | head -1; }
chk_before() { [ -n "$(before_dir)" ] || { echo "no /root/$BEFORE_GLOB folder"; return 1; }; }
app_before() {
  local d
  d="/root/harden-vm-before-$(date -u +%Y%m%dT%H%M%SZ)"
  sudo -n mkdir -m 700 "$d"
  sudo -n bash -c 'iptables-save > "$1/iptables-save.txt"; ip6tables-save > "$1/ip6tables-save.txt"
    for f in /etc/iptables/rules.v4 /etc/iptables/rules.v6; do [ -e "$f" ] && cp -p "$f" "$1/"; done; true' _ "$d"
}

chk_helper() {
  [ -f "$HELPER" ] || { echo "$HELPER missing"; return 1; }
  [ "$(sudo -n stat -c '%U %a' "$HELPER")" = "root 755" ] || { echo "$HELPER not root 755"; return 1; }
  same_text "$(cat "$HELPER")" "$HELPER_TEXT" || { echo "$HELPER differs from this script's text"; return 1; }
}
app_helper() { printf '%s\n' "$HELPER_TEXT" | sudo -n install -m 755 -o root -g root /dev/stdin "$HELPER"; }

chk_chain() {
  local want have
  have=$(sudo -n iptables -S VM-GUARD 2>/dev/null | grep -v '^-N ') || { echo "chain VM-GUARD missing"; return 1; }
  want=$(sudo -n bash -c "$HELPER_TEXT" _ --print) || { echo "cannot compute wanted rules"; return 1; }
  [ "$have" = "$want" ] || { echo "VM-GUARD rules differ from wanted"; return 1; }
}
app_chain() { sudo -n "$HELPER" --apply; }

chk_jump() {
  local n
  n=$(sudo -n iptables -S DOCKER-USER | grep -c -e '-j VM-GUARD$' || true)
  [ "$n" = 1 ] || { echo "$n jumps to VM-GUARD in DOCKER-USER (want 1)"; return 1; }
  [ "$(sudo -n iptables -S DOCKER-USER | sed -n '2p')" = "-A DOCKER-USER -j VM-GUARD" ] || { echo "jump is not the first rule"; return 1; }
}
app_jump() { sudo -n "$HELPER" --apply; }

chk_unit() {
  [ -f "$UNIT_FILE" ] || { echo "$UNIT_FILE missing"; return 1; }
  same_text "$(cat "$UNIT_FILE")" "$UNIT_TEXT" || { echo "$UNIT_FILE differs from this script's text"; return 1; }
}
app_unit() { printf '%s\n' "$UNIT_TEXT" | sudo -n install -m 644 -o root -g root /dev/stdin "$UNIT_FILE"; sudo -n systemctl daemon-reload; }

chk_enabled() { [ "$(systemctl is-enabled "$UNIT_NAME" 2>/dev/null || true)" = enabled ] || { echo "$UNIT_NAME not enabled"; return 1; }; }
app_enabled() { sudo -n systemctl enable "$UNIT_NAME"; }

chk_v6() {
  local have
  have=$(sudo -n ip6tables -S INPUT | grep -v '^-P ')
  [ "$have" = "$V6_WANT" ] || { echo "ip6tables INPUT is not the six wanted rules"; return 1; }
}
app_v6() {
  local have
  have=$(sudo -n ip6tables -S INPUT | grep -v '^-P ' || true)
  if [ -n "$have" ] && [ "$have" != "$V6_WANT" ]; then echo "ip6tables INPUT holds other rules; not touching it"; return 1; fi
  # one transaction, INPUT only (FORWARD belongs to Docker)
  { echo "*filter"; echo ":INPUT ACCEPT [0:0]"; echo "$V6_WANT"; echo "COMMIT"; } | sudo -n ip6tables-restore --noflush
}
# netfilter-persistent loads /etc/iptables/rules.v6 at boot; without it the file would load nothing
v6_ready() { [ -d /etc/iptables ] && [ "$(dpkg-query -W -f='${Status}' netfilter-persistent 2>/dev/null || true)" = "install ok installed" ]; }

chk_v6file() {
  sudo -n grep -qF "$V6_MARK_MATCH" "$V6_FILE" 2>/dev/null || { echo "$V6_FILE is not the wanted file"; return 1; }
  same_text "$(sudo -n cat "$V6_FILE" 2>/dev/null || true)" "$V6_FILE_TEXT" || { echo "$V6_FILE is not the wanted file"; return 1; }
}
app_v6file() {
  local n
  if [ -e "$V6_FILE" ] && ! sudo -n grep -qF "$V6_MARK_MATCH" "$V6_FILE"; then
    n=$(sudo -n grep -c '^-A ' "$V6_FILE" || true)
    if [ "$n" != 0 ]; then echo "$V6_FILE holds $n rules; STOP, not overwriting"; return 1; fi
  fi
  printf '%s\n' "$V6_FILE_TEXT" | sudo -n install -m 644 -o root -g root /dev/stdin "$V6_FILE"
  sudo -n ip6tables-restore --test < "$V6_FILE"
}

# step NAME CHECKFN APPLYFN
step() {
  local name="$1" chk="$2" app="$3" why
  if why=$("$chk" 2>&1); then row "$name" ok; return 0; fi
  if [ "$MODE" = check ]; then row "$name" "NOT OK: $why"; BAD=$((BAD + 1)); return 0; fi
  if why=$("$app" 2>&1 </dev/null) && why=$("$chk" 2>&1); then row "$name" changed; return 0; fi
  row "$name" "FAILED: $(printf '%s' "$why" | tail -3 | tr '\n' ' ')"; BAD=$((BAD + 1))
}

# ---- SSH daemon modes (own modes, never part of --apply) ---------------------------------------------------------------
wayback_armed() {
  sudo -n systemctl is-active --quiet "$WAYBACK.timer" 2>/dev/null || sudo -n systemctl is-active --quiet "$WAYBACK.service" 2>/dev/null
}
ssh_reload() {
  if sudo -n systemctl is-active --quiet ssh; then sudo -n systemctl reload ssh && echo "sshd reloaded"
  else echo "ssh.service is not active: ssh.socket starts it with the new file at the next connection"; fi
}
ssh_show() { sudo -n sshd -T | grep -iE '^(permitrootlogin|allowusers|x11forwarding|logingracetime|passwordauthentication) ' || true; }

if [ "$MODE" = apply-ssh ]; then
  # (a) refuse while an earlier way-back is armed
  if wayback_armed; then echo "a way-back timer ($WAYBACK) of an earlier run is still armed: wait for it or run --confirm-ssh" >&2; exit 1; fi
  # the user running this must be one of the allowed users, or the next login is refused
  case " $SSH_USERS " in *" $(id -un) "*) ;; *) echo "you ($(id -un)) are not in --ssh-users \"$SSH_USERS\"; nothing changed" >&2; exit 1 ;; esac
  if [ "$(sudo -n cat "$SSH_CONF" 2>/dev/null || true)" = "$SSH_TEXT" ]; then
    echo "$SSH_CONF already in place; nothing to do"; ssh_show; exit 0
  fi
  # (b) keep a copy of the file that is there (an earlier, confirmed run), then arm the way back BEFORE the new file is
  #     put in place: it puts that copy back, or removes the file when there was none, and reloads sshd
  sudo -n rm -f "$SSH_PREV"
  if sudo -n test -e "$SSH_CONF"; then
    sudo -n cp -p "$SSH_CONF" "$SSH_PREV" || { echo "could not copy $SSH_CONF; nothing changed" >&2; exit 1; }
    back="mv -f $SSH_PREV $SSH_CONF"; back_words="puts the earlier $SSH_CONF back"
  else
    back="rm -f $SSH_CONF"; back_words="removes $SSH_CONF"
  fi
  sudo -n systemd-run --on-active=180 --timer-property=AccuracySec=1s --unit="$WAYBACK" /bin/sh -c "$back; systemctl reload ssh || true" >/dev/null 2>&1 || {
    sudo -n rm -f "$SSH_PREV"; echo "could not arm the way back; nothing changed" >&2; exit 1; }
  wayback_armed || { sudo -n rm -f "$SSH_PREV"; echo "way-back timer not active; nothing changed" >&2; exit 1; }
  echo "way back armed: $WAYBACK fires in 180 s and $back_words"
  # any failure from here on: put back what was there, stop the timer, say what was done (sshd was not reloaded yet)
  undo_now() {
    local e
    sudo -n rm -f "$SSH_CONF.new" || true
    if e=$(sudo -n /bin/sh -c "$back" 2>&1); then
      sudo -n systemctl stop "$WAYBACK.timer" "$WAYBACK.service" 2>/dev/null || true
      sudo -n systemctl reset-failed "$WAYBACK.service" 2>/dev/null || true
      if wayback_armed; then echo "$SSH_CONF is as it was before this run, but the way-back timer is still armed (it fires within 180 s: a harmless reload)"
      else echo "way back done now: $SSH_CONF is as it was before this run and the timer is stopped"; fi
    else
      echo "could not put back what was there ($e); the way-back timer stays armed and tries again within 180 s"
    fi
  }
  # (c) write to a name sshd ignores, move into place, test the configuration
  { printf '%s\n' "$SSH_TEXT" | sudo -n install -m 644 -o root -g root /dev/stdin "$SSH_CONF.new" && sudo -n mv -f "$SSH_CONF.new" "$SSH_CONF"; } || {
    echo "could not write $SSH_CONF" >&2; undo_now >&2; exit 1; }
  if ! sudo -n sshd -t; then echo "sshd -t failed (the lines above name the file)" >&2; undo_now >&2; exit 1; fi
  # (d) reload (never restart)
  ssh_reload || { echo "reload of ssh failed" >&2; undo_now >&2; exit 1; }
  # (e)
  ssh_show
  echo "run the fresh-login test now, then --confirm-ssh within 3 minutes"
  exit 0
fi

if [ "$MODE" = confirm-ssh ]; then
  wayback_armed || { echo "no way-back timer is armed (it may have fired already): check $SSH_CONF and re-run --apply-ssh" >&2; exit 1; }
  sudo -n systemctl stop "$WAYBACK.timer" "$WAYBACK.service" 2>/dev/null || true
  sudo -n systemctl reset-failed "$WAYBACK.service" 2>/dev/null || true
  sudo -n rm -f "$SSH_PREV"
  # the file --apply-ssh wrote (whatever --ssh-users it was given); this mode needs no --ssh-users
  sudo -n grep -qxF "$SSH_MARK" "$SSH_CONF" 2>/dev/null || { echo "timer stopped, but $SSH_CONF is not in place" >&2; exit 1; }
  ssh_show
  echo "way back stopped; the SSH settings in $SSH_CONF are now permanent"
  exit 0
fi

if [ "$MODE" = revert-ssh ]; then
  sudo -n systemctl stop "$WAYBACK.timer" "$WAYBACK.service" 2>/dev/null || true
  sudo -n rm -f "$SSH_CONF" "$SSH_CONF.new" "$SSH_PREV"
  sudo -n sshd -t
  ssh_reload
  echo "$SSH_CONF removed"
  exit 0
fi

# ---- services (item 5) --------------------------------------------------------------------------------------------------
MASK_UNITS="rpcbind.socket rpcbind.service ModemManager.service"
apport_units() { systemctl list-unit-files 'apport*' --no-legend 2>/dev/null | awk '{print $1}' | grep -v '@'; }
unit_exists() { [ -n "$(systemctl list-unit-files "$1" --no-legend 2>/dev/null)" ]; }
svc_off() { # unit: not active; a systemctl that cannot answer (no bus, no permission) is not read as "not active"
  local s; s=$(systemctl is-active "$1" 2>&1) && { echo "$1 active"; return 1; }
  case "$s" in
    inactive|failed) return 0 ;;
    activating|deactivating|reloading|refreshing) echo "$1 $s"; return 1 ;;
    *) echo "could not ask systemctl about $1: $s"; return 1 ;;
  esac
}

chk_rpc()   { local u; for u in rpcbind.socket rpcbind.service; do unit_exists "$u" && { [ "$(systemctl is-enabled "$u" 2>/dev/null || true)" = masked ] || { echo "$u not masked"; return 1; }; }; done
              svc_off rpcbind.service; }
chk_modem() { ! unit_exists ModemManager.service || [ "$(systemctl is-enabled ModemManager.service 2>/dev/null || true)" = masked ] || { echo "ModemManager not masked"; return 1; }
              svc_off ModemManager.service; }
chk_apport() {
  local u st
  for u in $(apport_units); do
    st=$(systemctl is-enabled "$u" 2>/dev/null || true)
    case "$st" in enabled|enabled-runtime) echo "$u still enabled"; return 1 ;; esac
  done
  grep -qx 'enabled=0' "$APPORT_DEFAULT" 2>/dev/null || { echo "$APPORT_DEFAULT is not enabled=0"; return 1; }
}

record_services() { # once; never overwritten
  local d f u
  d=$(before_dir); [ -n "$d" ] || { echo "no before-folder"; return 1; }
  f="$d/$SERVICES_BEFORE"
  if sudo -n test -e "$f"; then return 0; fi
  { for u in $MASK_UNITS $(apport_units); do unit_exists "$u" && echo "$u $(systemctl is-enabled "$u" 2>/dev/null || true) $(systemctl is-active "$u" 2>/dev/null || true)"; done; true; } | sudo -n tee "$f" >/dev/null || return 1
  if ! sudo -n test -e "$d/apport.default" && ! sudo -n test -e "$d/apport.default.absent"; then
    if [ -f "$APPORT_DEFAULT" ]; then sudo -n cp -p "$APPORT_DEFAULT" "$d/apport.default"; else sudo -n touch "$d/apport.default.absent"; fi
  fi
}
app_rpc() {
  local mounts; mounts=$(findmnt -t nfs,nfs4 -n || true)
  [ -z "$mounts" ] || { echo "an NFS mount exists; rpcbind may be needed: $mounts"; return 1; }
  record_services || return 1
  sudo -n systemctl disable --now rpcbind.socket rpcbind.service 2>&1 || true
  sudo -n systemctl mask rpcbind.socket rpcbind.service
}
app_modem() {
  local m; m=$( { mmcli -L 2>&1 || true; } | grep -c '/Modem/' || true)
  [ "$m" = 0 ] || { echo "a modem is present"; return 1; }
  ! ls /sys/class/net | grep -qE '^ww' || { echo "a wwan interface is present"; return 1; }
  record_services || return 1
  sudo -n systemctl disable --now ModemManager.service 2>&1 || true
  sudo -n systemctl mask ModemManager.service
}
app_apport() {
  local u st
  record_services || return 1
  for u in $(apport_units); do
    st=$(systemctl is-enabled "$u" 2>/dev/null || true)
    case "$st" in enabled|enabled-runtime) sudo -n systemctl disable --now "$u" ;; esac
  done
  if [ -f "$APPORT_DEFAULT" ]; then
    if grep -q '^enabled=' "$APPORT_DEFAULT"; then sudo -n sed -i 's/^enabled=.*/enabled=0/' "$APPORT_DEFAULT"; else echo 'enabled=0' | sudo -n tee -a "$APPORT_DEFAULT" >/dev/null; fi
  else echo 'enabled=0' | sudo -n tee "$APPORT_DEFAULT" >/dev/null; fi
}

# ---- kernel settings (item 6) -------------------------------------------------------------------------------------------
chk_sysctl() {
  local k want have
  same_text "$(cat "$SYSCTL_FILE" 2>/dev/null || true)" "$SYSCTL_TEXT" || { echo "$SYSCTL_FILE is not the wanted file"; return 1; }
  for k in $SYSCTL_KEYS; do
    want=$(grep "^$k=" "$SYSCTL_FILE" | cut -d= -f2); have=$(sysctl -n "$k")
    [ "$have" = "$want" ] || { echo "$k is $have (want $want)"; return 1; }
  done
}
app_sysctl() {
  local d k
  d=$(before_dir); [ -n "$d" ] || { echo "no before-folder"; return 1; }
  if ! sudo -n test -e "$d/$SYSCTL_BEFORE"; then for k in $SYSCTL_KEYS; do echo "$k=$(sysctl -n "$k")"; done | sudo -n tee "$d/$SYSCTL_BEFORE" >/dev/null || return 1; fi
  printf '%s\n' "$SYSCTL_TEXT" | sudo -n install -m 644 -o root -g root /dev/stdin "$SYSCTL_FILE"
  sudo -n sysctl -p "$SYSCTL_FILE" >/dev/null
}

# ---- read-only rows: ssh settings and drift (item 4 values, item 7) ----------------------------------------------------
# ro NAME CHECKFN: like step, but never changes anything; a failure counts
ro() {
  local why
  if why=$("$2" 2>&1); then row "$1" ok; else row "$1" "NOT OK: $why"; BAD=$((BAD + 1)); fi
}
sshd_val() { sudo -n sshd -T 2>/dev/null | awk -v k="$1" '$1 == k { $1 = ""; print substr($0, 2) }' | sort | tr '\n' ' ' | sed 's/ $//'; }
sshd_is() { local h; h=$(sshd_val "$1"); [ "$h" = "$2" ] || { echo "$1 is '$h' (want '$2')"; return 1; }; }
chk_ssh_root()  { sshd_is permitrootlogin no; }
chk_ssh_users() { sshd_is allowusers "$SSH_USERS_SORTED"; }
chk_ssh_x11()   { sshd_is x11forwarding no; }
chk_ssh_grace() { sshd_is logingracetime 30; }
chk_ssh_pw()    { sshd_is passwordauthentication no; }

chk_listen() {
  local proto addr port procs ok bad="" ssh_ports out
  out=$(sudo -n ss -H -tulnp 2>&1) || { echo "could not list the sockets (ss): $out"; return 1; }
  ssh_ports=$(sshd_val port); [ -n "$ssh_ports" ] || ssh_ports=22
  while read -r proto addr procs; do
    case "$addr" in 127.*|"[::1]"*|*%lo:*) continue ;; esac
    port=${addr##*:}; ok=0
    if [ "$proto" = tcp ] && [[ " $ssh_ports " == *" $port "* ]]; then
      case "$procs" in *'"sshd"'*) ok=1 ;; esac
    elif [[ " $EXPECT_PORTS " == *" $port "* ]]; then ok=1
    else
      case "$proto $port" in
        "udp 68"|"udp 546") case "$procs" in *'"systemd-network"'*) ok=1 ;; esac ;;
        udp\ *) case "$procs" in *'"cloudflared"'*) ok=1 ;; esac ;;
      esac
    fi
    [ "$ok" = 1 ] || bad="$bad $proto/$addr(${procs:-no process info})"
  done < <(printf '%s\n' "$out" | awk 'NF {print $1, $5, $7}')
  [ -z "$bad" ] || { echo "unexpected listener(s):$bad"; return 1; }
}
chk_uu() {
  local s; s=$(systemctl is-active unattended-upgrades 2>&1) && return 0
  case "$s" in inactive|failed|activating|deactivating) echo "unattended-upgrades $s" ;; *) echo "could not ask systemctl about unattended-upgrades: $s" ;; esac
  return 1
}

if [ "$MODE" = revert ]; then
  printf '\n== revert\n'
  # rv NAME WORD READBACKFN: WORD only when the read-back succeeds; else FAILED: its reason and the errors collected in $err
  rv() { local why; if why=$("$3" 2>&1); then row "$1" "$2"; else row "$1" "FAILED: $why${err:+ ($err)}"; BAD=$((BAD + 1)); fi; }
  err=$( { sudo -n "$HELPER" --remove 2>/dev/null || sudo -n bash -c "$HELPER_TEXT" _ --remove; } 2>&1 ) || true
  rb_guard() {
    ! sudo -n iptables -S VM-GUARD >/dev/null 2>&1 || { echo "chain VM-GUARD still there"; return 1; }
    ! { sudo -n iptables -S DOCKER-USER 2>/dev/null | grep -q -e '-j VM-GUARD$'; } || { echo "jump to VM-GUARD still in DOCKER-USER"; return 1; }
  }
  rv "guard jump and chain" removed rb_guard
  err=""
  if [ -f "$UNIT_FILE" ]; then
    sudo -n systemctl disable "$UNIT_NAME" >/dev/null 2>&1 || true
    err=$( { sudo -n rm -f "$UNIT_FILE" && sudo -n systemctl daemon-reload; } 2>&1 ) || true
  fi
  rb_unit() { [ ! -e "$UNIT_FILE" ] || { echo "$UNIT_FILE still there"; return 1; }; }
  rv "unit" removed rb_unit
  err=$(sudo -n rm -f "$HELPER" 2>&1) || true
  rb_helper() { [ ! -e "$HELPER" ] || { echo "$HELPER still there"; return 1; }; }
  rv "rule script" removed rb_helper
  v6_have() { sudo -n ip6tables -S INPUT | grep -v '^-P ' || true; }
  have=$(v6_have)
  # the chain as it must be afterwards: everything except one copy of each rule of --apply, wherever it sits
  after=$(awk 'NR == FNR { w[$0] = 1; next } ($0 in w) && !seen[$0]++ { next } { print }' <(printf '%s\n' "$V6_WANT") <(printf '%s\n' "$have"))
  if [ "$after" != "$have" ]; then
    # in reverse order, REJECT first, so a stop part-way never leaves a REJECT without the accepts before it
    err=""
    while read -r r; do
      grep -qxF -- "$r" <<< "$have" || continue
      err=$(sudo -n ip6tables -D INPUT ${r#-A INPUT } 2>&1) || break
    done < <(printf '%s\n' "$V6_WANT" | tac)
    rb_v6() { [ "$(v6_have)" = "$after" ] || { echo "INPUT read back is not the chain without the rules of --apply"; return 1; }; }
    rv "ipv6 input" removed rb_v6
  else
    row "ipv6 input" "info: the rules of --apply are not in INPUT; nothing removed"
  fi
  d=$(before_dir)
  if sudo -n grep -qF "$V6_MARK_MATCH" "$V6_FILE" 2>/dev/null; then
    if [ -n "$d" ] && sudo -n test -e "$d/rules.v6"; then
      err=$(sudo -n cp -p "$d/rules.v6" "$V6_FILE" 2>&1) || true
      rb_v6file() { sudo -n cmp -s "$d/rules.v6" "$V6_FILE" || { echo "$V6_FILE is not the copy in $d"; return 1; }; }
      rv "rules.v6" restored rb_v6file
    else
      err=$(sudo -n rm -f "$V6_FILE" 2>&1) || true
      rb_v6file() { ! sudo -n test -e "$V6_FILE" || { echo "$V6_FILE still there"; return 1; }; }
      rv "rules.v6" removed rb_v6file
    fi
  else
    row "rules.v6" "info: not written by --apply; left as it is"
  fi
  if [ -n "$d" ] && sudo -n test -e "$d/$SERVICES_BEFORE"; then
    err=""
    while read -r u st act; do
      [ "$st" = masked ] && continue          # was masked before: leave it
      e=$(sudo -n systemctl unmask "$u" 2>&1) || err="$err $e"
      if [ "$st" = enabled ]; then
        e=$(sudo -n systemctl enable "$u" 2>&1) || err="$err $e"
        if [ "$act" = active ]; then e=$(sudo -n systemctl start "$u" 2>&1) || err="$err $e"; fi
      fi
    done < <(sudo -n cat "$d/$SERVICES_BEFORE")
    if sudo -n test -e "$d/apport.default"; then e=$(sudo -n cp -p "$d/apport.default" "$APPORT_DEFAULT" 2>&1) || err="$err $e"
    elif sudo -n test -e "$d/apport.default.absent"; then e=$(sudo -n rm -f "$APPORT_DEFAULT" 2>&1) || err="$err $e"; fi
    rb_services() {
      local u st act now
      while read -r u st act; do
        now=$(systemctl is-enabled "$u" 2>&1 || true)
        [ "$now" = "$st" ] || { echo "$u is $now (was $st)"; return 1; }
        if [ "$act" = active ]; then systemctl is-active --quiet "$u" || { echo "$u is not active (was active)"; return 1; }; fi
      done < <(sudo -n cat "$d/$SERVICES_BEFORE")
      if sudo -n test -e "$d/apport.default"; then sudo -n cmp -s "$d/apport.default" "$APPORT_DEFAULT" || { echo "$APPORT_DEFAULT is not the copy in $d"; return 1; }
      elif sudo -n test -e "$d/apport.default.absent"; then [ ! -e "$APPORT_DEFAULT" ] || { echo "$APPORT_DEFAULT still there"; return 1; }; fi
    }
    rv "services" restored rb_services
  else
    row "services" "info: no record of the services in a before-folder; nothing restored"
  fi
  err=""
  if [ -n "$d" ] && sudo -n test -e "$d/$SYSCTL_BEFORE"; then
    while IFS== read -r k v; do e=$(sudo -n sysctl -w "$k=$v" 2>&1 >/dev/null) || err="$err $e"; done < <(sudo -n cat "$d/$SYSCTL_BEFORE")
  fi
  e=$(sudo -n rm -f "$SYSCTL_FILE" 2>&1) || err="$err $e"
  rb_sysctl() {
    local k v
    [ ! -e "$SYSCTL_FILE" ] || { echo "$SYSCTL_FILE still there"; return 1; }
    if [ -n "$d" ] && sudo -n test -e "$d/$SYSCTL_BEFORE"; then
      while IFS== read -r k v; do [ "$(sysctl -n "$k")" = "$v" ] || { echo "$k is $(sysctl -n "$k") (was $v)"; return 1; }; done < <(sudo -n cat "$d/$SYSCTL_BEFORE")
    fi
  }
  rv "kernel settings" restored rb_sysctl
  [ "$BAD" = 0 ] || { echo "$BAD row(s) not ok" >&2; exit 1; }
  # all rows ok: this record is used up; the next --apply makes a fresh one
  if [ -n "$d" ]; then
    n="$d-reverted-$(date -u +%Y%m%dT%H%M%SZ)"
    if e=$(sudo -n mv "$d" "$n" 2>&1); then row "before-folder" "info: renamed to $n"
    else row "before-folder" "FAILED: $e"; echo "1 row(s) not ok" >&2; exit 1; fi
  fi
  exit 0
fi

printf '\n== harden (%s)\n' "$MODE"
step "before-save"       chk_before  app_before
if [ "$HAVE_DOCKER" = 1 ]; then
  step "rule script"       chk_helper  app_helper
  step "guard chain"       chk_chain   app_chain
  step "guard jump"        chk_jump    app_jump
  step "unit file"         chk_unit    app_unit
  step "unit enabled"      chk_enabled app_enabled
else
  row "docker guard" "info: Docker not installed, skipped"
fi
if [ "$MODE" = apply ] && ! v6_ready; then
  row "ipv6 input rules" "FAILED: /etc/iptables or netfilter-persistent is missing: install the package iptables-persistent, then run --apply again; item 3 not changed"
  BAD=$((BAD + 1))
else
  step "ipv6 input rules"  chk_v6      app_v6
  # the file is written only when the live chain holds exactly the rules of --apply
  if [ "$MODE" = check ] || chk_v6 >/dev/null 2>&1; then step "rules.v6 file" chk_v6file app_v6file
  else row "rules.v6 file" "FAILED: not written, because ip6tables INPUT is not the six rules (row above)"; BAD=$((BAD + 1)); fi
fi
step "rpcbind off"       chk_rpc     app_rpc
step "modemmanager off"  chk_modem   app_modem
step "apport off"        chk_apport  app_apport
step "sysctl settings"   chk_sysctl  app_sysctl
if sshd_err=$(sudo -n sshd -T 2>&1 >/dev/null); then
  ro "sshd permitrootlogin" chk_ssh_root
  ro "sshd allowusers"      chk_ssh_users
  ro "sshd x11forwarding"   chk_ssh_x11
  ro "sshd logingracetime"  chk_ssh_grace
  ro "sshd passwordauth"    chk_ssh_pw
else
  row "sshd settings" "NOT OK: sshd -T failed: $sshd_err"; BAD=$((BAD + 1))
fi
if [ "$MODE" = check ]; then
  ro "listening sockets"  chk_listen
  ro "unattended-upgrades" chk_uu
  row "reboot-required" "info: $([ -e /var/run/reboot-required ] && echo yes || echo no)"
  row "security updates" "info: $(apt-get -s dist-upgrade 2>/dev/null | grep -c '^Inst.*-security' || true) pending"
fi
[ "$BAD" = 0 ] || { echo "$BAD row(s) not ok" >&2; exit 1; }
