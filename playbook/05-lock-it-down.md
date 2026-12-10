---
cwd: ..
shell: bash
---

# 05 Lock it down

Checked on: 2026-12-10, `scripts/harden.sh --check` run against one Ubuntu 24.04 arm64 VM on Oracle Cloud, where the same items had been applied by the script this one is made from on 2026-12-09 and survived a reboot with every check row `ok`. Not yet walked through by a newcomer. The modes `--apply`, `--revert`, `--apply-ssh`, `--confirm-ssh` and `--revert-ssh` of `scripts/harden.sh` were run in throwaway containers on 2026-12-10, not yet on a fresh VM; the later fixes to the SSH way back, the undo on failure and the timer were tested without a real systemd: you are among the first to run them on a VM. The way back for each is in Undo, and the SSH step is built to undo itself if you do not confirm it.

- **You need:** chapters 03 and 04 done: `ssh "$VM"` goes through the Cloudflare Tunnel and port 22 is closed in Oracle's security list. If you installed Docker in chapter 03, it is running.
- **You get:** a second wall on the VM itself: fewer services, stricter SSH, IPv6 closed, Docker's ports guarded; and proof from outside that nothing answers.
- **Time:** about 30 minutes.
- **Where:** the laptop; most cells reach the VM over ssh.

## Why harden a machine nothing can reach

After chapter 04 nothing on the internet reaches the VM: Oracle's **security list** (the cloud-side filter in front of the VM) lets no connection in, and SSH arrives through the tunnel. That is the first wall. This chapter builds a second one on the VM itself, for three cases the first wall does not cover:

- **The security list is one setting in a web console.** A wrong click, a rule added for a quick test and forgotten, and a port is open to the whole internet. The VM should then still meet the visitor with a locked door.
- **Neighbours.** A second machine you add later to the same cloud network may be let in by rules you write for it. If that machine is ever broken into, it should not find an easy way to this one.
- **Containers.** If you run Docker, a container is a program you did not write. Docker's published ports go around the VM's own inbound rules, and a container could ask Oracle's metadata service (an address every cloud VM can reach, which answers questions about the instance) for facts about your account.

The script `scripts/harden.sh` does this in small, separate items. Each can be checked, and each is taken back by `--revert`. It never reboots, never restarts Docker, and restarts nothing in SSH (it only tells the SSH server to re-read its settings).

## What the items do

| Item | What it does | What it guards against |
|---|---|---|
| 1. Docker guard (only with Docker) | A rule chain `VM-GUARD` at the top of Docker's own `DOCKER-USER` chain drops every packet that arrives on the public network interface unless it answers a connection the VM started. Containers still reach each other. | A container port published by mistake, which Docker would otherwise open to anyone the security list lets through. |
| 2. Metadata block (only with Docker) | The same chain stops containers from reaching `169.254.0.0/16`, Oracle's instance metadata service, except the name server on port 53. A small system unit, `vm-guard.service`, puts the chain back each time Docker starts. | A container reading facts about your instance and, should the instance ever get cloud permissions, the tokens for them. |
| 3. IPv6 inbound | Replies, ICMPv6, loopback, SSH and DHCPv6 replies (how the VM gets an IPv6 address) are accepted on IPv6; everything else is refused. Saved in `/etc/iptables/rules.v6` so it comes back at boot. | The day the VM gets an IPv6 address, every service on it being reachable over IPv6, past the IPv4 rules. |
| 4. SSH daemon (its own step below) | No root login, only the users you name, no X11 forwarding (graphical programs over SSH), 30 seconds to log in. | Guessing attacks on `root` and on other accounts, and idle half-open logins. |
| 5. Unused services off | `rpcbind` (for network file shares, listens on port 111) and `ModemManager` (for mobile modems) are switched off and masked; crash reporting (`apport`) is off. | Services that listen or run for no reason; crash reports that can contain the memory of a program holding secrets. |
| 6. Kernel settings | The VM sends no ICMP redirects and accepts no IPv6 redirects (messages that change where traffic goes); privileged programs leave no core dumps. | A neighbour on the network re-routing the VM's traffic; secrets in crash dumps. |
| 7. Drift rows (check only) | Password login is off; every listening network port is an expected one; automatic updates run; two information rows. | Something changing later without you noticing: a package update, a new program listening on a port. |

What is not changed on purpose: SSH still listens on all addresses of the VM (if the tunnel breaks, reopening port 22 in the console must be enough to get in, chapter 04 "If you are locked out"); the number of login attempts (a laptop that offers several keys would be refused); TCP and agent forwarding (you may want to reach a web page on the VM through SSH); no automatic reboots.

## Step 1. Cell: check (changes nothing)

```sh {"name":"vm-harden-check"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/harden.sh
```

