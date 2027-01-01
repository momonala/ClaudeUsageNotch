# ClaudeUsageNotch

- `swift-project/ClaudeUsageNotch/`: the macOS notch app (Swift/SwiftUI).
- `claude-usage-notch-server/`: the analytics server (Flask, SQLite). A git submodule, so commit there first, then the pointer here.

`README.md` has the architecture, data flow and how the notch window and status ring behave. The server's own README has the API.

## Checking a change

Swift tests, from `swift-project/ClaudeUsageNotch/`. There is no Swift package, so `swift test` doesn't work:

```bash
xcodegen generate
xcodebuild test -project ClaudeUsageNotch.xcodeproj \
  -scheme ClaudeUsageNotch -destination 'platform=macOS'
```

Server tests and lint, from `claude-usage-notch-server/`:

```bash
bash test-and-lint.sh
```

Then, from the repo root, `./build.sh`. It quits the running app, builds and signs a new one, and opens it.
