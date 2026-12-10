# Conventions for this playbook

This file is for whoever writes or changes a chapter or a script. Readers who only want to set up their VM start at `README.md`.

## What the playbook is

A set of Markdown chapters under `playbook/` that a newcomer follows from top to bottom to get: an Oracle Cloud account, one Always Free ARM virtual machine ("the VM") running Ubuntu, a guard that keeps the account inside the free allowance, SSH through a Cloudflare Tunnel with a login in front, a hardened system, and (optional) a developer setup. The chapters are ordinary Markdown. With the VS Code extension Runme (`stateful.runme`) each command block becomes a cell with a Run button; without it, the reader copies the commands into a terminal. Both ways must work.

The reader's own computer is called **the laptop**. It is macOS, Linux, or Windows with WSL 2 running Ubuntu or Alpine (commands run inside WSL). The cloud machine is called **the VM**.

## Chapters and their order

| File | Chapter |
|---|---|
| `playbook/00-before-you-start.md` | what you need, tool check, your values |
| `playbook/01-oracle-vm.md` | Oracle account, network, the free VM, first SSH |
| `playbook/02-staying-free.md` | the quota guard and a budget alert |
| `playbook/03-first-login-baseline.md` | updates, swap, time zone, packages |
| `playbook/04-cloudflare-tunnel.md` | SSH through a Cloudflare Tunnel with Access; closing the public SSH port |
| `playbook/05-lock-it-down.md` | hardening: check, apply, check; probe from outside |
| `playbook/06-developer-comfort.md` | optional: zsh, tmux, Neovim, short SSH aliases |
| `playbook/07-upkeep.md` | monthly checks, how to undo each step, common faults |

## Every chapter

1. Starts with this front matter, so cells run from the repository root with bash:
   ```text
   ---
   cwd: ..
   shell: bash
   ---
   ```
2. Then a title, then four short lines: **You need** (what must be true before), **You get** (what is true after), **Time** (rough), **Where** (laptop, VM, web console, or a mix).
3. Then numbered steps. A step is one of four kinds, and says which:
   - **Console step**: something done in a web console (Oracle, Cloudflare). Written as a checklist of clicks and values, with the reason for each value that is not obvious. Menu names change: give the path as of the date in the chapter's "Checked on" line and say what the reader is looking for, so they can find it when a menu has moved.
   - **Cell**: a command block the reader runs.
   - **Verify**: a cell that changes nothing and proves the step before it worked, followed by an "Expect" line and an "If not" line.
   - **Edit**: a value the reader changes by hand in `my.env`.
4. Ends with **Undo** (how to take back what the chapter did) and **Next** (the next chapter).
5. Carries a line `Checked on: <date>, <what was checked and how>` under the title. A console step nobody has walked through as a newcomer says so: `Not yet walked through by a newcomer`.

## Cells

- Fence language `sh`, and a name on the fence line. The name starts with `laptop-` or `vm-`: where the command takes effect. A `vm-` cell is still started on the laptop; it reaches the VM over ssh.
  ````text
  ```sh {"name":"laptop-check-tools"}
  ```
  ````
- Names are unique across the whole repository, lower case, words joined by `-`.
- Where a command differs between the Linux distributions in WSL, there is one cell per distribution, named with the suffix `-ubuntu` or `-alpine` (for example `laptop-install-tools-ubuntu`); a cell that is the same everywhere stays single, without a suffix.
- A cell that needs the reader's values starts with `. ./my.env` (see below).
- A cell that changes something is safe to run twice and says what it changed. Where a script has modes, the order is always `--check`, then `--apply`, then `--check` again, as three cells.
- A cell never contains a real value: no address, no host name, no user name other than `ubuntu`, no e-mail address. Placeholders are the variables below, or documentation values: `203.0.113.10` for an address, `example.com` for a domain, `you@example.com` for an e-mail address.
- A block that is not meant to run (expected output, a config excerpt, text to paste into a console) uses the language `text` and the attribute `{"ignore":"true"}`.
- Secrets (the Cloudflare tunnel token above all) are never written to a file in this repository, never put in `my.env`, never echoed. A cell that needs one reads it with `read -rs` in a terminal (`{"interactive":"true"}` on the fence line) and passes it on through standard input or an environment variable of that one command.
- Commands that reach the VM use `ssh -o BatchMode=yes` under `timeout`, so an expired login fails quickly instead of hanging.
- A long action on the VM is a script under `scripts/`, sent as `ssh "$VM" 'bash -s -- --check' < scripts/<name>.sh`. Cells stay short.

