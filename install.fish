#!/usr/bin/env fish
# Fedora 45+ / Umbriel / Noctalia
# Run as your normal user: fish install.fish
# Installs applications, deploys dotfiles and greetd config, restores MesloLGS,
# and installs a compatible CachyOS kernel alongside Fedora when appropriate.
# Noninteractive after initial sudo authentication; stops on errors or conflicts.
#
# Environment overrides:
#   CACHYOS_KERNEL=0   skip the CachyOS kernel stage entirely
#   CACHYOS_IN_VM=1    allow the CachyOS kernel stage inside a VM
#
# Options:
#   --system           only re-apply greetd and dconf settings from the repo

# ---------------------------------------------------------------- helpers ---

function run
    echo "+ $argv"
    command $argv; or begin
        echo "Failed: $argv" >&2
        exit 1
    end
end

function die
    echo $argv >&2
    exit 1
end

# True if ANY of the given RPMs is installed.
function any_rpm_installed
    for pkg in $argv
        rpm -q --quiet $pkg; and return 0
    end
    return 1
end

# True if the Flatpak ref is installed (safe before flatpak itself exists).
function flatpak_installed
    type -q flatpak; and flatpak info $argv >/dev/null 2>&1
end

# ------------------------------------------------------------ greetd setup ---
# greetd runs as root and obeys its config, so the config is COPIED into /etc
# as a root-owned file. A symlink into ~/.dotfiles would let your user account
# rewrite the login manager's config (e.g. autologin as root) and is usually
# unreadable to greetd under SELinux (user_home_t).

# First word of a command line, e.g. "tuigreet" from "tuigreet --time".
function first_word
    string split -f1 ' ' -- (string trim -- $argv[1])
end

function command_exists
    test -n "$argv[1]"; and begin
        test -x "$argv[1]"; or command -q $argv[1]
    end
end

# Refuse a config that would leave greetd crash-looping on a black screen:
# it needs a [default_session] whose command and user exist. Session commands
# that are missing only produce warnings, since greetd can still start.
function greetd_config_ok --argument-names file
    set -l section
    set -l default_cmd
    set -l default_user greeter    # greetd's built-in default when omitted
    set -l initial_cmd
    for line in (string trim < $file)
        if string match -qr '^\[.*\]$' -- $line
            set section $line
            continue
        end
        set -l kv (string match -rg '^(command|user)\s*=\s*(["\'])(.*)\2\s*(#.*)?$' -- $line)
        or continue
        switch "$section:$kv[1]"
            case '[default_session]:command'
                set default_cmd $kv[3]
            case '[default_session]:user'
                set default_user $kv[3]
            case '[initial_session]:command'
                set initial_cmd $kv[3]
        end
    end

    if test -z "$default_cmd"
        echo "greetd config has no [default_session] command: $file" >&2
        return 1
    end
    set -l greeter (first_word $default_cmd)
    if not command_exists $greeter
        echo "greetd greeter command not found: $greeter" >&2
        return 1
    end
    if not getent passwd $default_user >/dev/null
        echo "greetd greeter user does not exist: $default_user (check: getent passwd greetd greeter)" >&2
        return 1
    end

    # Warnings only: the login screen still works without these.
    set -l session (string match -rg -- '--cmd[= ]\s*(\S+)' $default_cmd)
    if set -q session[1]; and not command_exists $session[1]
        echo "WARNING: tuigreet --cmd target not found: $session[1] (graphical login will fail until it exists)" >&2
    end
    if test -n "$initial_cmd"; and not command_exists (first_word $initial_cmd)
        echo "WARNING: [initial_session] command not found: "(first_word $initial_cmd)" (autologin will fall back to the greeter)" >&2
    end
    return 0
end

