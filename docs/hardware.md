# AYN Thor Hardware, Dual Displays & Controls

> **Full user guides & screenshots live on [thorch.org](https://thorch.org/):**
> [AYN Thor Status](https://thorch.org/devices/ayn-thor/) · [Dual Screens, Deck & Themes](https://thorch.org/guides/dual-screen-and-desktop/) · [Controls, Mouse & Hotkeys](https://thorch.org/guides/controls-and-hotkeys/) · [InputPlumber & Direct Mode](https://thorch.org/guides/input-modes/) · [Performance, Battery & Hardware](https://thorch.org/guides/hardware-and-power/) · [Troubleshooting](https://thorch.org/system/troubleshooting/)

## Dual Displays, Bottom Deck & Themes

- **Top Screen (`DSI-2`)**: 1080p OLED supporting 120 Hz and 60 Hz (toggleable right from the Bottom Deck).
- **Bottom Touchscreen (`DSI-1`)**: 1240×1080 touchscreen running the native **Bottom Deck** control center (top/bottom brightness & volume sliders, quick toggles, dedicated **Trackpad** and **Keyboard** laptop-mode tabs with split keyboard & multi-touch glass trackpad, Apps, Windows, GPU-rendered **Vitals**, and built-in **System** settings) plus the on-screen keyboard with sticky `Ctrl`/`Alt`, navigation keys, screen-swap button, and key-tap haptics.
- **Themes & Accents**: Switch between **Slate Dark**, **Paper Light**, and **OLED Black** with curated or custom hex accents in **Thorch Tools → Overview** or `thorch-themectl`. Plasma, GTK/Flatpak apps, the Bottom Deck, on-screen keyboard, wallpaper, and joystick RGB LEDs stay in sync.

Control displays and keyboard placement from the CLI with `thorch-screenctl`:

```bash
thorch-screenctl status
thorch-screenctl bottom toggle        # Turn bottom screen + touch off/on
thorch-screenctl top off              # Turn top screen off
thorch-screenctl docked auto          # Promote external DP/HDMI, sleep internal panels
thorch-screenctl keyboard top|bottom|auto|opposite
thorch-run-bottom <command> [args...] # Launch app directly on the bottom screen
```

## Gamepad, InputPlumber, Direct Mode, Calibration & Hotkeys

- **InputPlumber Mode *(default)***: Routes the built-in `rsinput` gamepad (~220 Hz MCU stream) and AYN button through **InputPlumber**, switching cleanly between **Desktop Mouse Mode** (Right Stick cursor with **Magnetic Mouse** smart button snapping and click stabilization, Left Stick 120 Hz inertial scrolling, D-Pad arrows, L1/R1 wheel, R2/A left-click, L2/B right-click, X middle-click, R3 toggle) and **Steam Deck Gamepad Mode** (virtual `deck-uhid` controller activated automatically when launching Steam Deck Gaming Mode or Gamepad Tester). Configure Magnetic Mouse in **Thorch Tools → Controller** or via `thorch-magneticctl`.
- **Direct Controller Mode *(opt-in)***: For lowest gamepad latency (~0.05 ms stick / ~0.07 ms button evdev delivery without InputPlumber's 8 ms stick tick), mask InputPlumber so Steam and games read the kernel `rsinput` gamepad node directly while in-kernel options (`xbox_face_codes`, `qam_chord`) fix SDL X/Y mapping and Steam's Quick Access chord and `thorch-inputd` handles hotkeys, the AYN button, and a fallback Desktop Mouse (`Guide + R3` toggle, Left Stick cursor, Right Stick scroll):

```bash
thorch-direct-input status      # Check active mode (off = InputPlumber, on = Direct)
sudo thorch-direct-input on     # Enable direct controller mode (persists across reboots)
sudo thorch-direct-input off    # Restore default InputPlumber mode
```

See [docs/input.md](input.md) for the full InputPlumber vs. Direct Controller Mode architecture, control mappings, calibration workflow, and troubleshooting guide.

- **Stick & Trigger Calibration**: Open **Thorch Tools → Controller / Gamepad** or run `sudo thorch-gamepad-calibration calibrate` to tune stick and trigger deadzones and bounds (saved calibration restores automatically at boot in both InputPlumber and Direct modes; switch to InputPlumber temporarily when running interactive calibration).
- **Hardware Hotkeys**: Volume Up and Volume Down act normally on their own, and unlock shortcuts when combined with modifier buttons:
  - **AYN button**: Toggle the Bottom Deck control center *(decoupled from `Back`, so `Back` and `Home + A` open Steam's `...` Quick Access Menu cleanly in Gamepad Mode)*
  - **R3** or **Guide + R3**: Toggle **Desktop Mouse ↔ Gamepad Mode**
  - **Guide + Volume Up / Down** *(or D-Pad)*: Volume / dual-screen brightness
  - **Start + Volume Up / Down**: Cycle joystick RGB mode (`battery` / `off`)
  - **Guide + Start + Volume Up / Down**: Toggle Wi-Fi radio
  - **Select + D-Pad Up / Down / Left / Right**: Move active window Top/Bottom or snap Left/Right
  - **Select + Y / X / A / B / L1 / R1**: Swap screens / maximize / Bottom Deck / On-Screen Keyboard / Overview / cycle window

## Performance, Fan, Haptics, Audio & USB Networking

- **Performance & Hardware Settings**: Adjust performance presets (`Eco` / `Balanced` / `Performance` / `Max`), the **LAVD** gaming scheduler, fan curves, joystick RGB LEDs, and click haptics in **Thorch Tools**, **System Settings → Thorch Hardware**, or via `thorch-hardwarectl`.
- **Joystick RGB**: **System Settings → Thorch Hardware → Lighting** offers battery status, a static color, a two-color gradient, and the `breathing`, `rainbow`, `wave`, and `spiral` effects. Pick any 24-bit color with the color picker, a hex value, or the red/green/blue sliders. Bottom Deck **System → Cooling & LED** has the same modes with touch hue and saturation sliders. From the CLI, use `thorch-hardwarectl set rgb-color`, `rgb-gradient`, or `rgb-effect`.
- **Haptics**: Tactile click feedback for Bottom Deck controls, Laptop Mode trackpad clicks/detents, and Desktop Mouse clicks is configurable in **Hardware Settings → Haptics** and Bottom Deck **System** settings. Keyboard tap vibration (`Light` / `Medium` / `Strong` / off) is configurable in **System Settings → Virtual Keyboard**.
- **Fan Control**: Uses smooth 3 °C downward hysteresis, turns the 5 V fan rail completely off at idle to stay quiet and save battery, excludes PMIC/battery sensors from CPU/GPU ramp spikes, and runs gently while charging in sleep mode if needed.
- **Speakers & Audio**: Custom speaker EQ attaches directly to the internal speakers so volume stays 1:1 and Bluetooth or USB-C headphones switch cleanly without applying speaker EQ to external audio.
- **Sleep & Battery Protection**: Clamshell Hall lid sensor prevents accidental wakes while closed, suspend hooks manage CPU idle and USB role cleanly across `s2idle`, and UPower cleanly powers off at `3%` battery to prevent brownouts.
- **USB Networking (`10.66.0.1`)**: Plugging into a PC over USB-C creates a direct Ethernet connection (`ssh thorch@10.66.0.1`) for fast SSH and file transfers even without Wi-Fi.
