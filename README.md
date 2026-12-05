# btrfs-course
Repo to learn btrfs filesystem

# For learning the btrfs filesystem, follow the below steps

## 1. Prepare Btrfs disk image and build artifacts
```
# Create a 512MB Btrfs disk image
dd if=/dev/zero of=btrfs-disk.img bs=1M count=512
mkfs.btrfs -L "btrfs_course" btrfs-disk.img
```

# Mount and execute the code (inside QEMU guest)
```
mkdir -p /mnt/btrfs_test
mount -t btrfs /dev/vdb /mnt/btrfs_test
```
