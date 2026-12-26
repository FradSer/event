# event ![Swift](https://img.shields.io/badge/Swift-6.2+-F05138) ![Platforms](https://img.shields.io/badge/platforms-macOS%20%7C%20Linux-lightgrey)

[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE) [![Twitter Follow](https://img.shields.io/twitter/follow/FradSer?style=social)](https://twitter.com/FradSer)

**English** | [简体中文](README.zh-CN.md)

A pure Swift CLI tool for managing Apple Reminders and Calendar. On macOS it reads and writes Apple data directly through EventKit; on Linux it works against a local SQLite store kept in sync with a Cloudflare D1 backend.

## Features

- Create, read, update, and delete reminders
- Full CRUD for calendar events
- Organize reminders into lists
- Add and manage subtasks within reminders
- Tag reminders for organization
- Markdown (default) and JSON output
- Cloud sync across devices with Cloudflare D1 via `event sync`
- Runs on macOS (EventKit) and Linux (local SQLite + sync)

## Requirements

- Swift 6.2 or later
- **macOS** 14.0 or later — reads and writes Apple Reminders and Calendar directly via EventKit
- **Linux** — no EventKit, so `event` works against a local SQLite database at `~/.local/share/event-sync/local.db`. Run `event sync` to populate it from Cloudflare D1, then use the same commands on that data

## Installation

### Homebrew (Recommended)

```bash
# Add tap
brew tap FradSer/brew

# Install
brew install event
```

### Build from Source

```bash
# Clone the repository
git clone https://github.com/FradSer/event.git
cd event

# Linux (for macOS use the signed build below)
swift build -c release
cp .build/release/event /usr/local/bin/
```

### Standalone macOS build

Run `scripts/build-and-sign.sh` from the repository root to build and verify
`.build/standalone/event`. Use this file for local installation. The script
embeds EventKit usage descriptions and signs the executable with the hardened
runtime and identifier `me.frad.event`. It defaults to the host architecture.
Pass `arm64` or `x86_64` to target a specific Mac. Release archives use this
same ad hoc signature, which provides no Developer ID or notarization.
Set `APPLE_SIGNING_IDENTITY` to select a signing identity from Keychain.
Run `scripts/verify-signature.sh .build/standalone/event` to check the installed
metadata without accessing personal data.

macOS still decides which host is responsible for requesting access. A desktop
launcher needs its own usage descriptions and applicable entitlements. Test
access from the intended host. Signing the child cannot grant the host access.
For encrypted sync, configure the same `EVENT_ENCRYPTION_KEY` on each device.

### First Run - Grant Permissions (macOS)

On first run, the tool requests access to Reminders and Calendar. If the system permission dialog doesn't appear, manually grant access:

**Recommended: Use AdvancedReminderEdit Shortcut**
- Download [AdvancedReminderEdit](https://www.icloud.com/shortcuts/b578334075754da9ba6e50b501515808)
- Open Shortcuts and run the shortcut once
- The linked Shortcut can handle URL and parent reminder edits. Its published version may ignore `isFlagged` or skip tags. Verify these fields in Reminders before relying on them. The CLI prints a warning to stderr even when the Shortcut exits successfully.

To repair a local copy of **AdvancedReminderEdit**, find the reminder by the input
`title` and `list` and stop if there is no unique match. Save that result in a
variable. If `isFlagged` is present, use **Edit Reminder** to set Flagged on that
variable for `Yes` and clear it for `No`. If `tags` is present, split its value
on commas and set Tags on the same saved reminder. Leave missing fields
unchanged. Check the result in Reminders because EventKit cannot verify these
fields. The CLI never replaces the installed Shortcut.

Alternatively, enable permissions in System Settings:
- System Settings > Privacy & Security > Reminders > Enable Terminal
- System Settings > Privacy & Security > Calendars > Enable Terminal

When run headless (SSH, launchd agent/daemon) the prompt cannot be displayed, so `event` returns a permission error immediately. If the prompt is pending but unanswerable (some launchd contexts), the request gives up after 15 s and reports `Permission denied: Timed out waiting for ...`. Tune the wait with `EVENT_PERMISSION_TIMEOUT_MS` (must stay below the MCP server's `EVENTKIT_CLI_TIMEOUT_MS` kill timeout of 30 s so the CLI answers with a readable error first).

## Usage

### Reminders

```bash
# List reminders
event reminders list

# Read one reminder by ID (no list scan)
event reminders get --id REMINDER_ID --json

# Create a reminder
event reminders create --title "Buy groceries"

# Create with tags
event reminders create --title "Buy groceries" --tags "shopping,urgent"

# Mark reminder complete
event reminders update --id <REMINDER_ID> --completed

# Alert at the due time and an hour before (needs a timed due date; no alarm is added by default)
event reminders create --title "Call the bank" --due "2026-10-01 09:00:00" --alarm 0 --alarm 60

# Replace, add to, or remove the time alerts (location alarms are kept)
event reminders update --id <REMINDER_ID> --alarm 15
event reminders update --id <REMINDER_ID> --add-alarm 1440
event reminders update --id <REMINDER_ID> --clear-alarms

# Move to another list (macOS). If EventKit refuses the move, AppleScript is used
# instead: macOS asks for Automation access to Reminders, and the ID may change
event reminders update --id <REMINDER_ID> --list "Work"

# Repeat monthly (a repeat rule needs a due date)
event reminders create --title "Pay rent" --due "2026-10-01 09:00:00" --recurrence monthly

# Repeat on the first weekday of each month
event reminders create --title "Bank statements" --due 2026-12-01 --recurrence monthly --recurrence-days mon,tue,wed,thu,fri --recurrence-positions 1

# Repeat every other Monday and Wednesday until year end; remove the rule
event reminders update --id <REMINDER_ID> --recurrence weekly --recurrence-interval 2 --recurrence-days mon,wed --recurrence-end 2026-12-31
event reminders update --id <REMINDER_ID> --clear-recurrence

# Delete a reminder
event reminders delete --id <REMINDER_ID>

# Skip the AdvancedReminderEdit Shortcut and write basic fields directly
# (pass the flag to the subcommand, after `create` or `update`)
event reminders create --title "Buy groceries" --url https://example.com --no-shortcuts
```

`--no-shortcuts` belongs to `reminders create` and `reminders update`. It writes the fields EventKit supports directly and skips the Shortcut, which is what a caller wants when the Shortcut is not installed. All diagnostic notes (missing Shortcut, disabled advanced fields) go to stderr; stdout carries only the JSON or plain-text result.

### Calendar

```bash
# List calendar events
event calendar list

# List events in date range
event calendar list --start "2026-03-01" --end "2026-03-31"

# List every calendar, including calendars with no events
# (macOS: the EventKit catalog; sync backends: names found in a four-year window)
event calendar calendars

# Show one event by ID (constant-time lookup, no date window needed)
event calendar get --id EVENT_ID

# Create an event
event calendar create --title "Meeting" --start "2026-03-10 14:00:00" --end "2026-03-10 15:00:00"

# Create a timed event in an explicit IANA timezone
event calendar create --title "New York meeting" --start "2026-03-10 14:00:00" --end "2026-03-10 15:00:00" --timezone America/New_York

# On macOS, change a timed event's timezone without changing its start or end instant
event calendar update --id EVENT_ID --timezone America/Los_Angeles
```

`--timezone` accepts an IANA timezone identifier and applies only to timed events. On macOS, create and update parse timed input in the supplied timezone; updates without a new date preserve the event's start and end instants. On Linux and through sync backends, the identifier is retained as event metadata.

`event calendar calendars` reports one entry per calendar. On macOS each entry carries `source`, `sourceType`, `allowsContentModifications`, `isImmutable`, and `color`, so two same-named calendars stay apart and a caller can tell a read-only calendar before a write fails. `event calendar get --id` resolves the event through `EKEventStore.event(withIdentifier:)`, the same lookup `update` and `delete` use, so an event that can be updated can always be read back.

Calendar sync payloads include a date-format version so newer clients can distinguish timezone-aware dates from records written by older clients. Legacy records without this marker keep their previous machine-local interpretation until they are reserialized by an authoritative macOS device; the original source machine timezone cannot be recovered from the legacy payload alone. Re-sync older calendar records from that device before relying on their per-event timezone across machines.

### Lists

```bash
# List all reminder lists
event reminders lists list

# Create a list
event reminders lists create --name "Work"
```

### Sync (Cloudflare D1)

`event sync` keeps reminders, calendar events, and lists in sync across devices
through a Cloudflare Worker backed by D1.

**Location privacy.** Upgrade every syncing client. Updated clients encrypt
the reminder’s location trigger, including its coordinates, on the next write
of that record. Existing remote rows and backups are unchanged by installation.
Older clients may still upload a plaintext copy of the trigger. Titles, list
names and dates remain visible to the server.

#### 1. Deploy the Worker (one-time)

The Worker source is a snapshot of the canonical
[apple-sync-kit/worker](https://github.com/FradSer/apple-sync-kit/tree/main/worker),
pre-configured for event (`ENTITIES="reminders,calendar_events,reminder_lists"`).

```bash
cd skills/apple-events/references/worker
pnpm install
pnpm exec wrangler login
pnpm exec wrangler d1 create event-sync   # copy the database_id into wrangler.toml
pnpm run db:migrate:remote                # create the D1 tables
openssl rand -hex 32 | pnpm exec wrangler secret put API_TOKEN   # auto-generate and set a strong shared token
pnpm run deploy                           # prints https://<worker>.workers.dev
```

> **Upgrading an existing deployment:** the pull cursor is keyed on a monotonic
> `seq` column added by migration `0002_events_seq_cursor`. Re-run
> `pnpm run db:migrate:remote` and then `pnpm run deploy` after pulling these
> changes. Devices stored with an older timestamp cursor self-heal on their next
> pull (they restart from the beginning once and re-converge), so no client
> action is needed.

#### 2. Configure each device

Set two environment variables — add them to `~/.zshrc` (or `~/.bashrc`) so they
persist across shells:

```bash
export EVENT_SYNC_API_URL=https://<your-worker>.workers.dev
export EVENT_SYNC_API_TOKEN=<the API_TOKEN from step 1>
# EVENT_SYNC_DEVICE_ID is optional; defaults to the machine hostname

event sync status   # verify the configuration
```

Environment variables take precedence. If they are unset, `event` falls back to
a config file written by `event sync config --api-url <URL> --api-token <TOKEN>`
(`--device-id` is optional and defaults to the machine hostname).

> **Note:** the config file at `~/.config/event-sync/config.json` stores the API
> token in plain text (mode `0600`, owner-only). Do not commit it to version
> control or copy it to shared storage.

#### 3. Sync

```bash
event sync   # full bidirectional sync: pull, then push
```

Run it on each device. The device id (hostname by default) keeps devices
distinct, and a device never pulls back its own writes. On Linux this is the
first step on a fresh machine — it fills the local SQLite store before the other
`event` commands have anything to show.

Advanced one-directional / selective sync:

```bash
event sync push --type all      # push only
event sync pull --type calendar # pull only, one entity type
```

> **Note:** Calendar sync covers events from one year in the past to two years
> ahead; events outside this window are not synced. Conflicts resolve by
> last-write-wins: a pull never overwrites a local copy that was modified more
> recently than the server's version, and that copy is pushed on the next sync.
> All entity cursors, ID mappings, and snapshots are checkpointed atomically in
> `~/.config/event-sync/sync-state.json`.

For more commands, run `event --help`.

## Agent Skill

The [`apple-events`](skills/apple-events/) skill lets AI agents manage your Apple Reminders and Calendar through `event`.

1. Ensure `event` CLI is installed and in your system PATH.
2. Install the skill:
   ```bash
   npx skills add https://github.com/FradSer/event --skill apple-events
   ```

## Related Projects

- [apple-sync-kit](https://github.com/FradSer/apple-sync-kit) — shared sync
  library and canonical D1 Worker (`worker/`) that powers `event sync`
- [note](https://github.com/FradSer/note) — companion CLI for Apple Notes;
  same architecture, separate backend

## License

MIT License

## Author

Frad Lee - [frad.me](https://frad.me)
