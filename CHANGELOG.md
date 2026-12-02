# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed

- The Control Strip disappeared while the stage was shown on macOS 26. The stage
  is no longer bound to the Control Strip button unless `showControlStrip` is `false`.

## [0.1.0] - 2026-12-02

### Added

- Touch Bar stage with an animated mascot that walks, turns and plays GIFs per state.
- States `idle`, `thinking`, `working`, `happy`, `error`, `waiting`, `sleeping`,
  plus custom states defined by packs, with timed transitions and per-session priority.
- Sprite packs (`pack.json` + GIFs) with file-name discovery, validation and hot reload.
- Built-in original pixel-art pack "Barbatana" (CC BY 4.0).
- Local event server on `127.0.0.1` with token, size and time limits.
- Claude Code hook installer and uninstaller with backups.
- CLI: `send`, `hooks`, `pack list/use/new/validate/install`, `config path`, `--demo`.
- Pack picker on the Touch Bar via the Control Strip button.
- `tools/make-pack` (sprite sheet → pack) and `tools/gen-default-pack.py`.
