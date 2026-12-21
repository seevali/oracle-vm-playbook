---
cwd: ..
shell: bash
---

# 07 Upkeep

Checked on: 2026-12-10, both scripts' `--check` run against one Ubuntu 24.04 arm64 VM on Oracle Cloud (the baseline check showed upgrades pending that were not security fixes, as step 2 describes). Not yet walked through by a newcomer. The upgrade, reboot and undo cells have not been run on any machine as written here. The correction of 2026-12-21 (`apt-get --with-new-pkgs upgrade`) was checked against Ubuntu's `apt-get` manual page and in a throwaway `ubuntu:24.04` container; it has not been run on a VM. The Oracle console steps in "When something is wrong" and "Undo everything" are general knowledge, not walked through; each says where to check it.

- **You need:** chapters 03 to 05 done.
- **You get:** a monthly routine of about 15 minutes that keeps the VM patched and tells you early when something drifts; a list of common faults and their fixes; the way to take the whole setup back.
- **Time:** 15 minutes a month.
- **Where:** the laptop, the VM over ssh, now and then the Oracle and Cloudflare consoles.

## Why once a month

The VM installs security fixes by itself every day (chapter 03). Everything else waits for you: other package updates, the reboot a new kernel needs, a disk slowly filling with logs, a check row that a package update changed. None of these hurts on the first day; all of them do after half a year. A fixed day each month (put it in your calendar) is enough for a single quiet VM.

## The monthly routine

### 1. Verify: you can get in

Your Cloudflare Access login lasts 24 hours, so a month later it has always expired.

```sh {"name":"laptop-upkeep-login-check"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "$VM" 'echo "in as $(id -un), up since $(uptime -s)"'
```

Expect: `in as ubuntu, up since ...`.
If not: a login URL, or nothing until the timeout, means the Access login has expired: log in again with the cell in chapter 04, "Living with it" (it also covers a login URL that keeps coming back). Then run this cell again. Anything else: "When something is wrong" below.

### 2. Cell: both checks

```sh {"name":"vm-upkeep-checks"}
. ./my.env
echo "=== baseline"
timeout 300 ssh -o BatchMode=yes "$VM" "bash -s -- --check ${TZ_NAME:+--tz $TZ_NAME}" < scripts/baseline.sh
echo "=== harden"
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s -- --check' < scripts/harden.sh
```

If you gave `--ssh-users` or `--expect-listen` in chapter 05, add the same to the harden line.

Expect: in the baseline part, every row `ok` or `info` **except** `upgrades applied  MISSING N package(s) to upgrade`. That row is expected every month: the automatic updates install security fixes only, the rest waits for step 3. In the harden part, every row `ok` or `info`.
If not: any other row that is not `ok` names its reason. Chapter 03, Step 4 and chapter 05, "How to read the check" explain each row; "When something is wrong" below covers a row that turned bad after an update.

### 3. Cell: apply pending upgrades

The baseline script's `--apply` brings every package up to date (`apt-get --with-new-pkgs upgrade`: it installs a new package an upgrade needs, such as a new kernel, and removes nothing) and makes sure the rest of chapter 03 is still in place. Upgrades keep your configuration files as you have them.

```sh {"name":"vm-upkeep-upgrade"}
. ./my.env
timeout 1800 ssh -o BatchMode=yes "$VM" "bash -s -- --apply ${TZ_NAME:+--tz $TZ_NAME}" < scripts/baseline.sh
```

With Docker, add `--with-docker`, as in chapter 03.

Expect: `upgrades applied  changed`, no `FAILED` row. Look at the row `reboot required`.
If not: a `FAILED` row carries its reason; a package lock usually means the daily automatic update is running at the same moment: wait ten minutes and run the cell again.

### 4. Cells: reboot, if required

If the row `reboot required` (or `reboot-required` in the harden check) says `info: yes`, reboot now. A security fix for the kernel or a core library protects you only after the reboot; until then the old, vulnerable code is still running. Doing it now, right after the upgrade, means that if anything does not come back, you know which change caused it.

```sh {"name":"vm-upkeep-reboot"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "$VM" 'sudo -n systemctl reboot' || true
echo "reboot requested; run the next cell to wait for the VM"
```

