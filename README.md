# ClaudeUsageNotch

A native macOS app that displays Claude Code usage (session + weekly quota) live in the hardware notch.

It works like the iPhone's Dynamic Island: the top of the panel hides behind the camera housing, black on black, and
only the strip below it shows. Hover to expand, click to pin open.

## Quick start

Needs macOS 26, a MacBook with a notch, Xcode's command line tools (`xcode-select --install`) and a Claude Code login
(run `claude` once).

```bash
git clone --recurse-submodules git@github.com:momonala/ClaudeUsageNotch.git   # the sync server is a submodule
cd ClaudeUsageNotch/swift-project/ClaudeUsageNotch
bash scripts/build.sh
open build/ClaudeUsageNotch.app
```

Day to day, `./build.sh` in the repo root quits the running app, builds and reopens it. It is gitignored because it
names this Mac's signing certificate. On a new Mac, write one that passes `SIGN_IDENTITY` to `scripts/build.sh`, see
[Signing](#signing).

To see what your sessions are doing in the notch, also add the [agent status hook](#agent-status-hook).

## How it works

```mermaid
flowchart LR
    oauth["Claude Code's<br/>OAuth token"] --> usage["UsageService<br/>polls and backs off"]
    usage --> coord[UsageCoordinator]
    incident[IncidentMonitor] --> state
    hook["agent-status-hook"] -->|agent-status.json| agent[AgentStatusService] --> state
    coord --> state[AppState] --> views[SwiftUI views]
    coord --> notif[NotificationService]
    coord -->|quota readings| server[(Sync server)]
    jsonl["~/.claude/projects<br/>JSONL history"] --> hist[HistorySyncService] -->|usage records| server
    server -->|aggregated charts| analytics[AnalyticsPane]
```

`AppState` holds what changes at runtime. `AppSettings` holds saved preferences separately, so changing a setting
doesn't re-trigger everything watching usage. Snapshots aren't saved: the app fetches fresh on launch.

The expanded panel has three modes (`ExpandedMode` in `AppState.swift`):

| Mode | Content |
|------|---------|
| `.usage` | One card per quota window, with its reset countdown |
| `.analytics` | API value and tokens by model, project and skill, plus quota, session and hourly charts (`AnalyticsPane`, backed by `AnalyticsData`) |
| `.settings` | Account, notifications, general and sync server settings |

Claude's usage endpoints are undocumented and may change without notice.

### Login

The app reads Claude Code's own token from the `Claude Code-credentials` Keychain item. It reads through
`/usr/bin/security` (`KeychainReader`), which that item already trusts, so macOS never prompts. Reading it in-process
would prompt again after every rebuild, because a self-signed build has no team ID.

The app never refreshes the token. Once it expires, the notch keeps the last numbers, reports an auth error and retries
every 15 s until Claude Code next runs and writes a new one.

### The notch window

`NotchWindowController` makes a borderless, non-activating `NSPanel` at level `.popUpMenu`, above the menu bar, anchored
to the top of the screen.

- **Pill width:** exactly the gap between the menu bar's two auxiliary areas (`ScreenUtils.notchWidth`), which is the
  cutout itself. Don't add a minimum width or an inset for the rounded corners: either is right on one Mac and wrong on
  the next. Screens without a cutout use `cutoutlessPillWidth`.
- **Panel margin:** the compact panel is wider than the pill by `AgentStatusGlow.outset` on its sides and bottom, so the
  status ring can be drawn outside the black. The margin is always there, so the window doesn't resize when an agent
  starts or stops.
- **At the session limit** the percentage becomes a countdown of at most three characters (`45m`, `2h`, rounded down).
  Anything longer doesn't fit and would stick out past the housing.
- **Only over Claude Code apps:** the bars show when a terminal, an editor or the Claude desktop app is in front
  (`FrontmostAppService`). Otherwise the pill is just the cutout and the status ring. The eye button hides the bars the
  same way. Both meet in `AppState.showsCompactContent`.
- **`FrontmostAppService` uses KVO with `.initial`,** not `didActivateApplicationNotification`, which only fires on a
  change and would leave a wrong first reading in place. It ignores this app itself, because the settings pane takes
  focus.

Hover is a 40 ms timer reading `NSEvent.mouseLocation`, because tracking areas and global event monitors are unreliable
on non-activating panels. The area that counts as hovering depends on the state (`hoverHitRect`):

| State | Region |
| --- | --- |
| compact, notched screen | the cutout itself: top `safeAreaInsets.top` of the panel frame, inset 20 pt per side *from the pill's edges* (i.e. 20 pt + the ring margin from the panel's) |
| compact, no cutout | full panel frame, inset 20 pt per side and 5 pt off the bottom, both measured from the pill |
| expanded | panel frame grown 4 pt on all sides |

You expand by covering the notch, not by touching the strip below it. The strip hangs over other windows' title bars, so
it would open the panel by accident.

### Agent status ring

A ring around the collapsed notch shows the most urgent state across this Mac's Claude Code sessions. It can't see cloud
sessions. Turn it off under Settings → "Agent status glow".

| State | Look |
| --- | --- |
| working | faint cyan ring with a comet running along it: a fifth of the perimeter, solid through the middle, fading at head and tail |
| needs input | amber ring breathing thicker and thinner (and fading out at the bottom of the breath), its inner edge pinned to the fill |
| just completed | flat green ring, no animation |

`agent-status-hook/hook.py` runs on Claude Code's hook events and writes each session's state to
`~/Library/Application Support/ClaudeUsageNotch/agent-status.json`. `AgentStatusService` reads that every 1.5 s and picks
needs input over working over completed. A working or waiting session with no update for 3 minutes counts as idle, so a
killed terminal can't hold its state. `agent-status-hook/transitions.json` lists what each event writes, and both test
suites replay it.

Claude Code has no single "waiting for you" event, so amber has two sources:

- **`Notification`**, by its `notification_type`: `permission_prompt`, `worker_permission_prompt` and
  `agent_needs_input` turn it amber. `idle_prompt` only keeps an existing amber, because it fires on a timer.
- **`Stop`**, when the last message's closing paragraph contains a `?`, or the message contains `[NEEDS-ACTION]`. Only
  the closing paragraph counts: a question mark earlier in a long answer is usually rhetorical.

The ring is animated in Core Animation (`PerimeterAnimation`), so the window server draws it. SwiftUI shapes would rebuild
their paths every frame, which costs a lot of CPU. Two traps in the comet:

- Its fade is built from nested segments that share a midpoint. Equal slices with their own opacity have to overlap, and
  the overlaps show as bands crawling along the ring.
- Keep its length constant along the path. Varying it near corners makes the tail lurch forward and back.

### Sync server

`claude-usage-notch-server/` is a Flask and SQLite service on the Raspberry Pi. It keeps usage history past Claude
Code's own 30 days or so, and aggregates it for the charts. Its README has the API.

- **Sending usage:** `HistorySyncService` posts new records every 10 minutes, 2,000 per request. Its `lastSyncedAt`
  cursor only moves once every batch succeeds. Each run looks back 10 minutes past the cursor, because Claude Code can
  write a line after its timestamp.
- **Several Macs** can share a server. The server stores one row per `request_id`, which the Claude API assigns, so
  retries and overlaps are safe.
- **Sending quota:** `QuotaSyncService` posts each poll's reading. The "% Quota" chart holds each one until the next, and
  shows 0 before the first and after a reset.
- **Charts:** `AnalyticsPane` fetches them when you open analytics mode and caches them for 60 s. With no server there is
  no chart: it never falls back to the local files.

Dollar figures are what the usage would have cost at API list prices, not what you pay. Prices are in the server's
`src/pricing.py`. A model missing from it is named in the panel's footer and counts as $0. "Projected" is the percentage
at reset if the pace so far holds. The grey line is your normal usage: the average for the same hour or weekday over the
last 28 full days, or the average month for All.

## Configuration

Preferences are saved in `UserDefaults` under `claudeusagenotch.*`. macOS owns launch at login.

### Agent status hook

Add this to `~/.claude/settings.json`, with the path to your clone. If you already have hooks for these events, append
to their arrays.

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "python3 /path/to/ClaudeUsageNotch/agent-status-hook/hook.py" }] }],
    "PreToolUse":       [{ "hooks": [{ "type": "command", "command": "python3 /path/to/ClaudeUsageNotch/agent-status-hook/hook.py" }] }],
    "Notification":     [{ "hooks": [{ "type": "command", "command": "python3 /path/to/ClaudeUsageNotch/agent-status-hook/hook.py" }] }],
    "Stop":             [{ "hooks": [{ "type": "command", "command": "python3 /path/to/ClaudeUsageNotch/agent-status-hook/hook.py" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "command": "python3 /path/to/ClaudeUsageNotch/agent-status-hook/hook.py" }] }]
  }
}
```

### Server address

Set it in the settings pane. The default is `http://localhost:5014`, and an empty field turns sync off. The server
listens only on its own machine, so reach the Pi's through `https://claude-usage-notch-server.mnalavadi.org`. That
address is behind Cloudflare Access: store a service token in the login Keychain once per Mac, or every request is
rejected.

