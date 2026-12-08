#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

SRC_IMG="/tmp/btrfs_src_lab07.img"
DST_IMG="/tmp/btrfs_dst_lab07.img"
SRC_MNT="/tmp/btrfs_src_lab07_mnt"
DST_MNT="/tmp/btrfs_dst_lab07_mnt"

cleanup() {
    echo "--- Cleaning up Lab 07 ---"
    umount "$SRC_MNT" 2>/dev/null || true
    umount "$DST_MNT" 2>/dev/null || true
    rm -rf "$SRC_MNT" "$DST_MNT" "$SRC_IMG" "$DST_IMG"
}
trap cleanup EXIT

echo "=== 1. Creating Two Separate Btrfs Filesystems (Source & Backup) ==="
truncate -s 256M "$SRC_IMG"
truncate -s 256M "$DST_IMG"
mkfs.btrfs -q "$SRC_IMG"
mkfs.btrfs -q "$DST_IMG"
mkdir -p "$SRC_MNT" "$DST_MNT"
mount -o loop "$SRC_IMG" "$SRC_MNT"
mount -o loop "$DST_IMG" "$DST_MNT"

echo "=== 2. Populating Source Subvolume & Creating Initial Read-Only Snapshot (snap1) ==="
btrfs subvolume create "$SRC_MNT/project"
dd if=/dev/urandom of="$SRC_MNT/project/dataset_base.bin" bs=1M count=40 status=none
echo "Version 1" > "$SRC_MNT/project/changelog.txt"
btrfs subvolume snapshot -r "$SRC_MNT/project" "$SRC_MNT/snap1"
sync

echo "=== 3. Full Initial Send -> Receive ==="
btrfs send "$SRC_MNT/snap1" | btrfs receive "$DST_MNT"
echo "Backup snapshots present:"
btrfs subvolume list "$DST_MNT"

echo "=== 4. Modifying Source Data & Creating Second Read-Only Snapshot (snap2) ==="
echo "Version 2 - Incremental Delta" >> "$SRC_MNT/project/changelog.txt"
dd if=/dev/urandom of="$SRC_MNT/project/delta_patch.bin" bs=1M count=5 status=none
btrfs subvolume snapshot -r "$SRC_MNT/project" "$SRC_MNT/snap2"
sync

echo "=== 5. Incremental Send (-p snap1 snap2) -> Receive ==="
# Notice the stream size is ~5MB (only the delta), NOT 45MB!
btrfs send -p "$SRC_MNT/snap1" "$SRC_MNT/snap2" | wc -c | xargs -I {} echo "Incremental stream size: {} bytes"
btrfs send -p "$SRC_MNT/snap1" "$SRC_MNT/snap2" | btrfs receive "$DST_MNT"

echo "=== 6. Verifying Backup Integrity ==="
cat "$DST_MNT/snap2/changelog.txt"
ls -lh "$DST_MNT/snap2/"

