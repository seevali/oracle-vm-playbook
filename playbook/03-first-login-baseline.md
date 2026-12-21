---
cwd: ..
shell: bash
---

# 03 First login and baseline

Checked on: 2026-12-10, `scripts/baseline.sh --check` run on one Ubuntu 24.04 arm64 VM on Oracle Cloud, where the same items had been set up by hand-written scripts on 2026-12-03. Not yet walked through by a newcomer. The `--apply` mode (with and without `--with-docker`) was run in a throwaway container on 2026-12-10, not yet on a fresh VM; the `--tz` check row and the reboot cells of this chapter have not been run on any machine as written here: you are among the first to run them. The correction of 2026-12-21 (`apt-get --with-new-pkgs upgrade`, applied and simulated) was checked against Ubuntu's `apt-get` manual page and in a throwaway `ubuntu:24.04` container; the changed script has not been run on a VM. Undo at the end shows the way back.

- **You need:** chapters 00 to 02 done: `my.env` filled in, and `ssh "$VM"` reaches the VM (chapter 01).
- **You get:** an up-to-date VM that installs security fixes by itself, has a swap file, runs in your time zone and, if you want it, has Docker.
- **Time:** 15 to 40 minutes, most of it waiting for the first upgrade.
- **Where:** the laptop; every cell reaches the VM over ssh.

## Why

A fresh cloud image is a snapshot made some weeks or months ago. Four things are worth doing on day one, before anything else is installed:

- **Updates.** The image's packages are as old as the image. Some of them have known security holes that are already fixed upstream. Updating first also means that everything you install later fits the current packages.
- **Automatic security updates.** The VM runs all the time and you will not log in every day. Ubuntu's `unattended-upgrades` installs security fixes by itself once a day. It installs **security fixes only**: other updates wait until you apply them (chapter 07 does that once a month).
- **A swap file.** The VM's memory is fixed by its shape; you cannot add memory for a moment. Swap is a file on disk that the system uses as overflow memory. Without it, a short peak (an upgrade, a build, a container starting) can make the kernel kill a process. The script makes a 4 GiB file and tells the kernel (`vm.swappiness=10`) to use it only when memory is really short, because disk is much slower than memory.
- **The time zone.** Logs and timers use the VM's clock. In your own time zone, "the job ran at 03:00" means what you think it means. `Etc/UTC` is a fine choice too, if you prefer all your machines on one clock.

The script `scripts/baseline.sh` does all four. You do not copy it to the VM: each cell sends it over ssh and runs it there. It never reboots the VM and never deletes anything.

## Step 1. Verify: you can reach the VM

```sh {"name":"vm-first-login"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "$VM" 'echo "logged in as $(id -un) on $(hostname)"; . /etc/os-release; echo "$PRETTY_NAME, $(uname -m)"; sudo -n true && echo "sudo works without a password"'
```

Expect: `logged in as ubuntu on ...`, an Ubuntu release with `aarch64`, and `sudo works without a password`.
If not: go back to the last verify step of chapter 01. If only the sudo line is missing, this chapter's script cannot run; Oracle's Ubuntu images normally allow sudo without a password for `ubuntu` (general knowledge, and so on the VM named in the Checked on line).

## Step 2. Cell: check (changes nothing)

```sh {"name":"vm-baseline-check"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" "bash -s -- --check ${TZ_NAME:+--tz $TZ_NAME}" < scripts/baseline.sh
```

The output is one row per item, in five groups (`a. packages` to `e. docker`). Each row says `ok`, `MISSING <reason>`, `info: ...` or, for a time zone name the VM does not know, `FAILED` (see If not). If `TZ_NAME` in `my.env` is empty, the cells leave `--tz` out, and the time zone is left as it is and shown as an `info` row. On a fresh VM most rows say `MISSING`: that is the list of what Step 3 will do. `info` rows never count as a failure.

Expect: rows ending with a line `N row(s) not ok`. The number does not matter here. Note the row `time zone ...`: if it says `MISSING is <zone>`, that zone is the one the VM had before; Undo needs it.
If not: the line `sudo -n true fails` before the first row means the script cannot run (see Step 1). A row `time zone ... FAILED not a known time zone` means the name in `my.env` is wrong: the names are like `Europe/Berlin` or `America/New_York`; list them after `. ./my.env` with `ssh "$VM" timedatectl list-timezones`.

