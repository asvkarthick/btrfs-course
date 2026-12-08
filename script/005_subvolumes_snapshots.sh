#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 05 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

truncate -s 256M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 1. Creating Subvolumes ==="
btrfs subvolume create "$MOUNT_DIR/app_data"
btrfs subvolume create "$MOUNT_DIR/snapshots"
echo "Production v1.0 config" > "$MOUNT_DIR/app_data/config.txt"

echo "=== 2. Taking Read-Only & Writable Snapshots ==="
btrfs subvolume snapshot -r "$MOUNT_DIR/app_data" "$MOUNT_DIR/snapshots/app_ro_snap"
btrfs subvolume snapshot "$MOUNT_DIR/app_data" "$MOUNT_DIR/snapshots/app_rw_snap"

echo "=== 3. Modifying Live Data & Verifying Snapshot Isolation ==="
echo "Corrupted update" > "$MOUNT_DIR/app_data/config.txt"
echo "Live config: $(cat "$MOUNT_DIR/app_data/config.txt")"
echo "RO Snapshot config: $(cat "$MOUNT_DIR/snapshots/app_ro_snap/config.txt")"

echo "=== 4. Listing and Deleting Subvolumes ==="
btrfs subvolume list "$MOUNT_DIR"
btrfs subvolume delete "$MOUNT_DIR/snapshots/app_rw_snap"