## The reader's values: `my.env`

Chapter 00 creates `my.env` in the repository root from `my.env.example`. It is ignored by git. It holds no secret. Every cell that needs a value reads it with `. ./my.env`. Variables:

| Variable | Meaning | Example |
|---|---|---|
| `VM` | the ssh alias for the VM that cells use | `myvm` |
| `VM_PUBLIC_IP` | the VM's public address (needed until chapter 04 is done) | `203.0.113.10` |
| `VM_USER` | the login user of the Ubuntu image | `ubuntu` |
| `SSH_KEY` | path of the private key on the laptop | `~/.ssh/oracle-vm` |
| `TUNNEL_HOSTNAME` | the host name SSH will use through Cloudflare | `ssh.example.com` |
| `ACCESS_EMAIL` | the e-mail address allowed to log in through Cloudflare Access | `you@example.com` |
| `TZ_NAME` | the VM's time zone | `Etc/UTC` |

A chapter that needs another variable adds it to `my.env.example` and to this table.

## Scripts

Under `scripts/`, bash, `set -euo pipefail`, a header that says in plain words what the script is for, where it runs, its modes, and what it never does. Modes: `--check` (default; changes nothing; exit 0 only when every row is ok) and `--apply` (safe to run twice); `--revert` where taking back is possible. Output is one row per item: a name, a state, and a short reason. The states, as the scripts print them: `ok` (already so); `changed` (done now); `info` (shown only, never a failure; `info:` with a colon in `baseline.sh` and `harden.sh`); `MISSING` (`baseline.sh`, `dev-*.sh`, `ssh-config-block.sh`) or `NOT OK:` (`harden.sh`) for an item that is not in place; `DIFFERS` (`dev-*.sh`) for an item that is there with other content; `FAILED` (`baseline.sh`), `FAILED:` (`harden.sh`) or `FAIL` (`dev-*.sh`, `ssh-config-block.sh`) for a step that did not work; `UNKNOWN` (`dev-shell.sh`) when the connection ended before the VM said whether a step worked; `removed` and `restored` (`harden.sh --revert`). Chapters use these words as the scripts print them. No script downloads and runs code from the internet without saying so in its header and in the chapter.

## Writing

Plain words, short sentences, written for someone who has not done this before. Say why, not only what: a reader who knows why can recover when a screen looks different. No jokes, no filler. A term of the trade is explained the first time a chapter uses it. Dates are absolute.

## The check before every commit

`bash tools/lint.sh` must exit 0. It checks: no private marker (a list kept outside the repository by the maintainer; the one exception is line 3 of `LICENSE`, the copyright line, matched in full); no public IPv4 address outside the documentation ranges; no IPv6 address outside `2001:db8::/32`, `3fff::/20`, link-local, loopback and unique-local `fc00::/7` (a `::` form counts only with a group of three or more hex digits or two groups after the `::`, so `12:30::` does not); no e-mail address outside `example.com`, `example.org`, `example.net` and their subdomains, domains ending in `.example`, `.test` or `.invalid`, and `users.noreply.github.com`, whatever its local part, apart from `git@<host>:` (an ssh remote); no identifiers (UUIDs, 32 hex characters in upper case, Oracle OCIDs of any realm, Cloudflare tunnel tokens `eyJ...`, private-key blocks including PuTTY key files, `<team>.cloudflareaccess.com` team names other than the placeholders `<team>` and `your-team`); no named home folder under `/home/`, `/Users/`, `/mnt/<drive>/Users/` or `C:\Users\` (`/home/linuxbrew` and `/Users/Shared` are allowed); front matter on every chapter; a valid and unique name on every `sh` cell; and `bash -n` on every script under `scripts/` and `tools/`.
