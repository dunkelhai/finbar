# Security policy

Finbar runs in the background and listens on a local port, so security reports
are very welcome.

## Reporting

Please **do not open a public issue** for vulnerabilities. Use GitHub's
[private vulnerability reporting](https://github.com/dunkelhai/finbar/security/advisories/new)
instead. Include the steps to reproduce, the impact and your macOS version.
You should get a reply within a week.

## Scope

In scope:

- The local HTTP server (`127.0.0.1`, `POST /event`): parsing, limits, token
  check and `Origin` filtering.
- Pack loading: path traversal, symlinks, oversized or malformed `pack.json` / GIFs.
- The hook installer: anything that could corrupt or leak `~/.claude/settings.json`.
- Anything that makes Finbar store or log prompt text or other hook payload data.

Out of scope:

- Local processes running as the same user. They can already read the token in
  `config.json`, just as they can read your other files.
- Breakage caused by macOS changing the private Touch Bar APIs.

## Design guarantees

- No outgoing network connections and no child processes in the app.
- Only `hook_event_name`, `tool_name` and `session_id` are read from hook payloads.
- Files read: `config.json`, pack folders (built-in and
  `~/Library/Application Support/Finbar/packs`), and `~/.claude/settings.json`,
  only when you run `finbar hooks …`.
