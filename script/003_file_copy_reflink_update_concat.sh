#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 03 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

truncate -s 512M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 1. Creating 80MB Base File ==="
dd if=/dev/urandom of="$MOUNT_DIR/base.bin" bs=1M count=80 status=none
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 2. Instant Reflink Copy ==="
cp --reflink=always "$MOUNT_DIR/base.bin" "$MOUNT_DIR/clone.bin"
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 3. Partial CoW File Update (16MB) ==="
dd if=/dev/urandom of="$MOUNT_DIR/clone.bin" bs=1M count=16 conv=notrunc status=none
sync
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

echo "=== 4. Zero-Copy File Concatenation (FICLONERANGE) ==="
dd if=/dev/urandom of="$MOUNT_DIR/partA.bin" bs=1M count=40 status=none
dd if=/dev/urandom of="$MOUNT_DIR/partB.bin" bs=1M count=40 status=none
sync

python3 -c '
import os, fcntl, struct
FICLONERANGE = 0x4020940d
src_a = os.open("'"$MOUNT_DIR"'/partA.bin", os.O_RDONLY)
src_b = os.open("'"$MOUNT_DIR"'/partB.bin", os.O_RDONLY)
dst = os.open("'"$MOUNT_DIR"'/combined.bin", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
fcntl.ioctl(dst, FICLONERANGE, struct.pack("qQQQ", src_a, 0, 40*1024*1024, 0))
fcntl.ioctl(dst, FICLONERANGE, struct.pack("qQQQ", src_b, 0, 40*1024*1024, 40*1024*1024))
os.close(src_a); os.close(src_b); os.close(dst)
'
sync
ls -lh "$MOUNT_DIR/combined.bin"
echo "Combined file shares extents of partA and partB:"
filefrag -v "$MOUNT_DIR/combined.bin"

