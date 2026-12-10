# AGENTS.md: doing this playbook with an AI agent

This file is for an AI coding agent (of any vendor) that a reader has asked to set up their VM with this playbook, and for the reader who sets the agent up. Readers who work through the chapters themselves start at `README.md`.

## For the agent

### What to read, and what the procedure is

1. Read `README.md`, then `CONVENTIONS.md`, then the chapters under `playbook/` in order (`00` to `07`). Chapter 06 is optional: ask the reader whether they want it.
2. The chapters **are** the procedure. Do not invent a shorter way, do not change the chapters or the scripts, and do not skip a step because it looks done: the checks say whether it is done.
3. Run the cells as written, in order, from the repository's top folder. Where a script has modes, run `--check`, then `--apply`, then `--check` again, as the chapter's three cells do.
4. After each **Verify**, compare the output with its **Expect** line before you go on. If it does not match, follow its **If not** line. If that does not help, stop and tell the reader; do not improvise a fix on the VM.
5. Each chapter's `Checked on` line says what was tried and what was not. Tell the reader before a step that the chapter marks as not yet walked through.

### Where cells run

- On the reader's laptop, in a bash-capable shell in the repository's folder. On Windows that is inside the WSL distribution set up in chapter 00 (Ubuntu or Alpine), **never PowerShell**: either you run inside WSL, or you run on Windows itself and send each cell into WSL ("On Windows, with a browser tool" below). The PowerShell lines of chapter 00 are text blocks for the reader to type.
- A `vm-` cell still starts on the laptop and reaches the VM over ssh (`CONVENTIONS.md`, "Cells").
- Cells marked `{"interactive":"true"}` need a real terminal with the reader at the keyboard: `laptop-create-ssh-key` (chapter 01, step 2: the passphrase), `vm-cloudflared-service-install` (chapter 04, Step 3: the token), `laptop-access-login` and `laptop-access-relogin` (chapter 04, Step 7 and "Living with it": the e-mail code). Hand these to the reader; do not run them in a shell the reader cannot type into.
- A cell that stops at its `timeout` with a Cloudflare login URL means the reader's Access login has expired (chapter 04, "Living with it"). Ask the reader to log in again; do not retry in a loop.

### Browser work

The **Console steps** of chapters 01, 02 and 04 (and the console parts of the Undo sections and of chapter 07) are clicks in Oracle's and Cloudflare's web consoles. If you have a browser tool, you may do them in the reader's own browser, with the reader watching, one checklist item at a time. Say what you are about to click and why. Menus move: look for what the step says you are looking for, and if the screen does not match, stop and describe what you see instead of guessing. If you have no browser tool, read each checklist item to the reader and let them click.

### On Windows, with a browser tool

**Not tried with a real agent.** Some agents' browser tools do not work inside WSL (Claude Code's do not; see "For the reader" below). Then the agent runs on Windows itself, where its browser tools work, and sends every cell into the WSL distribution of chapter 00. The cells still run in Linux, never in PowerShell.

- The distribution's name is the one chapter 00 set up: `Ubuntu` or `Alpine`. `wsl -l` lists the installed names (https://learn.microsoft.com/en-us/windows/wsl/basic-commands).
- The repository is the copy inside WSL (chapter 00: for example `~/oracle-vm-playbook`, in the Linux file system), not a copy on the Windows drive.
- Send each cell on standard input to a login bash in that distribution, with a `cd` to the repository first. From a bash on Windows (for Claude Code: Git Bash, which comes with Git for Windows), with the cell's text exactly as the chapter has it:
  ```text {"ignore":"true"}
  wsl.exe --distribution Ubuntu bash -l -s <<'CELL'
  cd ~/oracle-vm-playbook || exit 1
  <the cell, line for line>
  CELL
  ```
  Why this form: Microsoft's pages document `--distribution` (basic commands page above) and running a Linux command as `wsl <command>`, with piping into it ("`dir | wsl grep git`", https://learn.microsoft.com/en-us/windows/wsl/filesystems). They do not document `--cd`, `--exec` or `--`, so this form does not use them. The quoted `'CELL'` keeps the Windows-side bash from expanding `$VM`, `~` or anything else in the cell, so no quoting of the cell is needed. Without the `cd`, the command starts in the Windows folder the agent runs in. Change `Ubuntu` and the folder to the reader's.
