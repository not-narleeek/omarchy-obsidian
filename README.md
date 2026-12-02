# Obsidian Vault Manager (`io.github.not-narleeek.obsidian-vaults`)

An [Omarchy](https://omarchy.org/) shell bar widget plugin to browse, search, create, and open [Obsidian](https://obsidian.md/) vaults directly from the bar.

![Obsidian Vault Manager bar widget panel](preview.png)

*Dropdown panel anchored to the Omarchy bar showing open status, recent sorting, and quick folder/path actions.*

![Filtering vaults](screenshots/search.png)

*Inline vault search (`/`).*

![Creating or registering a vault](screenshots/add-vault.png)

*In-panel form to create a new vault or register an existing folder (`N`).*

## Features

- **Auto-detected vault list** — reads vaults from `$XDG_CONFIG_HOME/obsidian/obsidian.json`, `~/.config/obsidian/obsidian.json`, or Flatpak (`~/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json`), with an optional custom path override.
- **Live reload & status indicators** — watches `obsidian.json` for changes, shows open-vault badges, and flags vaults whose folder is missing on disk.
- **Search & sort** — filter vaults by name or path (search bar appears automatically with more than 4 vaults, or press `/`) and toggle between **Recent** and **Name** sorting.
- **Create or register vaults** — add a new vault folder or register an existing folder from inside the panel. Updates `obsidian.json` atomically via `add-vault.py` and prompts before restarting Obsidian if it is currently running.
- **Per-vault quick actions** — open a vault in Obsidian (`obsidian://open`), open its directory in your file manager, or copy its path to the clipboard.
- **Keyboard-first navigation & IPC** — navigate with arrows/`j`/`k`, quick-open vaults `1`–`9`, or drive the panel through `omarchy-shell` IPC.
- **Safe by design** — plugin text renders via `Text.PlainText`, dynamic strings passed to shared shell components have markup neutralized, vault IDs/paths are validated, and `obsidian.json` is never modified unless you explicitly submit the add-vault form.
- **Translatable** — uses Omarchy's `i18n/` catalog system (ships with English in `i18n/en.json`).

## Dependencies

- Omarchy shell (4.5 / 4.6+) with `omarchy-file-select` (used by the folder picker)
- [Obsidian](https://obsidian.md/) (native or Flatpak)
- `python3` (standard library only, used by `add-vault.py` when creating or registering a vault)
- `xdg-open` (`xdg-utils`) to open `obsidian://` URIs and vault folders
- `wl-copy` (`wl-clipboard`) to copy vault paths

## Installation

```bash
omarchy plugin add https://github.com/not-narleeek/omarchy-obsidian.git --enable
```

### Updating

```bash
omarchy plugin update io.github.not-narleeek.obsidian-vaults
```

### Removing

```bash
omarchy plugin remove io.github.not-narleeek.obsidian-vaults
```

## Usage & Shortcuts

- **Bar icon:**
  - Left-click: toggle the vault panel
  - Middle-click: open the top vault (or Obsidian's vault manager if none are listed)
  - Right-click: reload `obsidian.json`
- **Inside the panel:**
  - `Up` / `Down` (or `j` / `k`): move selection
  - `Enter` / `Space`: open the selected vault
  - `1`–`9`: open the vault in that slot
  - `/`: open the filter box
  - `N` or `+`: open the Create / Add existing vault form
  - `F`: open the selected vault's folder
  - `C`: copy the selected vault's path
  - `S`: toggle between Recent and Name sorting
  - `M`: open Obsidian's vault manager (`obsidian://choose-vault`)
  - `R`: reload vaults
  - `Esc`: close the add form, clear/close search, or close the panel

### IPC

```bash
omarchy-shell io.github.not-narleeek.obsidian-vaults toggle
omarchy-shell io.github.not-narleeek.obsidian-vaults open
omarchy-shell io.github.not-narleeek.obsidian-vaults close
omarchy-shell io.github.not-narleeek.obsidian-vaults refresh
omarchy-shell io.github.not-narleeek.obsidian-vaults openAddForm
omarchy-shell io.github.not-narleeek.obsidian-vaults openVault "<name-or-id>"
```

## Configuration

Settings can be edited in Omarchy's bar widget settings or in `~/.config/omarchy/shell.json`:

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `sortBy` | enum (`Recent`, `Name`) | `Recent` | Default sort order for vaults |
| `showPath` | boolean | `true` | Show the parent folder path under each vault name |
| `closeOnLaunch` | boolean | `true` | Close the panel after opening a vault or folder |
| `configPath` | path | `""` | Custom `obsidian.json` path (blank auto-detects XDG/Flatpak) |
| `defaultVaultDir` | path | `""` | Default parent folder for newly created vaults (blank infers from existing vaults or falls back to `~/Obsidian`) |

## Vault Configuration Safety

Browsing and opening vaults only reads `obsidian.json`. Writing occurs only when you submit the in-panel **Create new** or **Existing folder** form, using `add-vault.py` to write a temporary file and atomically replace `obsidian.json`. Because Obsidian caches its vault list in memory while running, the helper detects running Obsidian instances and prompts you to confirm **Restart & open** or switch to Obsidian's **Vault manager** instead of silently overwriting state.

## Development & Testing

Validate the plugin manifest and run the regression tests:

```bash
omarchy plugin validate .
node Model.test.js
```

## License

[MIT](LICENSE)
