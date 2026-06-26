<div align="center">
<img src="logo.png" width="72" alt="Tend"><br>

# Tend

Menu bar app for tracking billable time. Entries go straight into iCloud Calendar. No accounts, no subscriptions.

<img src="demo.png" width="340" alt="Tend screenshot">
</div>

## What it does

- Start a timer for a project with one click
- Stops save automatically
- Weekly breakdown by client with billing totals
- Hourly rates per project
- Rounds up to the nearest 30 minutes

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

Time entries are stored in a calendar called **Tend** inside iCloud Calendar.