function deploy_greetd --argument-names dotfiles
    set -l src "$dotfiles/system/etc/greetd/config.toml"
    set -l dst /etc/greetd/config.toml
    if not test -f "$src"
        echo "No saved greetd config at $src; skipping greetd."
        return 0
    end
    if not command -q greetd
        echo 'greetd is not installed yet; skipping greetd (run the full installer first).'
        return 0
    end
    if not greetd_config_ok "$src"
        echo 'Skipping greetd deployment and enablement; fix the config above and rerun.' >&2
        return 0
    end

    echo 'Deploying greetd / tuigreet configuration...'
    # Undo links left by an earlier `stow` into /etc. A folded /etc/greetd
    # would make the copy below write into the repository itself.
    if sudo -n test -L /etc/greetd
        run sudo -n rm -- /etc/greetd
    end
    if sudo -n test -L $dst
        run sudo -n rm -- $dst
    end
    run sudo -n install -d -o root -g root -m 0755 /etc/greetd
    if not sudo -n cmp -s "$src" $dst
        run sudo -n install --backup=numbered -o root -g root -m 0644 "$src" $dst
    else
        run sudo -n chown root:root $dst
        run sudo -n chmod 0644 $dst
    end
    run sudo -n restorecon $dst

    # Do not replace another display manager or restart the current session.
    set -l active_dm (systemctl show -p Id --value display-manager.service 2>/dev/null)
    if test -n "$active_dm"; and test "$active_dm" != greetd.service; and test "$active_dm" != display-manager.service
        echo "Another display manager is configured ($active_dm). Leaving it unchanged."
        echo 'Disable it manually before enabling greetd.service.'
    else
        run sudo -n systemctl enable greetd.service
        run sudo -n systemctl set-default graphical.target
        echo 'greetd config applied and enabled; it takes effect on the next boot.'
        echo '(Restarting greetd from inside a graphical session ends that session.)'
    end
end

# ----------------------------------------------------------- dconf setup ---
# GTK 4 apps and the desktop portal take the icon theme, cursor and fonts from
# dconf (gsettings), not from settings.ini, and dconf is not a dotfile.
# Save it on a configured machine with:
#   dconf dump /org/gnome/desktop/interface/ > ~/.dotfiles/system/dconf/interface.ini
function apply_dconf --argument-names dotfiles
    set -l dump "$dotfiles/system/dconf/interface.ini"
    if not test -f "$dump"
        echo "No saved dconf settings at $dump; skipping."
        return 0
    end
    if not command -q dconf
        echo 'dconf is not installed; skipping desktop interface settings.'
        return 0
    end
    echo 'Applying desktop interface settings (icon theme, cursor, fonts)...'
    run dconf load /org/gnome/desktop/interface/ <"$dump"
end

# ---------------------------------------------------------- preconditions ---

test (id -u) -ne 0; or die 'Run this as your normal user, not with sudo.'
if not test -f /etc/fedora-release; or not type -q dnf
    die 'This installer requires regular Fedora with DNF.'
end
set -l fedora (rpm -E %fedora)
if not string match -qr '^[0-9]+$' -- $fedora; or test $fedora -lt 45
    die 'This installer targets Fedora 45 or newer.'
end
set -l arch (uname -m)

# Locate the repository even when launched from another working directory.
set -l dotfiles (dirname (realpath (status filename)))
test -d "$dotfiles/.config"
or die "Expected a .config directory in $dotfiles; keep install.fish at the repository root."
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
    set -q installer_sudo_keepalive[1]; and kill $installer_sudo_keepalive 2>/dev/null
end

# `fish install.fish --system` re-applies only the system config (greetd)
# after editing it in the repository, without reinstalling anything.
if contains -- --system $argv
    deploy_greetd $dotfiles
    apply_dconf $dotfiles
    exit
end

# ---------------------------------------------------------- package lists ---
# Keep the package lists here so they are easy to edit.

set -l essentials \
    fish git stow openssh-clients curl wget2 unzip zip rsync \
    eza fastfetch btop jq ripgrep fd-find fzf \
    lm_sensors smartmontools flatpak fontconfig

set -l desktop \
    noctalia ghostty qt5ct qt6ct greetd tuigreet \
    pipewire pipewire-pulseaudio pipewire-alsa wireplumber pavucontrol \
    xdg-desktop-portal xdg-desktop-portal-gtk \
    wl-clipboard grim slurp brightnessctl playerctl \
    gvfs gvfs-fuse gvfs-smb gcr gnome-keyring \
    polkit xorg-x11-server-Xwayland \
    google-noto-color-emoji-fonts

# Steam and the 32-bit (multilib) packages only exist on x86_64.
set -l gaming \
    steam mangohud mangohud.i686 gamemode pipewire.i686 \
    mesa-vulkan-drivers mesa-vulkan-drivers.i686 \
    mesa-dri-drivers mesa-dri-drivers.i686

# Prefer native packages for these apps when available in enabled repositories.
# Existing installations (RPM or Flatpak) are retained, not migrated.
set -l native_preferred \
    vesktop:dev.vencord.Vesktop \
    gnome-text-editor:org.gnome.TextEditor \
    baobab:org.gnome.baobab

