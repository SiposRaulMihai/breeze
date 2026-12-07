# Breeze

A free, open-source, native fan-control and temperature app for Macs. It does what Macs Fan Control does, with a soft glass UI.
It was written from scratch using the public SMC interface (the same approach as the open-source smcFanControl and
Stats). No code from Macs Fan Control is used.

## What it does
- Live temperatures from every sensor: CPU performance and efficiency cores, GPU, SoC, SSD, battery, Wi-Fi, palm rest
  and more. Optionally shows every raw SMC sensor. Includes history sparklines and a live CPU chart.
- Per-fan control with the same three modes as Macs Fan Control:
  - **Auto**: macOS decides.
  - **Fixed**: a constant RPM.
  - **Curve**: follows a sensor. The fan stays at minimum until temperature A, then ramps linearly to maximum at B.
- Presets: Auto, Quiet, Cool, Full blast, plus your own (save with **+**, right-click to delete).
- Menu bar readout (any sensor, plus fan RPM) with a quick panel that has presets.
- °C or °F, refresh rate, open at login, and an option to hide the Dock icon.
- Safety: fans return to automatic when you quit, and the helper's watchdog returns them to automatic if the app stops
  responding for 15 seconds.

## Requirements
macOS 14 Sonoma or later, Apple Silicon or Intel. Building needs Xcode 15+ (or the Command Line Tools with Swift 5.9+).

## Install a release
Download `Breeze.zip` from Releases, unzip it, and drag Breeze to Applications. The app isn't notarized, so the first
time you open it, right-click it and choose **Open**, or run `xattr -dr com.apple.quarantine /Applications/Breeze.app`.

Don't run Breeze's fan control at the same time as another fan app (Macs Fan Control, TG Pro, smcFanControl). Quit the
other app first, or they will fight over the fans.

## Build
```
./build.sh          # -> build/Breeze.app
```
To install, drag `build/Breeze.app` to /Applications.

## Fan control
Reading temperatures needs no permissions. Writing fan speeds needs root, so on first use Breeze asks once for your
admin password. It then installs `BreezeHelper` as a LaunchDaemon (`/Library/LaunchDaemons/ro.razzzotto.breeze.helper.plist`).
The helper only accepts commands from your user account. You can uninstall it from Settings.

Fanless Macs (MacBook Air M1/M2/M3/M4) have nothing to control. Breeze shows temperatures and offers simulated
"demo fans" so you can try the controls.

## Layout
- `Sources/CSMC`: C code that talks to AppleSMC through IOKit, plus the Apple Silicon HID temperature sensors
- `Sources/BreezeHelper`: the root daemon that writes fan speeds over a Unix socket at /var/run/breeze-fan.sock
- `Sources/Breeze`: the SwiftUI app (model, glass theme, window, menu bar, settings)

## Disclaimer
Forcing fans to run slower than macOS wants can let your Mac run hot. Breeze clamps every speed to the fan's own
min/max, and it returns control to macOS on quit, but you use it at your own risk (see LICENSE).

MIT licensed. Not affiliated with CrystalIDEA or Macs Fan Control.
