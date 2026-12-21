---
cwd: ..
shell: bash
---

# 06 Developer comfort (optional)

Checked on: 2026-12-10, the three scripts' `--check` mode run read-only against one Ubuntu 24.04 arm64 VM on Oracle Cloud that has had this setup since 2026-12-04. Their `--apply` mode in this form has not yet been run on a fresh VM; the scripts it is generalised from ran on 2026-12-04. The ssh entries of step 4 are in daily use there since 2026-12-04, without the lines `IdentitiesOnly` and `StrictHostKeyChecking`, which are not tried in this block. The correction of 2026-12-21 (why an old `~/.tmux.conf` is moved aside) was checked with tmux 3.4 in an Ubuntu 24.04 container; the changed rows of `scripts/dev-tmux.sh` have not been run on a VM. Not yet walked through by a newcomer.

- **You need:** chapters 00 to 05 done: `ssh "$VM"` works through the Cloudflare Tunnel and the VM is hardened.
- **You get:** zsh with suggestions inside tmux, tmux sessions that survive a dropped connection and a reboot, Neovim with LazyVim, a set of command line tools, and short ssh names that land you straight in a tmux session (`ssh myvm.main`).
- **Time:** 30 to 45 minutes, most of it waiting (a tmux plugin is compiled on the VM, and Neovim downloads its plugins).
- **Where:** the laptop; the scripts reach the VM over ssh.

This chapter is **optional**. The VM is complete without it. Skip it if you only run services on the VM; do it if you will work in a terminal on the VM for hours at a time.

## What gets installed, and from where

Three scripts, each run from the laptop with your ssh alias. Each one copies its configuration files from `config/` in this repository to the VM.

| Script | Installs on the VM | Configuration it copies |
|---|---|---|
| `scripts/dev-shell.sh` | zsh with suggestions and syntax colours, bash completion, fzf (fuzzy search), zoxide (jump to frequent folders) | `config/zshrc` to `~/.zshrc`; `config/bashrc.dev-shell.sh` as a marked block at the end of `~/.bashrc` |
| `scripts/dev-tmux.sh` | tmux, sesh (a session picker), lazygit (a screen for git), Rust's cargo (only to compile one plugin), the tmux plugin manager and four plugins, the Catppuccin theme | `config/tmux.conf` to `~/.config/tmux/tmux.conf`; `config/sesh.toml` to `~/.config/sesh/sesh.toml` |
| `scripts/dev-tools.sh` | git, Neovim with LazyVim, ripgrep, fd, bat, eza, delta, btop, lazydocker, atuin; Claude Code only if you ask for it | `config/vm-edit` to `~/.local/bin/vm-edit` |

