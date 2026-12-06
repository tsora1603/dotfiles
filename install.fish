#!/usr/bin/env fish
# ============================================================================
#  install.fish: sets up a fresh Fedora machine the way I like it
# ============================================================================
#
#  WHAT IT DOES, IN ORDER
#    1. Checks the computer and asks for your password once
#    2. Adds extra software sources (RPM Fusion, Terra, VSCodium) and makes
#       sure Ghostty comes from Terra
#    3. Installs system apps with DNF
#    4. Installs Flatpak apps from Flathub
#    5. Links your config files from this folder into your home folder (Stow)
#    6. Applies desktop settings, the Noctalia logo, the SSH key agent,
#       and makes fish your shell
#    7. Installs the MesloLGS Nerd Font if it's missing
#    8. Sets up the login screen (greetd + tuigreet)
#    9. Installs the CachyOS kernel next to Fedora's (real hardware only)
#
#  HOW TO RUN IT
#    fish install.fish                 the full setup (safe to run again)
#    fish install.fish --system        only re-apply login screen, desktop settings, Noctalia logo
#    CACHYOS_KERNEL=0 fish install.fish    full setup, but skip the kernel
#    CACHYOS_IN_VM=1 fish install.fish     also try the kernel inside a VM
#
#  SAFETY
#    - Run it as yourself, not with sudo. It asks for your password once.
#    - It stops at the first error and says what went wrong.
#    - It never overwrites your files without making a backup first.
#    - It never removes your current kernel or changes what boots by default.
#
#  Lines starting with # are notes for humans; the computer ignores them.
# ============================================================================


# ============================================================================
#  YOUR SETTINGS: edit these lists to change what gets installed
#  (one name per line; every line except the last ends with a backslash \ )
# ============================================================================

# Basic command-line tools.
set -l essentials \
    fish git stow openssh-clients curl wget2 unzip zip rsync \
    eza fastfetch btop jq ripgrep fd-find fzf \
    lm_sensors smartmontools flatpak fontconfig

# The desktop: shell, terminal, login screen, sound, screenshots, Bluetooth, etc.
set -l desktop \
    noctalia ghostty qt5ct qt6ct greetd tuigreet \
    pipewire pipewire-pulseaudio pipewire-alsa wireplumber pavucontrol \
    xdg-desktop-portal xdg-desktop-portal-gtk \
    wl-clipboard grim slurp brightnessctl playerctl \
    gvfs gvfs-fuse gvfs-smb gcr gnome-keyring \
    polkit xorg-x11-server-Xwayland \
    google-noto-color-emoji-fonts \
    bluez

# Gaming. Only installed on normal 64-bit PCs (x86_64).
# Names ending in .i686 are the 32-bit versions many games still need.
set -l gaming \
    steam mangohud mangohud.i686 gamemode pipewire.i686 \
    mesa-vulkan-drivers mesa-vulkan-drivers.i686 \
    mesa-dri-drivers mesa-dri-drivers.i686

# Apps to install as normal system packages if possible, otherwise as a Flatpak.
# Format:  system-package-name:flatpak-id
set -l prefer_system_package \
    vesktop:dev.vencord.Vesktop \
    gnome-text-editor:org.gnome.TextEditor \
    baobab:org.gnome.baobab

# Apps to install from Flathub.
# Format:  flatpak-id:system-package-names-to-look-for
# If one of the system packages after the colon is already installed, the
# Flatpak is skipped so you don't end up with the app twice. (Commas between
# several names; nothing after the colon means "no system version exists".)
set -l flatpaks \
    dev.eden_emu.eden:eden-emulator,eden \
    md.obsidian.Obsidian:obsidian \
    org.prismlauncher.PrismLauncher:prismlauncher \
    app.zen_browser.zen:zen-browser \
    org.vinegarhq.Sober: \
    com.bitwarden.desktop:bitwarden,bitwarden-desktop

# GPU Screen Recorder is installed for all users, because that's the only way
# it can record the screen on AMD/Intel graphics.
set -l screen_recorder com.dec05eba.gpu_screen_recorder

# Files that programs create on their first run (with default contents).
# If this folder has its own version, the program's one is backed up and
# replaced. Any OTHER existing file stops the script instead.
set -l replaceable_files \
    .config/fish/config.fish \
    .local/state/noctalia/.setup-complete

# Folders linked AS A WHOLE into this repo, instead of file by file.
# Anything you save into them (e.g. a new wallpaper) lands straight in the
# repo, ready to commit.  Format:  folder-in-your-home:folder-in-this-repo
set -l linked_folders \
    Pictures/Wallpapers:wallpapers

# Image to use as Noctalia's own logo (in the bar's window title, etc.),
# as a path inside this folder. Leave it empty ('') to keep Noctalia's logo.
set -l noctalia_logo .local/share/icons/buuf-nestort/apps/noctalia.png

