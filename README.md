# Finbar 🦈

**An animated mascot for the MacBook Pro Touch Bar that reacts to your coding agent.**

Finbar puts a small character on your Touch Bar. It swims around while nothing
happens, thinks when you send a prompt, rushes while tools run, celebrates when
the task is done and asks for attention when the agent is waiting for you.
Characters come from **sprite packs**: a folder with GIFs and a `pack.json`, so
you can swap in any art you like without recompiling.

![Finbar on a real Touch Bar](docs/demo.gif)

*Recorded on a real Touch Bar with the built-in pack, Barbatana.*

> 🇧🇷 **Português:** veja a seção [Em português](#em-português) no fim.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Install](#install)
- [Connect Claude Code](#connect-claude-code)
- [Make it yours: packs](#make-it-yours-packs)
- [Map events to animations](#map-events-to-animations)
- [Other event sources](#other-event-sources)
- [Configuration](#configuration)
- [Command line](#command-line)
- [Security](#security)
- [Known limitations](#known-limitations)
- [Troubleshooting](#troubleshooting)
- [Development](#development)
- [Em português](#em-português)

## Features

- **Lives on the Touch Bar** in the app region; the Control Strip stays where it is.
- **Seven states:** `idle`, `thinking`, `working`, `happy`, `error`, `waiting`,
  `sleeping`, plus any **custom states** your pack defines (`coding`, `dance`…).
- **Timed transitions:** `happy` and `error` go back to `idle` on their own; no
  events for 30 minutes means `sleeping`; a stuck `working` gives up after 10 minutes.
- **Several sessions at once:** each Claude Code window has its own state, and
  the most important one wins (`error > waiting > working > thinking > happy > idle`).
- **Pluggable sprite packs** with hot reload: edit a GIF or `config.json` and the
  Touch Bar updates within two seconds.
- **Pack picker on the Touch Bar:** tap 🦈 in the Control Strip.
- **Safe Claude Code hook installer** that backs up your settings and touches
  only its own entries.
- **Local only:** a tiny HTTP endpoint on `127.0.0.1`, no network access, no telemetry.
- Universal binary (Apple Silicon + Intel), built with the Command Line Tools only.

## Requirements

- A MacBook Pro **with a Touch Bar** (2016–2022 models, Intel or Apple Silicon).
- macOS 13 Ventura or later.
- Xcode Command Line Tools (`xcode-select --install`) to build.
- `python3` only if you want the pixel-art tools in `tools/`.

## Install

```bash
git clone https://github.com/dunkelhai/finbar.git
cd finbar
make            # builds build/Finbar.app
make demo       # cycles through every state so you can see it working
```

When you are happy with it:

```bash
make install    # copies Finbar.app to ~/Applications
open ~/Applications/Finbar.app
```

Finbar has no Dock icon and no menu bar icon. To quit it, run
`pkill -x finbar`, or press Ctrl-C if you started it from a terminal. To start
it at login, add `Finbar.app` in *System Settings → General → Login Items*.

Prebuilt `.zip` files are on the [Releases](https://github.com/dunkelhai/finbar/releases)
page. They are signed ad hoc, not notarized, so macOS blocks them at first. Clear the
quarantine flag once:

```bash
xattr -dr com.apple.quarantine ~/Applications/Finbar.app
```

The CLI lives inside the app. An alias makes the commands below shorter:

```bash
alias finbar="$HOME/Applications/Finbar.app/Contents/MacOS/finbar"
```

## Connect Claude Code

```bash
finbar hooks install --dry-run   # preview the change
finbar hooks install             # add the hooks to ~/.claude/settings.json
```

The installer:

- backs up `settings.json` to `settings.json.finbar-backup-<date>` first;
- adds one hook per event, marked with `FINBAR_HOOK=1`, next to any hooks you
  already have; it never changes or removes anything else;
- running it again updates Finbar's entries instead of duplicating them;
- `finbar hooks uninstall` removes only Finbar's entries, and `finbar hooks status`
  shows what is installed.

The installer rewrites the file with sorted keys and standard JSON formatting.
Its contents stay the same, and the backup keeps the original layout.

Each hook runs this command. It sends the hook's JSON to Finbar, gives up after 1 s,
prints nothing, and never fails, so Claude Code is never slowed down or blocked:

```sh
FINBAR_HOOK=1 curl -s -m 1 -o /dev/null -X POST -H 'Content-Type: application/json' \
  -H 'X-Finbar-Token: <your token>' --data-binary @- http://127.0.0.1:47823/event >/dev/null 2>&1 || true
```

Restart your Claude Code sessions afterwards. Default mapping:

| Claude Code hook       | Finbar state                              |
|------------------------|-------------------------------------------|
| `SessionStart`         | idle                                      |
| `UserPromptSubmit`     | thinking                                  |
| `PreToolUse`           | working                                   |
| `PostToolUse`          | working                                   |
| `PostToolUseFailure`   | error (for 5 s)                           |
| `PermissionRequest`    | waiting                                   |
| `Notification`         | waiting                                   |
| `Stop`                 | happy (for 3 s)                           |
| `PreCompact`           | thinking                                  |
| `SessionEnd`           | session forgotten                         |

Try it without Claude Code: `finbar send happy`.

## Make it yours: packs

A pack is a folder whose name is its id:

```
my-pack/
  pack.json
  idle.gif        ← required: every missing state falls back to it
  working.gif
  happy-1.gif     ← several GIFs for one state: one is picked at random
  happy-2.gif
  coding.gif      ← any other name becomes a custom state
```

**The quick way, from a clone of this repo:**

```bash
finbar pack new my-pack --dir my-packs   # creates my-packs/my-pack with a pack.json and a README
# drop your GIFs into my-packs/my-pack, named after the states
make install-packs                       # validates and copies every pack in my-packs/
finbar pack use my-pack                  # switch (or tap 🦈 on the Touch Bar)
```

Everything in `my-packs/` is **git-ignored**, so personal GIFs never end up in
a commit. Installed packs live in `~/Library/Application Support/Finbar/packs/`,
and a pack there with the same id as a built-in pack replaces it.

**Any GIF works.** Finbar scales each GIF to the Touch Bar height (30 pt, or
60 px at 2x) and keeps its proportions. Transparent GIFs look best because the
Touch Bar is black. Big GIFs are shrunk when loaded, which keeps memory low.

### `pack.json`

Only `name`, `author` and `license` are required. States are discovered from
file names; add a `states` block only to fine-tune them.

```json
{
  "schemaVersion": 1,
  "name": "My Pack",
  "author": "you",
  "license": "CC-BY-4.0",
  "description": "Optional, up to 280 characters",
  "pixelArt": true,
  "facing": "right",
  "states": {
    "idle":    { "gifs": ["idle.gif"], "motion": "walk", "speed": 20 },
    "working": { "gifs": [{ "file": "run.gif", "offsetY": -2, "scale": 0.9 }], "motion": "walk", "speed": 60 },
    "happy":   { "gifs": ["happy-1.gif", "happy-2.gif"], "motion": "stay", "position": "center" },
    "coding":  { "gifs": ["coding.gif"], "duration": 5 }
  }
}
```

| Key | Meaning |
|-----|---------|
| `license` | License of the **art**, preferably an [SPDX id](https://spdx.org/licenses/) (`CC-BY-4.0`, `CC0-1.0`, `LicenseRef-Personal`…). |
| `pixelArt` | `true` scales with nearest-neighbor (crisp pixels); `false` smooths. |
| `facing` | Which way the art looks. Finbar mirrors it when the mascot turns around. |
| `gifs` | File names (or objects with `file`, `offsetY` in points, `scale` 0.1–2). |
| `motion` | `walk` moves side to side; `stay` stands still. Defaults: `idle` and `working` walk, others stay. |
| `speed` | Walking speed in points per second (0–300). |
| `position` | Where a `stay` state stands: `left`, `center`, `right` or `current`. |
| `duration` | Seconds before a custom state returns to `idle`. |

Check a pack with `finbar pack validate <folder>`.

### From a sprite sheet

`tools/make-pack` turns a PNG sprite sheet (one row per state) into transparent
GIFs at the right size, plus a `pack.json`. It needs only `python3`:

```bash
tools/make-pack sheet.png --frame 32x32 \
  --states idle,working,happy,error,waiting,thinking,sleeping \
  --fps 8 --name "My Pack" --author you --license CC-BY-4.0 \
  --out my-packs/my-pack
```

[`docs/barbatana-sheet.png`](docs/barbatana-sheet.png) is an example sheet
(48×30 frames). The built-in shark is drawn entirely by
[`tools/gen-default-pack.py`](tools/gen-default-pack.py). Regenerate it with
`make default-pack`.

> **About copyrighted GIFs.** Use whatever you like in your own packs. Before
> you **share** a pack, though, make sure you have the rights to its art. Clips
> of artists, movies or anime are usually not yours to redistribute. Only
> original or properly licensed art is accepted in this repository.

## Map events to animations

The `events` block of `config.json` decides which state each event shows.
Keys are `EventName` or `EventName:ToolName` (the more specific one wins). Values are
a state name, `@end` to forget the session, or `@ignore`:

```json
"events": {
  "claude-code": {
    "PreToolUse": "working",
    "PreToolUse:Edit": "coding",
    "PreToolUse:Write": "coding",
    "PreToolUse:WebSearch": "thinking",
    "PreToolUse:Read": "@ignore",
    "Stop": "happy"
  }
}
```

Combine this with custom states in your pack. For example, `coding.gif` can play while
Claude edits files and `working.gif` while it runs commands. The `priority` list
decides which state wins when several sessions disagree. Custom states not in the
list rank right after `working`.

## Other event sources

Anything that can make an HTTP request can drive Finbar. Send the `generic` source:

```bash
TOKEN=$(python3 -c 'import json,os;print(json.load(open(os.path.expanduser("~/Library/Application Support/Finbar/config.json")))["token"])')
curl -s -X POST http://127.0.0.1:47823/event \
  -H 'Content-Type: application/json' -H "X-Finbar-Token: $TOKEN" -H 'X-Finbar-Source: generic' \
  -d '{"state": "happy"}'
# or name an event and map it in config.json under "generic":
#   -d '{"event": "build_failed", "session": "ci"}'
```

Examples: run `finbar send error` when your build fails, or call it from a Git
hook, a test runner or the Codex CLI `notify` program. To add native support
for another tool, see [CONTRIBUTING.md](CONTRIBUTING.md#adding-an-event-source).

## Configuration

`~/Library/Application Support/Finbar/config.json` is created on first run and
reloaded automatically when you save it. Missing keys use the defaults:

```json
{
  "port": 47823,
  "token": "<generated>",
  "requireToken": true,
  "pack": "barbatana",
  "stage": {
    "width": 560,
    "showControlStrip": true,
    "showCloseBox": false,
    "reactToTouch": true,
    "trayIcon": "🦈"
  },
  "timers": {
    "happySeconds": 3,
    "errorSeconds": 5,
    "staleAfterMinutes": 10,
    "sleepAfterMinutes": 30
  },
  "priority": ["error", "waiting", "working", "thinking", "happy", "idle", "sleeping"],
  "events": { "claude-code": { "…": "see above" }, "generic": {} }
}
```

- `stage.width`: width of the stage in points. The app region holds roughly
  600–700 pt with the Control Strip collapsed.
- `stage.showControlStrip`: `true` keeps the Control Strip (brightness, volume, 🦈)
  next to the stage; `false` gives the stage the whole Touch Bar. In full-width
  mode the Control Strip is hidden, so the system "✕" is the way back.
- `stage.reactToTouch`: tap the mascot to make it happy.
- After changing `port` or `token`, run `finbar hooks install` again so the hooks use the new values.

## Command line

```
finbar                    start the app (what Finbar.app does)
finbar --demo             cycle through every state
finbar --verbose          print every event and state change
finbar --pack <id>        use a pack for this run only
finbar send <state>       show a state now
finbar hooks install|uninstall|status [--dry-run]
finbar pack list | use <id> | new <id> [--dir <folder>] | validate <path> | install <path> [--force]
finbar config path        where config.json and your packs live
```

## Security

Finbar is meant to be safe to leave running:

- The event server binds to **127.0.0.1 only**. It accepts only `POST /event`
  with `Content-Type: application/json`, a `Content-Length` of at most 64 KB and
  headers of at most 8 KB, read within 2 seconds, with at most 16 connections.
- Requests need the **token** from `config.json` (created with `0600` permissions).
  Requests with an `Origin` header are rejected, so web pages cannot reach the server.
- Finbar reads only `hook_event_name`, `tool_name` and `session_id` from a hook.
  **Prompt text, file contents and tool output are never stored or logged.**
- The app makes **no outgoing connections**, starts **no processes**, and reads
  only its config and pack folders.
- Pack manifests are validated. GIF paths must stay inside the pack folder (no
  `..`, no absolute paths, symlinks resolved), must really be GIFs, and have size,
  frame and count limits.

Found a problem? See [SECURITY.md](SECURITY.md).

## Known limitations

- **While Finbar is shown, other apps' Touch Bar controls are hidden.** Finbar
  takes over the app region. Tap 🦈 → *Hide* to get them back; tap 🦈 again
  to bring the mascot back.
- **Finbar uses private macOS APIs** (`presentSystemModalTouchBar`, `DFRFoundation`).
  They are not documented and could break in a future macOS release. Finbar
  checks for them at startup and exits with a clear message if they are missing.
- On recent macOS versions the system may show its own "✕" close box at the
  left of the stage regardless of `showCloseBox`. Tapping it hides the stage,
  and 🦈 in the Control Strip brings it back.
- Finbar doesn't work on Macs without a Touch Bar. `--force` exists for development only.

## Troubleshooting

- **The 🦈 button is missing from the Control Strip.** Finbar re-adds it every 30 s
  and after waking from sleep. If it stays missing, restart the Control Strip:
  `killall ControlStrip`.
- **The Touch Bar is stuck or blank.** `pkill -x finbar; killall ControlStrip`.
- **Nothing happens with Claude Code.** Check `finbar hooks status`, then start
  Finbar with `--verbose` and watch the events. Restart Claude Code after
  installing hooks. `finbar send happy` tests the app without Claude.
- **"Port in use".** Another Finbar is running, or another app uses 47823.
  Change `port` and reinstall the hooks.
- **My pack doesn't show up.** `finbar pack list` shows why each pack was skipped.

## Development

```bash
make            # release build of build/Finbar.app for this Mac
make universal  # arm64 + x86_64
make test       # XCTest suite (skipped when only the Command Line Tools are installed)
swift run finbar --demo --force   # quick run from source (uses ./Packs)
```

| Path | What lives there |
|------|------------------|
| `Sources/FinbarCore` | Logic without AppKit: states, events, config, packs, HTTP, hook installer. Fully unit-tested. |
| `Sources/Finbar` | The app: Touch Bar stage, private API wrapper, CLI. |
| `Packs/` | Built-in packs (original art only). |
| `my-packs/` | Your personal packs (ignored by git). |
| `tools/` | Python tools for pixel art: `make-pack`, `gen-default-pack.py`. |

See [CONTRIBUTING.md](CONTRIBUTING.md). Finbar was inspired by projects such as
Pock and MTMR, but contains no code from them.

## License

Code: [MIT](LICENSE). The built-in Barbatana pack: [CC BY 4.0](Packs/barbatana/LICENSE.txt).
Every other pack carries its own license in its `pack.json`.

---

## Em português

O **Finbar** coloca um mascote animado na Touch Bar dos MacBook Pro (2016–2022)
que reage ao que o seu agente de código está fazendo: nada quando está ocioso,
pensa quando você manda um prompt, corre enquanto as ferramentas rodam,
comemora quando termina e pede atenção quando está esperando você.

### Instalação

```bash
git clone https://github.com/dunkelhai/finbar.git
cd finbar
make            # gera build/Finbar.app
make demo       # percorre todos os estados na Touch Bar
make install    # copia para ~/Applications
alias finbar="$HOME/Applications/Finbar.app/Contents/MacOS/finbar"
```

Precisa de macOS 13+ e das Command Line Tools (`xcode-select --install`).

### Ligando ao Claude Code

```bash
finbar hooks install --dry-run   # mostra o que vai mudar
finbar hooks install             # grava no ~/.claude/settings.json (com backup)
```

O instalador faz backup antes, não duplica nada e só mexe nas entradas dele
(marcadas com `FINBAR_HOOK=1`). `finbar hooks uninstall` remove só essas entradas.
Reinicie as sessões do Claude Code depois.

### Seus próprios GIFs

```bash
finbar pack new meu-pack --dir my-packs   # cria my-packs/meu-pack
# coloque os GIFs com o nome do estado: idle.gif (obrigatório), working.gif,
# happy.gif, error.gif, waiting.gif, thinking.gif, sleeping.gif
make install-packs                        # valida e instala tudo que está em my-packs/
finbar pack use meu-pack                  # troca (ou toque no 🦈 da Control Strip)
```

- A pasta `my-packs/` é ignorada pelo git, então seus GIFs pessoais nunca vão
  para o repositório.
- Qualquer GIF serve: o Finbar ajusta à altura da Touch Bar. GIFs com fundo
  transparente ficam melhores, porque a barra é preta.
- Vários GIFs para o mesmo estado: `happy-1.gif`, `happy-2.gif` (um é sorteado).
- Qualquer outro nome vira um estado novo: `dancando.gif` cria o estado
  `dancando`, que você liga a um evento no `config.json`, por exemplo
  `"PreToolUse:Edit": "dancando"`.
- O `pack.json` controla movimento (`walk`/`stay`), velocidade, posição
  (`left`/`center`/`right`), deslocamento vertical e escala de cada estado.
- `tools/make-pack` converte uma sprite sheet PNG em GIFs no tamanho certo.

Antes de **compartilhar** um pack, confirme que você tem direito sobre os GIFs.
Trechos de clipes, filmes e animes geralmente não podem ser redistribuídos.

### Segurança

Servidor só em `127.0.0.1`, com token, limite de tamanho e de tempo. O app não
faz conexões para fora, não executa processos, não lê o texto dos prompts e só
acessa a própria configuração e as pastas de packs.

### Limitações

- Enquanto o Finbar aparece, os botões de Touch Bar dos outros apps ficam
  ocultos. Toque no 🦈 → *Hide* para trazê-los de volta.
- Ele usa APIs privadas do macOS, que podem mudar em atualizações.
- Se o botão 🦈 sumir da Control Strip: `killall ControlStrip`.