Everything that is downloaded from the internet, besides Ubuntu packages through apt (the versions are the ones that ran on 2026-12-04; each script's header lists the same):

- sesh 2.35.0 and lazygit 0.67.0, from their GitHub release pages (`github.com/joshmedeski/sesh/releases`, `github.com/jesseduffield/lazygit/releases`).
- rustup, Rust's installer, by its install script `https://sh.rustup.rs`; it fetches the Rust toolchain from `static.rust-lang.org` (about 1 GB on disk). It is needed because the tmux-thumbs plugin ships ready-made programs only for x86_64 machines, and the VM is ARM, so the plugin is compiled on the VM. The compile fetches Rust libraries from `crates.io`.
- tmux plugins, cloned from GitHub: `tmux-plugins/tpm`, `catppuccin/tmux` (tag v2.3.2), `omerxx/tmux-floax`, `fcsonline/tmux-thumbs`, `tmux-plugins/tmux-resurrect`, `tmux-plugins/tmux-continuum`.
- Neovim 0.12.7, lazydocker 0.25.2 and atuin 18.26.0, from their GitHub release pages (`github.com/neovim/neovim/releases`, `github.com/jesseduffield/lazydocker/releases`, `github.com/atuinsh/atuin/releases`). Ubuntu's own Neovim is too old for LazyVim.
- LazyVim's starter configuration (`github.com/LazyVim/starter`), and through it about 30 Neovim plugins from GitHub.
- Only with `--with-claude-code`: Claude Code, an AI coding tool, by its install script `https://claude.ai/install.sh`. Check the install command on the official page before you use the option: https://code.claude.com/docs/en/setup

**Your own files are kept.** When a script is about to replace a configuration file you already have on the VM and the two differ, it first keeps your version beside it as `<file>.before-oracle-vm-playbook` (a later replacement adds a date to that name) and its output row says so. An existing `~/.config/nvim` is never replaced at all.

**Every row of a `--check` says one of:** `ok`; `MISSING` (not installed yet); `DIFFERS` (a configuration file on the VM is not the same as the one in `config/`); `FAIL` (a test on the VM did not pass, or the connection to the VM was lost; the reason is on the row); `info` (for your information, not a fault). An `--apply` row can also say `changed`; an `--apply` step that fails ends the run with a `FAIL` row naming the step (`UNKNOWN` when the connection ended before the VM said whether the `~/.bashrc` block was written: run `--check`). The check exits 0 only when no row is `MISSING`, `DIFFERS` or `FAIL`.

## 1. The shell: zsh inside tmux

One thing this chapter does **not** do is make zsh your login shell (the shell ssh starts for you). It stays bash. Every cell in this playbook sends a command over ssh, like `ssh "$VM" 'bash -s -- --check' < script`, and the VM runs that command with the login shell. The commands are written for bash; under a zsh login shell some of them break. So zsh is started in two other ways: tmux starts it in every pane (`default-shell` in `config/tmux.conf`), and the ssh names of step 4 open tmux. A plain `ssh "$VM"` gives you bash; type `zsh` there if you want it.

Ubuntu's minimal image leaves out the folder `/usr/share/doc`, and fzf keeps its zsh key bindings there. The script writes one line to `/etc/dpkg/dpkg.cfg.d/fzf-zsh` that lets those files in, then reinstalls fzf once.

**Cell:** check (changes nothing).

```sh {"name":"vm-dev-shell-check"}
. ./my.env
bash scripts/dev-shell.sh --check "$VM"
```

**Cell:** apply (safe to run twice).

```sh {"name":"vm-dev-shell-apply"}
. ./my.env
bash scripts/dev-shell.sh --apply "$VM"
```

**Verify:** check again.

```sh {"name":"vm-dev-shell-check-again"}
. ./my.env
bash scripts/dev-shell.sh --check "$VM"
```

Expect: every row `ok`, and `login shell ok /bin/bash (kept on purpose)` or `/usr/bin/bash`.
If not: a `MISSING` row after `--apply` means a step failed; run `--apply` again and read the row it prints. `cannot reach` means ssh failed: if it printed a Cloudflare login link, open it, sign in, run again. `~/.bashrc block FAIL broken markers ...` (from `--check` or `--apply`) means a marker line of the block in `~/.bashrc` is missing, doubled or out of order: the script changed nothing; fix those lines by hand, then run `--apply` again. Each later change to `~/.bashrc` keeps a dated copy of the file beside it.

## 2. tmux: sessions that outlive the connection

tmux keeps your shells running on the VM when the ssh connection drops; you connect again and find everything as you left it. This setup adds: **Ctrl-a** as the prefix key (the key you press before a tmux command), a session picker (**Ctrl-a f**), saving and restoring sessions across a reboot, copying text to your laptop's clipboard through ssh, and lazygit in a popup (**Ctrl-a g**). Every key is in `docs/tmux-cheatsheet.md`.

Two things the script is careful about. It never stops a running tmux, so your open sessions survive a re-run; it loads the new configuration into the running tmux instead. And it moves an old `~/.tmux.conf` aside (to `~/.tmux.conf.before-oracle-vm-playbook`), because tmux 3.4 loads that file and then the new one: both apply, the new one wins where they conflict, and settings found only in the old file would mix in.

`config/sesh.toml` names one example session, `main`: your home folder on top and the system log below. Add your own sessions there (the file shows how) and run the apply cell again.

**Cell:** check.

```sh {"name":"vm-dev-tmux-check"}
. ./my.env
bash scripts/dev-tmux.sh --check "$VM"
```

**Cell:** apply. Expect it to take 10 to 20 minutes the first time, most of it compiling tmux-thumbs.

```sh {"name":"vm-dev-tmux-apply"}
. ./my.env
bash scripts/dev-tmux.sh --apply "$VM"
```

**Verify:** check again.

```sh {"name":"vm-dev-tmux-check-again"}
. ./my.env
bash scripts/dev-tmux.sh --check "$VM"
```

Expect: every row `ok`.
If not: `tmux-thumbs built MISSING` means the compile failed; run `--apply` again (it skips what is done). The rest of tmux works without it; only Ctrl-a Space is missing.

## 3. Editor and tools

Neovim is the editor, with LazyVim, a ready-made configuration that turns it into something close to an IDE. Its plugins are downloaded once by the script, so the first start is quick; the language servers (the parts that understand a programming language) install themselves on the first start you do by hand, watch `:Mason`. LazyVim's icons need a **Nerd Font** selected in the terminal on your laptop; without one you see boxes where icons should be. Nerd Fonts are offered on https://www.nerdfonts.com (not opened for this chapter): install one on the laptop, then choose it in your terminal's font settings.

The other tools: ripgrep (`rg`, fast search in files), fd (find files), bat (show a file with colours), eza (`ll`, `lt`: listings), delta (readable git diffs; set as git's pager only where you have not set one), btop (system monitor), lazydocker (a screen for Docker, useful once Docker is installed), atuin (searchable shell history on Ctrl-r). And `vm-edit`, a small helper in `~/.local/bin` that opens an editor layout in tmux: Neovim with its file explorer on top, a shell below, both in a folder under `~/projects`.

Claude Code is off by default. To install it too, add `--with-claude-code` to the apply cell; afterwards run `claude` once on the VM and follow the sign-in link it prints. `vm-edit` then starts it in the lower pane.

**Cell:** check.

```sh {"name":"vm-dev-tools-check"}
. ./my.env
bash scripts/dev-tools.sh --check "$VM"
```

**Cell:** apply. Expect 5 to 15 minutes the first time.

```sh {"name":"vm-dev-tools-apply"}
. ./my.env
bash scripts/dev-tools.sh --apply "$VM"
```

**Verify:** check again.

```sh {"name":"vm-dev-tools-check-again"}
. ./my.env
bash scripts/dev-tools.sh --check "$VM"
```

Expect: every row `ok`, except `claude code info`, which only tells you whether it is installed.
If not: `neovim plugins MISSING` after `--apply` usually means a download was cut off; run `--apply` again.

## 4. Short ssh names that land in a tmux session

This step adds entries to `~/.ssh/config` on the laptop, so that:

- `ssh myvm.<session>` attaches to tmux session `<session>` on the VM: an existing one is attached, a name from `sesh.toml` is created with its layout, any other name becomes a fresh session in your home folder. Try `ssh myvm.main`.
- `ssh myvm.edit` runs `vm-edit` in `~/projects`; `ssh myvm.edit.<project>` runs it in `~/projects/<project>`. A folder that does not exist is refused with the list of what does, so a typo never creates a stray folder. The session is called `edit-<project>`, because tmux does not allow dots in session names.

(`myvm` stands for your `VM` value.) `ssh "$VM"` itself stays a plain login with no tmux: the playbook's cells and scripts depend on it.

How it works: each entry has a `RemoteCommand`, the command ssh runs on the VM instead of a login shell, and `RequestTTY yes`, because tmux needs a terminal. That command runs in a non-interactive bash, and such a shell does not have `~/.local/bin` on its `PATH` (only a login shell adds it). `vm-edit` lives there, so the entries call it by its full path, `"$HOME/.local/bin/vm-edit"`. `sesh` and `tmux` are in `/usr/bin` and need no path. ssh uses the first value it finds for each setting, so the `edit` entries come before the general one.

The entries connect the same way as your `Host` entry from chapter 04: through `cloudflared` to your `TUNNEL_HOSTNAME`, as `VM_USER`, with your key. The cell writes them as one block named `sessions`, between marker lines, with the helper from chapter 01 (`scripts/ssh-config-block.sh`). Running it again replaces the block.

**Cell:** write the block.

```sh {"name":"laptop-dev-ssh-sessions"}
. ./my.env
bash scripts/ssh-config-block.sh set sessions <<EOF
Host $VM.edit.*
  RemoteCommand n=%n; exec "\$HOME/.local/bin/vm-edit" "\${n#$VM.edit.}"
Host $VM.edit
  RemoteCommand exec "\$HOME/.local/bin/vm-edit"
Host $VM.*
  RemoteCommand n=%n; n="\${n#$VM.}"; sesh connect "\$n" 2>/dev/null || exec tmux new-session -A -s "\$n" -c ~
Host $VM.*
  HostName $TUNNEL_HOSTNAME
  User $VM_USER
  IdentityFile $SSH_KEY
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
  ProxyCommand cloudflared access ssh --hostname %h
  RequestTTY yes
EOF
bash scripts/ssh-config-block.sh show sessions
```

The block, as it appears with the example values:

```text {"ignore":"true"}
Host myvm.edit.*
  RemoteCommand n=%n; exec "$HOME/.local/bin/vm-edit" "${n#myvm.edit.}"
Host myvm.edit
  RemoteCommand exec "$HOME/.local/bin/vm-edit"
Host myvm.*
  RemoteCommand n=%n; n="${n#myvm.}"; sesh connect "$n" 2>/dev/null || exec tmux new-session -A -s "$n" -c ~
Host myvm.*
  HostName ssh.example.com
  User ubuntu
  IdentityFile ~/.ssh/oracle-vm
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
  ProxyCommand cloudflared access ssh --hostname %h
  RequestTTY yes
```

**Verify:** what ssh would do for `myvm.main`, without connecting.

```sh {"name":"laptop-dev-ssh-sessions-verify"}
. ./my.env
ssh -G "$VM.main" | grep -E '^(hostname|user|proxycommand|remotecommand) '
```

Expect: `hostname` is your `TUNNEL_HOSTNAME`, `user` your `VM_USER`, and a `remotecommand` line that ends in `-c ~`. A line `Pseudo-terminal will not be allocated because stdin is not a terminal.` may come first; it comes from the entry's `RequestTTY yes` and means nothing here.
If not: no `remotecommand` line means the block is missing or an earlier entry in `~/.ssh/config` matches `myvm.*` first; look at the file around the `oracle-vm-playbook sessions` markers.

**Verify:** the tools answer on the VM (needs no terminal).

```sh {"name":"vm-dev-versions"}
. ./my.env
timeout 60 ssh -o BatchMode=yes "$VM" 'tmux -V; zsh --version; nvim --version | head -1; sesh --version'
```

Expect: four version lines, among them `NVIM v0.12.7`.
If not: run the check cell of the script whose tool is missing.

To see it for real, open a terminal on the laptop (not a Runme cell: tmux needs a full terminal) and type `ssh myvm.main`. Detach with Ctrl-a d.

## Undo

Each part can be taken back on its own. The ssh entries, on the laptop:

```sh {"name":"laptop-dev-ssh-sessions-remove"}
bash scripts/ssh-config-block.sh remove sessions
```

The rest happens on the VM. Log in with `ssh "$VM"` and run the lines of the part you want gone. They are not cells on purpose: read each line before you run it.

What `dev-shell.sh` added:

```text {"ignore":"true"}
# remove the ~/.bashrc block (the file as it was before the first change is ~/.bashrc.before-oracle-vm-playbook)
sed -i '/^# >>> oracle-vm-playbook dev-shell >>>/,/^# <<< oracle-vm-playbook dev-shell <<</d' ~/.bashrc
# put back your old ~/.zshrc if a copy was kept, else remove it
if [ -f ~/.zshrc.before-oracle-vm-playbook ]; then mv ~/.zshrc.before-oracle-vm-playbook ~/.zshrc; else rm -f ~/.zshrc; fi
sudo rm -f /etc/dpkg/dpkg.cfg.d/fzf-zsh
sudo apt-get remove zsh zsh-autosuggestions zsh-syntax-highlighting   # fzf, zoxide and bash-completion are harmless to keep
```

What `dev-tmux.sh` added (detach from tmux first):

```text {"ignore":"true"}
tmux kill-server                                  # ends every tmux session on the VM
rm -rf ~/.config/tmux ~/.config/sesh
[ -f ~/.tmux.conf.before-oracle-vm-playbook ] && mv ~/.tmux.conf.before-oracle-vm-playbook ~/.tmux.conf
sudo dpkg -r sesh
sudo rm -f /usr/local/bin/lazygit
~/.cargo/bin/rustup self uninstall -y             # removes ~/.cargo and ~/.rustup
```

What `dev-tools.sh` added:

```text {"ignore":"true"}
sudo rm -rf /opt/nvim-linux-arm64 /usr/local/bin/nvim /usr/local/bin/lazydocker /usr/local/bin/atuin
# only if the script made ~/.config/nvim (its row said "LazyVim starter copied"); a folder you had before was never touched
rm -rf ~/.config/nvim ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim   # keep a copy first if you changed it
rm -f ~/.local/bin/fd ~/.local/bin/bat
# put back your old vm-edit if a copy was kept, else remove it
if [ -f ~/.local/bin/vm-edit.before-oracle-vm-playbook ]; then mv ~/.local/bin/vm-edit.before-oracle-vm-playbook ~/.local/bin/vm-edit; else rm -f ~/.local/bin/vm-edit; fi
# the four git settings: unset only those you had not set yourself before this chapter
git config --global --unset core.pager; git config --global --unset interactive.diffFilter
git config --global --unset delta.navigate; git config --global --unset merge.conflictStyle
sudo apt-get remove ripgrep fd-find bat eza git-delta btop
```

atuin keeps its history database under `~/.atuin` or `~/.local/share/atuin`; remove it if you no longer want it. Claude Code, if you installed it: follow the uninstall section of https://code.claude.com/docs/en/setup (not walked through here).

## Next

`playbook/07-upkeep.md`: monthly checks and common faults.
