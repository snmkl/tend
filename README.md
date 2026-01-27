# TimeTracker

A lightweight macOS menu bar app that tracks time spent on tasks and logs them to Apple Calendar.

## Features

- **Menu Bar Only**: Lives in your menu bar with no dock icon
- **Simple Tracking**: Enter a task name, click Start, click Stop when done
- **Live Display**: Menu bar shows elapsed time and task name
- **Dedicated Calendar**: All entries go to a separate "Time Tracker" calendar
- **iCloud Sync**: If using iCloud, entries sync across all your devices

## Screenshot

```
Menu Bar (idle):     ⏱
Menu Bar (tracking): ⏱ Writing docs 01:23:45

┌─────────────────────────────┐
│ Start Tracking              │
│ ┌─────────────────────────┐ │
│ │ What are you working on?│ │
│ └─────────────────────────┘ │
│                   [▶ Start] │
├─────────────────────────────┤
│                       Quit  │
└─────────────────────────────┘
```

## Requirements

- macOS 13.0 (Ventura) or later
- Xcode Command Line Tools

## Building (No Xcode Required)

### 1. Install Command Line Tools

```bash
xcode-select --install
```

### 2. Build and Run

```bash
make run
```

### Other Make Targets

```bash
make              # Build debug version
make release      # Build optimized release
make run          # Build and launch
make run-foreground  # Run in terminal (see logs)
make install      # Build release and copy to /Applications
make uninstall    # Remove from /Applications
make clean        # Remove build directory
make check        # Verify prerequisites
make help         # Show all targets
```

## How It Works

1. **Click ⏱** in the menu bar
2. **Type a task name** (e.g., "Writing documentation")
3. **Press Enter or click Start**
4. Work on your task - the menu bar shows: `⏱ Writing doc... 00:45:32`
5. **Click ⏱ again** when done
6. **Click "Stop & Save"**
7. Your time entry appears in the **Time Tracker** calendar

## Calendar Integration

### Dedicated Calendar

TimeTracker automatically creates and uses a calendar named **"Time Tracker"**. This keeps your time entries separate from your personal/work events.

The calendar:
- Is created automatically on first use
- Prefers iCloud (syncs to all devices)
- Falls back to local storage if iCloud unavailable
- Appears in Calendar.app with a blue color

### Viewing Your Entries

Open **Calendar.app** and look for the "Time Tracker" calendar in the sidebar. Each entry shows:
- **Title**: Your task name
- **Time**: Start and end time
- **Notes**: Duration information

### Changing Calendar Name

Edit `Sources/TimeTracker/CalendarManager.swift`:
```swift
private let calendarName = "Time Tracker"  // Change this
```

## Project Structure

```
TimeTracker/
├── Makefile                    # Build system
├── CLAUDE.md                   # Guide for Claude Code
├── README.md                   # This file
├── Sources/
│   └── TimeTracker/
│       ├── main.swift                  # Entry point
│       ├── AppDelegate.swift           # Menu bar management
│       ├── TimeTrackingManager.swift   # Timer logic
│       ├── CalendarManager.swift       # EventKit integration
│       └── PopoverContentView.swift    # SwiftUI UI
└── Resources/
    ├── Info.plist              # App configuration
    └── TimeTracker.entitlements # Calendar permissions
```

## Troubleshooting

### "Calendar access denied"

1. Go to **System Settings** → **Privacy & Security** → **Calendars**
2. Enable **TimeTracker**
3. Restart the app

### Time entries not appearing

1. Open **Calendar.app**
2. Check the sidebar for "Time Tracker" calendar
3. Make sure it's checked/visible
4. Check **View** → **Show All-Day Events** if entries span days

### App not in menu bar

1. Check Activity Monitor for "TimeTracker"
2. Try running directly: `./build/TimeTracker.app/Contents/MacOS/TimeTracker`
3. Check Console.app for errors

### Build errors

```bash
# Check all prerequisites at once
make check

# Or manually:
xcode-select --install      # Install Command Line Tools
sw_vers -productVersion     # Check macOS version (need 13.0+)
swift --version             # Check Swift
```

## Technical Notes

- Uses EventKit for calendar access
- Timer accuracy maintained through Date-based calculation (survives sleep/wake)
- State persisted to UserDefaults for crash recovery
- Universal binary (Intel + Apple Silicon)

## License

MIT License - do whatever you want with it.

## Contributing

Feel free to modify! Some ideas:
- [ ] Keyboard shortcuts for start/stop
- [ ] Recent tasks dropdown
- [ ] Today's total time in menu bar
- [ ] Pomodoro timer mode
- [ ] Export to CSV