Each row says `ok`, `NOT OK: <reason>` or `info: ...`. On a fresh VM most rows say `NOT OK`: that is the list of what Step 2 will do.

Expect: rows, then a line `N row(s) not ok`.
If not: a `usage:` line means the cell was changed; copy it again.

## Step 2. Cell: apply (everything except SSH)

```sh {"name":"vm-harden-apply"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --apply' < scripts/harden.sh
```

Before its first change, the script saves the starting state in a folder `/root/harden-vm-before-<date and time>/` on the VM (row `before-save`). `--revert` uses it to put back exactly what was there. Each row says `ok` (already so), `changed` or `FAILED: <reason>`. Safe to run twice.

Expect: no `FAILED` row.
If not: the reason is on the row. A row `ipv6 input rules FAILED: /etc/iptables or netfilter-persistent is missing ...` means the package that loads the IPv6 rules at boot is not installed (it was on the VM named in the Checked on line): install it, after `. ./my.env`, with `ssh "$VM" 'sudo DEBIAN_FRONTEND=noninteractive apt-get install -y iptables-persistent'` (general knowledge, not run for this playbook), then run this cell again. Nothing that failed is half done in a way that harms access: SSH is not touched by this cell. Run `--revert` (Undo) if you want the VM back as it was, and note the row in an issue (chapter 07, "Keeping this playbook honest").

## Step 3. Verify: check again

```sh {"name":"vm-harden-check-after-apply"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/harden.sh
```

Expect: every row `ok` or `info`, **except** the rows `sshd permitrootlogin`, `sshd allowusers`, `sshd x11forwarding` and `sshd logingracetime`, which stay `NOT OK` until Step 4 is done.
If not: see "How to read the check" at the end of this chapter.

## Step 4. The SSH daemon change

This is the one step in the playbook where a mistake can lock you out of your own VM. The script is built to take the change back by itself if your new login fails; that was run in a container with systemd on 2026-12-10, not yet on a fresh VM, and the later fixes were tested without a real systemd (see the Checked on line). Read the whole step before you run its first cell.

**How it protects you.** The SSH server keeps every connection that is already open; the new settings apply only to new logins. So the test that counts is a **fresh** login, made after the change. Before it puts the new settings file in place, `--apply-ssh` sets a timer on the VM (`vm-sshd-wayback`) that takes the new settings back (it removes the new file, or puts back the one an earlier, confirmed run left) and tells the SSH server to re-read its settings after **180 seconds**. Only `--confirm-ssh` stops that timer. If you never get to confirm, because the login fails, the timer puts SSH back the way it was, by itself.

**Timing.** Cells 4b, 4c and 4d must all be done within 3 minutes of starting 4b. They take a few seconds each. Have this page open at 4b before you start.

**Who may log in.** By default only the user the script runs as may log in over SSH: `VM_USER` from `my.env` (`ubuntu`). If someone else must log in too (for example a second user you create later), add `--ssh-users "ubuntu <other name>"` to the cells 4b and 4e, the same list in both, and test a fresh login for each name in 4c. Every later `--check` cell (Step 5, chapter 07) then needs the same option, or its row `sshd allowusers` says `NOT OK`. The script refuses to run if you leave yourself out of the list.

### 4a. Verify: a login works right now

```sh {"name":"vm-harden-ssh-preflight"}
. ./my.env
timeout 30 ssh -o BatchMode=yes -o ControlMaster=no -o ControlPath=none "$VM" 'echo "fresh login works as $(id -un)"'
```

Expect: `fresh login works as ubuntu`.
If not: fix this before you go on. A Cloudflare login URL, or nothing until the timeout, means your Access login has expired: log in again with the cell in chapter 04, "Living with it", then run this cell again. Without this check, an expired Access login in 4c would look exactly like a broken SSH server.

### 4b. Cell: apply the SSH settings (the 3 minutes start here)

```sh {"name":"vm-harden-ssh-apply"}
. ./my.env
timeout 120 ssh -o BatchMode=yes "$VM" 'bash -s -- --apply-ssh' < scripts/harden.sh
```

