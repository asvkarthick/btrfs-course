#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 02 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

echo "=== 1. Formatting & Mounting 256MB Btrfs Loopback ==="
truncate -s 256M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 2. Standard CoW File Creation ==="
dd if=/dev/urandom of="$MOUNT_DIR/cow_file.bin" bs=1M count=20 status=none
sync
echo "Standard CoW file physical extents:"
filefrag -v "$MOUNT_DIR/cow_file.bin" | head -n 6

echo "=== 3. NOCOW File Creation (chattr +C) ==="
touch "$MOUNT_DIR/nocow_file.bin"
chattr +C "$MOUNT_DIR/nocow_file.bin"
dd if=/dev/urandom of="$MOUNT_DIR/nocow_file.bin" bs=1M count=20 status=none
sync
lsattr "$MOUNT_DIR/nocow_file.bin"
filefrag -v "$MOUNT_DIR/nocow_file.bin" | head -n 6