## Step 3. Cell: apply

This is the long one: the first upgrade on a fresh image can take 10 minutes or more. The cell allows 30 minutes.

```sh {"name":"vm-baseline-apply"}
. ./my.env
timeout 1800 ssh -o BatchMode=yes "$VM" "bash -s -- --apply ${TZ_NAME:+--tz $TZ_NAME}" < scripts/baseline.sh
```

Each row now says `ok` (was already so), `changed` (done now) or `FAILED <reason>`. It is safe to run twice: on the second run every row says `ok`.

Expect: no `FAILED` row.
If not: read the reason on the row. A package lock (another `apt` running, often the first automatic update just after boot) is waited on for up to 5 minutes; if it still fails, wait a few minutes and run the cell again. If the cell is stopped by `timeout`, run it again: the script picks up where it stopped. Its first row, `interrupted package run`, finishes a package run that was cut off before it does anything else. One refusal is on purpose: if `/swapfile` already exists with another size, the script leaves it alone and says `exists with another size`; take it out with the first Undo line below, then run the cell again.

## Step 4. Verify: check again

```sh {"name":"vm-baseline-check-after"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" "bash -s -- --check ${TZ_NAME:+--tz $TZ_NAME}" < scripts/baseline.sh && echo "ALL OK"
```

Expect: every row `ok` or `info`, and `ALL OK` at the end.
If not: a row still `MISSING` names its reason; run Step 3 again, then this cell.

### How to read the row "upgrades applied"

It counts the packages with an update waiting, by simulating the command Step 3 runs, `apt-get --with-new-pkgs upgrade`. That command also installs a new package an upgrade needs (a kernel with a new ABI, for example), which plain `apt-get upgrade` keeps back, and it removes nothing. Right after Step 3 it is `ok`. In a few days it will say `MISSING N package(s) to upgrade` again, **even on a healthy machine**: the automatic updates install security fixes only, and the other updates wait for you. That is expected. Chapter 07 applies them once a month. The row would only point to a problem if the automatic updates themselves stopped: that is the row `unattended-upgrades enabled, active`.

## Step 5. Cell and verify: reboot, if the check says so

Look at the row `reboot required` in the output of Step 4.

- `info: no`: skip this step.
- `info: yes`: an upgrade brought a new kernel or a new core library. It is installed, but the running system still uses the old one until it restarts. Reboot **now**, while you are here and nothing runs on the VM yet: if the VM does not come back, you lose nothing and you know at once that it was the upgrade. Later, with your own services on it and other changes made in between, a failed reboot is much harder to explain.

### Cell: reboot

```sh {"name":"vm-baseline-reboot"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "$VM" 'sudo -n systemctl reboot' || true
echo "reboot requested; run the next cell to wait for the VM"
```

The connection closes as the VM goes down; an error line from ssh here is normal. Running the cell again reboots the VM again, nothing worse.

### Verify: the VM is back

```sh {"name":"vm-baseline-reboot-verify"}
. ./my.env
sleep 30
back=no
for try in $(seq 1 20); do
  if timeout 20 ssh -o BatchMode=yes -o ConnectTimeout=10 "$VM" 'echo "back, up since $(uptime -s)"; [ -e /var/run/reboot-required ] && echo "reboot still required" || echo "no reboot required"'; then
    back=yes; break
  fi
  echo "not back yet (try $try of 20), waiting 15 s"
  sleep 15
done
[ "$back" = yes ] || { echo "FAILED: the VM did not answer within about 12 minutes"; false; }
```

Expect: `back, up since <a time a minute or two ago>` and `no reboot required`, usually within two minutes.
If not: look at the instance in Oracle's console. Its state should be **Running**. If it is, wait five more minutes and run this cell again. If it is still not reachable, see "When something is wrong" in chapter 07.

## Step 6 (optional). Cell and verify: Docker

Skip this step unless you know you want to run containers. You can come back to it at any time.

**What it is for.** Docker runs programs in containers: each one brings its own libraries, so a service installs and updates without touching the rest of the system, and is removed without traces. Many self-hosted services are shipped as containers.

**What it costs you**, in safety terms:

