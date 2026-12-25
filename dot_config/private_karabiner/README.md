# Karabiner Elements Config

> [!NOTE]
> This config is for basic row-staggered keyboards. For my custom keybord I use [qmk](https://github.com/ratoru/qmk_userspace).

## @mxstbr's Karabiner Elements configuration

This repo is built upon mxstbr's [upstream repo](https://github.com/mxstbr/karabiner/).

If you like TypeScript and want your Karabiner configuration maintainable & type-safe, you probably want to use the custom configuration DSL / generator I created in `rules.ts` and `utils.ts`!

## My keymap

**Right Command** acts as the primary layer key, enabling access to various sublayers and direct mappings. **Caps Lock** is mapped to Left Control when held (with Escape on tap alone), and cancels an active sticky sublayer.

There are three kinds of bindings:

1. **Direct mappings**: Right Command + key triggers an immediate action (e.g. Right Command + J = Left Arrow).
2. **Sublayers**: Right Command + sublayer key, then a sub-key, while held (e.g. Right Command + W + F = maximize). Pause on the sublayer key to list its keys on screen.
3. **Sticky sublayers**: Right Command + sublayer key latches a mode until the next key press. Its keys are listed on screen meanwhile, and any key it doesn't map just cancels it.

See [`KEYMAP.md`](./KEYMAP.md) for the full keymap.

## Development

### Install

Make sure you have [Karabiner Elements](https://karabiner-elements.pqrs.org/) and [Node.js](https://nodejs.org/) 24.2 or newer installed. Then store your config in one of the following places.

- **Option 1**: Manage this config with [chezmoi](https://www.chezmoi.io/), as I do. See [Making changes](#making-changes).
- **Option 2**:
  - Install & start Karabiner Elements
  - Clone this repository
  - Delete the default ~/.config/karabiner folder
  - Create a symlink with `ln -s ~/github/mxstbr/karabiner ~/.config` (where `~/github/mxstbr/karabiner` is your local path to where you cloned the repository)
  - Restart karabiner_console_user_server with `launchctl kickstart -k gui/$(id -u)/org.pqrs.karabiner.karabiner_console_user_server`

### Commands

```bash
# Install the formatter, linter and type checker (not needed to build)
npm install

# Build config (generates private_karabiner.json, which chezmoi deploys as karabiner.json)
npm run build

# Watch mode (rebuilds on changes)
npm run watch

# Regenerate the keymap doc (KEYMAP.md)
npm run docs

# Format code
npm run format

# Lint code
npm run lint

# Check types
npm run typecheck
```

### Making changes

Work in the chezmoi source folder, not in `~/.config/karabiner`. That one is only the deployed copy: `npm run build` there writes `private_karabiner.json`, which Karabiner Elements doesn't read, and `chezmoi apply` overwrites edits.

1. `cd ~/.local/share/chezmoi/dot_config/private_karabiner`
2. Edit `rules.ts`
3. `npm run build && npm run docs`
4. `chezmoi apply ~/.config/karabiner`

Karabiner Elements reloads `karabiner.json` by itself. It skips mappings it can't parse and only logs them, so if a key does nothing, look for `karabiner.json error` in `~/.local/share/karabiner/log/core_service.log`.

Without chezmoi, run `node rules.ts karabiner.json` in `~/.config/karabiner` instead.
