# Ubuntu workstation

Ansible configuration for personal and work **Ubuntu (24.04 and 26.04 amd64)** computers.

## Features

- Development tools: Git, Go, Neovim from the unstable PPA, fzf, fd-find,
  ripgrep, and Tree-sitter CLI installed with Cargo.
- Yazi file manager from its official stable apt repository, with preview/search
  tools, clipboard support, and Nerd Font symbols.
- zoxide smart directory navigation, installed upstream with Bash integration.
- tdf terminal PDF viewer, built from its upstream Git repository with Cargo.
- Kitty terminal and common GNOME desktop applications.
- Pi coding agent, ast-grep CLI, and five Pi extension packages:
  - `git:github.com/code-yeongyu/pi-ast-grep`
  - `npm:pi-web-access`
  - `git:github.com/samfoy/pi-lsp-extension`
  - `npm:pi-subagents`
  - `npm:pi-nvim`
- Docker Engine from Docker's official stable apt repository, with Compose
  and Buildx plugins.
- Mozilla's apt Firefox, replacing Firefox Snap.
- Upstream Syncthing stable-v2 and its per-user system service.
- Spotify, Claude Desktop, Zed, and Claude CLI.
- Full TeX Live and latexmk.

The bare Git repository at `~/.cfg` manages dotfiles. Ansible manages software,
apt sources, and system services. Bootstrap installs prerequisites and checks out
dotfiles; it does not apply the playbook.

Credentials, SSH keys, conversation history, browser profiles, Syncthing identities,
container data, and project directories are not copied by bootstrap or Ansible.
GNOME shortcut snapshots can be exported and applied separately with
[`~/.config/gnome/shortcuts.sh`](../gnome/README.md), or applied through Ansible
by opting in.
ROS, Bun, and hardware-specific tools are outside the scope of this configuration.

## Requirements

- Ubuntu 24.04 or 26.04 on amd64.
- A normal user with sudo access.
- Internet access to Ubuntu and vendor repositories, npm, and GitHub.
- Sufficient disk space for TeX Live, Docker, and their dependencies.

Other Ubuntu releases and architectures are rejected by the playbook.
Run Ansible as your normal user, not with `sudo ansible-playbook`.

## Bootstrap

