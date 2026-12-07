# PriceActionTimer

A lightweight macOS menu bar bar-close timer designed for price action trading (1m, 3m, 5m, 15m, or custom cycles).

## Features

- **US 23-hour & Overnight Schedules**: Supports cross-midnight trading windows (where close time is on the next calendar day), with one-click presets for:
  - **US Futures 23h (CME)**: Sun–Thu `18:00 – 17:00 +1d ET` (daily break `17:00–18:00 ET`, weekend closed Fri `17:00` – Sun `18:00 ET`)
  - **US Equities 23h**: Sun–Thu `21:00 – 20:00 +1d ET` (daily break `20:00–21:00 ET`, weekend closed Fri `20:00` – Sun `21:00 ET`)
  - **US Regular (RTH)**: Mon–Fri `09:30 – 16:00 ET`
- **DST-Aware Wall-Clock Scheduling & US Holidays**: Automatically adjusts across US Daylight Saving Time transitions, prevents macOS App Nap timer throttling during active sessions (releasing it when closed/paused), and optionally skips NYSE/Nasdaq full-day market holidays.
- **Menu Bar Countdown & Quick Controls**:
  - Live progress circle icon in the menu bar (blue → orange warning → red final 5 seconds), with visual indicators when **Paused** or **Muted**
  - Popover with exact digital countdown (or live-updating time until next market open), one-click timer switching, mute toggle, and **Pause** menu (`30m`, `1h`, or `Current session`)
- **Higher-Timeframe Bar Close Accents**: Optional `15m` / `1h` boundary accent with a distinct alert sound and countdown badge when larger bars close alongside your main cycle.
- **Click-Through Floating Countdown**: Customizable visibility (`Warning period only` or `Always while open`), display (`Main display`, `Screen with cursor`, or any connected monitor), corner, size, and opacity.
- **Instant Alert Sounds & Launch at Login**: Zero-latency system sound alerts with customizable initial/final-5s sounds and optional Launch at Login (`SMAppService`).

## Build, Test & Install

Requirements: macOS 14.0+ and Xcode.

```bash
# Run unit tests
xcodebuild -project PriceActionTimer.xcodeproj -scheme PriceActionTimer -destination 'platform=macOS,arch=arm64' test

# Test, build Release, install to /Applications/PriceActionTimer.app, and launch
./scripts/build_and_install.sh
```