# Version of the MesloLGS Nerd Font to download if it's missing.
set -l font_version v3.5.1


# ============================================================================
#  BEHIND THE SCENES: small helper tools used by the steps below.
#  You normally never need to change anything from here on.
# ============================================================================

# Show a big heading for each step, so you can see where the script is.
function step --argument-names number title
    set_color --bold blue
    echo
    echo "==> Step $number/9: $title"
    set_color normal
end

# Run a command, show it on screen, and stop everything if it fails.
function run
    echo "+ $argv"
    command $argv; or begin
        set_color red
        echo "Failed: $argv" >&2
        set_color normal
        exit 1
    end
end

# Stop the script with an error message.
function die
    set_color red
    echo $argv >&2
    set_color normal
    exit 1
end

# Is at least one of these system packages installed?
function any_package_installed
    for pkg in $argv
        rpm -q --quiet $pkg; and return 0
    end
    return 1
end

# Is this Flatpak app installed? (Works even before Flatpak itself exists.)
function flatpak_installed
    type -q flatpak; and flatpak info $argv >/dev/null 2>&1
end

# Does this program exist on the computer?
function command_exists
    test -n "$argv[1]"; and begin
        test -x "$argv[1]"; or command -q $argv[1]
    end
end

# The first word of a command, e.g. "tuigreet" from "tuigreet --time".
function first_word
    string split -f1 ' ' -- (string trim -- $argv[1])
end

# --- Luciole / GTK writable configuration -----------------------------------
# These files are edited by Luciole and must not be deployed as symlinks.
# Copy saved defaults only on first install or when replacing our own link.
function repair_luciole --argument-names dotfiles
    for dir in .config .config/gtk-3.0 .config/luciole
        if test -L "$HOME/$dir"
            die "Refusing to write through a directory symlink: $HOME/$dir"
        end
    end

    for rel in .config/gtk-3.0/bookmarks .config/luciole/settings.toml
        set -l src "$dotfiles/$rel"
        set -l dst "$HOME/$rel"
        if test -L "$dst"
            # Do not replace links owned by a different configuration manager.
            set -l resolved (realpath -m -- "$dst")
            set -l expected (realpath -m -- "$src")
            test -n "$resolved"; and test "$resolved" = "$expected"
            or die "Unexpected symlink at $dst; inspect it before continuing."
            test -f "$dst"; or die "Cannot read the linked file $dst."
        else if test -e "$dst"
            test -f "$dst"; or die "Expected a regular file at $dst."
            continue
        else if not test -e "$src"; and not test -L "$src"
            continue
        end
        test -f "$src"; or die "Cannot read $src."
        run mkdir -p -- (dirname "$dst")
        set -l tmp (mktemp "$dst.tmp.XXXXXXXX"); or die "Cannot create temporary file for $dst."
        if not install -m 0600 -- "$src" "$tmp"; or not mv -T -- "$tmp" "$dst"
            rm -f -- "$tmp"
            die "Could not copy $src to $dst."
        end
        echo "Installed writable local file: $dst"
    end

    # Lock files are runtime data. Unlink our existing Stow links only;
    # leave real lock files alone so active applications can keep using them.
    for rel in .config/gtk-3.0/.bookmarks.lock .config/luciole/.settings.toml.lock
        set -l dst "$HOME/$rel"
        if test -L "$dst"
            set -l resolved (realpath -m -- "$dst")
            set -l expected (realpath -m -- "$dotfiles/$rel")
            test -n "$resolved"; and test "$resolved" = "$expected"
            or die "Unexpected lock symlink at $dst; inspect it before continuing."
            run rm -- "$dst"
        end
    end

    # Migrate the old GitHub pin only if that folder is gone and Projects exists.
    set -l bookmarks "$HOME/.config/gtk-3.0/bookmarks"
    if test -f "$bookmarks"; and not test -e "$HOME/GitHub"; and not test -L "$HOME/GitHub"; and test -d "$HOME/Projects"
        set -l tmp (mktemp "$bookmarks.tmp.XXXXXXXX"); or die 'Cannot create temporary bookmarks file.'
        if not awk '
            BEGIN { old = "file://" ENVIRON["HOME"] "/GitHub"; new = "file://" ENVIRON["HOME"] "/Projects" }
            $1 == old { print new " Projects"; next }
            { print }
        ' "$bookmarks" > "$tmp"
            rm -f -- "$tmp"
            die 'Could not update the old GitHub bookmark.'
        end
        if cmp -s -- "$bookmarks" "$tmp"
            run rm -- "$tmp"
        else
            run mv -T -- "$tmp" "$bookmarks"
            echo 'Updated the old GitHub bookmark to Projects.'
        end
    end
end