```bash
security add-generic-password -U -s com.claudeusagenotch.server-access -a client-id -w '<client id>'
security add-generic-password -U -s com.claudeusagenotch.server-access -a client-secret -w '<client secret>'
```

## Development

`bash scripts/build.sh` compiles with `swiftc` and needs no Xcode. `USE_XCODEBUILD=1` builds with Xcode instead, which
needs `brew install xcodegen`. To work in Xcode, run `xcodegen generate` and open `ClaudeUsageNotch.xcodeproj`. On an
Intel Mac, change the `-target` in `scripts/build.sh` to `x86_64-apple-macosx26.0`.

### Tests

```bash
cd swift-project/ClaudeUsageNotch
xcodegen generate
xcodebuild test -project ClaudeUsageNotch.xcodeproj -scheme ClaudeUsageNotch -destination 'platform=macOS'

python3 -m unittest discover -s agent-status-hook     # from the repo root
bash test-and-lint.sh                                 # from claude-usage-notch-server/
```

The app is its own test host, so three things keep a test run from acting like a real launch:

- `AppDelegate.applicationDidFinishLaunching` returns early under XCTest. Otherwise a second notch, Keychain reads and
  polling would start inside the tests.
- The test target sets `INFOPLIST_KEY_NSPrincipalClass: ""`. Xcode's default creates a second `NSApplication`, which
  crashes before any test runs.