# Official or better-supported Flatpak builds for these applications.
set -l flatpaks \
    dev.eden_emu.eden \
    md.obsidian.Obsidian \
    org.prismlauncher.PrismLauncher \
    app.zen_browser.zen \
    org.vinegarhq.Sober \
    com.bitwarden.desktop

# GPU Screen Recorder requires a system Flatpak for AMD/Intel monitor capture.
set -l recorder com.dec05eba.gpu_screen_recorder

# ----------------------------------------------------------- repositories ---
# All repositories are configured first so every RPM can be installed in a
# single DNF transaction (one metadata load, one dependency solve).

# RPM Fusion (native Steam). Both release packages in one transaction.
set -l rpmfusion
for repo in free nonfree
    rpm -q --quiet rpmfusion-$repo-release
    or set -a rpmfusion "https://mirrors.rpmfusion.org/$repo/fedora/rpmfusion-$repo-release-$fedora.noarch.rpm"
end
set -q rpmfusion[1]; and run sudo -n dnf install -y $rpmfusion

# Terra (Umbriel and Luciole nightly packages)
# Bootstrap using the repository's published signing key, not --nogpgcheck.
if not rpm -q --quiet terra-release
    set -l terra "https://repos.fyralabs.com/terra$fedora"
    run sudo -n dnf install -y --repofrompath "terra,$terra" \
        --setopt="terra.gpgkey=$terra/key.asc" \
        --setopt=terra.gpgcheck=1 terra-release
end

# Native VSCodium (keeps access to host tooling and Git).
set -l want_codium 0
if not rpm -q --quiet codium
    set want_codium 1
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
        or die 'Could not write /etc/yum.repos.d/vscodium.repo'
    end
end

# ---------------------------------------------- native-vs-Flatpak choices ---
# One repoquery for all candidates instead of one DNF run per package.

set -l flatpak_apps     # user Flatpaks still to install
set -l native_rpms      # native-preferred RPMs that are available
set -l query_pkgs
set -l query_apps
for entry in $native_preferred
    set -l parts (string split -m 1 : -- $entry)
    if rpm -q --quiet $parts[1]; or flatpak_installed $parts[2]
        continue
    end
    set -a query_pkgs $parts[1]
    set -a query_apps $parts[2]
end
if set -q query_pkgs[1]
    # Privileged so it shares DNF's cache; -y accepts repo key imports.
    # DNF5's --queryformat does not append a newline, so add one explicitly.
    set -l available (sudo -n dnf -y -q repoquery --available --queryformat '%{name}\n' $query_pkgs)
    or die 'Failed to query repositories for native-preferred packages.'
    for i in (seq (count $query_pkgs))
        if contains -- $query_pkgs[$i] $available
            set -a native_rpms $query_pkgs[$i]
        else
            echo "$query_pkgs[$i] unavailable as RPM; using Flathub instead."
            set -a flatpak_apps $query_apps[$i]
        end
    end
end

# ----------------------------------------------------- single RPM install ---

# Retain an existing noctalia-git rather than conflict with it.
if rpm -q --quiet noctalia-git
    set desktop (string match -v -- noctalia $desktop)
end

set -l packages $essentials $desktop $native_rpms
if test "$arch" = x86_64
    set -a packages $gaming
    # Tools used by the CachyOS stage; usually preinstalled, cheap to ensure.
    test "$CACHYOS_KERNEL" != 0; and set -a packages dnf5-plugins grubby mokutil
else
    echo "Skipping Steam and 32-bit packages on $arch."
end
# Retain already-installed variants rather than replace them with nightlies.
type -q umbriel; or set -a packages umbriel-nightly
type -q luciole; or set -a packages luciole-nightly
test $want_codium -eq 1; and set -a packages codium

run sudo -n dnf install -y $packages

# Flatpak's /etc/profile.d script only adds its export directories to
# XDG_DATA_DIRS at login. Add them for this run too, so a freshly installed
# Flatpak doesn't warn on every command and the apps are found immediately.
# (Quoted so an unset variable gives "" instead of making string read stdin.)
set -l data_dirs (string split : -- "$XDG_DATA_DIRS" | string match -v '')
set -q data_dirs[1]; or set data_dirs /usr/local/share /usr/share
set -l flatpak_user_share "$HOME/.local/share/flatpak/exports/share"
test -n "$XDG_DATA_HOME"; and set flatpak_user_share "$XDG_DATA_HOME/flatpak/exports/share"
for dir in /var/lib/flatpak/exports/share $flatpak_user_share
    contains -- $dir $data_dirs; or set data_dirs $dir $data_dirs
