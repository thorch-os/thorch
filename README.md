# Thorch

**Linux for the AYN Thor** — a dual-screen Arch Linux ARM experience built specifically for the AYN Thor (Qualcomm QCS8550 / SM8550), built on top of [ROCKNIX](https://rocknix.org/) hardware enablement and [OpenABL](https://github.com/OpenHandheldCollective/OpenABL).

- **Website & Documentation**: **[thorch.org](https://thorch.org/)**
- **Downloads**: [GitHub Releases](https://github.com/thorch-os/thorch/releases)
- **Community & Support**: [Thorch Discord](https://discord.gg/vbmkGaCxdC)

> **Looking to install or use Thorch?** Head to **[thorch.org](https://thorch.org/)** for the full step-by-step installation guide, real screenshots, hotkey cheat sheets, and troubleshooting FAQ.

## Highlights

- **Dual-Screen Desktop & Bottom Deck**: Full **KDE Plasma** desktop on the 1080p 120Hz OLED top display paired with the native **Bottom Deck** on the lower touchscreen (brightness & volume sliders, quick toggles, window switcher, live vitals, and a split keyboard + glass trackpad **Laptop Mode**).
- **Steam & PC Gaming Built In**: One-tap setup for **Steam** and **Heroic Games Launcher** powered by **FEX**, **Proton** (Armada Proton, GE-Proton, Proton CachyOS), **Turnip** Vulkan drivers, and 1080p 120Hz **Steam Deck Gaming Mode** on the top screen while keeping the bottom display usable.
- **Handheld-First Controls**: Seamless switching between **Desktop Mouse Mode** (with smart button snapping and smooth stick scrolling) and **Steam Deck Gamepad Mode**, stick/trigger calibration, crisp haptic feedback, quiet smart fan curves, tuned speakers, and unified **Slate Dark**, **Paper Light**, and **OLED Black** themes.
- **Safe OTA Updates & Instant Rollback**: Signed over-the-air updates from `https://repo.thorch.org` backed by automatic **Btrfs** pre-update snapshots and atomic rollback that preserve your `/home` files, games, saves, and Flatpak apps.
- **No Default Passwords**: Release builds leave `THORCH_PASSWORD` empty so `thorch` and `root` stay locked until you choose your own password during first-boot setup.

## Documentation

Full, searchable documentation lives at **[thorch.org](https://thorch.org/)**, with quick-reference copies in this repository:

| Guide | Website (`thorch.org`) | In This Repo |
| --- | --- | --- |
| **Install on MicroSD & First Boot** | [thorch.org/getting-started/install/](https://thorch.org/getting-started/install/) | [docs/install.md](docs/install.md) |
| **OpenABL Bootloader Setup** | [thorch.org/getting-started/openabl/](https://thorch.org/getting-started/openabl/) | [docs/install.md](docs/install.md) |
| **Install to Internal Storage** | [thorch.org/getting-started/internal-storage/](https://thorch.org/getting-started/internal-storage/) | [docs/install.md](docs/install.md) |
| **Dual Screens, Deck & Controls** | [thorch.org/guides/dual-screen-and-desktop/](https://thorch.org/guides/dual-screen-and-desktop/) · [Controls & Hotkeys](https://thorch.org/guides/controls-and-hotkeys/) | [docs/hardware.md](docs/hardware.md) |
| **InputPlumber & Direct Controller Mode** | [thorch.org/guides/input-modes/](https://thorch.org/guides/input-modes/) | [docs/input.md](docs/input.md) |
| **Steam, Games & Apps** | [thorch.org/guides/gaming/](https://thorch.org/guides/gaming/) | [docs/install.md](docs/install.md) |
| **Performance, Battery & Hardware** | [thorch.org/guides/hardware-and-power/](https://thorch.org/guides/hardware-and-power/) · [AYN Thor Status](https://thorch.org/devices/ayn-thor/) | [docs/hardware.md](docs/hardware.md) |
| **System Updates & Rollback** | [thorch.org/system/ota-and-updates/](https://thorch.org/system/ota-and-updates/) · [Snapshots](https://thorch.org/system/snapshots-and-rollback/) | [docs/ota.md](docs/ota.md) |
| **Troubleshooting & FAQ** | [thorch.org/system/troubleshooting/](https://thorch.org/system/troubleshooting/) | — |
| **Building from Source** | [thorch.org/development/building/](https://thorch.org/development/building/) | [docs/build.md](docs/build.md) |

- [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Notices](NOTICE.md)
