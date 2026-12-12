# Thorch OTA Updates, Snapshots, and Repository Operations

> **User & maintainer guides on [thorch.org](https://thorch.org/):**
> [System Updates](https://thorch.org/system/ota-and-updates/) · [Snapshots & Rollback](https://thorch.org/system/snapshots-and-rollback/) · [Repository & Key Operations](https://thorch.org/development/repo-operations/)

Thorch delivers Over-The-Air (OTA) system updates through signed, multi-SoC Pacman repositories hosted on Cloudflare R2 (`https://repo.thorch.org`), backed by automatic Btrfs pre-update snapshots and atomic rollback that preserve your `/home` files, games, saves, and Flatpak apps.

## Architecture

### 1. Layered Signed Repositories (`https://repo.thorch.org`)

Devices configure `/etc/pacman.conf` with two managed `Include` files (`/etc/pacman.d/thorch.conf` and `/etc/pacman.d/thorch-base.conf`) ordered so Thorch packages always shadow upstream Arch Linux ARM:

| Stanza | URL Pattern | Contents |
|---|---|---|
| `[thorch-<soc>]` | `https://repo.thorch.org/<channel>/<soc>` | SoC-specific packages (`linux-thorch`, `thorch-bsp`, `thorch-openabl`, `thorch-firmware-*`, `thorch-mesa`, `thorch-gamescope`) |
| `[thorch-shared]` | `https://repo.thorch.org/<channel>/shared` | SoC-neutral packages (`thorch-keyring`, `thorch-base-lock`, `thorch-snapshots`, `thorch-updater`, `thorch-kwin`, `thorch-tools`, etc.) |
| `[thorch-base]` *(locked)* | `https://repo.thorch.org/base/<channel>` | Optional frozen Arch Linux ARM base snapshot shared across all `aarch64` SoCs |

- All Thorch repositories enforce **`SigLevel = Required DatabaseRequired`** (both package archives and repository databases must carry valid signatures).
- Trust is managed via the **`thorch-keyring`** package (`/usr/share/pacman/keyrings/thorch.{gpg,trusted,revoked}`), enabling seamless subkey rotation and future post-quantum key migration over standard `pacman -Syu`.
- Channels: **`nightly`** (auto-published by CI on `main`) and **`stable`** (promoted manually via `.github/workflows/promote-stable.yml` using cryptographically verified copies with zero rebuilds).

### 2. Btrfs 6-Subvolume Layout & Atomic Rollback

Both `scripts/build-image.sh` and `thorch-install-internal` create six Btrfs subvolumes on the root partition:

| Subvolume | Mountpoint | Rolls back? |
|---|---|---|
| `@` | `/` (mounted via Btrfs **default subvolume**) | Yes (OS packages, kernel image/DTBs, pacman DB) |
| `@home` | `/home` | No (user data, games, saves, configs) |
| `@snapshots` | `/.snapshots` | No |
| `@pacman-cache` | `/var/cache/pacman` | No |
| `@var-log` | `/var/log` | No |
| `@var-lib-flatpak` | `/var/lib/flatpak` | No (Bazaar / system Flatpak apps) |

- Every `pacman` transaction triggers `05-thorch-snapshot.hook` (PreTransaction, non-fatal, skipped if `< 1 GiB` free) and `99-thorch-snapshot-post.hook` (PostTransaction, marks `transaction_ok`, records `/run/thorch/reboot-required`, prunes beyond `THORCH_SNAPSHOT_KEEP=5` while preserving at least one kernel snapshot).
- `thorch-rollback` takes a `pre-rollback` snapshot of the current root, clones the selected snapshot to `@rb-<id>-<ts>`, stages `/boot` changes as `*.new`, writes `/var/lib/thorch/rollback-pending` **only inside the new root**, atomically flips the Btrfs default subvolume, renames `*.new` into place (preserving `/boot/Image.bak` + `Thorch (previous kernel)` BLS entry), and removes the pending marker.
- `thorch-rollback-repair.service` heals power loss in either direction on next boot: if `rollback-pending` is present it finishes promoting `*.new`; if absent it deletes orphaned `*.new` files without touching live `/boot`.

## On-Device Commands

All common update, channel, and rollback actions are available graphically in **Thorch Tools → Updates & Rollback** (`thorch-tools --page updates`), or via the CLI:

```bash
# Check for updates (throwaway dbpath; never mutates /var/lib/pacman/sync)
sudo thorch-update --check
sudo thorch-update --check --json

# Install updates (detached systemd-run + systemd-inhibit, or interactive)
thorch-update
sudo thorch-update --apply
thorch-update --status --json

# Switch OTA channel or base mode
thorch-channel status
sudo thorch-channel set-channel stable
sudo thorch-channel set-channel nightly
sudo thorch-channel set-base locked --yes
sudo thorch-channel set-base rolling --yes

# Inspect and roll back Btrfs snapshots
thorch-snapshots list
thorch-snapshots status
sudo thorch-rollback --to 0003
sudo thorch-rollback --internal --to 0003   # repair internal install from SD
```

## Maintainer Operations

### LAN Testing Before Publishing
```bash
make serve-repo   # serves unsigned staged repos on http://<host-ip>:8000/{shared,sm8550}
```

### Publishing Manually
```bash
THORCH_REPO_GPG_KEY='<subkey-fpr>!' make publish-repo
```

### Cutting & Promoting a Frozen `[thorch-base]` Snapshot
1. Run **Snapshot Frozen ALARM Base** (`.github/workflows/snapshot-base.yml`) with `promote_channel=none` to harvest, verify upstream ALARM `.sig` + `%SHA256SUM%`, sign, and publish to immutable `base/snapshots/<YYYYMMDD.N>/`.
2. Stamp `THORCH_BASE_SNAPSHOT=<YYYYMMDD.N>` in `config/thorch.conf` and `packages/thorch-base-lock/`, rebuild & verify all Thorch packages against the new base.
3. Run `.github/workflows/snapshot-base.yml` with `promote_channel=nightly` and `snapshot_id=<YYYYMMDD.N>` to advance `base/nightly/` atomically.

### Key Rotation & Subkey Security
- The **Master certify-only key** stays offline in your password manager (with its revocation cert) and is **never** uploaded to GitHub Actions.
- Only the 2-year **Signing subkey** (`sec#` master stripped) and its independent passphrase live in GitHub Environments `repo-nightly` (`main` only) and `repo-stable` (`main` only + manual approval).
- **Important:** Never add a signing subkey fingerprint to `packages/thorch-keyring/thorch-revoked` (`pacman-key` disables the entire primary key). To rotate or revoke a signing subkey, sign the new subkey (or subkey revocation packet) with the offline master key, update `config/thorch-repo.gpg` + `packages/thorch-keyring/thorch.gpg`, and publish a `thorch-keyring` update *before* switching CI to the new subkey.
