# Tend

macOS menu bar app for tracking billable time. Entries save to a dedicated Apple Calendar. No dock icon, no accounts, no cloud service.

## Requirements

- macOS 13.0+
- Xcode Command Line Tools (`xcode-select --install`)

## Build

```bash
make run       # build and launch
make install   # build release → /Applications
make help      # all targets
```

## Usage

1. Click the menu bar icon
2. Pick a project (tab to autocomplete), enter a description
3. Start — the menu bar shows the running timer
4. Stop & Save — entry written to the **Tend** calendar in Calendar.app

## Features

- **Project autocomplete** — history of 20 recent projects, fuzzy-matched, tab to select
- **30-min billing rounding** — each entry rounds up independently; weekly view shows both rounded and actual
- **Monthly summary** — week-by-week breakdown with per-project totals and entry drill-down
- **Hourly rates** — set per-project rates via [settings]; billing totals appear alongside time
- **CSV backup** — export all entries from [settings]
- **Calendar-native** — entries live in a "Tend" calendar, visible and editable in Calendar.app

## Calendar

Creates a calendar named **Tend** on first run. Prefers iCloud (syncs across devices), falls back to local. Each event stores project, description, and duration in its notes for reliable re-parsing.

If calendar access is denied: System Settings → Privacy & Security → Calendars → enable Tend.

## Structure

```
Sources/TimeTracker/
  main.swift                # entry point
  AppDelegate.swift         # menu bar, popover, wires managers
  TimeTrackingManager.swift # timer state
  CalendarManager.swift     # EventKit: save, parse, query, summarise
  Models.swift              # TimeEntry, ProjectSummary, ProjectHistoryManager
  PopoverContentView.swift  # root UI
  ProjectInputView.swift    # project + description fields
  WeeklySummaryView.swift   # monthly/weekly breakdown
  ProjectManagerView.swift  # settings sheet: projects, rates, backup
```