# --- Login screen (greetd) --------------------------------------------------
# The login screen runs as the administrator (root), so its config is COPIED
# into /etc and owned by root. A link into your home folder would let any
# program running as you change how the computer logs in, and SELinux usually
# blocks it from being read anyway.

# Check the login screen config before using it, so a mistake can't leave
# you with a black screen at boot.
function greetd_config_ok --argument-names file
    set -l section
    set -l default_cmd
    set -l default_user greeter    # greetd's own default if no user is given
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

    # Problems that WOULD break the login screen: refuse to continue.
    if test -z "$default_cmd"
        echo "The login screen config has no [default_session] command: $file" >&2
        return 1
    end
    set -l greeter (first_word $default_cmd)
    if not command_exists $greeter
        echo "The login screen program doesn't exist: $greeter" >&2
        return 1
    end
    if not getent passwd $default_user >/dev/null
        echo "The login screen user doesn't exist: $default_user (check: getent passwd greetd greeter)" >&2
        return 1
    end

    # Problems that only affect logging in: just warn.
    set -l session (string match -rg -- '--cmd[= ]\s*(\S+)' $default_cmd)
    if set -q session[1]; and not command_exists $session[1]
        echo "WARNING: the desktop started after login doesn't exist yet: $session[1]" >&2
    end
    if test -n "$initial_cmd"; and not command_exists (first_word $initial_cmd)
        echo "WARNING: the automatic-login command doesn't exist: "(first_word $initial_cmd)" (you'll get the normal login screen instead)" >&2
    end
    return 0
end

# Copy the login screen config into place and turn the login screen on.
function setup_login_screen --argument-names dotfiles
    set -l src "$dotfiles/system/etc/greetd/config.toml"
    set -l dst /etc/greetd/config.toml
    if not test -f "$src"
        echo "No login screen config saved at $src; skipping."
        return 0
    end
    if not command -q greetd
        echo 'greetd is not installed yet; skipping (run the full setup first).'
        return 0
    end
    if not greetd_config_ok "$src"
        echo 'Skipping the login screen; fix the problem above and run again.' >&2
        return 0
    end

    # Remove links left over from linking /etc with Stow by hand; otherwise
    # the copy below would write into this folder instead of /etc.
    if sudo -n test -L /etc/greetd
        run sudo -n rm -- /etc/greetd
    end
    if sudo -n test -L $dst
        run sudo -n rm -- $dst
    end

    run sudo -n install -d -o root -g root -m 0755 /etc/greetd
    if not sudo -n cmp -s "$src" $dst
        # Different from what's there: copy it (the old one is kept as a backup).
        run sudo -n install --backup=numbered -o root -g root -m 0644 "$src" $dst
    else
        # Already identical: just make sure the owner and permissions are right.
        run sudo -n chown root:root $dst
        run sudo -n chmod 0644 $dst
    end
    run sudo -n restorecon $dst    # give it the right SELinux label

    # Don't fight with another login screen (GDM, SDDM...) if one is active.
    set -l active_dm (systemctl show -p Id --value display-manager.service 2>/dev/null)
    if test -n "$active_dm"; and test "$active_dm" != greetd.service; and test "$active_dm" != display-manager.service
        echo "Another login screen is active ($active_dm). Leaving it alone."
        echo 'Turn it off yourself first if you want greetd instead.'
    else
        run sudo -n systemctl enable greetd.service
        run sudo -n systemctl set-default graphical.target
        echo 'Login screen set up; it takes effect at the next boot.'
        echo '(Restarting greetd while you are logged in would log you out.)'
    end
end

# --- Desktop settings (dconf) -----------------------------------------------
# The icon theme, cursor and fonts are stored in a settings database (dconf),
# not in a file, so they're saved to system/dconf/interface.ini in this folder.
# To update that file from a machine that's set up the way you like:
#   dconf dump /org/gnome/desktop/interface/ > ~/.dotfiles/system/dconf/interface.ini
function apply_desktop_settings --argument-names dotfiles
    set -l saved "$dotfiles/system/dconf/interface.ini"
    if not test -f "$saved"
        echo "No saved desktop settings at $saved; skipping."
        return 0
    end
    if not command -q dconf
        echo 'dconf is not installed; skipping desktop settings.'
        return 0
    end
    echo 'Applying icon theme, cursor and font settings...'
    run dconf load /org/gnome/desktop/interface/ <"$saved"
end