- Interactive cells (the key's passphrase, the tunnel token, the Access login; "Where cells run" above) are still the reader's: ask the reader to run them in their own WSL terminal, in the repository's folder, and tell you when they are done. A cell sent on standard input cannot ask the reader anything.
- An agent on Windows whose only shell is PowerShell (for Claude Code: no Git for Windows) has no `<<'CELL'`. That case is not covered here; install Git for Windows, or do the Console steps without the browser tool.

### What stays with the reader, always

Stop and hand over to the reader for each of these. Do not try them yourself, and do not ask the reader to tell you the value.

- **Accounts and terms:** creating the Oracle account (chapter 01, step 1), the Cloudflare account and the Zero Trust team name and plan (chapter 04, Step 1), accepting any terms.
- **Passwords, payment cards and identity data:** Oracle's sign-up asks for an address and a payment card (chapter 01, step 1); two-factor sign-in (chapter 01, step 1.4); the SSH key's passphrase (chapter 01, step 2) and `ssh-add`.
- **One-time codes and e-mail logins:** the Oracle e-mail confirmation, Cloudflare Access's one-time PIN (chapter 04, Step 7), any login page.
- **CAPTCHAs.**
- **The tunnel token** (chapter 04, Steps 1 and 3). It is a secret. When Cloudflare's "Install and run a connector" screen shows it, hand over: do not read, copy, store or take a picture of that screen, and never put the token into the chat, a file, `my.env` or a command line. The reader copies it and types it into the hidden prompt of the cell `vm-cloudflared-service-install`.
- **Spending and plan changes:** moving the Oracle account to Pay As You Go (chapter 01, step 5, "If the launch fails"), any paid plan or payment method at Cloudflare, any Oracle shape, size or service beyond what the chapter names. Confirm the shape, OCPUs, memory and boot volume size with the reader before you click **Create** (chapter 01, step 5).
- **The quota guard's values** (chapter 02, step 1): paste the seven statements exactly as the chapter has them. Any other number is the reader's decision. The reader reads the guard back (chapter 02, step 2). The budget's amount and e-mail address (chapter 02, step 3) are the reader's too.

### Stop points: ask before you go on

Ask the reader, and wait for a yes, before each of these:

| Where | What | Why |
|---|---|---|
| chapter 03, Step 5 (`vm-baseline-reboot`) | reboot the VM | the reader should know the VM goes down |
| chapter 03, Step 6 | install Docker | optional; adds a third-party package source |
| chapter 04, Step 8 | delete the SSH ingress rule (port 22) in Oracle's console | from then on the tunnel is the only way in; only after **both** verify cells of chapter 04, Step 7 (`laptop-verify-tunnel-ssh`, `laptop-verify-direct-ssh`) passed. Tell the reader where "If you are locked out" is first |
| chapter 04, Step 8 (`laptop-remove-direct-entry`) | remove the `direct` ssh entry | optional; the reader may want to keep it |
| chapter 05, Step 4 (before 4b, `vm-harden-ssh-apply`) | the SSH daemon change | the one step that can lock the reader out. Run 4a first. Ask once for 4b to 4d together: 4b, 4c and 4d must all be done within 3 minutes, so there is no time to ask at 4d. Run 4d (`vm-harden-ssh-confirm`) **only** if 4c printed the user name; if 4c fails, run nothing on the VM and wait 4 minutes (chapter 05, 4c, "If not") |
| chapter 05, Step 5 (`vm-harden-reboot`) | reboot the VM | as above |
| chapter 06 | each script's `--apply`; `--with-claude-code` | optional; downloads software from the internet (chapter 06, "What gets installed") |
| chapter 07, routine step 4 (`vm-upkeep-reboot`) | reboot the VM | as above |
| every Undo | `vm-harden-revert-ssh`, `vm-harden-revert` (chapter 05, Undo), chapter 03 Undo, chapter 04 Undo (in its own order), chapter 06 Undo, chapter 07 "Undo everything", terminating the instance or deleting a boot volume, network, quota policy, tunnel or Access application | each takes something back, and some cannot be undone themselves |

### Privacy

- `my.env` holds the reader's own values (address, domain, e-mail address). Never commit it (git ignores it; never `git add -f` it), never paste it into an issue, a web search or any site other than the reader's own laptop, VM, and Oracle and Cloudflare consoles.
- Never print, copy or store a private key, a passphrase or the tunnel token.
- When you help the reader report a fault (chapter 07, "Keeping this playbook honest"), take their addresses, names and tokens out of the output first.

### Report after each chapter

At the end of each chapter, tell the reader in a few lines:

1. **Done:** the steps you ran or clicked.
2. **Verified:** each Verify, and whether its output matched Expect.
3. **For you:** what the reader still has to do (a hand-over above, a value to fill into `my.env`, a mail to wait for), and anything that did not match the chapter.

Then ask before you start the next chapter.

## For the reader: setting up the agent

The agent needs a shell in the repository's folder (on Windows, inside WSL, or on Windows itself sending each cell into WSL: "On Windows, with a browser tool" above) and, for the Console steps, a browser tool that works in your own browser, where you can watch it. Without a browser tool it can still run the cells and read the Console steps out to you. For an agent of another vendor: use your agent's own browser tool, as its documentation describes.

**Claude Code with its browser extension.** These are product facts as of 2026-12-11; check them on https://code.claude.com/docs/en/chrome before you rely on them.

- It needs Google Chrome or Microsoft Edge (Claude Code's page names both; the extension's help article names Chrome only: https://support.claude.com/en/articles/12012173-getting-started-with-claude-in-chrome), the extension "Claude in Chrome", version 1.0.36 or later, and a direct Anthropic plan (Pro, Max, Ultra, Team or Enterprise).
- Claude Code must be signed in with `/login`. Signed in with an API key or a token from `claude setup-token`, it keeps the browser tools off.
- Start it with `claude --chrome`, or run `/chrome` and turn it on by default. `/chrome` also shows whether the extension is connected.
- **On Windows**, run Claude Code on Windows itself, not inside WSL, and let it send the cells into WSL as "On Windows, with a browser tool" above describes (not tried with a real agent). Claude Code runs natively on Windows 10 1809 or later; install it from PowerShell or CMD, as https://code.claude.com/docs/en/setup ("Set up on Windows") says. Install Git for Windows as well: "It provides Git Bash, which the Bash tool and the Monitor tool need" (same page); without it Claude Code's shell on Windows is PowerShell, and the route above does not fit.
- Documented reasons the browser tools are missing:
  - Claude Code runs inside WSL: "Chrome integration isn't supported in Windows Subsystem for Linux (WSL)."
  - Claude Code not started with `--chrome` and not turned on by default; the extension not installed, not enabled or Chrome not running; the extension signed in to a different claude.ai organization than Claude Code; Claude used through a third-party provider (Amazon Bedrock and the like); an organization with zero data retention. A repository cannot turn the browser tools on for you; this one does not try.
  - If the browser tools stay missing: do the Console steps yourself, with the agent reading each checklist item out to you.
- Claude Code reads this `AGENTS.md` by itself from version 2.1.277 on, unless a `CLAUDE.md` sits in the repository's folder or a folder above it; then add a `CLAUDE.md` with the line `@AGENTS.md` next to this file. Check this on https://code.claude.com/docs/en/memory (section "AGENTS.md").

Whatever agent you use: stay at the screen. The agent stops at the points above, and some of them (chapter 05, Step 4) are timed.
