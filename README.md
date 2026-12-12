# macos-peripheral-battery

Two independent tools that display peripheral battery levels in the native macOS Batteries widget.

| Tool | Tested hardware | What it does |
| --- | --- | --- |
| HHKB | HHKB Professional 2 retrofitted with a **third-party wired-to-wireless tri-mode kit**, advertising as `HHKB PRO2 V2.2` over Bluetooth LE | Displays the battery with a keyboard glyph and coalesces the duplicate mouse entry after reconnection. This targets the retrofit kit. Stock HHKB models and other kits are untested. |
| ATK | ATK A9 Ultra Max 2.0 Tri-Mode, connected via the 2.4 GHz USB receiver `373B:11FE` | Queries battery percentage and charging state over vendor HID reports and publishes a mouse entry. |

Tested on Intel macOS 15.8.3. The tools use private macOS power-source interfaces, so behavior on other versions and architectures is unverified.

## Install

Requires Xcode or the Xcode Command Line Tools. Clone this repository, enter its directory, and install either tool:

```sh
./install.sh hhkb
./install.sh atk
```

Each installs a separate per-user LaunchAgent for automatic startup at login. For ATK, add `~/Applications/ATK Mouse Battery.app` to **System Settings → Privacy & Security → Input Monitoring**. After authorizing, restart the agent:

```sh
launchctl kickstart -k "gui/$(id -u)/local.atk.mouse-battery"
```

Add the built-in **Batteries** widget to your desktop or Notification Center. Run `pmset -g accps` to see published accessory readings.

## Behavior

- **HHKB:** The helper publishes a keyboard record and relies on macOS deduplication. Switch the keyboard off and back on after installation so the helper can register first. A brief duplicate is possible during reconnection.
- **ATK:** The helper polls every 30 seconds and keeps the last measured percentage while the USB receiver is attached. The receiver's online response does not distinguish sleep, mouse power-off, and wireless dropout. An unplugged receiver clears the entry on the next poll. Rebuilding the locally signed app can require granting Input Monitoring again.

## Uninstall

Unload the corresponding agent, then move its plist and its installed program to the Trash. The source checkout can be kept separately.

| Tool | LaunchAgent under `~/Library/LaunchAgents` | Installed program |
| --- | --- | --- |
| HHKB | `local.hhkb.battery-keyboard.plist` | `~/Library/Application Support/HHKB Battery` |
| ATK | `local.atk.mouse-battery.plist` | `~/Applications/ATK Mouse Battery.app` and `~/Library/Application Support/ATK Mouse Battery` |

For example, to unload ATK:

```sh
launchctl bootout "gui/$(id -u)" "$HOME/Library/LaunchAgents/local.atk.mouse-battery.plist"
```

## Credits

The ATK code is a macOS port of the Mizu receiver implementation and uses the Compx protocol documented by atkctl. Their notices are included in [atk/LICENSE](atk/LICENSE) and [atk/atkctl-MIT.txt](atk/atkctl-MIT.txt).