# --- Noctalia logo ------------------------------------------------------------
# Noctalia shows its own logo from a fixed file instead of your icon theme.
# This replaces that file with your image, and adds a DNF hook that puts your
# image back after every Noctalia update (updates restore the original).
# Undo: sudo mv /usr/share/noctalia/assets/noctalia.svg.orig /usr/share/noctalia/assets/noctalia.svg
#       sudo rm /etc/dnf/libdnf5-plugins/actions.d/noctalia-logo.actions
function apply_noctalia_logo --argument-names dotfiles logo
    test -n "$logo"; or return 0
    set -l src "$dotfiles/$logo"
    set -l asset /usr/share/noctalia/assets/noctalia.svg
    set -l copy /usr/local/share/noctalia/logo.png
    if not test -e "$src"
        echo "Noctalia logo image not found at $src; skipping."
        return 0
    end
    if not test -e $asset
        echo 'Noctalia is not installed yet; skipping its logo.'
        return 0
    end
    echo 'Setting your Noctalia logo...'

    # A copy owned by the administrator, so the update hook never has to read
    # anything from your home folder.
    run sudo -n install -D -o root -g root -m 0644 (realpath "$src") $copy

    # Keep Noctalia's original logo once, so it can be put back.
    if not test -e $asset.orig
        run sudo -n cp -p $asset $asset.orig
    end
    run sudo -n install -o root -g root -m 0644 $copy $asset

    # The hook: after DNF installs or updates noctalia (or noctalia-git),
    # copy your logo over the original again.
    rpm -q --quiet libdnf5-plugin-actions; or run sudo -n dnf install -y libdnf5-plugin-actions
    printf '%s\n' \
        '# Put the custom Noctalia logo back after updates (added by install.fish).' \
        "post_transaction:noctalia:in::/usr/bin/install -m 0644 $copy $asset" \
        "post_transaction:noctalia-git:in::/usr/bin/install -m 0644 $copy $asset" \
        | sudo -n tee /etc/dnf/libdnf5-plugins/actions.d/noctalia-logo.actions >/dev/null
    or die 'Could not add the DNF hook for the Noctalia logo.'
end

# --- Font ---------------------------------------------------------------------
function has_meslo_font
    fc-list : family | string match -qr '(^|,)MesloLGS Nerd Font(,|$)'
end

# --- CachyOS kernel -----------------------------------------------------------
# Installs the CachyOS kernel NEXT TO Fedora's, which stays the default.
# Pick "CachyOS" in the boot menu to try it. Skipped (with the reason shown)
# on VMs, containers, unsupported CPUs and Secure Boot machines.
function install_cachyos_kernel
    if test "$CACHYOS_KERNEL" = 0
        echo 'Skipped: turned off with CACHYOS_KERNEL=0.'
        return 0
    end
    if test (uname -m) != x86_64
        echo 'Skipped: CachyOS only supports normal 64-bit PCs (x86_64).'
        return 0
    end
    if not type -q systemd-detect-virt
        echo 'Skipped: cannot tell whether this is a virtual machine.'
        return 0
    end
    if systemd-detect-virt --container --quiet
        echo 'Skipped: containers use the host computer'\''s kernel.'
        return 0
    end
    if systemd-detect-virt --vm --quiet; and test "$CACHYOS_IN_VM" != 1
        echo 'Skipped: this is a virtual machine (set CACHYOS_IN_VM=1 to try anyway).'
        return 0
    end

    # Ask the system which CPU feature level it really supports.
    # v3 = most CPUs from about 2015 on (normal CachyOS kernel)
    # v2 = older CPUs (long-term-support CachyOS kernel)
    set -l loader /lib64/ld-linux-x86-64.so.2
    if not test -x $loader
        echo 'Skipped: could not check the CPU.'
        return 0
    end
    set -l hwcaps (env LC_ALL=C $loader --help)
    or begin
        echo 'Skipped: could not check the CPU.'
        return 0
    end
    set -l level
    if string match -qr '^\s*x86-64-v3 \(supported, searched\)' -- $hwcaps
        set level v3
    else if string match -qr '^\s*x86-64-v2 \(supported, searched\)' -- $hwcaps
        set level v2
    else
        echo 'Skipped: this CPU is too old for CachyOS kernels.'
        return 0
    end

    # With Secure Boot on, the PC may refuse to start a kernel Fedora didn't
    # sign. The script never turns Secure Boot off by itself.
    if test -d /sys/firmware/efi
        set -l sb (env LC_ALL=C mokutil --sb-state 2>&1)
        or begin
            echo 'Skipped: could not check whether Secure Boot is on.'
            return 0
        end
        if not string match -q 'SecureBoot disabled' -- $sb
            echo 'Skipped: Secure Boot is on (or its state is unclear).'
            return 0
        end
    end

    # Pick the version. The faster "LTO" build is used unless something here
    # builds drivers itself (akmods/DKMS, e.g. NVIDIA drivers), which works
    # better with the normal build.
    set -l compiler lto
    any_package_installed akmods dkms kernel-cachyos-core kernel-cachyos-lts-core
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
    echo "Choosing: $kernel (CPU level $level, $compiler build)"

    # Make sure Fedora's own kernel is there as a fallback, and remember which
    # kernel starts by default right now.
    if not rpm -q --quiet kernel-core
        echo 'Skipped: Fedora'\''s own kernel is missing, so there would be no fallback.'
        return 0
    end
    set -l old_default (sudo -n grubby --default-kernel)
    or begin
        echo 'Skipped: could not find out which kernel starts by default.'
        return 0
    end
    if test (count $old_default) -ne 1; or not sudo -n test -f "$old_default"
        echo 'Skipped: could not confirm the current default kernel.'
        return 0
    end

    # Add the CachyOS software source and install the kernel. Old kernels are
    # never removed during this install.
    run sudo -n dnf -y copr enable $project
    set -l devel $kernel-devel-matched
    # The CachyOS server is sometimes very slow. By default DNF gives up when
    # a download gets under 1000 bytes/sec for 30 seconds; be more patient here.
    set -l patient --setopt=minrate=100 --setopt=timeout=120 --setopt=retries=10
    echo "+ sudo -n dnf install -y --setopt=installonly_limit=0 $patient $kernel $devel"
    if not sudo -n dnf install -y --setopt=installonly_limit=0 $patient $kernel $devel
        sudo -n grubby --set-default="$old_default"
        or echo 'WARNING: could not put back the previous default kernel.' >&2
        die 'Installing the CachyOS kernel failed.'
    end

    # Installing a kernel can make it the default. Put the old default back.
    run sudo -n grubby --set-default="$old_default"
    run rpm -q $kernel $devel
    echo "Installed $kernel. Fedora's kernel still starts by default: $old_default"
    echo 'To try CachyOS: pick its entry in the boot menu (GRUB).'
    if type -q getenforce; and test (getenforce) != Disabled
        echo 'The CachyOS Fedora maintainers recommend this SELinux setting:'
        echo '  sudo setsebool -P domain_kernel_load_modules on'
        echo 'Look into it before booting CachyOS; this script leaves SELinux unchanged.'
    end
    echo 'If CachyOS works well, make it the default while running it:'
    echo '  sudo grubby --set-default=/boot/vmlinuz-(uname -r)'
