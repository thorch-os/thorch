# Thorch

Experimental Arch Linux ARM (`aarch64`) distribution for the AYN Thor (Qualcomm QCS8550 / SM8550), built on top of ROCKNIX SM8550 hardware enablement and [OpenABL](https://github.com/OpenHandheldCollective/OpenABL).

- Discord: [Thorch Discord](https://discord.gg/vbmkGaCxdC)

## Overview

- **Boot & Kernel**: Direct EFI-stub Boot Loader Specification (BLS) via OpenABL `v1.3` (`/Image`, `/dtbs/qcs8550-ayn-thor.dtb`, `/loader/entries/thorch.conf`) with Linux `7.3.5`, `scx_lavd` (`sched_ext`), zstd-compressed firmware loading, NTSync, BinderFS, Landlock, Bluetooth RFCOMM, UHS-I SDR104 microSD, `1300 mV` LRA haptics, and Hall lid wake gating.
- **Root Filesystem**: Btrfs (`compress=zstd:1`) by default (`ext4` optional), auto-sized with online expansion (`thorch-expand-root`), plus opt-in `512 MiB` user cache `tmpfs` (with persistent Mesa shader cache stored under `~/.local/share/mesa_shader_cache`).
- **Desktop & Dual Screen**: KDE Plasma 6 with patched `thorch-kwin` (`6.8.4`), `thorch-plasma-keyboard` (`6.8.4` compact Thorch utility row with Hide/Swap Screen/Nav/Settings and sticky modifier chords pinned to `DSI-1`), unified 3-theme system (`thorch-themectl`: Slate Dark, Paper Light, OLED Black + custom accent colors), the native **Thorch Bottom Shell / Deck** (`thorch-bottom-shell`), **Thorch Tools** hub (`thorch-tools`), **Bazaar** (Flathub pre-configured), WirePlumber Smart Filter speaker EQ (`91-thorch-speaker-eq.conf`), and the compact `thorch-firstboot` setup wizard.
- **Gaming & Input**: Patched `thorch-mesa` (`26.3.1`, Freedreno/Turnip with A740 ir3/vkd3d-proton optimizations), `thorch-gamescope` (`3.16.31`), `thorch-fex` (`2610.20261012` with SquashFS RootFS), `thorch-inputplumber` (`0.86.0` with Controller Desktop Mouse & Steam Deck `deck-uhid` profiles), `thorch-mangohud` (`0.8.4`), `thorch-gamepadcalibration`, first-tap Steam Deck Gaming Mode (nested `gamescope` at 1080p120 on the top screen), Heroic & Community ARM64 Proton installers, and `thorch-inputd` hardware hotkeys.
- **Security**: `THORCH_PASSWORD` is empty in release builds so `thorch` and `root` stay locked until set during first boot. Never bake shared passwords into images.

## Documentation

- [Installation & OpenABL Setup](docs/install.md)
- [Building Packages & Images](docs/build.md)
- [OTA Updates, Snapshots & Rollback](docs/ota.md)
- [Hardware & Controls](docs/hardware.md)
- [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Notices](NOTICE.md)