end
set -gx XDG_DATA_DIRS (string join : -- $data_dirs)

# Prism Launcher is installed via Flatpak and manages its own Java runtimes.
# No host Java packages or Adoptium repository are needed for Minecraft.

# --------------------------------------------------------------- Flatpaks ---

# Flathub (user apps). Keep repository signature verification enabled.
run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# Keep existing installations and avoid creating duplicates where known.
for app in $flatpaks
    flatpak_installed $app; and continue
    set -l native_app
    switch $app
        case dev.eden_emu.eden
            set native_app eden-emulator eden
        case md.obsidian.Obsidian
            set native_app obsidian
        case org.prismlauncher.PrismLauncher
            set native_app prismlauncher
        case app.zen_browser.zen
            set native_app zen-browser
        case com.bitwarden.desktop
            set native_app bitwarden bitwarden-desktop
    end
    if any_rpm_installed $native_app
        echo "Keeping existing native installation for $app."
        test $app = org.prismlauncher.PrismLauncher
        and echo 'Native Prism may require separately installed Java runtimes.'
        continue
    end
    set -a flatpak_apps $app
end

# One Flatpak transaction for every missing user app (shared runtimes are
# resolved and downloaded once).
set -q flatpak_apps[1]; and run flatpak install --user -y flathub $flatpak_apps

# Install GPU Screen Recorder system-wide for AMD/Intel monitor capture.
# Never remove an existing user installation or its data automatically.
if not flatpak_installed --system $recorder
    if flatpak_installed --user $recorder
        echo 'GPU Screen Recorder already exists as a user Flatpak.'
        echo 'Installing system version for monitor capture; remove the user copy manually if desired.'
    end
    run sudo -n flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    run sudo -n flatpak install --system -y flathub $recorder
end

# --------------------------------------------------------------- dotfiles ---

# The existing Fish config expects the GCR socket.
run systemctl --user --no-ask-password enable --now gcr-ssh-agent.socket

# Files that programs create with defaults on first run (shell config,
# Noctalia's settings after its setup wizard). If the repository provides its
# own version, move the generated one aside so Stow can link yours. Anything
# not listed here still stops the run as a conflict.
set -l replaceable \
    .config/fish/config.fish \
    .local/state/noctalia/settings.toml \
    .local/state/noctalia/.setup-complete
set -l stamp (date +%Y%m%d-%H%M%S)
set -l moved_from
set -l moved_to

# A running Noctalia saves its in-memory settings back to settings.toml as
# soon as the file goes away, re-creating the conflict. Stop it first; it is
# started again by logging back in (or by your compositor's autostart).
set -l noctalia_settings .local/state/noctalia/settings.toml
set -l noctalia_stopped 0
if test -e "$dotfiles/$noctalia_settings"; and test -f "$HOME/$noctalia_settings"; and not test -L "$HOME/$noctalia_settings"
    and pgrep -u (id -u) -x noctalia >/dev/null
    echo 'Stopping Noctalia so it cannot rewrite its settings during deployment...'
    pkill -u (id -u) -x noctalia
    for i in (seq 10)
        pgrep -u (id -u) -x noctalia >/dev/null; or break
        sleep 0.5
    end
    pgrep -u (id -u) -x noctalia >/dev/null
    and die 'Noctalia is still running; quit it and run the installer again.'
    set noctalia_stopped 1
end

for rel in $replaceable
    set -l target "$HOME/$rel"
    test -e "$dotfiles/$rel"; or continue
    test -f "$target"; and not test -L "$target"; or continue
    set -l backup "$target.backup.$stamp"
    # Never overwrite an earlier backup.
    if test -e "$backup"; or test -L "$backup"
        die "Backup already exists at $backup; refusing to overwrite it."
    end
    run mv -- "$target" "$backup"
    set -a moved_from "$target"
    set -a moved_to "$backup"
end

# Deploy the repository as a single Stow package. Never adopt or overwrite
# existing configuration files automatically. Stop on remaining conflicts.
# --no-folding links individual files, never whole directories: otherwise a
# missing ~/.local/state/noctalia (etc.) would become a link into the repo and
# apps would write their runtime state and caches straight into your dotfiles.
set -l stow_args --dir="$dotfiles" --target="$HOME" --no-folding \
    --ignore='(^|/)install(-noninteractive)?\.fish$' \
    --ignore='^system$'

