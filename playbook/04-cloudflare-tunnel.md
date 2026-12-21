---
cwd: ..
shell: bash
---

# 04 SSH through a Cloudflare Tunnel

Checked on: 2026-12-03 to 2026-12-10, the finished setup (connector on the VM, proxied host name, Access application with a 24-hour session and one e-mail policy, the laptop's ssh entry with `ProxyCommand`, no inbound TCP port in Oracle's security list) in daily use on one Ubuntu 24.04 arm64 VM on Oracle Cloud. Not yet walked through by a newcomer: the console steps (creating the tunnel, the host name, the Access application), the install of `cloudflared` on the VM and on the laptop, and the cells of this chapter as written. Windows with WSL and Alpine: on 2026-12-11 Alpine was downloaded, imported and connected to VS Code on a PC (chapter 00); the install of `cloudflared` and `wslu` on Alpine given in Step 7 is not tried. The corrections of 2026-12-21 (the Access application before the host name, the port 22 probe, network security groups, where the token is kept) were checked against Cloudflare's and Oracle's documentation and `cloudflared`'s source; the changed steps and cells have not been run on a VM.

- **You need:** chapters 00 to 03 done: `ssh "$VM"` and `ssh "${VM}-direct"` both reach the VM. A domain whose DNS is managed by Cloudflare (the `example.com` in `TUNNEL_HOSTNAME=ssh.example.com`). `TUNNEL_HOSTNAME` and `ACCESS_EMAIL` filled in `my.env`.
- **You get:** `ssh "$VM"` goes through a Cloudflare Tunnel with a Cloudflare login in front of it; port 22 of the VM is closed to the internet.
- **Time:** about an hour.
- **Where:** Cloudflare dashboard, the laptop, the VM (over ssh), Oracle's console.

## Why

- A **tunnel** is an outgoing connection: a small program on the VM (`cloudflared`, the "connector") dials out to Cloudflare and keeps the line open. Nobody dials in to the VM; Cloudflare passes your SSH traffic down that line.
- **Access** is Cloudflare's login gate. Before any packet reaches the VM, Cloudflare asks who you are, and lets through only the e-mail address you allow.
- **Cost:** the tunnel and Access for a few users are on Cloudflare's free plan (check this on https://www.cloudflare.com/plans/zero-trust-services/). You need a domain on Cloudflare; the domain itself usually costs money each year.
- **What stays as it is:** your SSH key still does the SSH login. Cloudflare decides who may knock; your key decides who gets in.
- Once it works you close port 22 in Oracle's security list. Then nothing on the VM listens on the internet, and the VM's public address stops mattering.

## Step 1. Console step: create the tunnel

Cloudflare renames menus often. Paths below are as of 2026-12-10, from Cloudflare's documentation, not walked through: look for "Tunnels" under "Networks" in the Zero Trust part of the dashboard (check this on https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/).

- [ ] Log in at https://dash.cloudflare.com and open **Zero Trust**. The first time, Cloudflare asks for a team name and a plan: choose the Free plan. It may ask for a payment method even for the free plan (check on the plans page above).
- [ ] **Networks → Tunnels → Create a tunnel**. Choose the **Cloudflared** kind (the connector runs on your machine; the other kind is for routers and is not what you want).
- [ ] Name it after your VM, for example `myvm`. The name is only a label for you.
- [ ] On the next screen ("Install and run a connector"), pick **Debian** and **arm64** (the free VM is an ARM machine). The screen shows commands; the last one looks like `sudo cloudflared service install eyJ...`.
- [ ] Stop on this screen. Keep the browser tab open; do not click "Next" yet.

The long string after `service install` is the **tunnel token**. It is a secret: whoever has it can run your tunnel from their own machine and receive the traffic meant for your VM. Do not paste it into `my.env`, into any file of this repository, into a chat or into a note. Step 3 hands it to the VM without writing it down. If it ever leaks, the tunnel's page in the dashboard can refresh the token (check this on the page linked above), or you delete the tunnel and make a new one.

## Step 2. Cell: install the connector on the VM

