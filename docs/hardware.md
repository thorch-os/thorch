# AYN Thor Hardware & Controls

## Dual Displays & Screen Control

- **Top panel (`DSI-2`)**: 1080p120 OLED (`armada,dpu-8bpc-dither`, `icna3520.oled.lua` profile, toggleable 120 Hz ↔ 60 Hz from the Bottom Deck).
- **Bottom panel (`DSI-1`)**: 1240×1080 touchscreen with `pocknix,brightness-gamma-milli = <2700>` gamma matching, dynamic `WL_OUTPUT` touch routing in KWin (`thorch-kwin`), the native **Thorch Bottom Shell / Deck** (`thorch-bottom-shell`: Top/Bottom brightness & Volume capsules, paginated 3×3 quick toggles, dedicated **Trackpad** and **Keyboard** laptop-mode tabs with reversible multi-touch QWERTY/Symbols/Nav keyboard + glass trackpad & mouse buttons via `/dev/uinput`, plus Apps, Windows, GPU-rendered **Vitals**, and built-in **System** settings tabs), and `thorch-plasma-keyboard` (`6.8.4`) with the 9-key Thorch utility row (`123`/`Ctrl`/`Alt`/`Space`/`Nav↔ABC`/`Swap Screen`/`Settings`/`Hide`/`Enter`), sticky modifier chord forwarding, native PM8550B LRA key-tap haptics, and theme-adaptive palette.
- **Themes & Accents (`thorch-themectl`)**: Unified **Slate Dark**, **Paper Light**, and **OLED Black** themes with customizable accent colors synced across Plasma, GTK3/GTK4, Bottom Shell, Thorch Tools, Firstboot, Keyboard, and joystick RGB LEDs.

Control screens and virtual keyboard routing with `thorch-screenctl`:

```bash
thorch-screenctl status
thorch-screenctl bottom toggle        # Disables/enables DSI-1 panel + bottom_touchscreen
thorch-screenctl top off              # Turn upper panel off
thorch-screenctl docked auto          # Promote external DP/HDMI, sleep internal panels
thorch-screenctl keyboard top|bottom|auto|opposite
thorch-run-bottom <command> [args...] # Launch app moved to DSI-1
```

Global shortcuts (`thorch-action-{move-top,move-bottom,swap-window,toggle-bottom-screen}.desktop`) are pre-configured in `kglobalshortcutsrc` and editable in System Settings.

## Gamepad, Controller Mouse, Calibration & Hotkeys

- **Input & Desktop Mouse**: `inputplumber` maps the `rsinput` MCU (`axis-range = <1024>`) and switches cleanly via `thorch-mousectl` between **Desktop Mouse Mode** (`thorch-desktop-mouse.yaml`: Right Stick cursor with `thorch-magnetic-mouse` AT-SPI2 target assist, anti-drift click stabilization, dual-screen seam portal, and Left Stick smooth inertial scrolling; D-Pad arrows, L1/R1 wheel, R2/A left-click, L2/B right-click, X middle-click, R3 toggle; configurable in **Thorch Tools → Controller** or `thorch-magneticctl`) and **Gamepad Mode** (`thorch-gamepad.yaml`: Steam Deck `deck-uhid`, automatically activated when launching Steam Deck Gaming Mode or Gamepad Tester). KWin reconciles controller FD counts from `/proc/<pid>/fd` so stale Steam grips cannot break desktop focus.
- **Calibration**: Run `sudo thorch-gamepad-calibration calibrate` (or launch from **Thorch Tools → Gamepad**) to tune stick/trigger deadzones and bounds; `thorch-gamepad-calibration.service` replays saved values before `inputplumber` starts.
- **Hotkeys (`thorch-inputd`)**: `gpio-keys` (`KEY_VOLUMEUP`) and `pmic_resin` (`KEY_VOLUMEDOWN`) stay ungrabbed during normal presses so KDE Plasma handles native volume and OSD symmetrically, and are temporarily grabbed only while modifier chords are held:
  - `AYN button (KEY_F24)`: toggle Bottom-Screen Control Center (decoupled from `BTN_BACK` so `Back` and `Home + A` open Steam's Quick Access Menu `...` cleanly in Gamepad mode)
  - `R3` / `Guide (BTN_MODE) + R3`: toggle Controller Desktop Mouse ↔ Gamepad mode
  - `Guide (BTN_MODE) + Volume Up / Down` or `D-Pad`: volume / dual-panel brightness
  - `Start (BTN_START) + Volume Up / Down`: joystick RGB mode cycle (`battery` / `off`)
  - `Guide + Start + Volume Up / Down`: Wi-Fi radio toggle
  - `Select (BTN_SELECT) + D-Pad Up / Down / Left / Right`: move active window Top/Bottom or snap Left/Right
  - `Select + Y / X / A / B / L1 / R1`: swap screens / toggle maximize / Bottom Shell / On-Screen Keyboard / Overview / cycle window

## Power, Thermal, Audio & USB Gadget

- **Hardware settings**: `thorch-hardwarectl`, **Thorch Tools**, and the **Thorch Hardware** System Settings KCM manage performance presets (`Eco`/`Balanced`/`Performance`/`Max`), `scx_lavd` scheduler toggle, CPU/GPU governors, fan curves, RGB LEDs, and LRA click haptics (`THORCH_HAPTICS_CLICKS` / `THORCH_HAPTICS_STRENGTH`).
- **LRA Haptics (`pm8550b_hv_haptics`)**: `/usr/lib/udev/rules.d/90-thorch-haptics.rules` exposes `/dev/input/thorch-haptics` (`qcom-hv-haptics`, 1300 mV LRA with active closed-loop braking) to the desktop session. Click feedback (Bottom Shell controls/sliders, Laptop Trackpad clicks & scroll detents, and Controller Desktop Mouse clicks via `thorch-inputd`) is configurable or disableable in **Hardware Settings → Haptics** and the Bottom Shell **System** / **Keyboard** settings. Keyboard tap vibration and strength (`Light`/`Medium`/`Strong`) for both `thorch-plasma-keyboard` and the Bottom Shell Laptop keyboard are configurable or disableable in **Keyboard Settings** (`kcm_plasmakeyboard`).
- **Fan control**: `thorch-fancontrol` uses a 3 °C downward temperature hysteresis, powers off the 5 V fan boost rail at idle (`pwm1_enable=3`), excludes PMIC/battery thermal zones, and sets `pwm1_sleep_charging` (`THORCH_FAN_SLEEP_CHARGING_PWM=64`).
- **Speaker EQ**: PipeWire loads a SM8550 biquad EQ node (`thorch_speaker_eq`) in `91-thorch-speaker-eq.conf` as a WirePlumber 0.5 Smart Filter attached directly to the internal speaker sink, keeping `@DEFAULT_SINK@` on the real hardware sink for 1:1 volume control and automatic Bluetooth/USB/headphone switching.
- **Suspend (`s2idle`) & Low Battery**: `cpuidle/state1` and `usb_role` are managed across suspend/resume via `/usr/lib/systemd/system-sleep/thorch-{cpuidle-state1,usb-role}`. UPower cleanly powers off at `3%` battery to prevent brownouts.
- **USB CDC-NCM Networking**: Connect via USB to reach `10.66.0.1` once `sshd` is enabled or a password is configured (`thorch-usb-gadget` / `thorch-usb-network`).
