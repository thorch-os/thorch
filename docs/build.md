# Building Thorch

> Also published on **[thorch.org/development/building/](https://thorch.org/development/building/)**. Looking to install a prebuilt release instead? See **[thorch.org/getting-started/install/](https://thorch.org/getting-started/install/)**.

Thorch builds a Linux `7.3.5` SM8550 kernel, compiles 23 Arch Linux ARM (`aarch64`) packages under QEMU/native chroot (with loopback `distcc` cross-compilation on x86_64), and assembles a dual-partition GPT raw image (FAT32 `THORCH` boot + default `btrfs` `THORCH_ROOT`).

## Quick Start

On an Arch Linux host with `base-devel`, `aarch64-linux-gnu-gcc`, `btrfs-progs`, `dosfstools`, `mtools`, `qemu-user-static`, `qemu-user-static-binfmt`, `rsync`, `dtc`, `pahole`, `git`, `curl`, and `pacman-contrib`:

```bash
make sync          # Fetch pinned ROCKNIX SM8550 patches, DTS, and configs
make kernel        # Build Image, DTBs, and modules into build/kernel-out
make packages      # Build all 23 manifest packages into output/repo
make build         # Assemble output/thorch-arch-aarch64.img
make check         # Validate GPT layout, FAT32 boot, BLS entries, and OpenABL kit
```

Run `make doctor` to verify host prerequisites before building.

## Container Workflow

Use the pinned builder container for reproducible cross-distro builds:

```bash
make docker-image-pull || make docker-image-build
make docker-<target>   # e.g. make docker-nightly, make docker-packages, make docker-build
```

Rootless pull-request checks mirror `.github/workflows/ci.yml`:

```bash
THORCH_CI_BASE_REF=origin/main make ci
```

## Configuration (`config/thorch.conf`)

| Variable | Default | Notes |
| --- | --- | --- |
| `THORCH_ROOT_FSTYPE` | `btrfs` | Root filesystem (`btrfs` or `ext4`). |
| `THORCH_BTRFS_MOUNT_OPTIONS` | `rw,noatime,compress=zstd:1` | Root mount options written to BLS `options` and `/etc/fstab`. |
| `THORCH_USER_CACHE_TMPFS_SIZE` | `512M` | Optional user `~/.cache` tmpfs (`THORCH_USER_CACHE_TMPFS_SIZE=512M` default; set `0` to disable). |
| `THORCH_ROOTFS_RUNNER` | `chroot` | Rootfs execution backend (`chroot` default; fallback `THORCH_ROOTFS_RUNNER=systemd-nspawn`). |
| `THORCH_IMAGE_SIZE` | `auto` | Shrinks Btrfs root and adds `THORCH_IMAGE_AUTO_HEADROOM` (`1G`). |
| `THORCH_KERNEL_JOBS` | `nproc` | Parallel Kbuild jobs (`build-thorch-kernel.sh`). |
| `THORCH_PACKAGE_JOBS` | `nproc` | `MAKEFLAGS` and `CMAKE_BUILD_PARALLEL_LEVEL` inside `makepkg`. |
| `FEX_NINJA_JOBS` | `4` | Ninja job cap for memory-heavy `thorch-fex` builds. |
| `THORCH_PASSWORD` | _(empty)_ | Leave empty for releases so accounts stay locked until first boot. |

## Packages & Manifest

`manifests/packages.json` defines package build/image/release order (`scripts/package-manifest.py`):

- `build` / `release` (23 packages): adds `thorch-waydroid-installer` alongside the 22 base packages.
- `image` (22 packages): `linux-thorch`, `thorch-openabl`, `thorch-firmware-sm8550`, `thorch-bsp`, `thorch-keyring`, `thorch-base-lock`, `thorch-snapshots`, `thorch-updater`, `thorch-kwin`, `thorch-plasma-keyboard`, `thorch-kde-defaults`, `thorch-firstboot`, `thorch-installer`, `thorch-inputplumber`, `thorch-magnetic-mouse`, `thorch-mesa`, `thorch-fex`, `thorch-gamescope`, `thorch-mangohud`, `thorch-gamepadcalibration`, `thorch-gaming-installers`, `thorch-tools`.
- `make packages-userspace` skips rebuilding `linux-thorch`; `make fast` reuses fresh cached packages and regenerates the image.