This cell adds **Cloudflare's package repository** to the VM's package sources and installs `cloudflared` from it. Adding a package source means the VM trusts Cloudflare's signing key for that package from now on, and `apt upgrade` keeps `cloudflared` up to date. The commands follow Cloudflare's instructions as of 2026-12-10 and were not run from this chapter; compare them with https://pkg.cloudflare.com/index.html (section Debian / Ubuntu, "Any Debian based distribution") before you run it, and use the page's version if the key file name differs.

```sh {"name":"vm-cloudflared-install"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s' <<'EOF'
set -euo pipefail
if command -v cloudflared >/dev/null; then
  echo "cloudflared already installed: $(cloudflared --version)"
  exit 0
fi
sudo mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkg.cloudflare.com/cloudflare-public-v2.gpg | sudo tee /usr/share/keyrings/cloudflare-public-v2.gpg >/dev/null
echo 'deb [signed-by=/usr/share/keyrings/cloudflare-public-v2.gpg] https://pkg.cloudflare.com/cloudflared any main' \
  | sudo tee /etc/apt/sources.list.d/cloudflared.list >/dev/null
sudo apt-get update -q
sudo apt-get install -y -q cloudflared
echo "changed: installed $(cloudflared --version)"
EOF
```

Expect: `changed: installed cloudflared version ...`, or `already installed` on a second run.
If not: compare the two lines with `cloudflare-public-v2.gpg` and the `deb` line with the official page above; the key file name is the part most likely to have changed.

## Step 3. Cell: give the token to the VM

Run this cell in a terminal (in Runme it opens one, because it is marked interactive). It asks for the token without showing it. Copy the token from the dashboard: only the long string after `service install`, not the command.

Without Runme, do not paste this block into a terminal: a terminal without bracketed paste would hand the next pasted line to `read` as the token, and run the lines after it on the laptop (not tried). Save the block's lines in a file outside this repository instead, for example `/tmp/token-cell.sh`, run `bash /tmp/token-cell.sh` from the repository root, and paste only the token at its prompt. The file holds no token.

```sh {"name":"vm-cloudflared-service-install","interactive":"true"}
. ./my.env
printf 'Paste the tunnel token (nothing will show), then press Enter: '
read -rs CF_TUNNEL_TOKEN; echo
printf '%s\n' "$CF_TUNNEL_TOKEN" | timeout 120 ssh -o BatchMode=yes "$VM" '
  read -r t
  if [ -f /etc/systemd/system/cloudflared.service ]; then
    echo "info: the cloudflared service is already installed; nothing changed."
    echo "      To use a new token: sudo cloudflared service uninstall, then run this cell again."
  else
    sudo cloudflared service install "$t" >/dev/null 2>&1 && echo "changed: cloudflared service installed and started" || echo "FAILED: cloudflared service install"
  fi
  unset t'
unset CF_TUNNEL_TOKEN
```

Why it is done this way: the token travels on the standard input of `ssh` into a variable of the shell on the VM, so it never appears on a command line on the laptop (no process list, no shell history), never in a file of this repository and never on the screen. `printf` is built into bash, so it starts no process that could show the token. On the VM the token does end up in a file that `cloudflared` writes; that is Cloudflare's design (see Step 3 notes below).

Expect: `changed: cloudflared service installed and started`.
If not: `FAILED` most often means a token copied with a missing character or with the words `sudo cloudflared service install` in front. Run the cell again and paste only the string. Install output is hidden on purpose, because a failed install may repeat its arguments; to see the error, run on the VM in your own terminal `sudo journalctl -u cloudflared -n 30`.

Step 3 notes: on Linux, current `cloudflared` writes the token to `/etc/cloudflared/token`, owned by root with mode 600 (only root can read it), and writes a systemd service that runs the connector with `--token-file` pointing at that file, so the token is not on the service's command line (cloudflared's source, `cmd/cloudflared/linux_service.go` and `common_service.go`; seen on a working VM). Older versions put the token itself on the service's command line. After `. ./my.env`, `ssh "$VM" 'systemctl cat cloudflared'` shows which: look for `--token-file` in the line `ExecStart`. Any login on the VM that can use `sudo` can read the token; on Oracle's Ubuntu image that includes `ubuntu`. On a VM that only you log in to, that is acceptable; it is one more reason the VM gets no other users.

## Step 4. Verify: the connector runs

```sh {"name":"vm-cloudflared-verify"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'systemctl is-active cloudflared; systemctl is-enabled cloudflared'
```

