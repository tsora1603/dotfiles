# Buuf-Nestort Local Expanded

Based on your uploaded Buuf-Nestort snapshot and the four supplied Mattahan icon packs.
Original theme files and artwork are kept, except Minecraft's default is deliberately changed.
Original Minecraft artwork: `apps/minecraft-original-nestort.png`.
Original credits and license notice are retained in README.md and index.theme.

## Installation (Linux)

Extract the ZIP with `unzip` to preserve Unix symbolic links.

    mkdir -p ~/.local/share/icons
    unzip Buuf-Nestort-Local-Expanded.zip -d ~/.local/share/icons
    gtk-update-icon-cache -f ~/.local/share/icons/buuf-nestort-local

Select `buuf-nestort-local` (display name: Buuf For Many Desktops (Local Expanded))
in your desktop icon settings. The existing theme is not overwritten. If already
installed, move or remove the previous local-expanded directory before extracting
again to avoid stale files. `gtk-update-icon-cache` is optional if not installed.

## Search / customization

Open `browse-artwork.html` in your browser (locally, no server or internet).
Every one of the 2,466 original source entries is indexed. Search the original
title, folder, icon name, pack, category, selected visual tags or curated aliases.
The name below each thumbnail is a registered theme icon name.
The full mapping is in `artwork-index.csv`; `application-game-aliases.csv` lists
curated app/game aliases. Example: `Icon=tree-script` or `Icon=minecraft`.

New unique pixel artwork: 2181
Source entries matching existing artwork exactly: 262
Duplicate artwork within the source packs: 23
Curated aliases: 502 (includes Minecraft default).
120 aliases use `-buuf` because the existing application/game name was kept.
Steam icons are convention-based suggestions, not tested against installed Steam shortcuts.
Application and game matches are thematic suggestions, not official artwork.
Unmapped artwork remains available under searchable source titles/categories.
Names may be normalized and prefixed with pack names to avoid collisions.
Only selected icons have manual visual tags; the whole catalog is indexed by original metadata.
Matching is exact decoded RGBA pixel comparison (ignores hidden RGB in fully transparent pixels);
resized, recolored or otherwise different artwork is retained as a variant.
No PNG rescaling was applied. The seven machine-specific absolute symlinks
were converted to relative paths. Git metadata and stale icon cache are omitted.
