# Installing & Running Thorch

> **Full illustrated guides live on [thorch.org](https://thorch.org/):**
> [Install on MicroSD](https://thorch.org/getting-started/install/) · [OpenABL Setup](https://thorch.org/getting-started/openabl/) · [Install to Internal Storage](https://thorch.org/getting-started/internal-storage/) · [Steam & Gaming](https://thorch.org/guides/gaming/) · [Troubleshooting & FAQ](https://thorch.org/system/troubleshooting/)

Thorch is experimental community software for the **AYN Thor**. Always back up important data and your stock `abl_a` / `abl_b` bootloader partitions before flashing OpenABL or repartitioning internal storage. If you run into trouble, join the [Thorch Discord](https://discord.gg/vbmkGaCxdC) for help.

## 1. Download & Flash to MicroSD

1. Download the latest `.img.zst` image from [GitHub Releases](https://github.com/thorch-os/thorch/releases).
2. Extract it to get the raw `.img` file (using **7-Zip** / **PeaZip** on Windows, **The Unarchiver** / **Keka** on macOS, or `zstd -d` on Linux).
3. Flash the `.img` file to a fast UHS-I / A2 microSD card using **Raspberry Pi Imager**, **BalenaEtcher**, or **Rufus** — or from Linux:

```bash
zstd -d thorch-arch-aarch64-nightly-YYYYMMDD-<sha>.img.zst
make write DEVICE=/dev/sdX IMAGE=thorch-arch-aarch64-nightly-YYYYMMDD-<sha>.img
```

*(When flashing a local build, `IMAGE` defaults to `output/thorch-arch-aarch64.img`. You can also verify the written card with `make check IMAGE=/dev/sdX`.)*

If Windows asks to format the SD card right after flashing, click **Cancel** — that is normal because Windows cannot read the Btrfs Linux partition.

## 2. OpenABL Bootloader (`v1.3`)

To boot Linux instead of Android, install **OpenABL** once using the `/openabl/` kit already staged on the FAT32 `THORCH` boot partition of your flashed microSD card. See the step-by-step [OpenABL Setup guide](https://thorch.org/getting-started/openabl/) for rooted Android and fastboot instructions (always back up `abl_a.img` and `abl_b.img` off the device first).

To switch between **Linux** and **Android** anytime, power on or reboot while holding **Volume Down**, change **Boot mode**, and select **Start**.

Once running Thorch, check or update OpenABL from **Thorch Tools → Bootloader** or via CLI:

```bash
thorch-update-abl --status     # Show running OpenABL version and abl_a/abl_b hashes
sudo thorch-update-abl --stage # Stage OpenABL update if already booting via OpenABL >= 1.2
sudo thorch-update-abl         # Backs up abl_a/abl_b to /boot/openabl/ before direct slot write
```

`thorch-update-abl --direct` refuses to run below `30%` battery while off charger and preserves any existing `abl_a.img`/`abl_b.img` backups.

## 3. First Boot Setup Wizard

Release builds leave `thorch` and `root` locked with no default password. On first login, the **Thorch Setup** wizard guides you through:

1. **Theme & Brightness**: Pick Slate Dark, Paper Light, or OLED Black, an accent color, and top/bottom screen brightness.
2. **Wi-Fi**: Connect to your wireless network.
3. **Password, Hostname & Timezone**: Set the password for `thorch` (UID `1000`), choose a device name, and pick your timezone (which also sets your Wi-Fi regulatory region for reliable 5 GHz).
4. **Boot Check & Optional Internal Install**: Confirms your boot setup is healthy and offers a shortcut to **Thorch Tools**.

You can relaunch it anytime from the Application Menu (**Thorch Setup Wizard**) or via `thorch-firstboot`.

## 4. Install to Internal Storage, Apps & Gaming

Once booted from microSD, open **Thorch Tools → Internal Storage** (or run from a terminal) to move Thorch onto internal UFS storage while keeping Android as a dual-boot option:

```bash
sudo thorch-install-internal                        # Reuse existing Linux partitions or free space
sudo thorch-install-internal --create-from-userdata # First-time dual-boot resize of Android userdata
```

The installer validates target partitions (refusing Android system/vendor/userdata mistakes), sets up Btrfs with snapshot support, and never flashes OpenABL automatically. See [Install to Internal Storage](https://thorch.org/getting-started/internal-storage/) for full details.

- **Desktop Apps**: Open **Bazaar** (pre-installed with Flathub ready to go) to browse and install Flatpak apps.
- **Steam & Heroic**: Tap **Steam** or **Heroic** from the Application Menu to automatically download and configure Steam, **FEX**, and community ARM64 **Proton** builds (Armada Proton, GE-Proton, Proton CachyOS), then launch into 1080p 120Hz **Steam Deck Gaming Mode** on the top screen. See [Steam, Games & Apps](https://thorch.org/guides/gaming/) for tips and fixes.