```sh {"name":"vm-upkeep-reboot-verify"}
. ./my.env
sleep 45
back=no
for try in $(seq 1 20); do
  if timeout 60 ssh -o BatchMode=yes -o ConnectTimeout=10 "$VM" 'echo "back, up since $(uptime -s)"; [ -e /var/run/reboot-required ] && echo "reboot still required" || echo "no reboot required"; systemctl is-active cloudflared'; then
    back=yes; break
  fi
  echo "not back yet (try $try of 20), waiting 15 s"
  sleep 15
done
[ "$back" = yes ] || echo "FAILED: the VM did not answer within about 12 minutes"
```

Expect: `back, up since <a minute or two ago>`, `no reboot required`, `active`. Then run step 2 again: every row should be as before the reboot.
If not: "The VM does not come back after a reboot" in the table below.

### 5. Verify: disk and memory

```sh {"name":"vm-upkeep-disk-memory"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" '
df -h /
echo; free -h
echo; swapon --show
echo; journalctl --disk-usage
if command -v docker >/dev/null; then echo; docker system df; fi'
```

Expect: the root disk (`/`) below 80 % used (`Use%`). Under `free`, the column `available` well above zero, and in `swapon` a `USED` far below the size: a VM that uses its swap all the time needs a smaller load or a bigger shape.
If not: a full disk is most often logs or Docker. `sudo journalctl --vacuum-size=200M` on the VM shrinks the system log; `docker system df` shows what Docker keeps, and `docker image prune` removes images no container uses (general knowledge; check this on https://docs.docker.com/engine/manage-resources/pruning/ before you delete anything).

### 6. Verify: the tunnel connector

```sh {"name":"vm-upkeep-tunnel"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'systemctl is-active cloudflared; systemctl is-enabled cloudflared; cloudflared --version; echo "errors in the last 30 days: $(sudo -n journalctl -u cloudflared --since "30 days ago" -p err --no-pager -q | wc -l)"'
```

Expect: `active`, `enabled`, a version, and a small number of errors. A few errors a month are normal: the connector logs one each time its line to Cloudflare drops and is made again.
If not: since you came in through the tunnel, the connector must be running; anything other than `active` here is odd: look at `sudo journalctl -u cloudflared -n 50 --no-pager` on the VM. Many errors point at the same place. In the Cloudflare dashboard, under **Networks → Tunnels**, the tunnel should show **Healthy**. The connector is updated by step 3, because it comes from Cloudflare's package source (chapter 04, Step 2).

### The Cloudflare login

This is not a step; there is nothing to do each month: the next `ssh "$VM"` after 24 hours asks you to log in again. Chapter 04, "Living with it", explains what that looks like in a terminal and in a cell, and how to clear a login that keeps coming back.

## When something is wrong

| Symptom | Likely cause | What to do |
|---|---|---|
| `ssh "$VM"` prints a Cloudflare login URL and waits; a cell sits until its `timeout` | The Access login (24 hours) has expired; a cell cannot open a browser. | Run the login cell of chapter 04, "Living with it". If the URL comes back right after a login, look for lock files with the cell there. |
| `ssh: Could not resolve hostname <name>` | ssh found no `Host` entry for `$VM`, so it took the alias for a real host name. Either the entry is missing from `~/.ssh/config`, or `VM` in `my.env` differs from the name in the entry. | `bash scripts/ssh-config-block.sh show main` prints the entry. If it is empty, make it again with the cell in chapter 04, Step 7 (or chapter 01 if you are not past chapter 04). Compare its `Host` line with `VM` in `my.env`. |
| `Permission denied (publickey)` | The connection reached the VM, and the SSH server refused the key or the user. A wrong `User` or `IdentityFile` in the entry; or, after chapter 05, a user that is not in the allowed list. | Compare the entry (`show main`) with `VM_USER` and `SSH_KEY` in `my.env`. Right after chapter 05, Step 4: do not confirm, wait 4 minutes, the timer takes the change back. Later: you are probably logging in as a user you left out of `--ssh-users`; log in as `ubuntu` and run chapter 05, Step 4 again with the full list. |
| `ssh "${VM}-direct"` stopped working after the VM was stopped and started | Port 22 is closed since chapter 04, so the direct way works only while you reopen it. If you reopened it: the VM's public address can change at a stop and start (chapter 04, "If you are locked out"; an Oracle "reserved" public address does not change, check this on https://docs.oracle.com/en-us/iaas/Content/Network/Tasks/managingpublicIPs.htm). | Read the current public address on the instance's page in Oracle's console, put it into `VM_PUBLIC_IP` in `my.env`, and make the `direct` entry again with the cell in chapter 04, Undo, step 2. The tunnel way does not depend on the address. |
| A check row turned `MISSING` or `NOT OK` after a package update | A package update changed something a check looks at: a new program listening on a port (row `listening sockets`), a service switched back on, a settings file of the package. | Read the reason on the row. Run that script's `--apply` (chapter 03, Step 3, or chapter 05, Step 2), then its `--check`. If the row is `listening sockets` and the new port belongs to something you want, add it to `--expect-listen`. If `--apply` cannot fix it, note the row and the package in an issue (below). The row `upgrades applied` is not in this group: it is expected every month (routine, step 2). |
| The harden check says `security updates  info: N pending` with the same N for more than a week | The automatic updates are stuck: often a held package or a lock. | Check the row `unattended-upgrades`, then on the VM `sudo tail -n 50 /var/log/unattended-upgrades/unattended-upgrades.log` (the usual log place on Ubuntu, general knowledge). Routine step 3 installs the fixes by hand meanwhile. |
| The VM does not come back after a reboot (the verify cell ends with `FAILED`) | The boot is stuck or slow; or it came up and the tunnel connector did not start. | In Oracle's console, look at the instance's state. If it is **Running**: wait five minutes, run the verify cell again; then try the direct way (chapter 04, "If you are locked out"), which does not need the connector. If nothing answers at all: the instance page in Oracle's console has a **Console connection** (a serial console that shows the boot messages without the network) and **Reboot / Force reboot** actions. These are general knowledge, not walked through for this playbook: check this on https://docs.oracle.com/en-us/iaas/Content/Compute/References/serialconsole.htm. Note that a serial console login needs a password, and the image's `ubuntu` user has none: the boot messages are what it gives you without one. |

## Undo everything

To give back the whole setup, go backwards through the chapters, so you never lose your way in before you are done with the VM.

**If you keep the VM** and only want this setup off it:

1. Chapter 06, Undo (if you did chapter 06).
2. Chapter 05, Undo: `--revert-ssh`, then `--revert`.
3. Chapter 04, Undo, in its own order: it first reopens the direct way, and only then removes the tunnel.
4. Chapter 03, Undo: swap file and time zone; Docker by hand, if you installed it.

**If you are giving up the VM**, the VM-side undo steps are not needed: deleting the VM deletes all of it. In this order:

1. Chapter 04, Undo, steps 4, 5 and 7 only: in the Cloudflare dashboard, delete the Access application, the public host name (and its DNS record) and the tunnel. These live at Cloudflare and outlive the VM.
2. Chapter 01, Undo: terminate the VM in Oracle's console, with its boot volume, then the network chapter 01 made. A deleted boot volume cannot be brought back: copy off anything you want to keep first.
3. Chapter 02, Undo: the quota policy `free-allowance-guard` and the budget alert. Do this last on Oracle's side, so the guard protects you until nothing is left that could cost money.
4. On the laptop: `bash scripts/ssh-config-block.sh remove main`, `bash scripts/ssh-config-block.sh remove direct` and `bash scripts/ssh-config-block.sh remove sessions` (chapter 06) remove the playbook's ssh entries and leave the rest of `~/.ssh/config` alone (`~/.ssh/config.before-oracle-vm-playbook` is the copy made before the playbook's first change). Delete the key pair `SSH_KEY` and `SSH_KEY.pub` only if you use it nowhere else. `cloudflared` on the laptop can stay or go. Delete `my.env`.

Closing the Oracle or Cloudflare account itself is not covered here; each vendor's help pages describe it.

## Keeping this playbook honest

Web consoles change their menus every few months, and packages change their messages. Each chapter's `Checked on` line says when and how it was last checked. When a console screen no longer matches a chapter, a cell prints something its `Expect` line does not mention, or a step simply does not work: open an issue in the repository you got this playbook from, or tell the person who shared it with you. Say which chapter and step, what you saw (paste the output, without your addresses, names or tokens) and, if you found it, what worked instead. That is how the next reader gets a playbook that still fits.

## Next

Nothing: this is the last chapter. Come back here once a month.