echo 'Checking Stow deployment for conflicts...'
if not stow --simulate $stow_args .
    # Put the moved files back so a failed run leaves everything untouched.
    for i in (seq (count $moved_from))
        mv -- "$moved_to[$i]" "$moved_from[$i]"
        and echo "Restored $moved_from[$i]."
    end
    die 'Stow reported conflicts; nothing was deployed.'
end
run stow --verbose $stow_args .

# Make Fish the login shell. usermod is the noninteractive equivalent of
# `chsh -s` (Fedora ships chsh separately, in util-linux-user, and it would
# prompt for a password). Takes effect at the next login.
set -l fish_path (command -s fish)
set -l login_shell (string split : -- (getent passwd (id -un)))[7]
if test "$login_shell" != "$fish_path"
    grep -qxF -- "$fish_path" /etc/shells
    or die "$fish_path is not listed in /etc/shells; refusing to set it as the login shell."
    run sudo -n usermod --shell "$fish_path" (id -un)
    echo "Login shell changed from $login_shell to $fish_path (applies at next login)."
end
if set -q moved_to[1]
    echo 'Replaced program-generated defaults with your versions; backups:'
    printf '  %s\n' $moved_to
end
if test $noctalia_stopped -eq 1
    echo 'Noctalia was stopped. Log out and back in to start it with your settings.'
end
apply_dconf $dotfiles

# ------------------------------------------------------------------- font ---
# Restore the exact family used by Ghostty. Update (not force-rebuild) the
# font cache so fonts supplied by the dotfiles are detected first.

function has_meslo
    fc-list : family | string match -qr '(^|,)MesloLGS Nerd Font(,|$)'
end

run fc-cache
if not has_meslo
    echo 'Installing MesloLGS Nerd Font...'
    set -l font_version v3.5.1
    set -l data_home "$HOME/.local/share"
    test -n "$XDG_DATA_HOME"; and set data_home "$XDG_DATA_HOME"
    set -l font_dir "$data_home/fonts/MesloLGS"
    set -l tmp (mktemp -d); and test -d "$tmp"
    or die 'Could not create a temporary directory.'
    # The .tar.xz archive is ~4.5 MiB versus ~107 MiB for the .zip.
    if curl --fail --location --retry 3 --proto '=https' --output "$tmp/Meslo.tar.xz" \
            "https://github.com/ryanoasis/nerd-fonts/releases/download/$font_version/Meslo.tar.xz"
        and tar -xJf "$tmp/Meslo.tar.xz" -C "$tmp" --wildcards --transform='s|.*/||' '*MesloLGSNerdFont-*.ttf'
        and mkdir -p "$font_dir"
        and install -m 0644 "$tmp"/MesloLGSNerdFont-*.ttf "$font_dir/"
        rm -rf -- "$tmp"
    else
        rm -rf -- "$tmp"
        die 'MesloLGS Nerd Font installation failed.'
    end
    run fc-cache "$font_dir"
    has_meslo; or die 'MesloLGS Nerd Font was not detected by Fontconfig.'
end

# ----------------------------------------------------------------- greetd ---
# Deploy the login manager only after the user environment is ready.
deploy_greetd $dotfiles

# ---------------------------------------------------------- CachyOS kernel ---
# Install the Fedora port of CachyOS alongside the stock Fedora kernel.
# Default: skip VMs, containers and Secure Boot systems.
# Keep the existing default boot entry until the new kernel is tested.

