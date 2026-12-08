#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 06 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

truncate -s 512M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 1. Creating & Partially Deleting Data to Fragment Chunks ==="
for i in 1 2 3 4; do
    dd if=/dev/urandom of="$MOUNT_DIR/file_$i.bin" bs=1M count=60 status=none
done
sync
echo "Space allocation before delete:"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"
rm -f "$MOUNT_DIR/file_1.bin" "$MOUNT_DIR/file_2.bin" "$MOUNT_DIR/file_3.bin"
sync
echo "Space allocation before balance:"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 2. Running Filtered Balance (-dusage=50) ==="
btrfs balance start -dusage=50 "$MOUNT_DIR"
echo "Space allocation after balance:"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 3. Running Online Checksum Scrub ==="
btrfs scrub start -B "$MOUNT_DIR"

