# dotfiles

My **FUN** stack: **F**edora + **U**mbriel + **N**octalia. Umbriel is the
compositor, Noctalia the shell, with Ghostty and fish for the terminal. A fish script
script takes a fresh Fedora Everything install and turns it into this.

## Setting up a new machine

You need **Fedora 45 or newer** and an internet connection.

```fish
sudo dnf install -y git fish     # the script needs these two to start
git clone https://github.com/tsora1603/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
fish install.fish
```

Run it as yourself, not with `sudo`. It asks for your password once and then
goes through 9 steps on its own, showing which one it's on:

1. Checks the machine and asks for the password
2. Adds software sources (RPM Fusion, Terra, VSCodium)
3. Installs system apps
4. Installs Flatpak apps
5. Links the config files into your home folder
6. Applies desktop settings, the Noctalia logo, and makes fish the default shell
7. Installs the MesloLGS Nerd Font if it's missing
8. Sets up the login screen (greetd + tuigreet)
9. Installs the CachyOS kernel next to Fedora's

It stops at the first problem and says what went wrong. It's safe to run again;
anything already done gets skipped. Log out and back in (or reboot) when it's
finished.

### Options

| Command | What it does |
|---|---|
| `fish install.fish` | The full setup |
| `fish install.fish --system` | Only re-apply the login screen, desktop settings and Noctalia logo |
| `CACHYOS_KERNEL=0 fish install.fish` | Full setup, but skip the CachyOS kernel |
| `CACHYOS_IN_VM=1 fish install.fish` | Also try the kernel inside a virtual machine |

### Fresh minimal installs (Fedora Everything)

- **No Wi-Fi?** The minimal install can leave out the Wi-Fi firmware. Get online
  with a cable or USB tethering from your phone, then for Intel cards:
  `sudo dnf install iwlwifi-mvm-firmware` and reboot.
- **Wrong keyboard layout in the console?** `sudo localectl set-keymap <country-layout>`
  and `sudo localectl set-x11-keymap <country> <layout>`.

## What's in here

```
.config/          app configs (fish, ghostty, noctalia, umbriel, gtk, qt, btop...)
.local/share/     icon themes (buuf), app launcher entries
.local/state/     Noctalia's setup-wizard marker (nothing else from there)
.var/app/         files for Flatpak apps (Prism Launcher icon themes)
wallpapers/       linked as ~/Pictures/Wallpapers
system/           things outside the home folder, copied by the script:
  etc/greetd/       login screen config
  dconf/            icon theme, cursor and font settings
install.fish      the setup script
```

## How it works

**Config files** are linked with [GNU Stow](https://www.gnu.org/software/stow/):
every file here gets a link at the same spot in your home folder, so
`.config/ghostty/config.ghostty` here is what Ghostty reads. Edit the file in
either place; it's the same file.

**The `system/` folder** isn't linked. The login screen config is *copied* into
`/etc` and owned by root, because the login screen runs as root and shouldn't
take orders from a file your normal user can edit. Desktop settings are loaded
into dconf, which isn't a file at all.

**Wallpapers** are linked as a whole folder, so anything you save into
`~/Pictures/Wallpapers` ends up here, ready to commit.

**Flatpak apps** are sandboxed and can't see this folder by default, so the
script gives any app with files under `.var/app/` read-only access to it.

**The Noctalia logo** shown in the bar comes from a fixed file inside Noctalia,
not from the icon theme. The script swaps in the image set in its settings and
adds a small DNF hook that puts it back after every Noctalia update.

## Everyday stuff

**Track a new config file:** move it into the same path inside this folder,
then link it:

```fish
mv ~/.config/foo ~/.dotfiles/.config/
cd ~/.dotfiles
stow --no-folding --target=$HOME --ignore='(^|/)install(-noninteractive)?\.fish$' --ignore='^system$' --ignore='^wallpapers$' .
```

**Add or remove an app:** edit the lists under `YOUR SETTINGS` at the top of
`install.fish` and run it again.

**Change Noctalia settings:** there are two layers.

- `.config/noctalia/config.toml` (in this repo) is shared by every machine.
- The Settings window saves to `~/.local/state/noctalia/settings.toml`, which
  is **not** in the repo and only affects that machine.

So tweaking something in the Settings window on the laptop doesn't touch the
desktop. To make a change everywhere, copy it from that machine's
`settings.toml` into `config.toml` and commit. To see what a machine has that
the shared config doesn't:

```fish
diff (noctalia config export merged --credentials omit | psub) ~/.dotfiles/.config/noctalia/config.toml
```

**Umbriel** works the same way: put machine-only things (monitors, scaling) in
`~/.config/umbriel/local.toml`, which is ignored by git.

**Update the saved desktop settings** after changing the icon theme, cursor or
fonts:

```fish
dconf dump /org/gnome/desktop/interface/ > ~/.dotfiles/system/dconf/interface.ini
```

**Changed the login screen config?** Edit `system/etc/greetd/config.toml`, then
`fish install.fish --system`. It takes effect after a reboot.

## Troubleshooting

- **"Some existing files are in the way"**: a file already exists where a link
  should go. Move it into this folder (if you want to keep it) or delete it,
  then run again.
- **"These links point to a full path"**: a link inside this repo was made with
  a full path like `/home/tsora/...`. Recreate it from inside its folder with a
  short target: `ln -s other-file.png name.png`.
- **Black screen after boot**: the login screen didn't start. Press
  Ctrl+Alt+F3, log in, and check `journalctl -b -u greetd`. The script checks
  the config before using it, so this should only happen if it was changed by
  hand.
- **Flatpak looks stuck**: it's probably downloading a big runtime. Restarting
  the script often gets a faster connection; finished downloads are kept.
- **CachyOS kernel downloads crawl**: their package server is sometimes slow.
  Stop with Ctrl+C and try again later, or skip it with `CACHYOS_KERNEL=0`.
  Fedora's kernel stays the default either way; pick CachyOS in the boot menu
  to try it.
