---
cwd: ..
shell: bash
---

# 00 Before you start

Checked on: 2026-12-10, the cells of this chapter were written for this playbook and run in bash on Linux; the advice for macOS and for Windows (WSL 2) is general knowledge and was not tried on those systems. On 2026-12-11 the Windows route with Alpine was partly done on a PC: the download and import of Alpine, and VS Code connecting to it after packages were installed; the other Windows and Alpine steps are not tried. Not yet walked through by a newcomer.

- **You need:** a computer (macOS, Linux, or Windows with WSL 2 and Ubuntu or Alpine) and a copy of this repository on it.
- **You get:** your tools checked, and your own values in a file `my.env` that every later chapter reads.
- **Time:** 15 minutes.
- **Where:** the laptop.

## What you end up with

At the end of the playbook you have one virtual machine (a computer rented in a data centre, "the VM") in Oracle Cloud, on the "Always Free" allowance, running Ubuntu Linux on an ARM processor. A quota rule in your Oracle account refuses anything that would leave the free allowance. You log in to the VM with SSH (the standard way to get a terminal on a remote machine) from your own computer, which this playbook calls **the laptop**, through a Cloudflare Tunnel: the VM itself opens an outgoing connection to Cloudflare, and your SSH session travels through it after Cloudflare has checked your e-mail address. The VM then has no port open to the internet at all, so nobody can even try to log in to it from outside. The system is updated and hardened, and an optional chapter adds a comfortable shell and editor.

```text {"ignore":"true"}
laptop  --ssh-->  Cloudflare (checks your e-mail login)  <--tunnel, opened from the VM--  VM
                                                                                          no open port on the internet
```

Until chapter 04 is done, the laptop reaches the VM directly on its public address (port 22, the SSH port). Chapter 04 moves SSH into the tunnel and then closes the direct way.

## What you need

- **An Oracle Cloud account.** Chapter 01 creates it. Oracle asks for a payment card to confirm who you are, even for the free allowance. Oracle says it may place a small temporary charge on the card for this check and does not bill a free account; check this on Oracle's page for the free tier, https://www.oracle.com/cloud/free/faq/. Chapter 01 explains why you may still move the account to the paid plan ("Pay As You Go"), and chapter 02 sets up the guard that keeps the bill at zero.
- **A domain on Cloudflare.** A domain name you own (for example `example.com`), with its DNS handled by a Cloudflare account (the free Cloudflare plan is enough for this playbook). Chapter 04 creates a name under it, such as `ssh.example.com`, for SSH. If you do not have a domain yet, you can buy one at Cloudflare or move one there; check the steps on https://developers.cloudflare.com/dns/zone-setups/full-setup/.
- **An e-mail address** you can read on your phone or laptop. Oracle sends account mail to it, and Cloudflare sends a one-time code to it each time you log in through the tunnel.
- **Three to three and a half hours** for chapters 00 to 05, plus the wait for Oracle's account check. You can stop after any chapter and come back later.
- **A terminal.** Either VS Code with the extension Runme (`stateful.runme`), which turns each command block of these chapters into a cell with a Run button, or any terminal where you copy the commands by hand.
- **On Windows: WSL 2 with Ubuntu or Alpine.** WSL (the Windows Subsystem for Linux) runs a real Linux inside Windows. Every command in this playbook runs inside WSL, not in PowerShell. Set it up first, as the next section says.

## On Windows: WSL with Ubuntu or Alpine

Skip this section on macOS or Linux.

