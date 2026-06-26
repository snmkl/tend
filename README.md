<img src="logo.png" alt="Tend" width="64">

# Tend

<img src="demo.png" align="right" width="290" alt="Tend screenshot">

Menu bar app for tracking billable time. Entries go straight into iCloud Calendar. No accounts, no subscriptions.

## What it does

- Start a timer for a project with one click
- Stops save automatically
- Weekly breakdown by client with billing totals
- Hourly rates per project
- Rounds up to the nearest 30 minutes

<br clear="right">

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
