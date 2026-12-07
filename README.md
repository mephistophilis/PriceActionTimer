# PriceActionTimer

A lightweight macOS menu bar bar-close timer designed for price action trading (1m, 3m, 5m, 15m, or custom cycles).

## Features

- **US 23-hour & Overnight Schedules**: Supports cross-midnight trading windows (where close time is on the next calendar day), with one-click presets for:
  - **US Futures 23h (CME)**: Sun–Thu `18:00 – 17:00 +1d ET` (daily break `17:00–18:00 ET`, weekend closed Fri `17:00` – Sun `18:00 ET`)
  - **US Equities 23h**: Sun–Thu `21:00 – 20:00 +1d ET` (daily break `20:00–21:00 ET`, weekend closed Fri `20:00` – Sun `21:00 ET`)
  - **US Regular (RTH)**: Mon–Fri `09:30 – 16:00 ET`
- **DST-Aware Wall-Clock Scheduling**: Automatically adjusts across US Daylight Saving Time transitions and wakes precisely at second boundaries, warning thresholds, and session open times.
- **Menu Bar Countdown & Quick Controls**:
  - Live progress circle icon in the menu bar (blue → orange warning → red final 5 seconds)
  - Popover with exact digital countdown (or time until next market open), one-click timer switching, mute toggle, and **Pause Session** (silences through the end of the current/next session for holidays or early finishes)
- **Click-Through Floating Countdown**: Appears during the warning period on your chosen monitor (Main display, Screen with cursor, or any specific connected display) and corner.
- **Instant Alert Sounds & Launch at Login**: Zero-latency system sound alerts with customizable initial/final-5s sounds and optional Launch at Login (`SMAppService`).

## Build, Test & Install

Requirements: macOS 14.0+ and Xcode.

```bash
# Run unit tests
xcodebuild -project PriceActionTimer.xcodeproj -scheme PriceActionTimer -destination 'platform=macOS,arch=arm64' test

# Test, build Release, install to /Applications/PriceActionTimer.app, and launch
./scripts/build_and_install.sh
```
