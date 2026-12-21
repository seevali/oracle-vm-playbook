# Oracle VM playbook

A step-by-step guide to your own free Linux server in Oracle Cloud, reached over SSH through Cloudflare.

## Status

This playbook was written in December 2026. The scripts' `--check` modes were run read-only on one Ubuntu 24.04 arm64 VM on Oracle Cloud.

The steps in Oracle's and Cloudflare's web consoles were written from one account's setup and have not yet been walked through by a newcomer. Console pages change, and a step may not match what you see.

The modes that change a machine (`--apply`, `--revert`, and the SSH daemon modes of `scripts/harden.sh`) have not been run on a fresh VM. On 2026-12-10 those of `scripts/baseline.sh` and `scripts/harden.sh` were run in throwaway `ubuntu:24.04` Docker containers (the `--apply` modes of the developer scripts of chapter 06 were not), with no extra privileges beyond network administration. That run included the SSH daemon modes with systemd running, a lock-out undone by the way back, and the services being switched off and back on. The defects it found were fixed before publication. A container could not show swap, kernel settings, rules being restored at boot, a reboot, or Oracle's own image, so those are still unproven on a fresh VM. Chapter 05 keeps a way back open for that reason. Read each chapter's `Checked on` line and its Undo section before you run it.

Reports of a step that does not match are welcome as issues.

## For whom

For someone who has not run a cloud server before, on macOS, Linux, or Windows with WSL 2 running Ubuntu (the default) or Alpine (for PCs low on disk or memory; chapter 00 shows the steps for each). You should be able to open a terminal and paste a command; everything else is explained on the way.

## What you end up with

- An Oracle Cloud account with one "Always Free" ARM virtual machine (2 processor cores and 12 GB of memory; chapter 02 says why, and when 4 and 24 may be billed) running Ubuntu 24.04.
- A quota rule in the account that makes Oracle refuse anything above the free allowance, and a budget that mails you if money is spent anyway.
- SSH from your computer to the VM through a Cloudflare Tunnel, behind a login with your e-mail address. The VM has no port open to the internet.
- A hardened, updated system, and if you like, a comfortable shell and editor on it.

## The chapters

Follow them in order. Each one starts with what you need and what you get, and ends with how to undo it.

| Chapter | What it does |
|---|---|
| [00 Before you start](playbook/00-before-you-start.md) | what you need, a check of your tools, your values in `my.env` |
| [01 The Oracle account and the free VM](playbook/01-oracle-vm.md) | the account, the network, the VM, the SSH key, first login |
| [02 Staying free](playbook/02-staying-free.md) | the quota guard and a budget alert |
| [03 First login and baseline](playbook/03-first-login-baseline.md) | updates, swap, time zone, packages |
| [04 Cloudflare Tunnel](playbook/04-cloudflare-tunnel.md) | SSH through the tunnel with a login in front; closing the public SSH port |
| [05 Lock it down](playbook/05-lock-it-down.md) | hardening: check, apply, check; a probe from outside |
| [06 Developer comfort](playbook/06-developer-comfort.md) | optional: zsh, tmux, Neovim, short SSH names |
| [07 Upkeep](playbook/07-upkeep.md) | monthly checks, how to undo each step, common faults |

Plan on three to three and a half hours for chapters 00 to 05, plus the wait for Oracle's account check.

## How to use it

Get a copy of this repository on your computer (on Windows, inside WSL) and open the folder.

**With VS Code and Runme.** Install the VS Code extension Runme (`stateful.runme`; VS Code suggests it when you open this folder). Open a chapter: each command block gets a Run button, and its output appears under it. Run the cells from top to bottom.

**Without Runme.** Open the chapter in any Markdown viewer, open a terminal in the repository's folder, and paste each command block into it in order. Blocks marked as text (expected output, statements to paste into a web console) are not meant to be run.

**With an AI agent.** `AGENTS.md` says what an agent may do here, where it stops and asks you, and how to give it browser tools.

Each command block reads your own values (the VM's address, your SSH key's path, your domain) from the file `my.env`, which chapter 00 creates from `my.env.example`.

## Nothing personal is committed

`my.env` holds your values and is ignored by git (`.gitignore`), so it never ends up in a commit. It holds no secret. Passwords, tokens and private keys are never written into this folder: the chapters keep your SSH key in `~/.ssh` and ask for the Cloudflare token only when it is needed, without saving it. If you change the playbook and share your changes, run `bash tools/lint.sh` first; it looks for addresses, e-mail addresses and identifiers that should not be there.

## What this is not

- Not a course on Linux or on cloud computing: it explains what each step needs, no more.
- Not a way to run anything on the VM; it ends with an empty machine. What you put on it is up to you.
- Not affiliated with Oracle or Cloudflare. Their consoles change; where a chapter describes a screen, it says when it was written and what to look for.
- Not a guarantee of zero cost. The guard in chapter 02 covers compute and storage; read the chapter before you use any other Oracle service.

For people who change the playbook: `CONVENTIONS.md`.

## Licence

The MIT License; the text is in `LICENSE`.