function install_cachyos_kernel
    if test "$CACHYOS_KERNEL" = 0
        echo 'CachyOS kernel installation disabled.'
        return 0
    end
    if test (uname -m) != x86_64
        echo 'Skipping CachyOS: this installer supports its x86_64 builds only.'
        return 0
    end
    if not type -q systemd-detect-virt
        echo 'Skipping CachyOS: cannot reliably detect virtualization.'
        return 0
    end
    if systemd-detect-virt --container --quiet
        echo 'Skipping CachyOS: containers share their host kernel.'
        return 0
    end
    if systemd-detect-virt --vm --quiet; and test "$CACHYOS_IN_VM" != 1
        echo 'Skipping CachyOS in a VM (set CACHYOS_IN_VM=1 to test it).'
        return 0
    end

    # glibc reports ISA levels supported by the actual CPU and OS, including
    # virtual CPUs. Do not infer compatibility from a marketing/model name.
    set -l loader /lib64/ld-linux-x86-64.so.2
    if not test -x $loader
        echo 'Skipping CachyOS: x86-64 glibc loader unavailable.'
        return 0
    end
    set -l hwcaps (env LC_ALL=C $loader --help)
    or begin
        echo 'Skipping CachyOS: CPU compatibility check failed.'
        return 0
    end
    set -l level
    if string match -qr '^\s*x86-64-v3 \(supported, searched\)' -- $hwcaps
        set level v3
    else if string match -qr '^\s*x86-64-v2 \(supported, searched\)' -- $hwcaps
        set level v2
    else
        echo 'Skipping CachyOS: CPU does not report x86-64-v2 or v3 support.'
        return 0
    end

    # A third-party kernel may not be trusted by the Fedora Secure Boot chain.
    # Never disable Secure Boot or enroll keys automatically.
    if test -d /sys/firmware/efi
        set -l sb (env LC_ALL=C mokutil --sb-state 2>&1)
        or begin
            echo 'Skipping CachyOS: Secure Boot state could not be verified.'
            return 0
        end
        if not string match -q 'SecureBoot disabled' -- $sb
            echo 'Skipping CachyOS: Secure Boot enabled or state uncertain.'
            return 0
        end
    end

    # The Fedora LTO COPR can interfere with GCC-kernel AKMOD builds. Prefer
    # GCC if akmods/DKMS or a GCC CachyOS kernel is already installed.
    set -l compiler lto
    any_rpm_installed akmods dkms kernel-cachyos-core kernel-cachyos-lts-core
    and set compiler gcc

    set -l project bieszczaders/kernel-cachyos
    set -l kernel kernel-cachyos
    test $level = v2; and set kernel kernel-cachyos-lts
    if test $compiler = lto
        set project bieszczaders/kernel-cachyos-lto
        set kernel $kernel-lto
    end
    set -l cpu (env LC_ALL=C lscpu | string match -r '^Model name:.*$')
    set -q cpu[1]; and echo $cpu[1]
    echo "CachyOS selection: $kernel ($level, $compiler)"

    # Stock Fedora remains a recovery option. Do not use --allowerasing or
    # remove any existing kernels. Require an existing default boot image.
    if not rpm -q --quiet kernel-core
        echo 'Skipping CachyOS: no stock Fedora kernel-core installed for recovery.'
        return 0
    end
    set -l old_default (sudo -n grubby --default-kernel)
    or begin
        echo 'Skipping CachyOS: could not identify the current boot entry.'
        return 0
    end
    if test (count $old_default) -ne 1; or not sudo -n test -f "$old_default"
        echo 'Skipping CachyOS: existing default kernel image could not be verified.'
        return 0
    end

    # COPR enablement and GPG key imports are noninteractive; signatures
    # are still checked. A missing package/repository is a real error.
    run sudo -n dnf -y copr enable $project
    # Prevent install-only cleanup from removing recovery kernels in this transaction.
    set -l devel $kernel-devel-matched
    echo "+ sudo -n dnf install -y --setopt=installonly_limit=0 $kernel $devel"
    if not sudo -n dnf install -y --setopt=installonly_limit=0 $kernel $devel
        sudo -n grubby --set-default="$old_default"
        or echo 'WARNING: could not restore previous boot default.' >&2
        die 'CachyOS kernel installation failed.'
    end
    # Fedora kernel package hooks can change the default during installation.
    # Restore it explicitly; do not install a persistent default-switch hook.
    run sudo -n grubby --set-default="$old_default"
    run rpm -q $kernel $devel
    echo "Installed $kernel. Previous boot default retained: $old_default"
    echo 'Select the CachyOS entry in GRUB to test it before changing the default.'
    if type -q getenforce; and test (getenforce) != Disabled
        echo 'CachyOS Fedora maintainers recommend the SELinux module-loading policy:'
        echo '  sudo setsebool -P domain_kernel_load_modules on'
        echo 'Review this policy before booting CachyOS; the installer leaves SELinux unchanged.'
    end
    echo 'After a successful test boot, set it as default if desired:'
    echo '  sudo grubby --set-default=/boot/vmlinuz-(uname -r)  # Fish, while booted into CachyOS'
end

# Keep kernel work last so the regular desktop is deployed even if COPR fails.
install_cachyos_kernel

echo 'Application installation, dotfiles deployment, and font setup complete.'
echo 'Log out and back in to apply session-level changes.'