end


# ============================================================================
#  THE INSTALLATION
# ============================================================================

# ----------------------------------------------------------------------------
step 1 'Checking this computer'
# ----------------------------------------------------------------------------

test (id -u) -ne 0; or die 'Run this as your normal user, not with sudo.'
if not test -f /etc/fedora-release; or not type -q dnf
    die 'This script only works on Fedora.'
end
set -l fedora (rpm -E %fedora)    # Fedora version number, e.g. 45
if not string match -qr '^[0-9]+$' -- $fedora; or test $fedora -lt 45
    die 'This script needs Fedora 45 or newer.'
end
set -l arch (uname -m)            # type of processor, e.g. x86_64

# Find this folder, even if the script was started from somewhere else.
set -l dotfiles (dirname (realpath (status filename)))
test -d "$dotfiles/.config"
or die "No .config folder found in $dotfiles. Keep install.fish in the top of your dotfiles folder."
cd "$dotfiles"; or exit 1

# Ask for your password once, then keep it "remembered" in the background
# until the script ends, so it never stops halfway to ask again.
echo 'Your password is needed to install software:'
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

# Shortcut: "fish install.fish --system" only re-applies the login screen
# and desktop settings, then stops.
if contains -- --system $argv
    setup_login_screen $dotfiles
    apply_desktop_settings $dotfiles
    apply_noctalia_logo $dotfiles $noctalia_logo
    exit
end

# ----------------------------------------------------------------------------
step 2 'Adding software sources'
# ----------------------------------------------------------------------------
# Extra places to download software from, besides Fedora itself.

# RPM Fusion: Steam and other software Fedora can't include.
set -l rpmfusion
for repo in free nonfree
    rpm -q --quiet rpmfusion-$repo-release
    or set -a rpmfusion "https://mirrors.rpmfusion.org/$repo/fedora/rpmfusion-$repo-release-$fedora.noarch.rpm"
end
set -q rpmfusion[1]; and run sudo -n dnf install -y $rpmfusion

# Terra: Umbriel, Luciole, Ghostty and other newer software.
# (Its signing key is checked, so downloads can't be tampered with.)
if not rpm -q --quiet terra-release
    set -l terra "https://repos.fyralabs.com/terra$fedora"
    run sudo -n dnf install -y --repofrompath "terra,$terra" \
        --setopt="terra.gpgkey=$terra/key.asc" \
        --setopt=terra.gpgcheck=1 terra-release
end