Expect: `way back armed: vm-sshd-wayback fires in 180 s ...`, `sshd reloaded`, the five settings as the SSH server now reads them (among them `permitrootlogin no`, `allowusers ubuntu`, `x11forwarding no`, `logingracetime 30`), and `run the fresh-login test now, then --confirm-ssh within 3 minutes`. Go to 4c at once.
If not: a refusal before the timer is armed changes nothing and says `nothing changed`. A failure after that (for example `sshd -t failed`, with the SSH server's own lines above it naming the broken file) is taken back by the script at once, which then says `way back done now: ... is as it was before this run and the timer is stopped`. `a way-back timer ... is still armed` means an earlier attempt is still counting down: wait 4 minutes and start again at 4a. `ssh.service is not active: ssh.socket starts it ...` instead of `sshd reloaded` is not an error: on that image the SSH server starts on demand and reads the new settings at the next login.

### 4c. Verify: a fresh login, from a new connection

```sh {"name":"vm-harden-ssh-fresh-login"}
. ./my.env
timeout 30 ssh -o BatchMode=yes -o ControlMaster=no -o ControlPath=none "$VM" 'id -un'
```

`-o ControlMaster=no -o ControlPath=none` makes sure ssh opens a brand-new connection and does not reuse one that was open before the change; a reused connection would succeed even with a broken SSH server. If you allowed more users, repeat the login for each of them.

Expect: `ubuntu`.
If not: **run nothing more on the VM. Do not run 4d.** Wait 4 minutes. The timer takes the new settings back and the SSH server re-reads the old ones. Then run 4a: it should work again. Look at what 4b printed (the `allowusers` line above all) before you try again.

### 4d. Cell: confirm (only if 4c printed your user name)

```sh {"name":"vm-harden-ssh-confirm"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'bash -s -- --confirm-ssh' < scripts/harden.sh
```

Expect: the five settings, then `way back stopped; the SSH settings in /etc/ssh/sshd_config.d/10-vm-hardening.conf are now permanent`.
If not: `no way-back timer is armed (it may have fired already)` means you were later than 3 minutes: the timer has already taken the settings back, and you are back where you were before 4b. Nothing is broken. Start again at 4a and be quicker between the cells.

### 4e. Verify: the SSH rows are now ok

```sh {"name":"vm-harden-ssh-check"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/harden.sh && echo "ALL OK"
```

Expect: every row `ok` or `info`, and `ALL OK`.
If not: see "How to read the check" below.

## Step 5. Verify: it all survives a reboot

The rules of items 1 to 3 are loaded at boot by other programs than the script (a system unit, `netfilter-persistent`, the kernel settings files). The only proof that they come back is a reboot. Do it now, while you remember what you changed. On the VM named in the Checked on line, all check rows were `ok` before and after such a reboot (2026-12-09).

```sh {"name":"vm-harden-reboot"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "$VM" 'sudo -n systemctl reboot' || true
echo "reboot requested; run the next cell to wait for the VM"
```

```sh {"name":"vm-harden-reboot-verify"}
. ./my.env
sleep 45
back=no
for try in $(seq 1 20); do
  if timeout 60 ssh -o BatchMode=yes -o ConnectTimeout=10 "$VM" 'echo "back, up since $(uptime -s)"'; then
    timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/harden.sh && echo "ALL OK after reboot"
    back=yes; break
  fi
  echo "not back yet (try $try of 20), waiting 15 s"
  sleep 15
done
[ "$back" = yes ] || echo "FAILED: the VM did not answer within about 12 minutes"
```

Expect: `back, up since ...`, the check rows, and `ALL OK after reboot`. Through the tunnel this can take a minute or two longer than a direct login: the connector on the VM must start and reach Cloudflare first.
If not: if the VM does not answer, see chapter 04, "If you are locked out", and chapter 07, "When something is wrong". If it answers but a row is `NOT OK`, that item did not come back at boot: run Step 2 again, then this check, and note the row in an issue.

## Step 6. Verify from outside: nothing answers

The check above looks from inside the VM. This cell looks from where an attacker would: your laptop, across the internet, at the VM's public address. It tries a few ports: SSH (22, closed since chapter 04), the web (80, 443), `rpcbind` (111), Docker's unencrypted remote port (2375) and two ports development servers like to use (3000, 8080).

```sh {"name":"laptop-probe-public-ports"}
. ./my.env
open=0
for port in 22 80 111 443 2375 3000 8080; do
  if command -v nc >/dev/null; then
    nc -z -w 5 "$VM_PUBLIC_IP" "$port" 2>/dev/null && r=open || r=closed
  else
    timeout 5 bash -c "exec 3<>/dev/tcp/$VM_PUBLIC_IP/$port" 2>/dev/null && r=open || r=closed
  fi
  if [ "$r" = open ]; then echo "OPEN    tcp $port answers from the internet"; open=1; else echo "ok      tcp $port closed (no answer)"; fi
done
[ "$open" = 0 ] && echo "ALL CLOSED" || echo "at least one port is open"
```

Expect: seven `ok` lines and `ALL CLOSED`, after about 35 seconds (each closed port waits 5 seconds for an answer that never comes).
If not: an `OPEN` port means the security list lets that port in. In Oracle's console, look at the ingress rules of your VM's subnet (chapter 04, Step 8) and remove the rule for that port, unless you added it on purpose. Then run this cell again. If `VM_PUBLIC_IP` is no longer the VM's address (it can change after a stop and start), the probe tests someone else's address: compare it with the console first.

This probe proves what the first wall lets through. It cannot test the second wall from outside while the first one is closed; that is what the check's row `listening sockets` and the Docker guard rows are for.

## How to read the check

Each row of `--check` is one item. The states:

- `ok`: the item is as this chapter wants it.
- `NOT OK: <reason>`: it is not; the reason says what differs. Running `--apply` fixes every row except the SSH rows (Step 4) and the drift rows below. The check exits with an error as long as one row is `NOT OK`.
- `info: ...`: information only; never makes the check fail.

Rows that need a word:

| Row | Meaning |
|---|---|
| `before-save` | The folder with the starting state exists, so `--revert` can work. |
| `rule script`, `guard chain`, `guard jump`, `unit file`, `unit enabled` | Items 1 and 2, the Docker guard. Only shown with Docker. |
| `docker guard  info: Docker not installed, skipped` | Without Docker, items 1 and 2 are one info row. If you install Docker later (chapter 03, Step 6), run Steps 1 to 3 of this chapter again. |
| `ipv6 input rules`, `rules.v6 file` | Item 3, live and as saved for the next boot. |
| `rpcbind off`, `modemmanager off`, `apport off` | Item 5. |
| `sysctl settings` | Item 6. |
| `sshd permitrootlogin`, `sshd allowusers`, `sshd x11forwarding`, `sshd logingracetime` | Item 4, as the SSH server really runs (`sshd -T`). `NOT OK` until Step 4 is done. `allowusers` compares with `--ssh-users` (default: your own user). When the SSH server cannot read its settings, one row `sshd settings NOT OK: sshd -T failed: ...` names the file and line instead. |
| `sshd passwordauth` | Password login is off. Oracle's Ubuntu images come so (seen on one VM of this kind; not checked on a fresh image). If it is `NOT OK`, something turned password login on: find the file, after `. ./my.env`, with `ssh "$VM" 'sudo grep -ri passwordauthentication /etc/ssh/'`. |
| `listening sockets` | Every program that listens on a network address other than the VM's own loopback is an expected one: the SSH server on its port, the network address client on udp 68 (and udp 546 for IPv6), the tunnel connector on udp. `NOT OK` lists the others. If one is your own service on purpose (a container with a published port, for example), add `--expect-listen "<port>,<port>"` to every `--check` cell. |
| `unattended-upgrades` | The automatic security updates run. |
| `reboot-required  info: yes/no` | An update is waiting for a reboot. See chapter 07. |
| `security updates  info: N pending` | Security fixes waiting to be installed. A small number for a day or two is normal: the automatic updates run once a day. A number that stays above 0 for a week means the automatic updates are stuck; see chapter 07. |

## Undo

Two separate commands, in this order. `--revert-ssh` only removes the stricter SSH settings file and tells the SSH server to re-read its settings; like the other SSH modes, it was run in a container with systemd on 2026-12-10, not yet on a fresh VM, and the later fixes were tested without a real systemd.

```sh {"name":"vm-harden-revert-ssh"}
. ./my.env
timeout 120 ssh -o BatchMode=yes "$VM" 'bash -s -- --revert-ssh' < scripts/harden.sh
```

Expect: `sshd reloaded` and `/etc/ssh/sshd_config.d/10-vm-hardening.conf removed`.

```sh {"name":"vm-harden-revert"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --revert' < scripts/harden.sh
```

Expect: the rows `guard jump and chain removed`, `unit removed`, `rule script removed`, `ipv6 input removed`, `rules.v6 restored` (or `removed`, when there was no file before), `services restored`, `kernel settings restored`, then `before-folder info: renamed to ...`. Each `removed` or `restored` is printed only after the script read the result back. The script's IPv6 rules are removed wherever they sit; rules of your own, also between them, stay. Instead of `removed`, the `ipv6 input` row can say `info: the rules of --apply are not in INPUT; nothing removed` (nothing to take back), and the `rules.v6` row `info: not written by --apply; left as it is`. A step that did not work says `FAILED: <reason>`; the cell then ends with `N row(s) not ok` and an error. The services (with `/etc/default/apport`, removed if `--apply` created it) and kernel settings come back exactly as the folder `/root/harden-vm-before-.../` recorded them before the first `--apply`. After a revert whose rows are all ok, that folder is renamed to `/root/harden-vm-before-...-reverted-<date and time>/`, so a later `--apply` records a fresh starting state; after a `FAILED` row it keeps its name, for the next `--revert`.

Then `vm-harden-check` (Step 1) shows the items `NOT OK` again, as on a fresh VM.

## Next

`playbook/06-developer-comfort.md` (optional): a comfortable shell and editor on the VM. Or `playbook/07-upkeep.md`: what to do once a month.
