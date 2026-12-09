#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

IMG_FILE="/tmp/btrfs_disk.img"
MOUNT_DIR="/tmp/btrfs_disk_mnt"

cleanup() {
    echo "--- Cleaning up Lab 09 ---"
    umount "$MOUNT_DIR" 2>/dev/null || true
    rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

truncate -s 256M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

echo "=== 1. Enabling Btrfs Quotas ==="
btrfs quota enable "$MOUNT_DIR"

echo "=== 2. Creating Team Subvolumes ==="
btrfs subvolume create "$MOUNT_DIR/team_alpha"
btrfs subvolume create "$MOUNT_DIR/team_beta"

echo "=== 3. Setting a 50MB Hard Limit on team_alpha ==="
btrfs qgroup limit 50M "$MOUNT_DIR/team_alpha"

echo "=== 4. Writing 30MB to team_alpha (Within Quota) ==="
dd if=/dev/urandom of="$MOUNT_DIR/team_alpha/data1.bin" bs=1M count=30 status=none
sync

echo "=== 5. Creating Shared Reflink in team_beta (Testing Referenced vs Exclusive Space) ==="
cp --reflink=always "$MOUNT_DIR/team_alpha/data1.bin" "$MOUNT_DIR/team_beta/shared_data1.bin"
sync

echo "=== 6. Inspecting Qgroup Accounting (rfer vs excl) ==="
btrfs qgroup show -re "$MOUNT_DIR"

echo "=== 7. Attempting to Exceed 50MB Limit on team_alpha (Expecting EDQUOT Error) ==="
if dd if=/dev/urandom of="$MOUNT_DIR/team_alpha/overflow.bin" bs=1M count=25 status=none 2>/dev/null; then
    echo "Unexpected success"
else
    echo "Quota enforced! Write blocked cleanly with Disk Quota Exceeded."
fi
sync
btrfs qgroup show -re "$MOUNT_DIR"