# Ghostty comes from Terra only. The scottames/ghostty COPR packages Ghostty
# differently: its Ghostty clashes with Terra's ghostty-fish-completion and
# makes every "dnf upgrade" fail. If that source is here, remove it and move
# an installed Ghostty over to Terra's build (this can mean a slightly older
# version until Terra catches up).
set -l ghostty_copr copr:copr.fedorainfracloud.org:scottames:ghostty
if sudo -n dnf -q repo list --all 2>/dev/null | string match -q -- "*$ghostty_copr*"
    echo 'Removing the scottames/ghostty COPR (Ghostty now comes from Terra).'
    run sudo -n dnf -y copr remove scottames/ghostty
    if rpm -q --quiet ghostty
        run sudo -n dnf -y distro-sync ghostty
    end
end

# VSCodium: the code editor (as a normal app, so it can use your terminal tools).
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
        or die 'Could not add the VSCodium software source.'
    end
end

# ----------------------------------------------------------------------------
step 3 'Installing system apps'
# ----------------------------------------------------------------------------

# For each "prefer system package" app: is it available as a system package?
# If not, remember to install its Flatpak in step 4 instead.
set -l flatpak_apps          # Flatpaks to install in step 4
set -l system_choices        # system packages chosen here
set -l to_check_pkgs
set -l to_check_apps
for entry in $prefer_system_package
    set -l parts (string split -m 1 : -- $entry)
    if rpm -q --quiet $parts[1]; or flatpak_installed $parts[2]
        continue             # already installed one way or the other
    end
    set -a to_check_pkgs $parts[1]
    set -a to_check_apps $parts[2]
end
if set -q to_check_pkgs[1]
    set -l available (sudo -n dnf -y -q repoquery --available --queryformat '%{name}\n' $to_check_pkgs)
    or die 'Could not check which apps are available as system packages.'
    for i in (seq (count $to_check_pkgs))
        if contains -- $to_check_pkgs[$i] $available
            set -a system_choices $to_check_pkgs[$i]
        else
            echo "$to_check_pkgs[$i] isn't available as a system package; using the Flatpak instead."
            set -a flatpak_apps $to_check_apps[$i]
        end
    end
end

# Build the full shopping list.
set -l packages $essentials $desktop $system_choices

# Keep a "noctalia-git" you installed yourself instead of replacing it.
if rpm -q --quiet noctalia-git
    set packages (string match -v -- noctalia $packages)
end

if test "$arch" = x86_64
    set -a packages $gaming
    # Small tools the CachyOS step needs (usually already installed).
    test "$CACHYOS_KERNEL" != 0; and set -a packages dnf5-plugins grubby mokutil
else
    echo "Skipping Steam and 32-bit packages: this isn't a normal 64-bit PC ($arch)."
end

# Keep any Umbriel/Luciole you already have instead of the nightly builds.
type -q umbriel; or set -a packages umbriel-nightly
type -q luciole; or set -a packages luciole-nightly
test $want_codium -eq 1; and set -a packages codium

# Install everything in one go (much faster than one app at a time).
run sudo -n dnf install -y $packages

# Turn on the Bluetooth service now and at every boot.
# (It does nothing on computers without Bluetooth.)
run sudo -n systemctl enable --now bluetooth.service

# ----------------------------------------------------------------------------
step 4 'Installing Flatpak apps'
# ----------------------------------------------------------------------------

# Flatpak normally only finds its apps after you log in again. Tell this
# session where they are now, so it doesn't print warnings.
set -l data_dirs (string split : -- "$XDG_DATA_DIRS" | string match -v '')
set -q data_dirs[1]; or set data_dirs /usr/local/share /usr/share
set -l flatpak_user_share "$HOME/.local/share/flatpak/exports/share"
test -n "$XDG_DATA_HOME"; and set flatpak_user_share "$XDG_DATA_HOME/flatpak/exports/share"
for dir in /var/lib/flatpak/exports/share $flatpak_user_share
    contains -- $dir $data_dirs; or set data_dirs $dir $data_dirs
end
set -gx XDG_DATA_DIRS (string join : -- $data_dirs)

# Add Flathub, the app store most Flatpaks come from.
run flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

# Decide which Flatpaks still need installing.
for entry in $flatpaks
    set -l parts (string split -m 1 : -- $entry)
    set -l app $parts[1]
    set -l system_names (string split , -- "$parts[2]" | string match -v '')
    flatpak_installed $app; and continue        # already installed
    if any_package_installed $system_names
        echo "Skipping $app: you already have it as a system package."
        test $app = org.prismlauncher.PrismLauncher
        and echo '(The system version of Prism may need Java installed separately.)'
        continue
    end
    set -a flatpak_apps $app
end

# Install them all at once (shared parts are only downloaded once).
# Big downloads can take a while; the progress bar shows it's working.
set -q flatpak_apps[1]; and run flatpak install --user -y flathub $flatpak_apps

# GPU Screen Recorder, for all users (see "YOUR SETTINGS").
if not flatpak_installed --system $screen_recorder
    if flatpak_installed --user $screen_recorder
        echo 'You also have GPU Screen Recorder installed just for you; you can remove that copy later.'
    end
    run sudo -n flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    run sudo -n flatpak install --system -y flathub $screen_recorder
