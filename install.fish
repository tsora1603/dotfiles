#!/usr/bin/env fish
# Fedora 45+ / Umbriel / Noctalia
# Run as your normal user: fish install.fish
# Installs applications, deploys dotfiles and greetd config, and restores MesloLGS Nerd Font.
# Noninteractive after initial sudo authentication; stops on errors or conflicts.

function run
    echo "+ $argv"
    command $argv; or begin
        echo "Failed: $argv" >&2
        exit 1
    end
end

if test (id -u) -eq 0
    echo 'Run this as your normal user, not with sudo.' >&2
    exit 1
end
if not test -f /etc/fedora-release; or not type -q dnf
    echo 'This installer requires regular Fedora with DNF.' >&2
    exit 1
end
set -l fedora (rpm -E %fedora)
if not string match -qr '^[0-9]+$' -- $fedora; or test $fedora -lt 45
    echo 'This installer targets Fedora 45 or newer.' >&2
    exit 1
end

# Locate the repository even when launched from another working directory.
set -l dotfiles (dirname (realpath (status filename)))
if not test -d "$dotfiles/.config"
    echo "Expected a .config directory in $dotfiles; keep install.fish at the repository root." >&2
    exit 1
end
cd "$dotfiles"; or exit 1

# Authenticate once; refresh the sudo timestamp while the installer runs.
# All subsequent sudo commands use -n so they fail instead of prompting.
echo 'Authenticating for system installation...'
sudo -v; or exit 1

fish --no-config -c '
    while kill -0 $argv[1] 2>/dev/null
        sudo -n -v; or exit 1
        sleep 60
    end
' $fish_pid </dev/null >/dev/null 2>&1 &
set -g installer_sudo_keepalive $last_pid

function stop_sudo_keepalive --on-event fish_exit
    if set -q installer_sudo_keepalive[1]
        kill $installer_sudo_keepalive 2>/dev/null
    end
end

# Keep the package lists here so they are easy to edit.
set -l essentials \
    fish git stow openssh-clients curl wget2 unzip zip rsync \
    eza fastfetch btop jq ripgrep fd-find fzf \
    lm_sensors smartmontools flatpak fontconfig

set -l desktop \
    noctalia ghostty qt5ct qt6ct greetd tuigreet \
    pipewire pipewire.i686 pipewire-pulseaudio pipewire-alsa wireplumber pavucontrol \
    xdg-desktop-portal xdg-desktop-portal-gtk \
    wl-clipboard grim slurp brightnessctl playerctl \
    gvfs gvfs-fuse gvfs-smb gcr gnome-keyring \
    polkit xorg-x11-server-Xwayland \
    google-noto-color-emoji-fonts

set -l gaming \
    steam prismlauncher mangohud mangohud.i686 gamemode \
    mesa-vulkan-drivers mesa-vulkan-drivers.i686 \
    mesa-dri-drivers mesa-dri-drivers.i686 \
    java-21-openjdk java-17-openjdk

set -l flatpaks \
    app.zen_browser.zen \
    dev.vencord.Vesktop \
    md.obsidian.Obsidian

# Base tools
run sudo -n dnf install -y $essentials

# RPM Fusion (native Steam)
for repo in free nonfree
    if not rpm -q rpmfusion-$repo-release >/dev/null 2>&1
        run sudo -n dnf install -y "https://mirrors.rpmfusion.org/$repo/fedora/rpmfusion-$repo-release-$fedora.noarch.rpm"
    end
end

# Terra (Umbriel and Luciole nightly packages)
# Bootstrap using the repository's published signing key, not --nogpgcheck.
if not rpm -q terra-release >/dev/null 2>&1
    set -l terra "https://repos.fyralabs.com/terra$fedora"
    run sudo -n dnf install -y --repofrompath "terra,$terra" \
        --setopt="terra.gpgkey=$terra/key.asc" \
        --setopt=terra.gpgcheck=1 terra-release
end

# Retain already-installed variants rather than replace them with nightlies.
if not type -q umbriel
    run sudo -n dnf install -y umbriel-nightly
end
if not type -q luciole
    run sudo -n dnf install -y luciole-nightly
end
if rpm -q noctalia-git >/dev/null 2>&1
    set -l filtered
    for pkg in $desktop
        if test "$pkg" != noctalia
            set -a filtered $pkg
        end
    end
    set desktop $filtered
end
run sudo -n dnf install -y $desktop
run sudo -n dnf install -y $gaming

# Native VSCodium (keeps access to host tooling and Git).
if not rpm -q codium >/dev/null 2>&1
    if not test -f /etc/yum.repos.d/vscodium.repo
        printf '%s\n' \
            '[gitlab.com_paulcarroty_vscodium_repo]' \
            'name=VSCodium' \
            'baseurl=https://paulcarroty.gitlab.io/vscodium-deb-rpm-repo/rpms/' \
            'enabled=1' \
            'gpgcheck=1' \
            'repo_gpgcheck=1' \
            'gpgkey=https://gitlab.com/paulcarroty/vscodium-deb-rpm-repo/raw/master/pub.gpg' \
            'metadata_expire=1h' | sudo -n tee /etc/yum.repos.d/vscodium.repo >/dev/null
        or exit 1
    end
    run sudo -n dnf install -y codium
