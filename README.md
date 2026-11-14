<div align="center">
<img src="logo.png" width="72" alt="Tend"><br>

# Tend

Menu bar app for tracking work and personal time. Sessions are written to
iCloud Calendar through EventKit.

<img src="docs/screens/01-home.png" width="340" alt="Tend home">
</div>

## Behavior

- The popover opens with today's slots and four choices: **1 WORK**,
  **2 PERSONAL**, **3 STATS**, **4 BREAK**.
- Work: pick an active project by number, type a description, `↩` starts.
  Stopping saves the session. Sleep ends a session at the sleep timestamp.
- Personal: pick a todo by number, `↩` starts. Stopping asks `1 remove` or
  `2 keep` for the todo. No description is recorded.
- Stats: month matrix and year chart replace the home content; `Esc` returns.
- Breaks: timed, with ambient audio (a bell every minute, a lower bell every
  fifth minute).
- Work duration rounds up to the nearest 30 minutes; hourly rates come from the
  project config and are used for the month's billing totals.

## Screens

Click a screenshot to enlarge it.

<table>
  <tr>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/01-home.png" width="230"></summary>
        <img src="docs/screens/01-home.png" width="420"><br><sub>home</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/02-work-picker.png" width="230"></summary>
        <img src="docs/screens/02-work-picker.png" width="420"><br><sub>work — pick a project</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/03-work-selected.png" width="230"></summary>
        <img src="docs/screens/03-work-selected.png" width="420"><br><sub>work — description</sub>
      </details>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/04-personal-list.png" width="230"></summary>
        <img src="docs/screens/04-personal-list.png" width="420"><br><sub>personal todos</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/05-personal-selected.png" width="230"></summary>
        <img src="docs/screens/05-personal-selected.png" width="420"><br><sub>personal — picked</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/06-personal-add.png" width="230"></summary>
        <img src="docs/screens/06-personal-add.png" width="420"><br><sub>personal — add (`n`)</sub>
      </details>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/07-stats-month.png" width="230"></summary>
        <img src="docs/screens/07-stats-month.png" width="420"><br><sub>stats — month</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/08-stats-year.png" width="230"></summary>
        <img src="docs/screens/08-stats-year.png" width="420"><br><sub>stats — year</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/09-todos-editor.png" width="230"></summary>
        <img src="docs/screens/09-todos-editor.png" width="420"><br><sub>todo editor (`e`)</sub>
      </details>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/10-projects.png" width="230"></summary>
        <img src="docs/screens/10-projects.png" width="420"><br><sub>settings (`⌘,`)</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/11-tracking.png" width="230"></summary>
        <img src="docs/screens/11-tracking.png" width="420"><br><sub>tracking</sub>
      </details>
    </td>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/12-break.png" width="230"></summary>
        <img src="docs/screens/12-break.png" width="420"><br><sub>break</sub>
      </details>
    </td>
  </tr>
  <tr>
    <td align="center" valign="top">
      <details>
        <summary><img src="docs/screens/13-finished-prompt.png" width="230"></summary>
        <img src="docs/screens/13-finished-prompt.png" width="420"><br><sub>finished? prompt</sub>
      </details>
    </td>
  </tr>
</table>

## Setup

Requires macOS 13+ and [Xcode Command Line Tools](https://developer.apple.com/xcode/resources/).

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

Calendar access is requested on first launch; if it goes missing, check System
Settings → Privacy & Security → Calendars. `make login-item` and
`make login-item-remove` toggle launch at login; `make release` builds an
optimized universal binary.

## Storage

| Data | Location |
|---|---|
| Work sessions | **Tend** calendar, one event per session |
| Personal time slots | **Tend Personal** calendar, one event per session |
| Breaks | **Tend Breaks** calendar |
| Personal todos | `~/Library/Application Support/Tend/todos.json` |
| Project config and rates | `TEND_CONFIG` event in the **Tend** calendar, one per month |
| Status for external readers | `~/Library/Application Support/Tend/status.txt` and `.json` |

Older versions stored todos as calendar events. On first launch after the change,
Tend copies those events (and the old `TEND_TODOS` JSON event) into `todos.json`
and then deletes the events.

Backups: **settings → Backup** writes CSV to `~/Documents/Tend Backups`.

## Keyboard

| Key | Action |
|---|---|
| `1` / `2` / `3` / `4` | work / personal / stats / break |
| `1–8` | pick a project or todo on the current page |
| `9` / `0` | next / previous page of projects or todos |
| `↩` | start the picked item; end a break |
| `⌘↩` | start; stop and save |
| `Esc` | clear the selection, then go back; leave stats |
| `n` / `e` | new personal todo / edit the todo list |
| `1` / `2` | answer the finished? prompt |
| `m` / `y` | stats: month / year |
| `←` / `→` | stats: previous / next month or year |
| `1–n` | stats: expand that project |
| `⌘,` / `⌘Q` | settings / quit |
| `⌘B` | start or end a break from anywhere |

A new todo can include its slot: `Gym 19:00-20:00`. In sheets: `Tab` moves
between fields, `⌘N` adds a row, `⌘↩` saves, `Esc` cancels.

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

A failed calendar write (stale store, revoked access) keeps the session in a
retry queue; `[! N unsaved]` in the footer shows its size.
