# Thorch

Experimental Arch Linux ARM (`aarch64`) distribution for the AYN Thor (Qualcomm QCS8550 / SM8550), built on top of ROCKNIX SM8550 hardware enablement and [OpenABL](https://github.com/OpenHandheldCollective/OpenABL).

- Discord: [Thorch Discord](https://discord.gg/vbmkGaCxdC)

## Overview

- **Boot & Kernel**: Direct EFI-stub Boot Loader Specification (BLS) via OpenABL `v1.3` (`/Image`, `/dtbs/qcs8550-ayn-thor.dtb`, `/loader/entries/thorch.conf`) with Linux `7.3.5-thorch1`, `scx_lavd` (`sched_ext`), zstd-compressed firmware loading, BinderFS, UHS-I SDR104 microSD, `1300 mV` LRA haptics, and Hall lid wake gating.
- **Root Filesystem**: Btrfs (`compress=zstd:1`) by default (`ext4` optional), auto-sized with online expansion (`thorch-expand-root`), plus opt-in `512 MiB` user cache `tmpfs`.
- **Desktop & Dual Screen**: KDE Plasma 6 with patched `thorch-kwin` (`6.8.4`), `thorch-plasma-keyboard` (`6.8.4` compact Thorch utility-row layout, sticky modifier chords, OLED dark theme pinned to `DSI-1`), per-screen toggles (`thorch-screenctl`), Action Drawer quick settings, `91-thorch-speaker-eq.conf` speaker EQ, and OLED-dark `thorch-firstboot` setup wizard.
- **Gaming & Input**: Patched `thorch-mesa` (`26.3.1`, Freedreno/Turnip), `thorch-gamescope` (`3.16.31`), `thorch-fex` (`2610.20261012`), `thorch-inputplumber` (`0.86.0`), `thorch-mangohud` (`0.8.4`), `thorch-gamepadcalibration`, SteamOS session helpers, and `thorch-inputd` hardware hotkeys.
- **Security**: `THORCH_PASSWORD` is empty in release builds so `thorch` and `root` stay locked until set during first boot. Never bake shared passwords into images.

## Documentation

- [Installation & OpenABL Setup](docs/install.md)
- [Building Packages & Images](docs/build.md)
- [Hardware & Controls](docs/hardware.md)
- [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Notices](NOTICE.md)
