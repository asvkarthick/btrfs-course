#!/usr/bin/env bash
set -euo pipefail

# 1. Check
if ! command -v mkfs.btrfs &> /dev/null; then
	echo "Error: btrfs-progs is not installed. Install it first"
	exit 1
fi

IMG_FILE="/tmp/btrfs_demo.img"
MOUNT_DIR="/tmp/btrfs_demo_mnt"

# Cleanup function to unmount and delete temporary files on exit
cleanup() {
	echo "---------- Cleaning up -------------"
	umount "$MOUNT_DIR" 2>/dev/null || true
	rm -rf "$MOUNT_DIR" "$IMG_FILE"
}
trap cleanup EXIT

# 2. Create a 256MB virtual disk file and format it as Btrfs
echo "-------- 1. Creating and formatting virtual Btrfs filesystem ----------"
truncate -s 256M "$IMG_FILE"
mkfs.btrfs -q "$IMG_FILE"

# 3. Mount the Btrfs filesystem
mkdir -p "$MOUNT_DIR"
mount -o loop "$IMG_FILE" "$MOUNT_DIR"

# 4. Create a 100MB test file with random data
echo "-------- 2. Creating 100MB file -------------"
dd if=/dev/urandom of="$MOUNT_DIR/original.bin" bs=1M count=100 status=none
sync

echo "Disk usage after creating original.bin"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

# 5. Create a reflink copy
echo "-------- 3. Creating reflink copy (clone.bin) --------"
time cp --reflink=always "$MOUNT_DIR/original.bin" "$MOUNT_DIR/clone.bin"
sync

echo "Disk usage immediately after reflink"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"

# 6. Verify shared physical extents using filefrag
echo "-------- 4. Verifying shared physical extents using filefrag"
echo "Original extents:"
filefrag -v "$MOUNT_DIR/original.bin" | head -n 6
echo "Clone extents (notice identical physical offset)"
filefrag -v "$MOUNT_DIR/clone.bin" | head -n 6

# 7. Modify 20MB inside clone.bin to trigger Copy-On-Write
echo "-------- 5. Writing 20MB into clone.bin (triggering CoW) -----"
dd if=/dev/urandom of="$MOUNT_DIR/clone.bin" bs=1M count=20 conv=notrunc status=none
sync

echo "Disk usage after modifying 20MB of clone.bin"
btrfs filesystem df "$MOUNT_DIR" | grep "Data,"
