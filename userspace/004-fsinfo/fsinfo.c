/*
 * Ask a mounted btrfs about itself using only system calls:
 *   statfs()                 -> generic VFS view (f_type, block counts)
 *   BTRFS_IOC_FS_INFO        -> fsid, number of devices, node/sector size, csum type
 *   BTRFS_IOC_DEV_INFO       -> per-device path, size and usage
 *   BTRFS_IOC_SPACE_INFO     -> allocation per block-group type/profile
 *                               (what "btrfs filesystem df" prints)
 *
 * Build:  gcc fsinfo.c -o fsinfo
 *         truncate -s 256M /tmp/btrfs_disk.img
 *         mkfs.btrfs /tmp/btrfs_disk.img
 *         mkdir -p /mnt/btrfs
 *         mount -t btrfs /tmp/btrfs_disk.img /mnt/btrfs
 * Run:    ./fsinfo /mnt/btrfs          (no root needed except DEV_INFO paths)
 */
#include <errno.h>
#include <fcntl.h>
#include <linux/btrfs.h>
#include <linux/btrfs_tree.h>
#include <linux/magic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/vfs.h>
#include <unistd.h>

static void uuid_print(const char *label, const __u8 *u)
{
	printf("%-20s ", label);
	for (int i = 0; i < 16; i++)
		printf("%02x%s", u[i], (i == 3 || i == 5 || i == 7 || i == 9) ? "-" : "");
	printf("\n");
}

static const char *profile(__u64 flags)
{
	if (flags & BTRFS_BLOCK_GROUP_RAID0) return "RAID0";
	if (flags & BTRFS_BLOCK_GROUP_RAID1) return "RAID1";
	if (flags & BTRFS_BLOCK_GROUP_DUP) return "DUP";
	if (flags & BTRFS_BLOCK_GROUP_RAID10) return "RAID10";
	if (flags & BTRFS_BLOCK_GROUP_RAID5) return "RAID5";
	if (flags & BTRFS_BLOCK_GROUP_RAID6) return "RAID6";
	if (flags & BTRFS_BLOCK_GROUP_RAID1C3) return "RAID1C3";
	if (flags & BTRFS_BLOCK_GROUP_RAID1C4) return "RAID1C4";
	return "single";
}

static const char *bg_type(__u64 flags)
{
	if (flags & BTRFS_SPACE_INFO_GLOBAL_RSV) return "GlobalReserve";
	switch (flags & BTRFS_BLOCK_GROUP_TYPE_MASK) {
	case BTRFS_BLOCK_GROUP_DATA: return "Data";
	case BTRFS_BLOCK_GROUP_METADATA: return "Metadata";
	case BTRFS_BLOCK_GROUP_SYSTEM: return "System";
	case BTRFS_BLOCK_GROUP_DATA | BTRFS_BLOCK_GROUP_METADATA: return "Data+Metadata";
	}
	return "?";
}

static const char *csum_name(__u16 t)
{
	static const char *n[] = { "crc32c", "xxhash64", "sha256", "blake2b" };
	return t < 4 ? n[t] : "unknown";
}

int main(int argc, char **argv)
{
	if (argc != 2) {
		fprintf(stderr, "usage: %s <path-on-btrfs>\n", argv[0]);
		return 1;
	}
	int fd = open(argv[1], O_RDONLY);
	if (fd < 0)
		return perror(argv[1]), 1;

	/* 1. the generic VFS view */
	struct statfs sf;
	if (fstatfs(fd, &sf) < 0)
		return perror("statfs"), 1;
	printf("statfs f_type       0x%lx %s\n", (unsigned long)sf.f_type,
	       sf.f_type == BTRFS_SUPER_MAGIC ? "(BTRFS_SUPER_MAGIC)" : "(NOT btrfs!)");
	if (sf.f_type != BTRFS_SUPER_MAGIC)
		return 1;
	printf("statfs f_bsize      %ld, blocks %llu, free %llu, avail %llu\n", (long)sf.f_bsize,
	       (unsigned long long)sf.f_blocks, (unsigned long long)sf.f_bfree,
	       (unsigned long long)sf.f_bavail);

	/* 2. filesystem-wide info */
	struct btrfs_ioctl_fs_info_args fi;
	memset(&fi, 0, sizeof(fi));
	fi.flags = BTRFS_FS_INFO_FLAG_CSUM_INFO | BTRFS_FS_INFO_FLAG_GENERATION |
		   BTRFS_FS_INFO_FLAG_METADATA_UUID;
	if (ioctl(fd, BTRFS_IOC_FS_INFO, &fi) < 0)
		return perror("BTRFS_IOC_FS_INFO"), 1;
	uuid_print("fsid", fi.fsid);
	if (fi.flags & BTRFS_FS_INFO_FLAG_METADATA_UUID)
		uuid_print("metadata_uuid", fi.metadata_uuid);
	printf("%-20s %llu (max devid %llu)\n", "num_devices", (unsigned long long)fi.num_devices,
	       (unsigned long long)fi.max_id);
	printf("%-20s %u\n%-20s %u\n", "nodesize", fi.nodesize, "sectorsize", fi.sectorsize);
	if (fi.flags & BTRFS_FS_INFO_FLAG_CSUM_INFO)
		printf("%-20s %s (%u bytes)\n", "csum", csum_name(fi.csum_type), fi.csum_size);
	if (fi.flags & BTRFS_FS_INFO_FLAG_GENERATION)
		printf("%-20s %llu\n", "generation", (unsigned long long)fi.generation);

	/* 3. per device (devids can have holes after device removal) */
	printf("\ndevices:\n");
	for (__u64 id = 1; id <= fi.max_id; id++) {
		struct btrfs_ioctl_dev_info_args di;
		memset(&di, 0, sizeof(di));
		di.devid = id;
		if (ioctl(fd, BTRFS_IOC_DEV_INFO, &di) < 0) {
			if (errno == ENODEV)
				continue;
			perror("BTRFS_IOC_DEV_INFO");
			break;
		}
		printf("  devid %-3llu size %12llu used %12llu  %s\n", (unsigned long long)di.devid,
		       (unsigned long long)di.total_bytes, (unsigned long long)di.bytes_used,
		       (char *)di.path);
	}

	/* 4. space info: first call with 0 slots to learn the count */
	struct btrfs_ioctl_space_args sa = { .space_slots = 0 };
	if (ioctl(fd, BTRFS_IOC_SPACE_INFO, &sa) < 0)
		return perror("BTRFS_IOC_SPACE_INFO"), 1;
	size_t sz = sizeof(sa) + sa.total_spaces * sizeof(struct btrfs_ioctl_space_info);
	struct btrfs_ioctl_space_args *sp = calloc(1, sz);
	sp->space_slots = sa.total_spaces;
	if (ioctl(fd, BTRFS_IOC_SPACE_INFO, sp) < 0)
		return perror("BTRFS_IOC_SPACE_INFO"), 1;
	printf("\nspace (like 'btrfs filesystem df'):\n");
	for (__u64 i = 0; i < sp->total_spaces; i++) {
		struct btrfs_ioctl_space_info *s = &sp->spaces[i];
		printf("  %-14s %-8s total %12llu used %12llu\n", bg_type(s->flags), profile(s->flags),
		       (unsigned long long)s->total_bytes, (unsigned long long)s->used_bytes);
	}
	free(sp);
	close(fd);
	return 0;
}

