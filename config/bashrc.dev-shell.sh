# >>> oracle-vm-playbook dev-shell >>>
# Added to ~/.bashrc by scripts/dev-shell.sh (chapter 06 of the playbook); the script replaces this block on every run.
# bash stays the login shell (commands sent over ssh are written for bash); zsh runs inside tmux.
command -v zoxide >/dev/null && eval "$(zoxide init bash)"
export PATH="$HOME/.cargo/bin:$PATH"
[ -z "${EDITOR:-}" ] && export EDITOR=nano
# No XON/XOFF flow control: a stray Ctrl-s must never freeze a pane
[[ $- == *i* ]] && stty -ixon 2>/dev/null
# Ctrl+Backspace deletes a word (many terminals send ^H for it)
[[ $- == *i* ]] && bind '"\C-h": backward-kill-word' 2>/dev/null
# <<< oracle-vm-playbook dev-shell <<<
