#!/usr/bin/env bash
# btrfs_reloc_demo.sh
set -euo pipefail

IMG="/tmp/btrfs_reloc_demo.img"
MNT="/tmp/btrfs_reloc_mnt"

cleanup() {
    sudo umount "$MNT" 2>/dev/null || true
    rm -rf "$MNT" "$IMG"
}
trap cleanup EXIT

echo "1. Creating a 512MB loopback Btrfs filesystem"
truncate -s 512M "$IMG"
mkfs.btrfs -f -L "reloc-lab" "$IMG" > /dev/null
mkdir -p "$MNT"
sudo mount -o loop "$IMG" "$MNT"

echo "2. Creating a subvolume, writing data and taking a shared snapshot"
sudo btrfs subvolume create "$MNT/subvol_a"
sudo dd if=/dev/urandom of="$MNT/subvol_a/data.bin" bs=1M count=32 status=none
sync
# Create a readonly snapshot sharing the exact same data extents
sudo btrfs subvolume snapshot -r "$MNT/subvol_a" "$MNT/snap_a"

echo "3. Inspecting initial Tree Roots (Root Tree)"
sudo btrfs inspect-internal dump-tree -t root "$IMG" | grep -E "ROOT_ITEM|DATA_RELOC|TREE_RELOC" -A 2 || true

echo "4. Checking physical/logical chunl layout BEFORE balance"
sudo btrfs filesystem df "$MNT"
sudo filefrag -v "$MNT/subvol_a/data.bin" | head -n 8

echo "5. Triggering relocation on Data chunks (btrfs balance)"
# Forces Btrfs to evacuate existing data chunks into newly allocated chunks
# using Data Reloc Tree (-9) and temporary Reloc Trees (-8)
sudo btrfs balance start -dusage=100 "$MNT"

echo "6. Checking extent physical offset AFTER relocation"
# Note the physical block offset changed while subvol_a and snap_a stay identical
sudo filefrag -v "$MNT/subvol_a/data.bin" | head -n 8
diff -q "$MNT/subvol_a/data.bin" "$MNT/snap_a/data.bin" && echo "Snapshot data verified intact!"
