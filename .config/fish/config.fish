# ~/.config/fish/config.fish

# SSH
set -gx SSH_AUTH_SOCK $XDG_RUNTIME_DIR/openssh-agent.socket

# Aliases
alias ls='eza --icons=auto -a'
alias ll='eza --icons=auto -l --git --group-directories-first --time-style long-iso'
alias la='eza --icons=auto -la'
alias lt='eza --icons=auto --tree'
alias ai='cd ~/AI; opencode'

# Abbreviations
abbr ns 'nh os switch'
abbr nt 'nh os test'
abbr nx 'cd ~/nixos'
abbr nxh 'cd ~/nixos/home'
abbr sn 'sudo nano'
abbr sx 'sudo nano ~/nixos/configuration.nix'

# Interactive shell settings
set -g fish_prompt_pwd_dir_length 0
set -g fish_transient_prompt 1
set -g __fish_git_prompt_show_informative_status true
set -g fish_greeting ''

# opencode
fish_add_path /home/tsora/.opencode/bin