end

# User Flatpaks; avoid duplicates of system Flatpaks or native RPMs.
run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
for app in $flatpaks
    set -l native_app
    switch $app
        case app.zen_browser.zen
            set native_app zen-browser
        case dev.vencord.Vesktop
            set native_app vesktop
        case md.obsidian.Obsidian
            set native_app obsidian
    end
    if flatpak info "$app" >/dev/null 2>&1
        continue
    end
    if test -n "$native_app"; and rpm -q "$native_app" >/dev/null 2>&1
        continue
    end
    run flatpak install --user -y --noninteractive flathub "$app"
end

# The existing Fish config expects the GCR socket.
run systemctl --user --no-ask-password enable --now gcr-ssh-agent.socket

# Deploy the repository as a single Stow package. Never adopt or overwrite
# existing configuration files automatically. Stop on conflicts.
set -l stow_args --dir="$dotfiles" --target="$HOME" \
    --ignore='(^|/)install(-noninteractive)?\.fish$' \
    --ignore='^system$'

echo 'Checking Stow deployment for conflicts...'
run stow --simulate --verbose $stow_args .
run stow --verbose $stow_args .

# Restore the exact family used by Ghostty. First refresh the font cache so
# fonts supplied by the dotfiles are detected before downloading anything.
run fc-cache -f
if not fc-list : family | string match -qr '(^|,)MesloLGS Nerd Font(,|$)'
    echo 'Installing MesloLGS Nerd Font...'
    set -l font_version v3.5.1
    set -l font_dir "$HOME/.local/share/fonts/MesloLGS"
    if set -q XDG_DATA_HOME[1]; and test -n "$XDG_DATA_HOME"
        set font_dir "$XDG_DATA_HOME/fonts/MesloLGS"
    end
    set -l tmp (mktemp -d)
    if test -z "$tmp"; or not test -d "$tmp"
        echo 'Could not create a temporary directory.' >&2
        exit 1
    end
    if curl --fail --location --retry 3 --output "$tmp/Meslo.zip" \
            "https://github.com/ryanoasis/nerd-fonts/releases/download/$font_version/Meslo.zip"; \
            and unzip -j -o "$tmp/Meslo.zip" 'MesloLGSNerdFont-*.ttf' -d "$tmp"; \
            and mkdir -p "$font_dir"; \
            and install -m 0644 "$tmp"/MesloLGSNerdFont-*.ttf "$font_dir/"
        rm -rf -- "$tmp"
    else
        rm -rf -- "$tmp"
        echo 'MesloLGS Nerd Font installation failed.' >&2
        exit 1
    end
    run fc-cache -f
    if not fc-list : family | string match -qr '(^|,)MesloLGS Nerd Font(,|$)'
        echo 'MesloLGS Nerd Font was not detected by Fontconfig.' >&2
        exit 1
    end
end

# Deploy the login manager only after the user environment is ready.
# Copy reviewed configuration as root; never stow /etc into a user-owned tree.
set -l greetd_config "$dotfiles/system/etc/greetd/config.toml"
if test -f "$greetd_config"
    echo 'Deploying greetd / tuigreet configuration...'
    run sudo -n install -d -o root -g root -m 0755 /etc/greetd
    if not sudo -n cmp -s "$greetd_config" /etc/greetd/config.toml; or sudo -n test -L /etc/greetd/config.toml
        run sudo -n install --backup=numbered -o root -g root -m 0644 \
            "$greetd_config" /etc/greetd/config.toml
    else
        run sudo -n chown root:root /etc/greetd/config.toml
        run sudo -n chmod 0644 /etc/greetd/config.toml
    end
    run sudo -n restorecon /etc/greetd/config.toml

    # Do not replace another display manager or restart the current session.
    set -l active_dm (systemctl show -p Id --value display-manager.service 2>/dev/null)
    if test -n "$active_dm"; and test "$active_dm" != greetd.service; and test "$active_dm" != display-manager.service
        echo "Another display manager is configured ($active_dm). Leaving it unchanged."
        echo 'Disable it manually before enabling greetd.service.'
    else
        run sudo -n systemctl enable greetd.service
        run sudo -n systemctl set-default graphical.target
        echo 'greetd is enabled for the next boot; it has not been restarted.'
    end
else
    echo "No saved greetd config at $greetd_config; skipping config deployment and service enablement."
end

echo 'Application installation, dotfiles deployment, and font setup complete.'
echo 'Log out and back in to apply session-level changes.'