- **A third-party package source.** Docker Engine comes from Docker's own package repository (`download.docker.com`), not from Ubuntu. From then on, `apt` trusts packages signed by Docker's key as much as Ubuntu's own, and the monthly upgrade updates Docker too.
- **Group `docker` is as good as root.** The script puts your login user in group `docker`, so you can run `docker` without `sudo`. A member of that group can start a container that mounts the whole disk and change anything on it, so being in the group equals having root (general knowledge; see "Docker daemon attack surface" on https://docs.docker.com/engine/security/). That is acceptable on a VM where you are the only user; do not add other people to the group.
- **Published container ports skip the VM's own firewall rules.** Chapter 05 has two items that exist only for this case (a guard chain and a block on the cloud metadata service). With Docker installed, they apply, and chapter 05's check covers them.

The script also limits the size of each container's log (10 MB, 3 files), so a chatty container cannot fill the disk.

### Cell: apply with Docker

```sh {"name":"vm-baseline-apply-docker"}
. ./my.env
timeout 1800 ssh -o BatchMode=yes "$VM" "bash -s -- --apply ${TZ_NAME:+--tz $TZ_NAME} --with-docker" < scripts/baseline.sh
```

Expect: the earlier rows `ok`, the rows of group `e. docker` `changed`, no `FAILED`.
If not: the reason is on the row. A failure to fetch Docker's key or package list usually means a passing network fault; run the cell again.

### Verify: Docker runs and you may use it

The group membership takes effect at your next login. Every cell opens a new login, so the next cell already has it.

```sh {"name":"vm-baseline-docker-verify"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" "bash -s -- --check ${TZ_NAME:+--tz $TZ_NAME} --with-docker" < scripts/baseline.sh && echo "ALL OK"
timeout 30 ssh -o BatchMode=yes "$VM" 'docker version --format "docker server {{.Server.Version}}"'
```

Expect: `ALL OK`, then `docker server <version>`.
If not: `permission denied ... docker.sock` means the session still predates the group: if you use a terminal that stays connected (or ssh connection sharing), log out completely and in again. Check the row `reboot required` again too, and reboot with Step 5 if it says yes.

## Undo

Package upgrades are not taken back: `apt` cannot do that safely, and you would not want old, unpatched packages back. The script's header gives the commands for what can be taken back. Run them on the VM (for example after `ssh "$VM"`):

```text {"ignore":"true"}
sudo swapoff /swapfile; sudo sed -i '\|^/swapfile |d' /etc/fstab; sudo rm -f /swapfile /etc/sysctl.d/60-swappiness.conf; sudo sysctl -w vm.swappiness=60
sudo timedatectl set-timezone <the zone that the first check showed>
```

The first line removes the swap file, its line in `/etc/fstab` and the swappiness setting, and sets the live swappiness back to the kernel's default, 60. Each part runs even if the one before it fails: `swapoff` says `Invalid argument` when the swap was not on, and that is fine. The second sets the time zone back; the zone the VM had before is the one Step 2 printed on the row `time zone ...` (`MISSING is <zone>`). If the script replaced a different `/etc/apt/apt.conf.d/20auto-upgrades`, your earlier file is kept beside it as `20auto-upgrades.bak` (the file as it was before the first change; a later run does not overwrite it).

Docker has no undo in this script. If you installed it and want it gone: first take back chapter 05 with its cell `vm-harden-revert` (chapter 05, Undo). That `--revert` takes back everything chapter 05's `--apply` added, not only the Docker guard: also the IPv6 rules, the disabled services (and `/etc/default/apport`, which it removes if `--apply` created it) and the kernel settings. It leaves the SSH daemon item alone. Then follow "Uninstall Docker Engine" on https://docs.docker.com/engine/install/ubuntu/ (general knowledge, not run for this playbook), then remove `/etc/apt/sources.list.d/docker.list` and `/etc/apt/keyrings/docker.asc` so `apt` stops trusting Docker's key. Once Docker is gone, run chapter 05's Steps 1 to 3 again (check, apply, check), so the rest of chapter 05 is back; without Docker, its Docker items are skipped.

If you are giving up the whole VM, none of this is needed: deleting the VM (chapter 07, "Undo everything") removes it all.

## Next

`playbook/04-cloudflare-tunnel.md`: SSH through a Cloudflare Tunnel, and the public SSH port closed.
