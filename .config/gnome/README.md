# GNOME shortcut sync

Run as your normal user in a GNOME desktop session. Requires `dconf`
(on Ubuntu, provided by `dconf-cli`).

## Export on the source machine

```bash
bash ~/.config/gnome/shortcuts.sh export

git --git-dir="$HOME/.cfg" --work-tree="$HOME" add \
  .config/gnome/shortcuts.sh .config/gnome/README.md .config/gnome/shortcuts
# Review before committing: custom shortcut commands may contain private data.
git --git-dir="$HOME/.cfg" --work-tree="$HOME" diff --cached
```

Commit and push using your normal dotfiles workflow.

## Apply on another machine

After pulling your dotfiles:

```bash
bash ~/.config/gnome/shortcuts.sh apply
```

The script backs up current settings under
`${XDG_STATE_HOME:-$HOME/.local/state}/gnome-shortcuts/backups/` before loading
snapshots. Backups are not stored with the tracked configuration.
To restore a backup, run `dconf load PATH < FILE` for each file, using the
corresponding GNOME path from `shortcuts.sh`.

## Focus Changer: additional Vim-style shortcuts

Install and enable Focus Changer on both machines. Its settings live under
`/org/gnome/shell/extensions/focus-changer/`, separately from GNOME's built-in
shortcuts. The sync script includes this subtree as `focus-changer.dconf`.

GNOME normally reserves Super+h for minimize and Super+l for lock screen.
Inspect their current bindings before changing them:

```bash
gsettings get org.gnome.desktop.wm.keybindings minimize
gsettings get org.gnome.settings-daemon.plugins.media-keys screensaver
```

If they are the defaults, release Super+h and move lock screen to Super+Escape:

```bash
gsettings set org.gnome.desktop.wm.keybindings minimize "[]"
gsettings set org.gnome.settings-daemon.plugins.media-keys screensaver "['<Super>Escape']"
```