end

# ----------------------------------------------------------------------------
step 5 'Linking your config files'
# ----------------------------------------------------------------------------
# Stow puts a link in your home folder for every file in this folder, so
# programs read your config straight from here. Edit the file here, and every
# program sees the change.

# Stow refuses links in this folder that point to a full path like
# /home/you/... (they would break on another machine or user name).
# Find them first and explain how to fix them.
set -l absolute_links (find "$dotfiles" \( -path "$dotfiles/.git" -o -path "$dotfiles/system" \) -prune \
    -o -type l -lname '/*' -print)
if set -q absolute_links[1]
    echo 'These links in your dotfiles point to a full path, which Stow cannot use:' >&2
    printf '  %s\n' $absolute_links >&2
    echo 'Recreate each one with a short target from inside its folder, e.g.:' >&2
    echo '  cd FOLDER; rm NAME; ln -s other-file.png NAME' >&2
    die 'Nothing was changed. Fix the links above and run again.'
end

# Remove links in your home folder that point to files no longer in this
# folder (e.g. after "git pull" removed something). Only links pointing into
# this folder are touched; programs recreate generated files themselves.
set -l repo_name (basename "$dotfiles")
for link in (find $HOME/.config $HOME/.local $HOME/.ssh $HOME/.var -xtype l 2>/dev/null)
    set -l points_to (readlink -- "$link")
    if string match -q -- "*$repo_name/*" "$points_to"
        echo "Removing broken link: $link"
        rm -- "$link"
    end
end

# Repair existing writable-file links before Stow checks for conflicts.
repair_luciole "$dotfiles"

# Programs that already ran may have created their own default files.
# Back those up (as NAME.backup.DATE-TIME) so your versions can be linked.
set -l stamp (date +%Y%m%d-%H%M%S)
set -l moved_from
set -l moved_to
for rel in $replaceable_files
    set -l target "$HOME/$rel"
    test -e "$dotfiles/$rel"; or continue                    # you don't have your own version
    test -f "$target"; and not test -L "$target"; or continue  # nothing to replace
    set -l backup "$target.backup.$stamp"
    if test -e "$backup"; or test -L "$backup"
        die "A backup already exists at $backup; not overwriting it."
    end
    run mv -- "$target" "$backup"
    set -a moved_from "$target"
    set -a moved_to "$backup"
end

# What Stow should skip: this script and the "system" folder (handled separately).
# --no-folding: link each file, never a whole folder, so programs can't write
# their temporary files into this folder by accident.
set -l stow_args --dir="$dotfiles" --target="$HOME" --no-folding \
    --ignore='(^|/)install(-noninteractive)?\.fish$' \
    --ignore='^system$' \
    --ignore='(^|/)\.config/gtk-3\.0/(bookmarks|\.bookmarks\.lock)$' \
    --ignore='(^|/)\.config/luciole/(settings\.toml|\.settings\.toml\.lock)$'
# The "linked folders" (see YOUR SETTINGS) are linked whole further below,
# so Stow skips them.
for entry in $linked_folders
    set -l repo_folder (string split -m 1 : -- $entry)[2]
    set -a stow_args --ignore="^"(string escape --style=regex -- $repo_folder)"\$"
end

# Try it first without changing anything. If any of your existing files
# would be in the way, stop and put back the backups from above.
echo 'Checking for files that are in the way...'
if not stow --simulate $stow_args .
    for i in (seq (count $moved_from))
        mv -- "$moved_to[$i]" "$moved_from[$i]"
        and echo "Put back $moved_from[$i]."
    end
    die 'Some existing files are in the way (listed above); nothing was linked. Move or delete them and run again.'
end
run stow --verbose $stow_args .
# SSH wants its folder private; Stow creates it with normal permissions.
test -d "$HOME/.ssh"; and run chmod 700 "$HOME/.ssh"
if set -q moved_to[1]
    echo 'Replaced default files with your versions. Backups:'
    printf '  %s\n' $moved_to
end

# Link the "linked folders" as a whole (see YOUR SETTINGS).
for entry in $linked_folders
    set -l parts (string split -m 1 : -- $entry)
    set -l target "$HOME/$parts[1]"      # e.g. ~/Pictures/Wallpapers
    set -l source "$dotfiles/$parts[2]"  # e.g. ~/.dotfiles/wallpapers
    test -d "$source"; or continue       # not in the repo (yet): nothing to do
    if test -L "$target"
        if test (realpath "$target") = (realpath "$source")
            continue                     # already linked correctly
        end
        die "$target is a link to somewhere else. Remove it and run again."
    end
    if test -d "$target"
        # An empty folder (e.g. created by the system) can simply go.
        # A folder with files in it is never deleted.
        rmdir -- "$target" 2>/dev/null
        or die "$target already has files in it. Move them into $source, delete the empty folder, and run again."
    else if test -e "$target"
        die "$target exists but is not a folder. Move it away and run again."
    end
    run mkdir -p (dirname "$target")
    run ln -s "$source" "$target"