- `UserDefaults.standard` in a test is the real app's preferences, so `NotificationService` takes its store through
  `init(defaults:)`.

### Signing

Without `SIGN_IDENTITY` a build is signed ad-hoc, and macOS treats every rebuild as a different app. A certificate keeps
its identity the same. List yours, then pass one:

```bash
security find-identity -v -p codesigning
SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" bash scripts/build.sh
```

To make a self-signed one that lasts ten years, with no Apple ID:

```bash
cat > cert.cnf <<'EOF'
[ req ]
distinguished_name = dn
x509_extensions    = v3_codesign
prompt             = no
[ dn ]
CN = ClaudeUsageNotch Local Signing
[ v3_codesign ]
basicConstraints   = critical,CA:false
keyUsage           = critical,digitalSignature
extendedKeyUsage   = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes \
  -keyout key.pem -out cert.pem -config cert.cnf

# -macalg/-keypbe/-certpbe: Security.framework cannot verify the MAC OpenSSL 3
# writes by default, and the import fails with "MAC verification failed".
openssl pkcs12 -export -out bundle.p12 -inkey key.pem -in cert.pem \
  -name "ClaudeUsageNotch Local Signing" \
  -macalg sha1 -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -passout pass:transient

security import bundle.p12 -k ~/Library/Keychains/login.keychain-db \
  -P transient -T /usr/bin/codesign -T /usr/bin/security

# Without this the identity imports but stays CSSMERR_TP_NOT_TRUSTED, and
# `find-identity -v` reports 0 valid identities.
security add-trusted-cert -r trustRoot -p codeSign \
  -k ~/Library/Keychains/login.keychain-db cert.pem

rm -f key.pem bundle.p12          # the private key lives in the keychain now
security find-identity -v -p codesigning
```

To check it worked, `codesign -d -r- <app>` should name the certificate and print the same thing after a rebuild.

### Release

From `swift-project/ClaudeUsageNotch`:

```bash
scripts/release.sh 0.6.0 --dry-run              # build the DMG, publish nothing
scripts/release.sh 0.6.0 --notes "Bug fixes"    # publish
```

Publishing bumps the version, commits, pushes the current branch and a tag, creates a GitHub release with
the DMG, and updates the Homebrew cask in `momonala/homebrew-claude-usage-notch`. It needs an authenticated
`gh`. Commit any changes to `Info.plist` first: the dry run restores that file from git.

Releases are ad-hoc signed, so a downloaded copy has to be opened with right-click > Open.
`scripts/sign_and_notarize.sh` signs and notarizes a build instead. It needs a Developer ID certificate in
`DEVELOPER_ID_APP` and a `notarytool` Keychain profile; its header has the setup command.

## Project structure

Everything in the app is under `swift-project/ClaudeUsageNotch/Sources/`. To follow the data, start at
`Services/UsageCoordinator.swift`.

| Path | Purpose |
|------|---------|
| `App/` | Entry point; `AppDelegate` creates the long-lived objects, onboarding window and login item |
| `Core/Domain/` | Data types: usage windows and snapshots, JSONL records, analytics, agent status, incidents |
| `Core/State/` | `AppState` (runtime), `AppSettings` (saved preferences), and the connection and notch-phase state machines |
| `Providers/Claude/` | Fetches plan usage with Claude Code's OAuth token and maps the response |
| `Services/` | Polling, notifications, status-page incidents, frontmost app, agent status, and sync to the server |
| `Platform/` | Keychain reads, notch detection and panel positioning |
| `UI/Notch/` | The window: panel, hover polling, size animation |
| `UI/Compact/` | The collapsed pill and the agent-status ring |
| `UI/Expanded/` | The hovered or pinned panel, one folder per `ExpandedMode` |
| `UI/Onboarding/`, `UI/Shared/` | First-launch window; theme and shared shapes |

Outside the app, `agent-status-hook/` is the Claude Code hook and `claude-usage-notch-server/` the sync server.
