# AYN Thor Hardware & Controls

## Dual Displays & Screen Control

- **Top panel (`DSI-2`)**: 1080p OLED (`armada,dpu-8bpc-dither`, `icna3520.oled.lua` profile).
- **Bottom panel (`DSI-1`)**: 1240x1080 touchscreen with `pocknix,brightness-gamma-milli = <2700>` gamma matching, dynamic `WL_OUTPUT` touch routing in KWin (`thorch-kwin`), and `thorch-plasma-keyboard` (`6.8.4`) with the compact Thorch utility row (`Ctrl`/`Alt`/`Nav`/`Settings`), sticky modifier chord forwarding, and OLED dark theme.

Control screens and virtual keyboard routing with `thorch-screenctl`:

```bash
thorch-screenctl status
thorch-screenctl bottom toggle        # Disables/enables DSI-1 panel + bottom_touchscreen
thorch-screenctl top off              # Turn upper panel off
thorch-screenctl docked auto          # Promote external DP/HDMI, sleep internal panels
thorch-screenctl keyboard top|bottom|auto
thorch-run-bottom <command> [args...] # Launch app moved to DSI-1
```

Global shortcuts (`thorch-action-{move-top,move-bottom,swap-window,toggle-bottom-screen}.desktop`) are pre-configured in `kglobalshortcutsrc` and editable in System Settings.

## Gamepad, Calibration & Hotkeys

- **Input**: `inputplumber` maps the `rsinput` MCU (`axis-range = <1024>`); KWin reconciles controller FD counts from `/proc/<pid>/fd` so stale Steam grips cannot break desktop focus.
- **Calibration**: Run `sudo thorch-gamepad-calibration calibrate` to tune stick/trigger deadzones and bounds; `thorch-gamepad-calibration.service` replays saved values before `inputplumber` starts.
- **Hotkeys (`thorch-inputd`)**: Passive listener on volume/gamepad buttons (only `InputPlumber Keyboard` is temporarily grabbed):
  - `Volume Up / Down`: speaker volume (`pactl` against `thorch_speaker_eq` / `@DEFAULT_SINK@`)
  - `Guide (BTN_MODE) + Volume Up / Down`: dual-panel brightness
  - `Guide + D-Pad Up / Down / Left / Right`: volume / brightness
  - `Start (BTN_START) + Volume Up / Down`: joystick RGB mode cycle (`battery` / `off`)
  - `Guide + Start + Volume Up / Down`: Wi-Fi radio toggle

## Power, Thermal, Audio & USB Gadget

- **Hardware settings**: `thorch-hardwarectl` and the **Thorch Hardware** System Settings KCM manage `scx_lavd` scheduler toggle, CPU/GPU governors, fan curves, and RGB LEDs.
- **Fan control**: `thorch-fancontrol` uses a 3 °C downward temperature hysteresis and sets `pwm1_sleep_charging` (`THORCH_FAN_SLEEP_CHARGING_PWM=64`).
- **Speaker EQ**: PipeWire loads a SM8550 biquad EQ sink (`thorch_speaker_eq`) in `91-thorch-speaker-eq.conf`, selected on first login by `thorch-audio-init`.
- **Suspend (`s2idle`)**: `cpuidle/state1` and `usb_role` are managed across suspend/resume via `/usr/lib/systemd/system-sleep/thorch-{cpuidle-state1,usb-role}`.
- **USB RNDIS Debug**: Connect via USB to reach `10.66.0.1` once `sshd` is enabled or a password is configured.
