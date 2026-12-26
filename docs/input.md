# InputPlumber & Direct Controller Mode

> **Full user guides & hotkey cheat sheets also live on [thorch.org](https://thorch.org/):**
> [InputPlumber & Direct Mode](https://thorch.org/guides/input-modes/) · [Controls, Mouse & Hotkeys](https://thorch.org/guides/controls-and-hotkeys/) · [AYN Thor Hardware](hardware.md)

Thorch supports two controller input modes on the AYN Thor:

- **InputPlumber Mode (default):** Routes the built-in `rsinput` MCU gamepad and AYN button through **InputPlumber**, exposing a virtual **Steam Deck** controller (`deck-uhid`) in Gamepad Mode and a full-featured **Desktop Mouse + Keyboard** profile on the desktop (including `thorch-magnetic-mouse` target snapping and 120 Hz Left-Stick inertial scrolling).
- **Direct Controller Mode (opt-in via `thorch-direct-input`):** Stops and masks InputPlumber so Steam and games read the kernel `rsinput` gamepad node directly for lowest input latency, while `rsinput` handles Xbox face-button mapping and Steam's Quick Access chord in-kernel and `thorch-inputd` keeps hardware hotkeys, the AYN button, and a fallback Desktop Mouse working.

## Quick Comparison

| Feature | InputPlumber Mode *(default)* | Direct Controller Mode *(opt-in)* |
| --- | --- | --- |
| **How to enable** | Default (`sudo thorch-direct-input off`) | `sudo thorch-direct-input on` |
| **Exposed gamepad** | Virtual Steam Deck (`deck-uhid`) | Native `rsinput` evdev/js (`AYN Odin2 Gamepad`) |
| **Input latency (evdev → game)** | ~1.4 ms buttons; ~5 ms median / ~15 ms p90 sticks *(InputPlumber 0.86 uses an 8 ms stick tick)* | ~0.07 ms buttons; ~0.05 ms median sticks *(direct kernel evdev, ~220 Hz MCU stream)* |
| **Desktop Mouse cursor / scroll** | Right Stick cursor (`thorch-magnetic-mouse`) + Left Stick 120 Hz inertial scroll + L1/R1 wheel | Left Stick cursor (`thorch-magnetic-mouse` snap, L1 slow / R1 fast) + Right Stick wheel |
| **Desktop Mouse toggle** | `R3` or `Guide + R3` | `Guide + R3` *(bare `R3` stays free for games)* |
| **Desktop keyboard shortcuts** | D-Pad arrows, Start=Enter, Back=Esc, Y/L3/Select shortcuts | Modifier chords only (`Select + ...`, `Guide + ...`, `Start + ...`) |
| **Steam Quick Access (`...`)** | `BTN_BACK` → InputPlumber `QuickAccess` | `BTN_BACK` → in-kernel `Guide` + `A` chord (`qam_chord=1`) |
| **AYN button (Bottom Deck)** | Forwarded via `InputPlumber Keyboard` (`KEY_F24`) | Read directly from `gpio-keys-ayn` (`KEY_F24`) by `thorch-inputd` |
| **Stick/trigger calibration** | Saved calibration restored at boot + interactive calibration supported | Saved calibration restored at boot; switch to InputPlumber temporarily to re-calibrate |

---

## Hardware Input Architecture

On the AYN Thor, physical controls come from four kernel input sources:

1. **Gamepad MCU (`rsinput-gamepad/input0`, `AYN Odin2 Gamepad`):** Built-in `rsinput` serdev driver over UART15 (`89c000.serial`) running at ~220 reports/s (kernel patch `1313` removes the 4 ms post-report MCU sleep while keeping the 6-count change threshold).
2. **AYN Button (`gpio-keys-ayn`, `KEY_F24`):** Toggles the Bottom Deck control center. Decoupled from `BTN_BACK` so `Back` remains dedicated to Steam's Quick Access Menu.
3. **Volume Keys (`gpio-keys` / `pmic_resin`):** Left ungrabbed during normal presses so KDE Plasma handles volume/OSD natively, and temporarily grabbed by `thorch-inputd` only while modifier chords (`Guide`, `Start`) are held.
4. **Hall Lid Sensor (`gpio-keys-lid`, `SW_LID`):** Never claimed by InputPlumber or grabbed by `thorch-inputd` so `systemd-logind` handles clamshell sleep cleanly.

`thorch-inputd.service` runs in both modes to handle modifier hotkeys (`Guide`, `Start`, `Select` chords), the AYN button (`KEY_F24`), and haptics.

---

## InputPlumber Mode (Default)

The `thorch-inputplumber` package ships InputPlumber `0.86.0` with Thor-specific device definitions and profiles under `/usr/share/inputplumber/`:

- **Composite device (`devices/02-ayn-thor-controller.yaml`):** Claims `rsinput-gamepad/input0` and `gpio-keys-ayn` using `capability_maps/thor-gamepad.yaml` (swapping `BTN_NORTH`/`BTN_WEST` to Xbox West/North, mapping `BTN_BACK` to `QuickAccess`, and forwarding `KEY_F24` as keyboard `KeyF24`).
- **Source hiding:** InputPlumber `0.86.0` hides the raw physical `/dev/input/event*` nodes in place (`MODE="0000"`, `GROUP="root"`, symlinked under `/dev/inputplumber/by-hidden/`) so games never see duplicate controllers. `thorch-inputd` detects in-place hidden `gpio-keys-ayn` nodes (`mode 0000` or `/dev/inputplumber/by-hidden/<event>`) and ignores them while InputPlumber is active so `KEY_F24` never double-fires.
- **Profiles:**
  - **Desktop Mouse (`profiles/thorch-desktop-mouse.yaml`):** Targets virtual `keyboard` + `mouse` (hiding the virtual gamepad from desktop apps):
    - **Right Stick:** Cursor movement (950 pps) enhanced by `thorch-magnetic-mouse` target snapping and click stabilization.
    - **Left Stick:** Routed via InputPlumber's `DBusDevice` (`ui_up`/`ui_down`/`ui_left`/`ui_right`) to `thorch-magnetic-mouse` for smooth 120 Hz inertial scrolling.
    - **Buttons:** `R2`/`A` Left Click, `L2`/`B` Right Click, `X` Middle Click, `L1`/`R1` Wheel Up/Down, `D-Pad` Arrow keys, `Start` Enter, `Back` Escape, `Y` Swap Screens (`F16`), `L3` Toggle Maximize (`F17`), `R3` Toggle Mouse Mode (`F18`), `Select` Toggle On-Screen Keyboard (`F19`).
  - **Gamepad (`profiles/thorch-gamepad.yaml`):** Targets `deck-uhid` + `keyboard` for native Steam Deck controller behavior in Steam, Gamescope, and games.

### Controlling Desktop Mouse & Magnetic Mouse

```bash
thorch-mousectl status          # Show current Desktop Mouse state (on/off)
thorch-mousectl on|off|toggle   # Switch InputPlumber profile and update state
thorch-mousectl apply           # Re-apply saved state to InputPlumber

thorch-magneticctl status       # Inspect Magnetic Mouse snapping & scroll settings
```

`thorch-steamos-mode` automatically saves your Desktop Mouse state, switches to Gamepad Mode while Steam Deck Gaming Mode is running, and restores Desktop Mouse when you exit back to Plasma.

`thorch-switch-session desktop-game` (reboots) closes Plasma while Game Mode runs and offers the bottom screen to games as a DRM lease. Without Plasma, the Bottom Deck, its button shortcuts and Plasma's brightness and volume overlays are not available. `thorch-switch-session desktop` turns it off.

---

## Direct Controller Mode (`thorch-direct-input`)

Direct Controller Mode bypasses InputPlumber completely so Steam, SDL, and games read the kernel `rsinput` gamepad node directly. Nothing changes on a stock install unless you opt in.

### Enabling & Disabling

```bash
thorch-direct-input status      # Check whether direct mode is on or off
sudo thorch-direct-input on     # Enable direct mode (persists across reboots)
sudo thorch-direct-input off    # Restore default InputPlumber mode
```

### What `thorch-direct-input on` Does

1. **Enables runtime `rsinput` kernel options (patch `1312`):**
   - `/sys/module/rsinput/parameters/xbox_face_codes=1` — reports `BTN_Y` for the top face button and `BTN_X` for the left face button so SDL/Steam do not swap X and Y without InputPlumber.
   - `/sys/module/rsinput/parameters/qam_chord=1` — translates `BTN_BACK` into Steam's Quick Access chord (`Guide` down, +80 ms `A` down; on release, `A` up, +80 ms `Guide` up) in-kernel without interfering with physical `Guide`/`A` presses, and cancels cleanly across `s2idle` suspend.
   - Both parameters default to `0` and latch only when affected buttons are released, so toggling them at runtime never leaves a stuck key.
2. **Stops, disables, and masks `inputplumber.service`:** Removes any stale runtime hide rules under `/run/udev/rules.d/*-inputplumber-hide-*.rules`, restores any leftover nodes if InputPlumber previously crashed, and triggers udev so `/dev/input/event*` and `/dev/input/js*` become readable (`root:input`) by the desktop user.
3. **Enables `thorch-inputd`'s built-in Desktop Mouse fallback:** Writes `/etc/systemd/system/thorch-inputd.service.d/50-direct-input.conf` with `THORCH_INPUTD_MOUSE_ENABLE=1` and restarts `thorch-inputd.service`. Once `gpio-keys-ayn` is unhidden, `thorch-inputd` automatically opens it to keep the AYN button working.
4. **Persists state across reboots:** Creates `/var/lib/thorch/direct-input`. On boot, `thorch-direct-input.service` (`ConditionPathExists=/var/lib/thorch/direct-input`, ordered `Before=thorch-inputd.service`) runs `thorch-direct-input apply` to re-enable `xbox_face_codes` and `qam_chord`. `thorch-gamepad-calibration.service` is also ordered `Before=thorch-inputd.service` so saved stick/trigger calibration is applied before `thorch-inputd` caches axis bounds.

### What `thorch-direct-input off` Does

1. Removes `/var/lib/thorch/direct-input` first so `inputplumber.service`'s `ExecStartPost` (`thorch-mousectl apply`) loads your active Thorch profile on startup.
2. Resets `xbox_face_codes` and `qam_chord` to `0` *(if you booted an older kernel without patch `1312`, such as OpenABL's `Thorch (previous kernel)` / `/boot/Image.bak`, missing sysfs files are skipped so `off` still restores InputPlumber cleanly)*.
3. Removes `/etc/systemd/system/thorch-inputd.service.d/50-direct-input.conf`, unmasks and enables `inputplumber.service`, and restarts `thorch-inputd.service`.

### Behavior & Tradeoffs in Direct Mode

- **Desktop Mouse controls differ from InputPlumber:** `thorch-inputd` creates a `/dev/uinput` pointer (`Thorch Controller Mouse`, which `thorch-magnetic-mouse` still hooks for target snapping) with:
  - **Left Stick:** Cursor movement (hold `L1` for 0.35× precision, `R1` for 1.85× speed).
  - **Right Stick:** Vertical and horizontal wheel scrolling.
  - **Buttons:** `R2`/`A` Left Click, `L2`/`B` Right Click, `X` Middle Click.
  - **Toggle:** `Guide + R3` (or `thorch-mousectl toggle`). Bare `R3` is not intercepted.
  - InputPlumber's Desktop Mouse keyboard bindings (D-Pad arrows, Start=Enter, Back=Esc, Y/L3/Select shortcuts) and Left-Stick DBus inertial scrolling are not active in Direct Mode.
- **Automatic mouse pause when a gamepad consumer is active:** Because `thorch-inputd` does not grab the physical gamepad node, it automatically pauses Desktop Mouse output whenever another non-system process holds `/dev/input/js*`, `/dev/hidraw*`, or the gamepad evdev node (for example, Steam running in the desktop background or a browser Gamepad API tab).
- **Interactive calibration:** Saved calibration is restored normally at boot via `thorch-gamepad-calibration.service`, but running interactive calibration (`sudo thorch-gamepad-calibration calibrate` or **Thorch Tools → Controller / Gamepad**) currently talks to InputPlumber over D-Bus. To re-calibrate sticks or triggers, switch back temporarily:

```bash
sudo thorch-direct-input off
sudo thorch-gamepad-calibration calibrate
sudo thorch-direct-input on
```

---

## Shared Hotkeys & Daemon Configuration

All `thorch-inputd` hardware hotkeys work in both InputPlumber Mode and Direct Controller Mode (configured in `/etc/thorch/inputd.conf`):

- **AYN button:** Toggle Bottom Deck control center
- **Guide + Volume Up / Down** *(or D-Pad)*: Volume / dual-screen brightness
- **Guide + R3:** Toggle Desktop Mouse ↔ Gamepad Mode
- **Start + Volume Up / Down:** Cycle joystick RGB mode
- **Guide + Start + Volume Up / Down:** Toggle Wi-Fi radio
- **Select + D-Pad Up / Down / Left / Right:** Move active window Top/Bottom or snap Left/Right
- **Select + Y / X / A / B / L1 / R1:** Swap screens / maximize / Bottom Deck / On-Screen Keyboard / Overview / cycle window

---

## Diagnostics & Troubleshooting

```bash
# Check active input mode and kernel parameters
thorch-direct-input status
cat /sys/module/rsinput/parameters/xbox_face_codes /sys/module/rsinput/parameters/qam_chord

# Check service states
systemctl status inputplumber.service thorch-direct-input.service thorch-inputd.service

# Check active InputPlumber profile (when direct mode is off)
busctl get-property org.shadowblip.InputPlumber \
  /org/shadowblip/InputPlumber/CompositeDevice0 \
  org.shadowblip.Input.CompositeDevice ProfileName

# Check which input devices thorch-inputd has open
journalctl -u thorch-inputd.service -b --no-pager
```

- **`thorch-direct-input on` reports missing patch `1312`:** Your running kernel predates `linux-thorch 7.3.5-7` (or you booted `Thorch (previous kernel)`). Update via `thorch-update` and reboot into the latest kernel.
- **`thorch-direct-input on` reports permission error:** Run with `sudo` (`sudo thorch-direct-input on`).
- **Stuck on older kernel with InputPlumber masked:** Run `sudo thorch-direct-input off` — it skips missing sysfs options and restores InputPlumber cleanly.
