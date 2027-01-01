# ClaudeUsageNotch

A native macOS app that displays Claude Code usage (session + weekly quota) live in the hardware notch.

The notch panel works like iOS Dynamic Island: the top portion sits inside the physical camera housing (black on black), and only the visible extension below is rendered. Hover to expand; click to pin open.

---

## Build

Clone with `--recurse-submodules`; the sync server is a git submodule.

```bash
./build.sh
```

Run from the repo root, this kills any running instance, builds the app and relaunches it. `build.sh` is
gitignored because each Mac names its own signing certificate in it. On a new Mac, use the modes below, or
write one that passes `SIGN_IDENTITY` to `swift-project/ClaudeUsageNotch/scripts/build.sh`.

Without `SIGN_IDENTITY` the build is signed ad-hoc. That signature is derived from the binary, so macOS
treats every rebuild as a different app. A certificate keeps the app's identity the same across rebuilds.
It doesn't stop Keychain prompts on its own, which is why the app reads the Keychain through
`/usr/bin/security` (see [Auth](#auth)).

**Giving a new machine a stable identity** (no Xcode, no Apple ID, no yearly expiry).
Either use Keychain Access → Certificate Assistant → Create a Certificate… (Self Signed
Root, Code Signing, override the defaults to extend the 365-day validity), or from the
shell:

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

Confirm a build is stable with `codesign -d -r- <app>`: the designated requirement should name the
certificate and be identical across two rebuilds.

**Mode A — no Xcode required (default)**

```bash
cd swift-project/ClaudeUsageNotch
bash scripts/build.sh
open build/ClaudeUsageNotch.app
```

Compiles with `swiftc` directly and signs ad-hoc.

To sign with a specific certificate (an Apple Development
cert, or the self-signed one above):

```bash
# list available certs
security find-identity -v -p codesigning

SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" bash scripts/build.sh
```

**Mode B — xcodebuild**

```bash
brew install xcodegen
cd swift-project/ClaudeUsageNotch
USE_XCODEBUILD=1 bash scripts/build.sh
open build/ClaudeUsageNotch.app
```

Generates an Xcode project via XcodeGen, then builds with `xcodebuild`. `SIGN_IDENTITY` works here too.

**Intel Mac:** change `-target arm64-apple-macosx26.0` to `-target x86_64-apple-macosx26.0` in `scripts/build.sh`.

**Xcode development:**

```bash
brew install xcodegen
cd swift-project/ClaudeUsageNotch
xcodegen generate
open ClaudeUsageNotch.xcodeproj
```

## Release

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

---

## Tests

**Swift** — an XcodeGen unit-test target, so it runs through `xcodebuild`
(there is no SPM package):

```bash
cd swift-project/ClaudeUsageNotch
xcodegen generate
xcodebuild test -project ClaudeUsageNotch.xcodeproj -scheme ClaudeUsageNotch -destination 'platform=macOS'
```

Two things make this work that are easy to undo by accident:

- `AppDelegate.applicationDidFinishLaunching` returns early when
  `NSClassFromString("XCTestCase") != nil`. The app bundle is its own test host,
  so a normal launch would start a second notch panel, Keychain reads and
  network polling inside the test process.
- The test target sets `INFOPLIST_KEY_NSPrincipalClass: ""`. Xcode's generated
  Info.plist otherwise defaults it to `NSApplication`, XCTestDriver instantiates
  a *second* one, and AppKit traps before any test runs.

Because the host is the app bundle, `UserDefaults.standard` inside a test is the
live app's own preferences. `NotificationService` takes its store by injection
(`init(defaults:)`) so its tests run against a throwaway suite instead of
clobbering real high-water marks.

**Hook** — stdlib only, run under bare `python3`, matching how Claude Code
invokes it:

```bash
python3 -m unittest discover -s agent-status-hook
```

**Server** — from `claude-usage-notch-server/`, `bash test-and-lint.sh`
(pytest + ruff format + ruff check).

---

## Requirements

- macOS 26.0+ (arm64; Intel works with target swap above) — `scripts/build.sh`
  passes `-target arm64-apple-macosx26.0`, and `project.yml` matches it
- MacBook with a hardware notch
- Xcode CLI tools (`xcode-select --install`)
- Full Xcode + `brew install xcodegen` for Mode B only

---

## Architecture

Everything is under `swift-project/ClaudeUsageNotch/Sources/`. To trace data, start at
`Services/UsageCoordinator.swift`, which connects the services to `AppState`.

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

---

## Data flow

```
ClaudeOAuthCredential (Claude Code login)
    │
    ▼
UsageService (poll loop + backoff)
    │
    ├─ snapshotPublisher ──► UsageCoordinator ──► AppState.snapshot
    │                                         ├──► NotificationService.evaluate(...)
    │                                         └──► QuotaSyncService.push ──POST──► sync server (when apiBaseURL set)
    │
    └─ errorPublisher ────► UsageCoordinator ──► AppState.connection
                                                       │
    IncidentMonitor ────────────────────────────────► AppState.incident
                                                       │
                                                       ▼
                                              SwiftUI views (CompactView, ExpandedPanelView, …)

~/.claude/projects/**/*.jsonl
    │
    └─ LocalHistoryReader ──► HistorySyncService (timer) ──POST──► sync server   (when apiBaseURL set)

AnalyticsPane (analytics mode only; not part of the poll loop)
    └─ SyncServer.fetchAnalytics ──GET──► sync server   (pre-aggregated; requires apiBaseURL)
```

`AppState` is the primary `ObservableObject` for runtime data. `AppSettings` holds persisted preferences separately so settings changes don't re-trigger usage observers.

The analytics chart does not poll — on switching to analytics mode it fetches pre-aggregated analytics from the sync server (see [Sync server](#sync-server-optional)), with a 60-second in-memory cache to avoid re-fetching on hover-away/return.

---

## Expanded panel modes

`ExpandedMode` (defined in `AppState.swift`) controls what the expanded panel shows:

| Mode | Content |
|------|---------|
| `.usage` | One card per quota window, with its reset countdown |
| `.analytics` | API value and tokens by model, project and skill, plus quota, session and hourly charts (`AnalyticsPane`, backed by `AnalyticsData`) |
| `.settings` | Account, notifications, general and sync server settings |

Mode buttons live in `HeaderRow`.

---

## How the notch window works

`NotchWindowController` creates a borderless, non-activating `NSPanel` at window level `.popUpMenu` (101 — above the macOS menu bar compositor). The panel anchors at `screen.frame.maxY`. Its height is `safeAreaInsets.top` (the hardware notch height — 32 pt on a 14" M5, but read it per-screen, it varies by model) plus the visible content height.

**Compact width.** The pill is exactly as wide as the physical cutout, in every
state. `ScreenUtils.notchWidth` is the gap between the menu bar's two auxiliary
areas (`screen.frame.width - auxiliaryTopLeftArea.width -
auxiliaryTopRightArea.width`), taken raw — macOS documents those areas as
abutting the camera housing, so the gap *is* the cutout.

Don't add a minimum width or a fixed inset for the cutout's rounded corners: either one is right on one Mac
and wrong on the next. A 14" MBP reports a 185 pt gap, with 665 pt left and 662 pt right of a physically
centred cutout, so about 3 pt is the accuracy limit. Screens with no cutout use `cutoutlessPillWidth` (176 pt).

**Panel vs. pill.** The compact *panel* is wider than the pill: it carries
`AgentStatusGlow.outset` points of transparent margin on its sides and bottom,
and the pill sits centred inside it. That margin exists so the agent-status ring
can be drawn *outside* the black: a stroke centred on the edge would cover the
outermost points of the cutout. Each stroke is pushed `lineWidth / 2` outward, so its inner edge lands
flush on the fill and its full weight adds to the silhouette. The margin is
reserved whether or not the ring is showing, so the window doesn't resize every
time an agent starts or stops working.

**At the session limit** the pill swaps the `%` readout for a reset countdown —
in the same label slot, so the silhouette doesn't move.
`UsageWindow.timeToReset(.compact)` keeps it to three characters (`45m`, `2h`,
`1d`, floored: `2h` means at least two hours) so it fits the 25 pt slot. The
roomier `.short` width (`2h 58m` — 33 pt of text at 9 pt bold) would not, and
widening the panel to fit it sticks the pill out past the black housing.

**What the pill shows depends on which app you're in.** `FrontmostAppService`
watches `NSWorkspace.frontmostApplication` and publishes whether it's an app a
Claude Code session runs in — a terminal, an editor with one embedded, or the
Claude desktop app, matched by bundle-ID prefix so build variants (VS Code
Insiders, Cursor's per-build ToDesktop identifiers) come along for free.

| Frontmost | Compact panel |
| --- | --- |
| a Claude Code host | the full strip: bars, percentages, reset countdown |
| anything else | the cutout alone — black invisible behind the housing, nothing but the status ring |

The eye button in the expanded header (`isNotchUIHidden`) drops the readout
the same way, so hiding the notch by hand behaves exactly like being away from
your terminal — status ring and hover intact. Both inputs meet in
`AppState.showsCompactContent`, which is also what sizes the compact panel.

Hover expands the full panel from either state; this only governs what the
*collapsed* pill draws. Two details matter. The service ignores activations of
this app itself, since the settings pane takes key focus and that isn't the
user leaving their terminal. And it observes the property by KVO with
`.initial` rather than listening for `didActivateApplicationNotification`: that
notification only fires on a change, so a first reading taken during launch —
while `open` is briefly activating things — would stick until the user next
switched apps, leaving the pill collapsed with the terminal plainly in front.

**Hover detection** uses a 40 ms `Timer` polling `NSEvent.mouseLocation` — `NSTrackingArea` and global event monitors are unreliable on non-activating panels.

The hit region is asymmetric by state (`NotchWindowController.hoverHitRect`):

| State | Region |
| --- | --- |
| compact, notched screen | the cutout itself: top `safeAreaInsets.top` of the panel frame, inset 20 pt per side *from the pill's edges* (i.e. 20 pt + the ring margin from the panel's) |
| compact, no cutout | full panel frame, inset 20 pt per side and 5 pt off the bottom, both measured from the pill |
| expanded | panel frame grown 4 pt on all sides |

Compact is tight on purpose: **you expand by covering the notch, not by
touching the strip.** The strip carrying the bars hangs below the menu bar over
ordinary window content, so as a hover target it would expand the panel whenever
the pointer travelled up to a window's title bar. Screens with no cutout have nothing to
aim at, so they fall back to the strip.

The two regions can't oscillate: collapsing requires leaving the whole expanded
frame, which is far larger than the cutout band inside it.

Expanded stays forgiving — the pointer is already inside the card and a hairline
miss along its edge would collapse it mid-interaction.

---

## Auth

The app uses Claude Code's own login, so signing in means running `claude` once. It reads the
token from the `Claude Code-credentials` Keychain item.

Keychain reads go through `/usr/bin/security` (`KeychainReader`). The items allow Apple's
tools, so this never prompts. Reading them in-process would: a self-signed build has no team
id, so "Always Allow" only lasts until the next rebuild.

The app never refreshes the token. Once it expires the notch keeps the last numbers and
reports an auth error until Claude Code next runs and writes a new one. It retries every 15 s meanwhile.

---

## State persistence

`AppSettings` persists every preference to `UserDefaults` under `claudeusagenotch.*`, except launch at login, which macOS owns.

`HistorySyncService` persists its `lastSyncedAt` cursor under the same prefix.

`AppState` persists `isNotchUIHidden`. Snapshots are not persisted — the app fetches fresh on launch.

---

## Agent status pulse (optional)

A thin animated stroke around the notch perimeter, visible only in the compact,
unhovered state (`NotchPhase` not expanded), reflecting the most-actionable state
across your local Claude Code CLI sessions: amber pulse = a session needs your
input, cyan pulse = a session is working, steady green = a session finished
within the last 30 s (suppressed while any other session is working or waiting,
so it can never mask one that needs you). It disappears the instant you hover,
and stays off entirely when no session is active. Toggle it off in Settings ("Agent status glow") without
affecting the rest of the app.

This only sees **local** CLI sessions on this Mac — there's no visibility into
remote/cloud-hosted sessions.

**Drawing.** The stroke wraps the pill from *outside* — see "Panel vs. pill"
above — so it adds to the silhouette rather than covering the outermost points
of black. Three looks, one weight (`ringLineWidth`, except the amber's breath):

| State | Look |
| --- | --- |
| working | faint cyan ring with a comet running along it: a fifth of the perimeter, solid through the middle, fading at head and tail |
| needs input | amber ring breathing thicker and thinner (and fading out at the bottom of the breath), its inner edge pinned to the fill |
| just completed | flat green ring, no animation |

`PerimeterAnimation` runs the comet and the breath in Core Animation, so the window
server draws them. SwiftUI shapes would rebuild their paths in the app on every display
frame, which costs a lot of CPU while a session is working.

Two things are less obvious than they look. The comet's fade is built from
nested segments sharing a midpoint rather than from equal slices with
per-slice opacity: slices have to overlap or a seam shows, the overlap
composites to a third alpha, and those bands crawl along the ring as it
travels. And its length is constant along the whole perimeter — the
compress-through-the-turns, stretch-on-the-straights look comes free from
foreshortening, since the same length of path spans far less visual width once
it wraps a corner. Don't vary the length near corners: the head moves at constant
speed, so the tail would lurch forward and fall back twice a lap.

**Mechanism.** `agent-status-hook/hook.py` (stdlib-only Python) is invoked by
Claude Code hooks and read-modify-writes a small JSON file at
`~/Library/Application Support/ClaudeUsageNotch/agent-status.json`, keyed by
`session_id`. `AgentStatusService` polls that file (~1.5 s), treats
`working` and `needsInput` entries older than 3 minutes as idle (a session that never sent `Stop`/`SessionEnd` — e.g. a
killed terminal — so it can't hold its status forever), and
aggregates the rest with `needsInput` > `working` > `completed` > `idle` priority
so a session waiting on you is never hidden behind one that's merely working.
The app decodes only `idle`, `working` and `needsInput`, so the hook writes a
finished turn as `idle` with event `Stop` and the app reads that entry as
`completed` for 30 s. `agent-status-hook/transitions.json` pins each hook
event to its status and written entry, and both test suites replay it.

**What fires amber.** Two independent paths, because Claude Code has no single
"waiting on the user" event:

1. `Notification` — classified by the payload's `notification_type`, not by
   scraping the message text. `permission_prompt`, `worker_permission_prompt`
   and `agent_needs_input` mean something is blocked on you. `idle_prompt` (the
   60 s "Claude is waiting for your input" nudge) does not: it fires on a timer
   regardless of whether anything is pending, so it only ever preserves an
   existing amber, never creates one.
2. `Stop` — a turn that just ends on a question ("Want me to also update the
   README?") produces no `Notification` at all, yet the session is every bit as
   blocked. The `Stop` handler reads the payload's last assistant message and
   fires amber when its **closing paragraph contains a `?`**, or when the message
   carries the literal marker `[NEEDS-ACTION]`.

Only the closing paragraph is tested. A question mark earlier in a long answer is
usually rhetorical or quoted, and matching it would leave the notch amber after
nearly every turn. The `[NEEDS-ACTION]` marker is honoured but optional — it
depends on a global CLAUDE.md instruction that isn't installed on every machine,
which is exactly why the closing-question heuristic exists.

To enable it, add this to `~/.claude/settings.json` (adjust the path to where
you cloned this repo):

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

If you already have hooks configured for these events, append to the existing
arrays rather than replacing them.

---

## Sync server (optional)

`claude-usage-notch-server/` is a companion Flask + SQLite service, run on a Raspberry Pi. It
stores `UsageRecord`s parsed from the local JSONL history, so analytics outlive Claude Code's
~30-day retention, and aggregates them for the charts. Its README covers the API.

The address in the settings pane defaults to `http://localhost:5014`. Point it at your server
(e.g. `http://raspberrypi.local:5014`), or clear it to turn sync off.

When the server sits behind Cloudflare Access (`https://claude-usage-notch-server.mnalavadi.org`),
store an Access service token in the login Keychain once per Mac. `SyncServer` sends it
on every sync request; without both items, requests go out without the headers and Access
rejects them.

```bash
security add-generic-password -U -s com.claudeusagenotch.server-access -a client-id -w '<client id>'
security add-generic-password -U -s com.claudeusagenotch.server-access -a client-secret -w '<client secret>'
```

- **Producer** — `HistorySyncService` POSTs new records on a timer (`syncIntervalSeconds`,
  default 10 min), 2,000 per request. A `lastSyncedAt` cursor (in `UserDefaults`) only advances
  once every batch succeeds, so failed pushes retry next tick; the server dedupes by `request_id`,
  making retries safe. Each sync looks back 10 minutes past the cursor, because Claude Code can
  write a line after its timestamp, and skips transcripts not modified since then.
- **Consumer** — `AnalyticsPane` fetches pre-aggregated analytics from
  `GET /api/analytics` via `SyncServer.fetchAnalytics` (8 s timeout). There is
  **no** local fallback: with no `apiBaseURL`, or an unreachable Pi, the chart shows
  nothing/an error rather than re-parsing local JSONL.

`UsageRecord` is `Encodable` against the server's snake_case schema; local JSONL parsing
stays manual in `LocalHistoryReader` because the on-disk keys differ from the API's.

Multiple laptops can point at the same server with no extra setup: `request_id` is
assigned by the Claude API (not generated locally), so each device's local history
merges into one row per request regardless of which machine sent it.

### Quota snapshots — real history for the % Quota chart

On every successful poll, `QuotaSyncService` POSTs the live utilization of each window to
`quota_snapshots`. The "% Quota" toggle plots these as a step function: each reading holds until the
next one. It shows 0 before the first reading and after the window resets.

### API value, not spend

Dollar figures are what the usage would have cost at Anthropic's API list prices. A Claude plan
charges a flat price, so they measure how much you get from it, not what you pay. The prices live in
the server's `src/pricing.py`; a model missing from it is named in the panel's footer and counts as $0.
"Projected" in the weekly header is the percentage at reset if the pace so far holds.

The faint grey line behind each chart is your normal usage: the average for the same hour or weekday
over the last 28 full days (for All, the average month, without the first and current ones). Usage credits don't have one.

---

## Note

Claude's usage endpoints are undocumented and may break on API changes.

---

## License

MIT, see `swift-project/ClaudeUsageNotch/LICENSE`.