Obtain `bootstrap.sh` from the
[dotfiles repository](https://github.com/rezenders/dotfiles) and run:

```bash
bash bootstrap.sh
```

If the dotfiles are already checked out, the wrapper is also available:

```bash
bash ~/setup_ubuntu.sh
```

Bootstrap uses sudo to install Git and ansible-core, then clones the public
dotfiles repository over HTTPS. Set `DOTFILES_URL` to use another repository;
private repositories require authentication.

Checkout never uses `--force`. If existing files conflict, back them up and retry:

```bash
git --git-dir="$HOME/.cfg" --work-tree="$HOME" checkout
```

An existing `~/.cfg` is left untouched: bootstrap does not automatically pull or
check it out. Shell aliases are not configured by bootstrap. The repository hides
untracked home files from status; explicit `config add PATH` still works.

## Configure

Configuration is split across `vars/common.yml` and profile-specific files in `vars/`:
- `vars/personal.yml`: Default profile for personal Ubuntu 26.04 machines (includes LaTeX, Syncthing, GNOME desktop packages, Claude, Spotify, and Zed).
- `vars/work.yml`: Profile for work Kubuntu 24.04 machines (omits LaTeX, Syncthing, GNOME packages, and Thunderbird; includes Spotify, Zed, and the local `pi-nvim` fork).

- `vars/server.yml`: Server profile without desktop packages, Firefox, or personal applications; Syncthing is enabled.

Zathura and its document-format plugins are included in the personal and work desktop package lists, not the shared package list.

Select a profile with `-e workstation_profile=<profile>`:

```bash
# Personal profile (default)
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --ask-become-pass

# Work profile
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --ask-become-pass -e workstation_profile=work
```

| Variable | Default | Purpose |
| --- | --- | --- |
| `install_latex` | `true` | Install the TeX Live package set |
| `install_personal_apps` | `true` | Install Spotify, Claude Desktop, Zed, and Claude CLI |
| `install_firefox` | `true` | Configure Mozilla apt sources, install Firefox, and replace its Snap; disabled on server |
| `apply_gnome_shortcuts` | `false` | Back up current GNOME shortcuts and apply the saved snapshots |
| `enable_syncthing` | `true` | Install Syncthing and enable its service |
| `install_zoxide` | `true` | Install zoxide and initialize it in Bash |
| `install_tdf` | `true` | Build and install the tdf terminal PDF viewer with Cargo |
| `install_pi` | `true` | Install Node.js, npm, Pi, ast-grep, and Pi extensions |
| `install_betterleaks` | `true` | Install Betterleaks secret scanner CLI |
| `enable_global_git_hook` | `true` | Install a user-global Betterleaks pre-commit hook and configure Git to use it |
| `install_docker` | `true` | Install Docker CE and enable its system service |
| `docker_add_user_to_group` | `false` | Grant the invoking user root-equivalent Docker access |
| `package_state` | `latest` | Upgrade managed apt packages; use `present` for missing packages only |
| `update_vendor_apps` | `false` | Rerun Zed and Claude CLI installers |
| `update_pi` | `false` | Reinstall/update the managed Pi and ast-grep npm packages |
| `update_pi_extensions` | `false` | Reconcile/update all declared personal Pi packages |

Kitty, fzf, fd-find, and ripgrep are part of the base desktop/development package
lists. Neovim's fzf-lua pickers require `fzf`; `ripgrep` supplies `rg` for live grep
and the configuration-file picker. `fd-find` is an optional faster file finder;
Ubuntu names its binary `fdfind`, which fzf-lua detects automatically. The default
Neovim previewer does not require `bat`.
Disabling an option skips management; it does not uninstall software, remove
repositories, revoke existing Docker group membership, or stop existing services.
Removing entries from package lists does not uninstall them.

Example without LaTeX or personal applications:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass -e '{"install_latex": false, "install_personal_apps": false}'
```

## Preview and apply

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --syntax-check

ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --check --diff

ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass
```

Check mode cannot fully simulate a fresh installation. New apt sources cannot be
refreshed, so their packages may not be found. npm installations, Pi package
commands, vendor installers, and service changes are skipped. Pi setup is deferred
when Node.js or npm is absent. Logseq icon extraction is skipped in check mode.

The personal and work profiles install the checksum-pinned Logseq OG AppImage
at `~/Applications/Logseq.AppImage` and create a user desktop launcher. The
server profile skips it. To install just Logseq, run:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags logseq
```

The launcher keeps Electron sandboxing enabled by default. If Logseq will not
start because of a sandbox error and you accept the reduced isolation, add
`-e logseq_disable_sandbox=true` to reproduce the manual `--no-sandbox` launcher.

The personal and work profiles also install JabRef 6.0 from its checksum-pinned
upstream amd64 `.deb`, with dependencies resolved by APT. The server profile
skips it. Run with `--tags jabref` to install only JabRef. The package download
and installation are skipped in check mode.

The personal and work profiles also install the JabKit CLI from the upstream
Linux amd64 main build. The bundle and its libraries stay together in
`~/.local/opt/jabkit`, with a launcher at `~/.local/bin/jabkit`. Existing
installs aren't automatically updated. To install just JabKit without sudo:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --tags jabkit
~/.local/bin/jabkit --help
```

Task tags are `repositories`, `packages`, `applications`, `logseq`, `jabref`, `jabkit`, `tree_sitter`, `zoxide`, `tdf`, `pi`,
`betterleaks`, `yazi`, `docker`, `services`, and `gnome_shortcuts`. Docker and Yazi require their apt sources to be
configured first:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags repositories,docker

ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags pi
```

## GNOME shortcuts

The workspace-switching bindings are stored in
[`~/.config/gnome/shortcuts/window-manager.dconf`](../gnome/shortcuts/window-manager.dconf).
To apply them through Ansible, install `dconf-cli` and run this as your normal
user from a GNOME desktop session:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --tags gnome_shortcuts -e apply_gnome_shortcuts=true
```

This backs up current settings and applies all saved GNOME shortcut snapshots,
not just the workspace bindings. Without the opt-in, Ansible skips the task.

## Tree-sitter CLI

The `tree_sitter` tasks install native build tools and rustup (if missing),
then run `cargo +stable install --locked tree-sitter-cli` as the normal user.
The CLI is installed under `~/.cargo/bin` and skipped if `~/.cargo/bin/tree-sitter`
already exists. The Cargo installation step is skipped in check mode.

The playbook adds this line to `~/.profile` for future login shells. To use the CLI
in your current shell immediately, also run:

```bash
export PATH="$HOME/.cargo/bin:$PATH"
tree-sitter --version
```

Shells that do not read `~/.profile` need the same export in their startup file.
To install just these tools:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags tree_sitter
```

`--locked` uses the crate's lockfile but does not pin the CLI release. Existing
installations are not automatically upgraded; rerun the Cargo install command
manually to request an update.

## Yazi file manager

Yazi is installed from the [official stable apt repository](https://yazi-rs.github.io/docs/installation/#apt).
When `~/.config/yazi/package.toml` (or the manifest in your custom Yazi config
directory) is present, the playbook runs `ya pkg install` as your normal user
to restore the declared plugins and flavors. It skips this step in check mode
or when the manifest is absent. If you restore your Yazi dotfiles after running
the playbook, run `ya pkg install` or rerun the playbook with `--tags yazi`.
The `yazi` tasks (also included in the `packages` tag) install `file`, FFmpeg,
non-standalone `7zip`, `jq`, `poppler-utils`, `resvg`, ImageMagick, `wl-clipboard`
for Wayland, and `xclip` for X11. Existing base packages provide `fzf`, `fd-find`,
and `ripgrep`; the default-enabled `zoxide` tasks provide history navigation.
Disabling `install_zoxide` also disables that optional Yazi integration.
Ubuntu 26.04's fzf and ImageMagick satisfy upstream's minimum versions
(0.53.0 and 7.1.1 respectively). Yazi supports Ubuntu's `fdfind` binary name.

The tasks also install Nerd Fonts v3.4.0's **Symbols Nerd Font Mono** and its
license under `~/.local/share/fonts/NerdFontsSymbolsOnly`, then refresh the user
font cache when changed. This supplies fallback icons without changing the
terminal's primary font. Restart the terminal after installation; if icons are
still missing, configure its symbol fallback font. The font-cache command is
skipped in check mode.

To install the complete set on a fresh machine:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \\
  --ask-become-pass --tags repositories,packages,zoxide
```

Once repositories and base tools are configured, use `--tags yazi` to manage
Yazi, its preview/clipboard tools, and the symbols font. Apt packages follow
`package_state`; the font release is pinned in `tasks/yazi.yml`.

## zoxide

The `zoxide` tasks download the upstream installer from
`https://raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh` and run it
with `sh` as the normal user. The script is cached under
`~/.cache/workstation/installers`. Installation is skipped when
`~/.local/bin/zoxide` already exists, and in check mode. The installer is unpinned
and executes third-party code.

A managed block in `~/.bashrc` adds `~/.local/bin` to PATH before running
`eval "$(zoxide init bash)"`. Open a new Bash session after applying, or run
`source ~/.bashrc` in your current Bash session.

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags zoxide
```

## tdf terminal PDF viewer

The `tdf` tasks install Git, curl, CA certificates, build-essential, Clang,
Fontconfig development headers, and pkg-config. Ubuntu's apt Rust/Cargo may be
older than tdf requires, so these tasks install rustup as the normal user when
missing and update its stable toolchain before building a missing tdf binary.
The build explicitly runs `~/.cargo/bin/cargo +stable install --git
https://github.com/itsjunetime/tdf.git`, avoiding system Cargo and any older
default toolchain. Existing rustup defaults are not changed.

The rustup installer is downloaded from `https://sh.rustup.rs` and cached under
`~/.cache/workstation/installers`; it runs without sudo.

The binary is installed under `~/.cargo/bin`, which is added to `~/.profile`.
For the current shell, run `export PATH="$HOME/.cargo/bin:$PATH"`.
Installation is skipped if `~/.cargo/bin/tdf` exists, and in check mode.

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags tdf
```

The Git source is unpinned and builds third-party code. Existing installations
are not automatically upgraded. To update manually, run `rustup update stable`
and `cargo +stable install --git https://github.com/itsjunetime/tdf.git`.

## Pi and extensions

Pi and ast-grep are installed as the normal user with npm under `~/.local`.
The playbook installs Ubuntu's Node.js and npm and requires Node.js 22.19 or newer.
It uses explicit system executable paths rather than loading an interactive NVM
environment. Override `pi_node_executable` and `pi_npm_executable` if needed.

Add `~/.local/bin` to your shell's `PATH`, ahead of other Pi installations:

```bash
export PATH="$HOME/.local/bin:$PATH"
pi --version
ast-grep --version
rg --version
```

Existing NVM, Snap, or manually installed tools are not removed. The managed
installation may coexist with them. On Linux, use `ast-grep` rather than `sg`,
which is also the name of an unrelated system command.

Extension sources are declared in `pi_packages`. Missing declarations are added
using `pi install`, preserving other settings and packages in
`~/.pi/agent/settings.json`. Existing declarations are reconciled when Pi is
first installed by the playbook or when `update_pi_extensions=true`.
Pi commands use the personal `~/.pi/agent` directory, not project-local settings.

Pi and ast-grep install only when missing unless `update_pi=true`.
For version pinning, set `pi_npm_package` or `ast_grep_npm_package` to an npm
specification with a version, and use versioned npm sources or Git refs in
`pi_packages`. Changing an already installed CLI specification requires an
explicit update. Defaults are unpinned.

## Betterleaks and Git pre-commit hook

The playbook installs `~/.config/git/hooks/pre-commit` and sets
`core.hooksPath` in `~/.gitconfig` to `~/.config/git/hooks` (as an absolute path).
Existing hooks in that global directory, such as `pre-push`, are
preserved. 

### How the hook works

Before each normal commit, Git invokes `~/.config/git/hooks/pre-commit`, which 
executes:

```bash
betterleaks git --pre-commit --staged --redact -v
```

- **Scope**: Scans only staged changes (including added and modified files).
- **Security**: The `--redact` flag obscures detected secrets in terminal output
  while reporting the rule name, file path, and line numbers.
- **Enforcement**: If secrets are detected, Betterleaks exits with code `1` and
  aborts the commit. If no secrets are found, it exits with `0` and allows the commit.
- **Repository context**: Uses the committing repository's Git environment,
  including bare-repository aliases with an explicit work tree.

### Manual scanning

You can run Betterleaks manually at any time:

```bash
# Scan staged changes in the current repository
betterleaks git --pre-commit --staged --redact -v

# Scan an entire directory or working tree
betterleaks dir ~/rock_local_ws -v --redact

# Scan arbitrary input from stdin
cat file.txt | betterleaks stdin -v --redact
```

### Handling false positives

If Betterleaks flags a false positive:
1. **Inline comment**: Append `# betterleaks:allow` or `# gitleaks:allow` to the
   offending line in code or configuration files.
2. **Ignore file**: Add `.betterleaksignore` in the working tree with the finding's
   rule ID or file path.

### Bypassing the hook

In emergency situations where a commit must proceed despite a detection:

```bash
git commit --no-verify -m "commit message"
```

## Updates

With the `config` alias configured for the dotfiles repository:

```bash
config status
# Resolve local changes before pulling.
config pull --ff-only
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --ask-become-pass
```

Only managed apt packages are upgraded, although dependencies may also change.
Normal Ubuntu system updates remain separate. Docker upgrades may restart its
daemon and affect running containers.

To update Pi, ast-grep, and all declared Pi packages explicitly:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --ask-become-pass --tags pi -e update_pi=true -e update_pi_extensions=true
```

To rerun the Zed and Claude CLI installers:

```bash
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, \
  --tags applications -e update_vendor_apps=true
```

Vendor installers run as the normal user and are cached under
`~/.cache/workstation/installers`. They are not pinned or sandboxed.
Pi extensions and npm lifecycle scripts also execute third-party code;
review package sources before installing.

## Tests

```bash
bash -n ~/setup_ubuntu.sh ~/.config/workstation/bootstrap.sh
python3 -m unittest discover -s ~/.config/workstation/tests -v
ansible-playbook ~/.config/workstation/workstation.yml -i localhost, --syntax-check
```

Tests use temporary homes and stub privileged operations and package commands.
The Pi task tests require `ansible-playbook` on `PATH`. A disposable Ubuntu VM
is recommended for end-to-end installation testing.

## Workstation doctor

Run the read-only doctor after checkout or when an integration stops working:

```bash
~/.local/bin/workstation-doctor
# Equivalent without the launcher:
python3 ~/.config/workstation/doctor.py
~/.local/bin/workstation-doctor --help
~/.local/bin/workstation-doctor --tests
~/.local/bin/workstation-doctor --strict
```

The doctor reports the selected `kitty`, `nvim`, `node`, and `pi` executables,
resolved symlink targets, and shadowed PATH alternatives. Required core tools
are explicitly labelled; workflow tools and configured language-server commands
are optional and also searched in Neovim's Mason bin directory. The server list
mirrors `nvim/init.lua` and `lua/custom/latex/lsp.lua` without loading them.
LaTeX tools and servers are never required, including on the work profile.
Font checks inventory installed Nerd Fonts and the configured Kitty font family
rather than treating a Fontconfig fallback as an exact match.

Configuration checks use Kitty's `load_config` with accumulated bad lines,
compile `tab_bar.py` without executing it or writing bytecode, and run only
`loadfile` syntax checks for the local Neovim init, Lua modules, and after-files
under `nvim --clean`. User-service checks list failed `systemd --user` services;
a missing user bus/session is a warning, not a failure. Subprocesses have a
10-second deadline (20 seconds per optional test).

`--tests` runs **only** the existing Neovim `health.lua`, `runtime.lua`, and
`file_autocmds.lua` tests, with temporary HOME, XDG, and temporary-file directories.
Missing optional tests are warnings. It does not run the workstation provisioning
test suite. Neither mode starts normal Neovim init, installs plugins, contacts
package registries, repairs configuration, updates software, or restarts services.
The doctor is diagnostic, not a sandbox for untrusted configuration or tests.
Kitty's parser evaluates configured `geninclude` scripts, so use it only with
trusted local configuration (the current theme generators only print includes).

Exit status is nonzero for missing required tools, invalid configuration, failed
user services, or failed optional tests. Warnings are counted in the summary but
only affect the exit status with `--strict`. Test the doctor itself without real
subprocesses, network access, or service queries:

```bash
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover \
  -s ~/.config/workstation/tests -p test_doctor.py -v
```