Expect: `active` and `enabled`. In the dashboard, the tunnel's screen now shows a connector, and under **Networks → Tunnels** the tunnel's status is **Healthy**.
If not: after `. ./my.env`, `ssh "$VM" 'sudo journalctl -u cloudflared -n 50 --no-pager'` shows why. A connector that cannot dial out points at the egress rule of the security list: it must allow all traffic out to `0.0.0.0/0` (chapter 01 leaves it so).

Keep the tunnel's install screen open in its tab; do not click **Next** yet. Step 5 is done in another tab, and Step 6 comes back to this screen.

## Step 5. Console step: the Access login in front

Cloudflare recommends creating the Access application before the tunnel route, because a route without one is open to anyone on the internet (https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/self-hosted-public-app/). So the gate comes first, and the host name of Step 6 only after it. Paths as of 2026-12-10, not walked through; whether the dashboard accepts the application before the host name exists was not walked through either (check on the page above).

- [ ] In a second browser tab: Zero Trust → **Access → Applications → Add an application → Self-hosted**.
- [ ] **Name:** anything, for example `myvm SSH`. **Domain:** exactly `TUNNEL_HOSTNAME` (subdomain and domain, no path).
- [ ] **Session duration:** `24 hours`. That is how long one login lasts on your laptop.
- [ ] Add one **policy**: action **Allow**, name for example `only me`, rule **Include → Emails →** the address in `ACCESS_EMAIL`. Some dashboards create policies separately under **Access → Policies** and then attach them to the application; the content is the same.
- [ ] Login methods: leave **One-time PIN** on (it is on by default on new accounts; check under **Settings → Authentication**).
- [ ] Save.

Two mistakes to avoid:

- **A rule that includes "Everyone"** (or a whole e-mail domain like `gmail.com`): the gate opens for anyone who can receive an e-mail. Your SSH key still guards the login, but the SSH server is then exposed to the whole internet again.
- **No policy at all**: Access lets nobody in, and you are locked out of the tunnel. Fix it by adding the policy; the direct way (`ssh "${VM}-direct"`) still works until Step 8.

How the login works with only an e-mail address (One-time PIN): Cloudflare shows a page asking for your e-mail address, sends a short code to that address if the policy allows it, and you type the code. No account with any other service is needed.

## Step 6. Console step: the host name

- [ ] Back on the tunnel's install screen, click **Next**, and on the next screen add a public host name (newer dashboards call it **Published application routes**; on an existing tunnel: the tunnel → **Edit** → the tab with that name; check on https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/routing-to-tunnel/).
- [ ] **Subdomain:** the part of `TUNNEL_HOSTNAME` before your domain (`ssh` for `ssh.example.com`). **Domain:** your domain.
- [ ] **Service type:** `SSH`. **URL:** `localhost:22`. This is from the VM's point of view: the connector hands the traffic to the SSH server on the same machine.
- [ ] Save.

What this creates: a DNS record `TUNNEL_HOSTNAME` of type CNAME, **proxied** (orange cloud), pointing at `<tunnel-id>.cfargotunnel.com`. Proxied means the name resolves to Cloudflare's addresses, never to the VM's. There is no A record with your VM's address anywhere, so the name gives nobody a way to find the VM. You can see the record under your domain → **DNS → Records**.

## Step 7. Cells: the laptop

### Cell: check that `cloudflared` is on the laptop

The laptop needs `cloudflared` too: ssh calls it to pass through the Access login. This cell only checks.

```sh {"name":"laptop-cloudflared-check"}
command -v cloudflared && cloudflared --version || echo "MISSING: cloudflared is not on this laptop"
```

