#!/usr/bin/env bash
set -euo pipefail

if ! command -v mkfs.btrfs &> /dev/null; then
    echo "Error: btrfs-progs is not installed."
    exit 1
fi

DEV1="/tmp/btrfs_dev1_lab08.img"
DEV2="/tmp/btrfs_dev2_lab08.img"
DEV3="/tmp/btrfs_dev3_lab08.img"
MNT="/tmp/btrfs_raid_lab08_mnt"

cleanup() {
    echo "--- Cleaning up Lab 08 ---"
    umount "$MNT" 2>/dev/null || true
    losetup -D 2>/dev/null || true
    rm -rf "$MNT" "$DEV1" "$DEV2" "$DEV3"
}
trap cleanup EXIT

echo "=== 1. Creating Three 256MB Virtual Block Devices ==="
truncate -s 256M "$DEV1" "$DEV2" "$DEV3"
LOOP1=$(losetup --find --show "$DEV1")
LOOP2=$(losetup --find --show "$DEV2")
LOOP3=$(losetup --find --show "$DEV3")

echo "=== 2. Formatting Multi-Device Btrfs Pool (RAID1 Data & Metadata) ==="
mkfs.btrfs -q -d raid1 -m raid1 "$LOOP1" "$LOOP2"
mkdir -p "$MNT"

echo "=== 3. Mounting with Transparent Zstd Compression (compress=zstd:3) ==="
mount -o compress=zstd:3 "$LOOP1" "$MNT"

echo "=== 4. Writing Highly Compressible Log Data (50MB) ==="
python3 -c '
with open("'"$MNT"'/application.log", "w") as f:
    line = "2026-12-08T01:30:00Z INFO [worker-04] Transaction committed successfully.
"
    f.write(line * 650000)
'
sync

echo "Logical file size on disk:"
ls -lh "$MNT/application.log"
echo "Actual physical space used across RAID1 pool:"
btrfs filesystem df "$MNT"

if command -v compsize &> /dev/null; then
    compsize "$MNT/application.log"
else
    echo "(Install 'compsize' package to view exact compressed vs uncompressed byte ratios)"
fi

echo "=== 5. Online Device Addition & RAID Conversion (RAID1 -> RAID0 Data) ==="
btrfs device add "$LOOP3" "$MNT"
btrfs balance start -dconvert=raid0 "$MNT"
echo "Updated RAID profiles:"
btrfs filesystem df "$MNT"
btrfs filesystem show "$MNT"

