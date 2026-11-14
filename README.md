<div align="center">
<img src="logo.png" width="72" alt="Tend"><br>

# Tend
</div>

Menu bar app for tracking work and personal time. Sessions are written to iCloud
Calendar through EventKit.

## Build and install

Requires macOS 13+ and Xcode Command Line Tools.

```bash
make             # build build/Tend.app (universal, ad-hoc signed)
make run         # build, then launch it
make run-demo    # launch with synthetic data; no calendar access
make install     # optimized build, copy to /Applications
make uninstall   # remove /Applications/Tend.app
```

`make install` refuses to run while Tend is open. macOS ties the Calendar grant to
the binary's ad-hoc signature, so replacing a running copy's binary revokes access
until it is relaunched:

```bash
pkill -f "Tend.app/Contents/MacOS/Tend"   # or quit from the popover
make install
```

Calendar access is requested on first launch. If it goes missing, check System
Settings → Privacy & Security → Calendars. `make login-item` and
`make login-item-remove` toggle launch at login; `make release` builds an optimized
universal binary.

## Behavior

- The popover opens with today's slots and four choices: 1 WORK, 2 PERSONAL,
  3 STATS, 4 BREAK.
- Work: pick an active project by number, type a description, Return starts.
  Stopping saves the session; closing the lid ends it at the sleep timestamp.
- Personal: pick a todo by number, Return starts. Stopping asks 1 remove or
  2 keep for the todo. No description is recorded.
- Stats: the month matrix and year chart replace the home content; Esc returns.
- Breaks: timed, with ambient audio — a bell every minute, a lower bell every
  fifth minute.
- Work duration rounds up to the nearest 30 minutes; hourly rates come from the
  project config and feed the month's billing totals.

## Storage

- Work sessions — **Tend** calendar, one event per session
- Personal time slots — **Tend Personal** calendar, one event per session
- Breaks — **Tend Breaks** calendar
- Personal todos — `~/Library/Application Support/Tend/todos.json`
- Project config and rates — `TEND_CONFIG` event in **Tend**, one per month
- Status for external readers — `~/Library/Application Support/Tend/status.txt`
  and `.json`

Older versions stored todos as calendar events. On first launch after the change,
Tend copies those events (and the old `TEND_TODOS` JSON event) into `todos.json`
and then deletes the events.

Backups: settings → Backup writes CSV to `~/Documents/Tend Backups`.

## Keys

- `1` `2` `3` `4` — work, personal, stats, break
- `1`–`8` — pick a project or todo on the current page
- `9` / `0` — next / previous page
- `Return` — start the picked item; end a break
- `⌘Return` — start; stop and save
- `Esc` — clear the selection, then go back; leave stats
- `n` / `e` — new personal todo / edit the todo list
- `1` / `2` — answer the finished? prompt
- `m` / `y` — stats: month / year
- `←` / `→` — stats: previous / next month or year
- `1`–`n` — stats: expand that project
- `⌘,` / `⌘Q` — settings / quit
- `⌘B` — start or end a break from anywhere

A new todo can include its slot: `Gym 19:00-20:00`. In the editors: Tab moves
between fields, `⌘N` adds a row, `⌘Return` saves, `Esc` goes back.

## Status line

`status.txt` is rewritten once a second while a session runs:

```
acme 00:42 · 3h25 today · 34h00 W45
```

`status.json` holds the same numbers (`sessionStarted`, `todayWork`,
`weekRoundedSeconds`, `pendingEntries`, …).

```tmux
set -g status-interval 1
set -g status-right '#(cat "$HOME/Library/Application Support/Tend/status.txt") %H:%M'
```

A failed calendar write (stale store, revoked access) keeps the session in a retry
queue; `[! N unsaved]` in the footer shows its size.

## Screens

<details><summary>home</summary><img src="docs/screens/01-home.png" width="420"></details>
<details><summary>work — pick a project</summary><img src="docs/screens/02-work-picker.png" width="420"></details>
<details><summary>work — description</summary><img src="docs/screens/03-work-selected.png" width="420"></details>
<details><summary>personal todos</summary><img src="docs/screens/04-personal-list.png" width="420"></details>
<details><summary>personal — picked</summary><img src="docs/screens/05-personal-selected.png" width="420"></details>
<details><summary>personal — add a todo</summary><img src="docs/screens/06-personal-add.png" width="420"></details>
<details><summary>stats — month</summary><img src="docs/screens/07-stats-month.png" width="420"></details>
<details><summary>stats — year</summary><img src="docs/screens/08-stats-year.png" width="420"></details>
<details><summary>todo editor</summary><img src="docs/screens/09-todos-editor.png" width="420"></details>
<details><summary>settings</summary><img src="docs/screens/10-projects.png" width="420"></details>
<details><summary>tracking</summary><img src="docs/screens/11-tracking.png" width="420"></details>
<details><summary>break</summary><img src="docs/screens/12-break.png" width="420"></details>
<details><summary>finished? prompt</summary><img src="docs/screens/13-finished-prompt.png" width="420"></details>
