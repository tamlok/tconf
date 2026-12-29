# tconf
Configuration files for Linux/Windows.

## Install configs

From the repository root:

```powershell
.\setup.ps1 -Action config
```

```sh
./setup.sh config
```

These deploy the tracked WezTerm, OMP (including the checkpoint reviewer),
GitHub Copilot CLI, Herdr App (`keys.json`, `settings.json`, `shared.json`), and Zellij configs. Re-running overwrites those configs.
Claude, Kilo, Nushell, OpenCode, and Windows Terminal configs are no longer
managed; existing copies are left untouched.

Omit `-Action config` (Windows) or `config` (Linux/macOS) to also run the existing
package/tool and font installation steps.
Full setup no longer installs or upgrades Kilo, Nushell, or OpenCode; existing
installations are left untouched.
Full setup includes the SQLite CLI: Scoop's `sqlite` on Windows, `sqlite3` on
Ubuntu, and Homebrew's `sqlite` on macOS. Config-only setup does not install it.
Homebrew's formula is keg-only; setup does not change PATH to override macOS's
system `sqlite3`.
The Linux/macOS config action also sets the global Git name and email.

## Herdr (Windows)

Full Windows setup installs Herdr via Scoop (`scoop install herdr`). Both full
setup and `-Action config` copy `herdr/config.toml` to
`%APPDATA%\herdr\config.toml`; config-only setup does not install Herdr.
First-launch welcome/setup is disabled with top-level `onboarding = false`.
Pane scrollbars are disabled with `ui.pane_scrollbars = false`.
Herdr's mouse UI remains enabled with `ui.mouse_capture = true`.
Automatic copying is enabled with `ui.copy_on_select = true`.
New panes use the default shell and start in the user home directory (`terminal.new_cwd = "~"`).
Use `"~"`, not `"home"`: Herdr 0.9.5's `"home"` policy only checks `HOME`, which
may be unset on Windows; tilde expansion resolves `USERPROFILE` instead.
After deploying, run `herdr server reload-config`. Existing panes keep their
current directory.

The prefix is `Ctrl+G`:

| Shortcut | Action |
|---|---|
| `prefix+t` | New tab |
| `prefix+y` | Copy mode |
| `prefix+shift+s` | New workspace |
| `prefix+{` | Previous workspace |
| `prefix+}` | Next workspace |
| `prefix+[` | Previous agent |
| `prefix+]` | Next agent |
| `prefix+shift+1..9` | Focus agent 1–9 |
| `prefix+0` | Last pane |

Workspace bindings use literal braces because terminals may report `{` / `}`
rather than Shift plus a bracket. On a US layout, press `Ctrl+G`, release Ctrl,
then press `Shift+[` or `Shift+]`.

Experimental pane history is enabled. Zellij remains configured.

## Herdr App

Full setup installs `herdr-app` via Scoop (`extras/herdr-app`) on Windows, Homebrew
(`brew install --cask herdr-app`) on macOS, and the official installer on Ubuntu.
Both full setup and config-only setup copy `herdr-app/keys.json` (Windows/Linux) or
`herdr-app/keys.macos.json` (macOS) to `keys.json`, `herdr-app/settings.json` to
`settings.json`, and `herdr-app/shared.json` to `shared.json` under `HERDR_APP_HOME`,
else `XDG_CONFIG_HOME/herdr-app`, else `~/.config/herdr-app`. Only `keys.json`,
`settings.json`, and `shared.json` are managed; layouts, mods, and other runtime state
are left untouched. `settings.json` sets the font, zoom, terminal display options, and
default `theme` (`atom-one-dark` dark / `paper` light), which applies to layouts that
do not specify a theme unless overridden by a saved theme-picker selection in
`layouts/.state/`. `shared.json` selects the `main` layout, marks onboarding finished
(`frame.welcomed`), and enables both the Files and Changes panels (`workspace.panels`).
Close `herdr-app` before deploying so its in-memory state does not overwrite
`shared.json`; re-deploying resets other runtime keys in `shared.json` (such as dragged
sidebar width, space colors, and Flockbook UI state).

On Windows, full setup also configures Scoop to use its 64-bit AnyCPU `scoopcs`
shim (`scoop config shim scoopcs`, followed by `scoop reset *` when switching
from another shim). Scoop's default `kiennq` shim is 32-bit (WOW64), which
`herdr-core` skips when reading `foreground.cwd`, breaking working-directory
inheritance for new tabs and splits started from shimmed CLI tools. If a shimmed
tool is running when switching shims, close it and re-run `scoop reset <app>`.

`keys.json` keeps each platform's default shortcuts and layers the same `Ctrl+G`
prefix shortcuts as Herdr TUI on top (`ctrl-g t` new tab, `ctrl-g o` new tab with
`omp`, `ctrl-g a` new tab with `agency copilot`, `ctrl-g {`/`}` previous/next
space, `ctrl-g [`/`]` previous/next agent, `ctrl-g shift+1..9` focus agent, `ctrl-g 1..9`
and `ctrl-g p`/`n` tabs, `ctrl-g h`/`j`/`k`/`l` pane focus, `ctrl-g v`/`-` split,
`ctrl-g x`/`z`/`b` close/zoom/sidebar, `ctrl-g w`/`s`/`?` picker/settings/help,
`ctrl-g shift+s`/`w`/`d`/`t`/`x`/`p` space/tab/pane actions, and `ctrl-g ctrl-g` to
send literal `Ctrl+G` to the terminal). Herdr TUI's `copy_mode` (`prefix+y`) and
`last_pane` (`prefix+0`) have no direct `herdr-app` command equivalent.

## OMP

`omp/config.yml` uses `github-copilot/gemini-4-neon-1m:high` for the `default`,
`slow`, and `plan` roles, and `github-copilot/gpt-6-luna-1m:low` for `smol`.
The checkpoint reviewer uses `github-copilot/gpt-6.3-astra-1m:high` via the
`advisor` role; the continuous advisor remains disabled.

Use the exact `-1m` selectors (`gpt-6.3-astra-1m` and `gemini-4-neon-1m`): the
installed OMP catalog reports 1,050,000 context tokens for `gpt-6.3-astra-1m`
(versus 400,000 for `gpt-6.3-astra`) and 1,048,576 for `gemini-4-neon-1m`
(versus 265,536 for `gemini-4-neon`). The explicit 1M variants work with
`extendedContext: false`; no context override is needed. Inspect the current
metadata with `omp models find astra --json` and `omp models find neon --json`.
This checks OMP's context budget, not server acceptance of a million-token
request.

Deploying a new default does not switch an existing session's active model.
Start a fresh session or select `github-copilot/gemini-4-neon-1m` with `/model`.
