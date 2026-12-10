---
cwd: ..
shell: bash
---

# 00 Before you start

Checked on: 2026-12-10, the cells of this chapter were written for this playbook and run in bash on Linux; the advice for macOS and for Windows (WSL 2) is general knowledge and was not tried on those systems. Not yet walked through by a newcomer.

- **You need:** a computer (macOS, Linux, or Windows with WSL 2) and a copy of this repository on it.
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
- **On Windows: WSL 2** (the Windows Subsystem for Linux, which runs a real Ubuntu inside Windows). Every command in this playbook runs inside WSL, not in PowerShell. Keep the repository in the Linux file system (for example `~/oracle-vm-playbook`, not under `/mnt/c/`), and open it in VS Code from the WSL terminal with `code .`. To install it, run `wsl --install` in a PowerShell opened as administrator, then restart Windows. That command is general knowledge from Microsoft's instructions, not tried for this playbook; check it on https://learn.microsoft.com/windows/wsl/install.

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