Why not PowerShell alone: this playbook does not cover Windows without WSL, because Runme runs cells on Windows only under WSL 2 ("To use Runme on a Windows machine, you have to use the Windows Subsystem for Linux 2 (WSL 2)", https://docs.runme.dev/installation/windows-prerequisites) and the helper scripts under `scripts/` need bash.

**Choose a Linux for WSL:**

- **Ubuntu**: the default, and the one this playbook was written on. Take it unless your PC is short of disk space or memory.
- **Alpine**: a very small Linux for PCs low on disk or memory. The download is about 4 MB (https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/). It is not in the Microsoft Store; you download it from Alpine's site and import it. It needs a few more steps by hand, below.

The commands in PowerShell below are shown as text blocks: Runme cannot run them (it does not run PowerShell cells), so type or paste them into a PowerShell window yourself.

### If you chose Ubuntu

In a PowerShell opened as administrator, then restart Windows. This installs WSL and Ubuntu, which is the default distribution ("By default, the installed Linux distribution will be Ubuntu", https://learn.microsoft.com/en-us/windows/wsl/install). Not tried on a PC for this playbook.

```text {"ignore":"true"}
wsl --install
```

Then open Ubuntu from the Start menu; on its first start it asks for a user name and a password for Linux.

### If you chose Alpine

Partly tried by the playbook's author on 2026-12-11 (the download, the import, and VS Code connecting after packages were installed); every other line here is not tried on a PC. Type these steps in PowerShell and in the Alpine terminal, not in Runme: Runme needs bash, and VS Code needs two libraries, and Alpine has neither until you install them.

1. Install WSL without a distribution, in a PowerShell opened as administrator, then restart Windows. The option `--no-distribution` is documented on https://learn.microsoft.com/en-us/windows/wsl/basic-commands ("Do not install a distribution when installing WSL"). Not tried on a PC.
   ```text {"ignore":"true"}
   wsl --install --no-distribution
   ```
2. Download Alpine's **Mini root filesystem** for `x86_64` from https://alpinelinux.org/downloads/. The file tried on 2026-12-11 was https://dl-cdn.alpinelinux.org/alpine/v3.25/releases/x86_64/alpine-minirootfs-3.25.0-x86_64.tar.gz; take the newest version that page lists.
3. Import it as a WSL distribution named `Alpine`, in PowerShell, in the folder where the file is. `C:\WSL\Alpine` is the folder where WSL keeps Alpine's disk; any empty folder will do. The command's form is from https://learn.microsoft.com/en-us/windows/wsl/use-custom-distro (`wsl.exe --import <Distro> <InstallLocation> <FileName> [Options]`, option `--version`).
   ```text {"ignore":"true"}
   wsl --import Alpine C:\WSL\Alpine .\alpine-minirootfs-3.25.0-x86_64.tar.gz --version 2
   wsl --distribution Alpine
   ```
   The second line opens the Alpine terminal. Its prompt ends in `#`: you are `root`, the administrator, the only user the mini root filesystem has.
4. In the Alpine terminal, as root, install the packages. Not tried on a PC in this form.
   ```text {"ignore":"true"}
   apk update
   apk add bash libgcc libstdc++ openssh-client-default openssh-keygen git curl netcat-openbsd coreutils
   ```
   What each is for, and where it is listed:
   - `apk update` fetches the package lists (https://wiki.alpinelinux.org/wiki/Alpine_Package_Keeper).
   - `libgcc libstdc++`: the libraries VS Code names for Alpine, so its server can run in WSL (https://code.visualstudio.com/docs/remote/linux, table "Tips by Linux distribution").
   - `bash`: every chapter runs its cells with bash, and the scripts are bash scripts. Alpine has only a smaller shell (`ash`) until you add it.
   - `openssh-client-default` (`ssh`), `openssh-keygen` (`ssh-keygen`), `git`, `curl`, `netcat-openbsd` (`nc`), `coreutils` (GNU `timeout`): the tools cell 1 below checks. All are in Alpine's `main` repository (https://pkgs.alpinelinux.org/packages).
5. Still as root, create your own user, here `yourname` (put your own in its place; `adduser` asks for a password), and make it the default user of this distribution. `adduser` is from https://wiki.alpinelinux.org/wiki/Setting_up_a_new_user; the `[user]` section of `/etc/wsl.conf` is from https://learn.microsoft.com/en-us/windows/wsl/wsl-config. `-s /bin/bash` makes bash your login shell; without it Alpine's `adduser` gives you `/bin/sh` (`-s SHELL`, "Login shell", in https://busybox.net/downloads/BusyBox.html). Not tried on a PC; `-s /bin/bash` not tried at all.
   ```text {"ignore":"true"}
   adduser -s /bin/bash yourname
   printf '[user]\ndefault=yourname\n' >> /etc/wsl.conf
   exit
   ```
6. In PowerShell, stop Alpine so that it reads `/etc/wsl.conf` again when it next starts (`wsl --terminate`, https://learn.microsoft.com/en-us/windows/wsl/basic-commands), and open it again. The prompt now ends in `$`: you are your own user. Not tried on a PC.
   ```text {"ignore":"true"}
   wsl --terminate Alpine
   wsl --distribution Alpine
   ```

To get a root terminal later (for example to install a package), in PowerShell: `wsl --distribution Alpine --user root` (same Microsoft page).

One caveat: VS Code warns that "extensions installed in Alpine Linux may not work due to glibc dependencies in native source code inside the extension" (https://code.visualstudio.com/docs/remote/wsl). Whether Runme's Run button works on Alpine is not yet tried; if it does not, copy each cell into the Alpine terminal instead.

### Both: get the repository and open it in VS Code

- Install VS Code on Windows (not inside WSL) with its extension **WSL**, as https://code.visualstudio.com/docs/remote/wsl says.
- In your distribution's terminal (Ubuntu or Alpine), keep the repository in the Linux file system, for example `~/oracle-vm-playbook`, not under `/mnt/c/` and not opened through `\\wsl.localhost\` from Windows.
- From that terminal, in the repository's folder, run `code .`. The VS Code window's title (and the green field in its bottom-left corner) must show `[WSL: Ubuntu]` or `[WSL: Alpine]`. Only then do Runme's cells run inside Linux.
- If `code` is not found in Alpine's terminal, open the folder from PowerShell instead, with the form documented on https://code.visualstudio.com/docs/remote/wsl (`code --remote wsl+<distro name> <path in WSL>`). Run `pwd` in the repository's folder in Alpine's terminal; it prints the path in WSL. Then, in PowerShell, with that path in place of `PATH-FROM-PWD`:
  ```text {"ignore":"true"}
  code --remote wsl+Alpine PATH-FROM-PWD
  ```

**Troubleshooting:**

| What you see when you press Run | What it means | Fix |
|---|---|---|
| `is not recognized` (for example `';' is not recognized`), or a `C:\...>` or `PS C:\...>` prompt | the cell ran on the Windows side: the VS Code window is not connected to WSL | close the window and open the folder again with `code .` from the WSL terminal (or `code --remote wsl+...` as above), until the title shows `[WSL: ...]` |
| `bash: not found` | the distribution has no bash (Alpine) | as root in Alpine: `apk add bash` |

## How the chapters work

Each chapter is a list of numbered steps. A step is one of four kinds:

- **Console step:** something you click in a web console (Oracle's or Cloudflare's). Menus move from time to time, so each one says what you are looking for, not only where it was.
- **Cell:** a block of commands you run. With Runme you press its Run button; without Runme you copy the block into a terminal that is in the repository's folder (`cd` into it first). Every cell runs from the repository's top folder and starts by reading your values with `. ./my.env`.
- **Verify:** a cell that changes nothing and proves that the step before it worked. Under it, **Expect** says what you should see and **If not** says what usually went wrong.
- **Edit:** a value you change by hand in `my.env`, in your editor.

The name of each cell starts with `laptop-` or `vm-`. That is where the command takes effect. A `vm-` cell still starts on your laptop and reaches the VM over SSH. Where a script does the work, you run it three times in a row: first `--check` (looks, changes nothing), then `--apply` (makes the change; safe to run twice), then `--check` again to see that every row is now `ok` or `info` (`info` rows only show something and never count as a failure).

Each chapter ends with **Undo** (how to take back what it did) and **Next**.

## 1. Cell: check the laptop's tools

```sh {"name":"laptop-check-tools"}
for t in ssh ssh-keygen git curl nc timeout; do
  if command -v "$t" >/dev/null 2>&1; then
    printf '%-12s %-8s %s\n' "$t" ok "$(command -v "$t")"
  elif [ "$t" = nc ]; then
    printf '%-12s %-8s %s\n' "$t" info "not found; the port checks will use bash's /dev/tcp instead"
  elif [ "$t" = timeout ] && command -v gtimeout >/dev/null 2>&1; then
    printf '%-12s %-8s %s\n' "$t" MISSING "gtimeout is there; put the gnubin folder on your PATH (see below)"
  else
    printf '%-12s %-8s %s\n' "$t" MISSING "install it (see below)"
  fi
done
```

**Expect:** one row per tool, each `ok` (for `nc`, `info` is fine).

**If not:**

- **Linux or WSL (Ubuntu):** `sudo apt update && sudo apt install -y openssh-client git curl netcat-openbsd`. `timeout` is part of `coreutils`, which every Ubuntu has.
- **WSL (Alpine):** as root (`wsl --distribution Alpine --user root` in PowerShell), `apk update && apk add openssh-client-default openssh-keygen git curl netcat-openbsd coreutils`. These are the packages of step 4 of "If you chose Alpine" above; the names are from https://pkgs.alpinelinux.org/packages. Not tried on a PC.
- **macOS:** `ssh`, `ssh-keygen`, `curl` and `nc` come with the system, and `git` comes with Apple's command line tools (`xcode-select --install`). `timeout` is missing by default. The cells use it so that a connection that cannot finish fails after a few minutes instead of hanging. With Homebrew (https://brew.sh), `brew install coreutils` installs it as `gtimeout`; to get it under its plain name, add the line `export PATH="$(brew --prefix)/opt/coreutils/libexec/gnubin:$PATH"` to `~/.zshrc` (and `~/.bash_profile`, since the cells run in bash) and open a new terminal. This is general knowledge of Homebrew, not tried for this playbook; check it on https://formulae.brew.sh/formula/coreutils.

`cloudflared`, the Cloudflare program for the laptop, is installed in chapter 04, not now.

## 2. Cell: create your `my.env`

`my.env` holds your own values: the VM's address, your SSH key's path, your domain, your e-mail address. Git ignores it (see `.gitignore`), so it never ends up in a commit. It holds no secret: no password, no token, no private key.

```sh {"name":"laptop-create-my-env"}
if [ -f my.env ]; then
  echo "my.env already exists; left as it is"
else
  cp my.env.example my.env
  echo "created my.env from my.env.example"
fi
git check-ignore -q my.env && echo "my.env is ignored by git: ok" || echo "WARNING: my.env is NOT ignored by git; do not commit it"
```

## 3. Edit: fill in `my.env`

Open `my.env` in your editor (in VS Code, it is in the top folder of the repository). Each line is `NAME=value` with a comment after `#`. Do not put spaces around `=`. Change only the value.

Values you can set now:

| Value | What to put | Keep the example? |
|---|---|---|
| `VM` | the short name you will type after `ssh`, for example `myvm` | yes, if you like it |
| `VM_USER` | the login user of Oracle's Ubuntu image | yes, `ubuntu` |
| `SSH_KEY` | where your SSH key for this VM will live; chapter 01 creates it there; the path must not contain a space | yes, `~/.ssh/oracle-vm` |
| `TZ_NAME` | your time zone, such as `Europe/Berlin` or `America/New_York` (the list: `timedatectl list-timezones` on Linux) | `Etc/UTC` is fine if you prefer UTC |
| `TUNNEL_HOSTNAME` | a name under your Cloudflare domain for SSH, such as `ssh.example.com` with your domain in place of `example.com`; it must not exist yet | no |
| `ACCESS_EMAIL` | the e-mail address that may log in through Cloudflare (yours) | no |

Value that comes later:

| Value | Where it comes from |
|---|---|
| `VM_PUBLIC_IP` | chapter 01, step "Put the address into `my.env`", from the Oracle console once the VM exists |

## 4. Verify: which values are still the example ones

```sh {"name":"laptop-verify-my-env"}
[ -f my.env ] || echo "my.env           MISSING  run the cell laptop-create-my-env first"
[ -f my.env ] && for v in VM VM_PUBLIC_IP VM_USER SSH_KEY TUNNEL_HOSTNAME ACCESS_EMAIL TZ_NAME; do
  ex="$(unset "$v"; . ./my.env.example; eval "printf '%s' \"\${$v:-}\"")"
  mine="$(unset "$v"; . ./my.env; eval "printf '%s' \"\${$v:-}\"")"
  case "$v" in
    VM|VM_USER|SSH_KEY|TZ_NAME) keep=1 ;;
    *) keep=0 ;;
  esac
  if [ -z "$mine" ]; then status=MISSING; why="empty"
  elif [ "$mine" != "$ex" ]; then status=ok; why="$mine"
  elif [ "$keep" = 1 ]; then status=ok; why="$mine (the example value; fine to keep)"
  elif [ "$v" = VM_PUBLIC_IP ]; then status=info; why="still the example; chapter 01 fills it in"
  else status=info; why="still the example; set it before chapter 04"
  fi
  printf '%-16s %-8s %s\n' "$v" "$status" "$why"
done
```

**Expect:** `ok` for `VM`, `VM_USER`, `SSH_KEY`, `TZ_NAME`, and for `TUNNEL_HOSTNAME` and `ACCESS_EMAIL` if you set them; `info` for `VM_PUBLIC_IP` (it comes in chapter 01).

**If not:** a row `MISSING` means the line is empty or was deleted: copy it back from `my.env.example`. If the cell prints an error such as `command not found` for a line of `my.env`, there is a space around an `=` or a value with spaces that needs quotes.

## Undo

Delete `my.env` (`rm my.env`). Nothing else was changed.

## Next

`playbook/01-oracle-vm.md`: the Oracle account, the network and the VM.
