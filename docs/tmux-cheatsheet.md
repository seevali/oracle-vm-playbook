# tmux on the VM: a guided tour

For the setup installed by `scripts/dev-tmux.sh` (configuration: `config/tmux.conf`; chapter 06 explains why it looks like this). In the examples your ssh alias is `myvm`; use the value of `VM` in your `my.env`.

The prefix is **Ctrl-a**. Every "Ctrl-a X" below means: press Ctrl-a, let go, press X.

## 1. Get in

```text
ssh myvm.main              # the example session from config/sesh.toml: home folder on top, system log below
ssh myvm.anything          # a session called "anything", created on the spot in your home folder
ssh myvm.edit              # editor layout in ~/projects: Neovim with its file explorer on top, a shell below
ssh myvm.edit.<project>    # the same in ~/projects/<project> (the folder must exist)
ssh myvm                   # plain login, no tmux (the playbook's cells use this one)
```

The `myvm.*` names are entries in `~/.ssh/config` on your laptop (chapter 06), the same as `ssh -t myvm 'sesh connect <name>'`. Detach with **Ctrl-a d**. The session keeps running; the next connect puts you back in it.

## 2. Sessions that survive reboots (resurrect and continuum)

Continuum saves every 15 minutes; resurrect brings back windows, panes, working folders and pane contents when the tmux server next starts.

```text
# inside tmux: make a layout worth keeping
Ctrl-a c   (new window)   then   Ctrl-a |   (split)   then run   btop   in one pane
Ctrl-a Ctrl-s                           # save now instead of waiting 15 minutes
# then, from a plain ssh shell, act out a reboot of tmux:
tmux kill-server; tmux new -d -s probe; tmux ls   # the saved sessions are back beside 'probe'
Ctrl-a Ctrl-r                           # restore by hand, if ever needed
```

## 3. Jumping around (sesh, zoxide, fzf)

```text
Ctrl-a f          # picker: sessions, sesh.toml entries, zoxide folders. Tab / Shift-Tab move; Enter connects
                  #   ^t tmux sessions only, ^x zoxide folders, ^g sesh.toml entries, ^d kill the highlighted session
Ctrl-a Tab        # bounce to the previous session and back
Ctrl-a s          # tmux's own session tree, if you prefer it
```

zoxide learns from `cd`. Visit a few folders once (`cd ~/projects; cd /etc; cd ~`), then `z proj` jumps by a fragment of the name and `zi` is an interactive picker. Visited folders appear under ^x in the Ctrl-a f list.

## 4. Panes and windows

```text
Ctrl-a |    split right, same folder           Ctrl-a -    split below
Alt-h/j/k/l move focus                         Ctrl-a H/J/K/L  resize by 5 (hold Ctrl-a, repeat the letter)
Ctrl-a z    zoom a pane to full size and back  Ctrl-a x    close pane
Ctrl-a c    new window in the current folder   Ctrl-a 1..9 go to window N (numbering starts at 1)
Ctrl-a ,    rename window                      Ctrl-a w    window and pane tree
```

The mouse works too: scroll, click a pane, drag a border. Closing the last window of a session moves you to another live session instead of out of tmux (`detach-on-destroy off`).

## 5. Copying text to your laptop's clipboard (OSC 52)

What you copy travels through ssh to the terminal you are typing in (a terminal feature called OSC 52). Windows Terminal, VS Code's terminal, iTerm2, kitty and WezTerm accept it.

```text
ls -la /etc               # something worth copying
Ctrl-a Enter              # copy mode, vi keys: h j k l, w b, 0 $, / to search, n next
v   ...move...   y        # select, copy to your clipboard; Ctrl-v switches to block selection
Ctrl-a ]                  # paste tmux's buffer back into a pane
```

Dragging with the mouse also copies when you let go.

## 6. Copying by hints (tmux-thumbs)

```text
git log --oneline -8      # or: docker ps, journalctl output, anything with ids, paths or URLs
Ctrl-a Space              # letters appear over every match; press one and it is copied to your clipboard
```

Works on container ids, commit ids, addresses, file paths and URLs. Esc cancels.

## 7. Floating panes

```text
Alt-p                 # tmux-floax: a floating shell over your layout that stays. Run `btop` in it.
Alt-p                 # hides it; btop keeps running. Alt-p again brings it back.
Ctrl-a g              # lazygit in a popup that closes when you quit, in the current pane's folder (try it in a git repository)
```

Any command can get a popup: `tmux display-popup -E -w 80% -h 80% 'sudo journalctl -n 200'`.

## 8. The example session

The `main` session in `config/sesh.toml` opens `sudo journalctl -f -n 50` in its lower pane. Ctrl-a z zooms it when you want the whole screen; Ctrl-c in that pane stops following, Ctrl-a x closes the pane, and `sesh connect main` on a fresh tmux server builds it again. Add your own sessions to `config/sesh.toml` on the laptop and run `bash scripts/dev-tmux.sh --apply "$VM"`.

## 9. Housekeeping

```text
Ctrl-a r                      # reload ~/.config/tmux/tmux.conf (edit config/tmux.conf on the laptop, re-run dev-tmux.sh --apply)
Ctrl-a I                      # (capital i) plugin manager: install plugins you add to tmux.conf
Ctrl-a U                      # plugin manager: update plugins
tmux show -g prefix           # should print C-a
```

## 10. The shell (zsh)

- **Right arrow** or **End** accepts the grey suggestion; **Ctrl-Right** accepts one word of it.
- **Tab** opens menu completion; Tab again cycles.
- **Ctrl-r** searches history; **Ctrl-t** inserts a file name picked by fuzzy search; **Alt-c** changes to a folder picked the same way.
- **Ctrl+Backspace** / **Ctrl+Delete** delete a word (a path one segment at a time).
- `z <fragment>` jumps to a frequent folder.
- zsh runs inside tmux. A plain `ssh myvm` gives bash, the login shell, on purpose (chapter 06 says why). Type `zsh` there if you want it.

## 11. Editor and tools (scripts/dev-tools.sh)

- `ssh myvm.edit` / `ssh myvm.edit.<project>` open the editor layout: Neovim with the explorer open on top, a shell in a 40% pane below (Claude Code starts there if you installed it with `--with-claude-code`). Alt-j / Alt-k move between them; Ctrl-a z zooms one to full screen; Ctrl-a d detaches and both keep running.
- LazyVim: **Space** is the leader key. Space e file tree; Space Space or Space f f find files; Space / search text in all files; Space g g lazygit; Space c a code action; `:Mason` language servers; `:Lazy` plugins.
- LazyVim's icons need a Nerd Font in the terminal on your laptop; without one you see boxes in place of icons.
- `lazydocker` is a screen for Docker (useful once Docker is installed); `btop` is the system monitor.
- **Ctrl-r** is atuin's history search when atuin is installed (fzf keeps Ctrl-t and Alt-c).
- `bat file` shows a file with colours; `ll` is a long listing, `lt` a two-level tree.

## Things that feel different

- The start of the shell line is **Ctrl-a Ctrl-a** (the first Ctrl-a is the prefix).
- If a copy does not reach your clipboard, the terminal on your laptop does not accept OSC 52; the text is still in tmux's buffer (`Ctrl-a ]`).
- Alt chords need the terminal to pass Alt through; Windows Terminal does by default. On macOS, set the Option key to act as Alt (Meta) in your terminal's settings.
- **A pane that shows nothing you type** has almost certainly received Ctrl-s (XOFF), which stops output until **Ctrl-q**. What you typed still ran. The shells set up here run `stty -ixon`, so this cannot happen in them.
