# Contributing to Finbar

Thanks for helping! The two most useful contributions are **sprite packs** and
**event sources**. Bug fixes and docs are welcome too.

## Ground rules

- Be kind. Assume good intent.
- Keep the app safe: no outgoing network access, no spawning processes,
  no reading files outside the config and pack folders, no logging of payloads.
- Every change to `Sources/FinbarCore` comes with tests (`make test`).
- One topic per pull request. Describe what you changed and how you tested it,
  ideally on a real Touch Bar (`make demo`).

## Contributing a sprite pack

Built-in packs ship inside `Finbar.app`, so they must be **original art or art
under a license that allows redistribution** (CC0, CC BY, CC BY-SA…).
**No fan art, no characters, people or footage you do not own the rights to.**
Pull requests with copyrighted material are closed.

1. Create the pack in `my-packs/<id>/` (`finbar pack new <id> --dir my-packs`).
2. Add at least `idle.gif`. Ideally add all seven states: `idle`, `thinking`,
   `working`, `happy`, `error`, `waiting`, `sleeping`.
3. Guidelines:
   - Transparent background. The Touch Bar is black, so add a light edge if
     your character is dark.
   - 60 px tall (30 pt at 2x) for pixel art, scaled by whole numbers. Use
     `tools/make-pack` to convert a sprite sheet.
   - Keep each GIF small (well under 1 MB) and loops short (0.5–3 s).
   - Art facing right, or set `"facing": "left"`.
4. Fill in `pack.json`: `name`, `author`, an SPDX `license`, and `"pixelArt": true`
   if it is pixel art. Add a `LICENSE.txt` with the attribution text.
5. Run `finbar pack validate my-packs/<id>` and `make install-packs`, and look at
   it on a Touch Bar (`finbar --pack <id> --demo`).
6. Move the folder to `Packs/<id>/` and open a pull request with a screenshot or
   a short recording (`screencapture -b touchbar.png` captures the Touch Bar).

If a script generates your art, as `tools/gen-default-pack.py` does, commit the
script too.

## Adding an event source

Events flow like this:

```
something happens → EventSource → MascotEvent → EventMapper (config "events") → StateMachine → Touch Bar
```

There are two ways to plug in.

### 1. A payload decoder (most tools)

If the tool can run a command or make an HTTP request on events (hooks, notify
scripts, CI steps), have it `POST` its JSON to `http://127.0.0.1:<port>/event`
with `X-Finbar-Source: <your-source>`. Then:

1. Add a decoder in `Sources/FinbarCore/Events.swift`:

   ```swift
   public struct MyToolDecoder: PayloadDecoder {
       public let sourceID = "my-tool"
       public init() {}
       private struct Payload: Decodable { let type: String?; let session: String? }
       public func decode(_ body: Data) -> MascotEvent? {
           guard let p = try? JSONDecoder().decode(Payload.self, from: body),
                 let name = FieldSanitizer.identifier(p.type) else { return nil }
           return MascotEvent(source: sourceID, name: name,
                              session: FieldSanitizer.identifier(p.session, maxLength: 128))
       }
   }
   ```

   **Read only the fields you need.** Never keep prompt text, code, file paths
   or command output.

2. Add a default mapping for it in `EventMapper.defaultTable`.
3. Register the decoder in `AppController.makeServer()`.
4. Add tests in `Tests/FinbarCoreTests/EventTests.swift` covering a real payload
   and garbage input.
5. If the tool needs setup (like `finbar hooks install`), add a command and
   document it in the README.

### 2. A new `EventSource`

For sources that are not HTTP-based (a socket, a file watcher, a timer), conform
to `EventSource`:

```swift
public protocol EventSource: AnyObject {
    var id: String { get }
    func start(emit: @escaping (MascotEvent) -> Void) throws
    func stop()
}
```

`DemoEventSource` is the simplest example. Start it from `AppController.startSources()`.
Sources must stay inside the security rules above. A source that polls a remote
service is out of scope for the core app.

## Development setup

```bash
make            # build build/Finbar.app
make test       # run the tests (needs full Xcode for XCTest)
make demo       # see every state on the Touch Bar
make universal  # check the arm64 + x86_64 build
```

The build uses only Swift Package Manager and the Command Line Tools. Please
don't add an Xcode project or third-party dependencies.

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org/)
(`feat:`, `fix:`, `docs:`…), in English or Portuguese.
