#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 04 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

truncate -s 256M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 1. Creating 100MB File & Two Reflink Clones ==="
dd if=/dev/urandom of="$MOUNT_DIR/original.bin" bs=1M count=100 status=none
cp --reflink=always "$MOUNT_DIR/original.bin" "$MOUNT_DIR/clone1.bin"
cp --reflink=always "$MOUNT_DIR/original.bin" "$MOUNT_DIR/clone2.bin"
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 2. Deleting original.bin (Refcount 3 -> 2, 0 bytes freed) ==="
rm "$MOUNT_DIR/original.bin"
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 3. Deleting clone1.bin (Refcount 2 -> 1, 0 bytes freed) ==="
rm "$MOUNT_DIR/clone1.bin"
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 4. Deleting final reference clone2.bin (Refcount 1 -> 0, 100MB freed!) ==="
rm "$MOUNT_DIR/clone2.bin"
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