end

# Flatpak apps run in a sandbox that can't see this folder, so the links
# made for them under ~/.var/app would point to nothing. Give every Flatpak
# app that has files in .var/app here READ-ONLY access to this folder.
for app_folder in $dotfiles/.var/app/*/
    set -l app (basename $app_folder)
    run flatpak override --user --filesystem="$dotfiles:ro" $app
end

# Note: Noctalia's shared settings are in .config/noctalia/config.toml here.
# Changes made in Noctalia's Settings window stay on that machine only
# (~/.local/state/noctalia/settings.toml, not part of this folder).

# ----------------------------------------------------------------------------
step 6 'Desktop settings and shell'
# ----------------------------------------------------------------------------

# Icon theme, cursor and fonts.
apply_desktop_settings $dotfiles

# Your image as Noctalia's own logo (see "YOUR SETTINGS").
apply_noctalia_logo $dotfiles $noctalia_logo

# The SSH key agent your fish config uses: OpenSSH's own, defined in
# .config/systemd/user/openssh-agent.service. You type your key's passphrase
# once after logging in; it's remembered until you log out.
if test -f "$dotfiles/.config/systemd/user/openssh-agent.service"
    run systemctl --user daemon-reload
    run systemctl --user --no-ask-password enable --now openssh-agent.service
    # Turn off GNOME's agent, which can't show its passphrase prompt here.
    # Fedora turns it on for every user, so if it's still on after disabling,
    # block it for this user ("mask").
    systemctl --user --no-ask-password disable --now gcr-ssh-agent.socket gcr-ssh-agent.service 2>/dev/null
    if systemctl --user -q is-enabled gcr-ssh-agent.socket 2>/dev/null
        run systemctl --user --no-ask-password mask --now gcr-ssh-agent.socket gcr-ssh-agent.service
    end
end

# Make fish your default shell (same as "chsh -s /usr/bin/fish"; applies at next login).
set -l fish_path (command -s fish)
set -l login_shell (string split : -- (getent passwd (id -un)))[7]
if test "$login_shell" != "$fish_path"
    grep -qxF -- "$fish_path" /etc/shells
    or die "$fish_path is not an allowed login shell (missing from /etc/shells)."
    run sudo -n usermod --shell "$fish_path" (id -un)
    echo "Default shell changed from $login_shell to fish (applies at next login)."
else
    echo 'fish is already your default shell.'
end

# ----------------------------------------------------------------------------
step 7 'Checking the terminal font'
# ----------------------------------------------------------------------------
# Ghostty uses MesloLGS Nerd Font. Download it only if it's not installed yet.

run fc-cache    # refresh the list of installed fonts
if not has_meslo_font
    echo 'Downloading MesloLGS Nerd Font...'
    set -l data_home "$HOME/.local/share"
    test -n "$XDG_DATA_HOME"; and set data_home "$XDG_DATA_HOME"
    set -l font_dir "$data_home/fonts/MesloLGS"
    set -l tmp (mktemp -d); and test -d "$tmp"
    or die 'Could not create a temporary folder.'
    if curl --fail --location --retry 3 --proto '=https' --output "$tmp/Meslo.tar.xz" \
            "https://github.com/ryanoasis/nerd-fonts/releases/download/$font_version/Meslo.tar.xz"
        and tar -xJf "$tmp/Meslo.tar.xz" -C "$tmp" --wildcards --transform='s|.*/||' '*MesloLGSNerdFont-*.ttf'
        and mkdir -p "$font_dir"
        and install -m 0644 "$tmp"/MesloLGSNerdFont-*.ttf "$font_dir/"
        rm -rf -- "$tmp"
    else
        rm -rf -- "$tmp"
        die 'Installing MesloLGS Nerd Font failed.'
    end
    run fc-cache "$font_dir"
    has_meslo_font; or die 'MesloLGS Nerd Font was installed but the system cannot find it.'
else
    echo 'MesloLGS Nerd Font is already installed.'
end

# ----------------------------------------------------------------------------
step 8 'Setting up the login screen'
# ----------------------------------------------------------------------------
setup_login_screen $dotfiles

# ----------------------------------------------------------------------------
step 9 'CachyOS kernel'
# ----------------------------------------------------------------------------
# Last on purpose: if this fails, everything else is already done.
install_cachyos_kernel

# ----------------------------------------------------------------------------
set_color --bold green
echo
echo 'All done!'
set_color normal
echo 'Log out and back in (or reboot) so every change takes effect.'
