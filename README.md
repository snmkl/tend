<div align="center">
<img src="logo.png" width="72" alt="Tend"><br>

# Tend

Menu bar app for tracking billable time. Entries go straight into iCloud Calendar. No accounts, no subscriptions.

<img src="demo.png" width="340" alt="Tend screenshot">
</div>

## What it does

- Start a timer for a project with one click
- Stops save automatically
- Closing the laptop ends the session and logs it at the moment of sleep
- Weekly breakdown by client with billing totals
- Hourly rates per project
- Rounds up to the nearest 30 minutes
- Breaks: a timed break with faint ambient audio — a bell every minute, a lower
  bell every fifth minute — saved to its own **Tend Breaks** calendar

## Setup

Requires macOS 13+ and [Xcode Command Line Tools](https://developer.apple.com/xcode/resources/).

```bash
make install
```

Open Tend from Applications. It appears in the menu bar with no dock icon.

## How to use

1. Click the drop icon in the menu bar, or press **⌘⌥T** from anywhere
2. Type a project name and what you're working on
3. Hit **Start**
4. Press **⌘⌥T** again (or open the menu) and hit **Stop & Save**
5. For a break, hit **[break]** in the menu or press **⌘⌥B** — any running work
   session is saved first. Hit **END BREAK** (or **⌘⌥B** again) when you're done.

Time entries are stored in a calendar called **Tend** inside iCloud Calendar.
Breaks go to **Tend Breaks**, so they never appear in billing totals.

## Status line

Tend keeps `~/Library/Application Support/Tend/status.txt` current — the
formatted line, rewritten once a second only while a session is running:

```
acme 00:42 · 3h25 today · 34h00 W45
```

and `status.json` alongside it with the raw numbers (`sessionStarted`,
`todayWork`, `weekRoundedSeconds`, `pendingEntries`, …). No helper script, no IPC;
reading the line is one `cat`:

```tmux
set -g status-interval 1
set -g status-right '#(cat "$HOME/Library/Application Support/Tend/status.txt") %H:%M'
```