Expect: a path and a version.
If not, install it, following https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/ (not run for you here):
- macOS: `brew install cloudflared` (with Homebrew).
- Linux on Debian or Ubuntu, and Windows with WSL 2 and Ubuntu: the six lines of Step 2's cell from `sudo mkdir` to `sudo apt-get install`, typed in your laptop's (or WSL's) terminal; with WSL install it inside WSL, not on Windows.
- Windows with WSL 2 and Alpine: `cloudflared` is not in Alpine's stable package repositories (only in `testing`, on the development branch `edge`: https://pkgs.alpinelinux.org/packages?name=cloudflared&branch=edge). Take Cloudflare's own Linux program instead, the file `cloudflared-linux-amd64` that the page above links, and put it into `/usr/local/bin/cloudflared` with mode 755 (readable and runnable by everyone, writable only by root). Type this in a root terminal of Alpine (in PowerShell: `wsl --distribution Alpine --user root`), not in Runme; then run the cell above again. Not tried on a PC; whether this program runs on Alpine is checked by the playbook's container test.
  ```text {"ignore":"true"}
  mkdir -p /usr/local/bin
  curl -fL -o /tmp/cloudflared https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64
  install -m 755 /tmp/cloudflared /usr/local/bin/cloudflared
  rm /tmp/cloudflared
  cloudflared --version
  ```
- Other Linux: the page lists packages and binaries.

### Cell: point the `main` ssh entry at the tunnel

This replaces the `Host <VM>` entry that chapter 01 made with one that goes through Cloudflare. The `<VM>-direct` entry stays as it is, so you keep a way in while you test.

```sh {"name":"laptop-ssh-entry-tunnel"}
. ./my.env
printf '%s\n' \
  "Host $VM" \
  "  HostName $TUNNEL_HOSTNAME" \
  "  User $VM_USER" \
  "  IdentityFile $SSH_KEY" \
  "  IdentitiesOnly yes" \
  "  StrictHostKeyChecking accept-new" \
  "  ProxyCommand cloudflared access ssh --hostname %h" \
  | bash scripts/ssh-config-block.sh set main
bash scripts/ssh-config-block.sh show main
```

Expect: the entry printed with your host name and the `ProxyCommand` line. `ProxyCommand` tells ssh not to open a network connection itself but to talk through `cloudflared`, which carries the connection to Cloudflare and through the tunnel; `%h` stands for the `HostName`.

### Cell: log in to Access

```sh {"name":"laptop-access-login","interactive":"true"}
. ./my.env
if command -v wslview >/dev/null; then export BROWSER=wslview; fi
cloudflared access login "https://$TUNNEL_HOSTNAME"
```

A browser opens on Cloudflare's login page: enter `ACCESS_EMAIL`, then the code from the e-mail. The command ends when the login is done.
On Windows with WSL the browser opens only when WSL knows how to start one: install the package `wslu` in WSL (on Alpine, as root: `apk add wslu`; it is in Alpine's `community` repository, https://pkgs.alpinelinux.org/packages?name=wslu&branch=v3.25; not tried on a PC); the cell then sets `BROWSER=wslview` itself, because a variable exported in another terminal does not reach the cell. If no browser opens, `cloudflared` prints the login URL: open it in any browser by hand.

### Verify: SSH through the tunnel, and the direct way still works

```sh {"name":"laptop-verify-tunnel-ssh"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'echo through the tunnel; hostname'
```

Expect: `through the tunnel` and the VM's name.
If not: `Permission denied (publickey)` means Cloudflare let you through and the key is wrong (compare `User` and `IdentityFile` with the `-direct` entry). A login URL, or nothing until the timeout, means the Access login is missing or expired: run the login cell again. `websocket: bad handshake` usually means the host name has no Access application or the tunnel is down: recheck Steps 4 to 6. `Host key verification failed` or `REMOTE HOST IDENTIFICATION HAS CHANGED` means `~/.ssh/known_hosts` already holds a different key for `TUNNEL_HOSTNAME` (for example from an earlier VM behind the same name): if you are sure the name now points at your VM, remove the old key with `ssh-keygen -R "$TUNNEL_HOSTNAME"` (after `. ./my.env`) and run the cell again.

```sh {"name":"laptop-verify-direct-ssh"}
. ./my.env
timeout 30 ssh -o BatchMode=yes "${VM}-direct" 'echo direct still works'
```

Expect: `direct still works`. Both cells must pass before Step 8.
If not: the causes are the same as for the first login, chapter 01, Step 8, "If not". Do not go on to Step 8 until this passes.

## Step 8. Console step: close the public door

Do this only after both verify cells of Step 7 passed. From here on the tunnel is your only way in over SSH. Read "If you are locked out" at the end of this step before you remove the rule: it is the way back if the tunnel fails afterwards.

### Console step: remove the SSH rule

In Oracle's console (paths as in chapter 01; menus move, look for the security list of your VM's subnet):

- [ ] **Networking → Virtual cloud networks →** your network **→ Security** (older console: **Security Lists**) **→** the default security list **→ Security rules / Ingress rules**.
- [ ] Delete the ingress rule with source `0.0.0.0/0`, protocol TCP, destination port 22.
- [ ] Check that no **network security group** (NSG, a set of firewall rules attached to the VM's network card, its VNIC, rather than to the subnet) on the VM's VNIC allows TCP port 22. Oracle applies the rules of the security list and of every NSG on the VNIC together, so an NSG that allows port 22 keeps it open after the rule above is gone (https://docs.oracle.com/iaas/Content/Network/Concepts/securityrules.htm). Look on the instance's page, at its primary VNIC, for **Network security groups** (path not walked through). If it lists none, there is nothing to do; if one allows TCP 22, delete that rule.
- [ ] Leave the ICMP rules: they let networking errors reach the VM so connections work properly. Leave the egress rule (all traffic out): the tunnel's connector needs it.

### Verify: port 22 is closed, the tunnel still works

```sh {"name":"laptop-probe-port-22-closed"}
. ./my.env
if [ -z "${VM_PUBLIC_IP:-}" ] || [ "$VM_PUBLIC_IP" = 203.0.113.10 ]; then
  echo "FAILED: VM_PUBLIC_IP in my.env is empty or the example value; put the VM's current public address there first"
elif command -v nc >/dev/null; then
  nc -z -w 5 "$VM_PUBLIC_IP" 22 2>/dev/null && echo "OPEN: port 22 still answers from the internet" || echo "ok: port 22 closed (no answer)"
else
  timeout 5 bash -c "exec 3<>/dev/tcp/$VM_PUBLIC_IP/22" 2>/dev/null && echo "OPEN: port 22 still answers from the internet" || echo "ok: port 22 closed (no answer)"
fi
```

Expect: `ok: port 22 closed (no answer)` after about five seconds. That line means something only if `VM_PUBLIC_IP` is the VM's current address: the probe prints it for any address that does not answer, a wrong or unresolvable one included.
If not: the rule takes effect within a minute; if it says `OPEN`, wait a minute and run it again, then recheck the console, the network security groups included. `FAILED: VM_PUBLIC_IP ...` means `my.env` has no real address: read it on the instance's page in Oracle's console (chapter 01, step 6). If `VM_PUBLIC_IP` is no longer the VM's address (it can change after a stop and start), the probe tests someone else's address: compare it with the console first.

```sh {"name":"laptop-verify-tunnel-after-close"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'echo still in through the tunnel'
```

Expect: `still in through the tunnel`.
If not: see "If you are locked out" below.

`ssh "${VM}-direct"` now fails on purpose. You may keep the entry for the day you reopen the port (Undo), or remove it:

```sh {"name":"laptop-remove-direct-entry"}
bash scripts/ssh-config-block.sh remove direct
```

### If you are locked out

Oracle's console does not depend on SSH, so the way back is always there:

1. Add the ingress rule again in the same place: source `0.0.0.0/0`, TCP, destination port 22. Then `ssh "${VM}-direct"` works again (if you removed the entry, Undo below shows how to make it again; check `VM_PUBLIC_IP` in the console, the address changes if the VM was stopped and started).
2. Over the direct way, look at the connector: `systemctl is-active cloudflared` and `sudo journalctl -u cloudflared -n 50 --no-pager`.
3. In the dashboard: is the tunnel **Healthy**, does the host name still point at it with `SSH` and `localhost:22`, does the Access application have its Allow policy with your address?
4. When the tunnel works again, close the port again (Step 8).

The SSH server is still hardened in chapter 05, although nothing reaches it from the internet: the closed port depends on one setting in a console, and a wrong click there, or another machine in the same cloud network, should still meet a locked door.

## Living with it

- **The 24-hour login.** One Access login lasts 24 hours on this laptop. The first `ssh "$VM"` after that opens the browser login again; sign in and ssh carries on. A login done before the 24 hours ran out does not always give a fresh 24 hours (seen in daily use; the cause is not known), so expect the prompt at odd times.
- **What an expired login looks like.** In a terminal: ssh prints a Cloudflare login URL and waits (or a browser opens). In a cell: every cell that reaches the VM uses `-o BatchMode=yes` under `timeout`, because without a terminal the login cannot be done; the cell prints the URL and is stopped by `timeout` after its time limit. Either way, log in again:

```sh {"name":"laptop-access-relogin","interactive":"true"}
. ./my.env
if command -v wslview >/dev/null; then export BROWSER=wslview; fi
cloudflared access login "https://$TUNNEL_HOSTNAME"
```

- **A login URL although you just logged in.** A `cloudflared` that was stopped in the middle of a login (by `timeout`, or a closed terminal) can leave a lock file behind; every later connection waits on it and asks for a login although the saved one is still valid. Look for it:

```sh {"name":"laptop-access-stale-locks"}
ls -l ~/.cloudflared/*.lock 2>/dev/null || echo "ok: no lock files"
```

Pasted into zsh instead of a Runme cell, it may first print `no matches found`; that also means there is none. If one is listed, check that no `cloudflared` is running (`ps -e | grep cloudflared`), then delete the lock file and try again.
- **The public address no longer matters.** ssh uses `TUNNEL_HOSTNAME`, and the connector dials out from wherever the VM is. If the VM gets a new public address after a stop and start, nothing changes for you. `VM_PUBLIC_IP` in `my.env` is only used by the probe in Step 8 and by Undo.

## Undo

In this order, so you are never without a way in:

1. **Open port 22 again**: in Oracle's console add the ingress rule (source `0.0.0.0/0`, TCP, destination port 22), as in "If you are locked out". Check `VM_PUBLIC_IP` in `my.env` against the console.
2. **Verify the direct way.** If you removed the `direct` entry, make it again first:

```sh {"name":"laptop-undo-direct-entry"}
. ./my.env
printf '%s\n' \
  "Host ${VM}-direct" \
  "  HostName $VM_PUBLIC_IP" \
  "  User $VM_USER" \
  "  IdentityFile $SSH_KEY" \
  "  IdentitiesOnly yes" \
  "  StrictHostKeyChecking accept-new" \
  | bash scripts/ssh-config-block.sh set direct
timeout 30 ssh -o BatchMode=yes "${VM}-direct" 'echo direct works'
```

Expect: `direct works`. Do not go on until it does.
3. **Switch the main ssh entry back** to the direct address:

```sh {"name":"laptop-undo-ssh-entry-direct"}
. ./my.env
printf '%s\n' \
  "Host $VM" \
  "  HostName $VM_PUBLIC_IP" \
  "  User $VM_USER" \
  "  IdentityFile $SSH_KEY" \
  "  IdentitiesOnly yes" \
  "  StrictHostKeyChecking accept-new" \
  | bash scripts/ssh-config-block.sh set main
timeout 30 ssh -o BatchMode=yes "$VM" 'echo main entry is direct again'
```

4. **Console step:** on the tunnel, delete the public host name. Check under your domain → DNS → Records that the CNAME for `TUNNEL_HOSTNAME` is gone; delete it if not. The host name goes before the Access application, so the route is never open without the gate (Step 5).
5. **Console step:** Zero Trust → Access → Applications: delete the application for `TUNNEL_HOSTNAME` (and its policy, if the dashboard keeps policies separately).
6. **Remove the connector from the VM**:

```sh {"name":"vm-undo-cloudflared"}
. ./my.env
timeout 300 ssh -o BatchMode=yes "$VM" 'bash -s' <<'EOF'
set -uo pipefail
if [ -f /etc/systemd/system/cloudflared.service ]; then sudo cloudflared service uninstall && echo "changed: service removed"; else echo "ok: no cloudflared service"; fi
if dpkg -s cloudflared >/dev/null 2>&1; then sudo apt-get remove -y -q cloudflared && echo "changed: package removed"; else echo "ok: package not installed"; fi
sudo rm -fv /etc/apt/sources.list.d/cloudflared.list /usr/share/keyrings/cloudflare-public-v2.gpg
EOF
```

7. **Console step:** Zero Trust → Networks → Tunnels: delete the tunnel. It should show as down now; deleting it also makes its token worthless.

`cloudflared` on the laptop can stay or be removed the way you installed it.

## Next

`playbook/05-lock-it-down.md`: harden the system, then probe it from outside.
