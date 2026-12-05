/*
 * Module 001: Inspecting Btrfs Superblock and btrfs_fs_info
 * Demonstrates resolving a mount point in kernel space, validating
 * BTRFS_SUPER_MAGIC, and reading live filesystem geometry from btrfs_fs_info.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <uapi/linux/magic.h>

#include "ctree.h"
#include "fs.h"
#include "volumes.h"

static char *mnt_path = "/mnt/btrfs_test";
module_param(mnt_path, charp, 0444);
MODULE_PARM_DESC(mnt_path, "Mount path of the Btrfs filesystem");

static int __init btrfs_sb_inspect_init(void)
{
    struct path sys_path;
    struct super_block *sb;
    struct btrfs_fs_info *fs_info;
    int ret;

    ret = kern_path(mnt_path, LOOKUP_FOLLOW, &sys_path);
    if (ret) {
        pr_err("btrfs_001: kern_path(%s) failed: %d\n", mnt_path, ret);
        return ret;
    }

    sb = sys_path.dentry->d_sb;
    if (sb->s_magic != BTRFS_SUPER_MAGIC) {
        pr_err("btrfs_001: %s is not Btrfs (magic=0x%lx)\n",
               mnt_path, sb->s_magic);
        path_put(&sys_path);
        return -EINVAL;
    }

    fs_info = sb->s_fs_info;
    pr_info("btrfs_001: Btrfs Superblock and fs_info\n");
    pr_info("btrfs_001: Mount path     : %s\n", mnt_path);
    pr_info("btrfs_001: Magic          : 0x%lx\n", sb->s_magic);
    pr_info("btrfs_001: Node size      : %u bytes\n", fs_info->nodesize);
    pr_info("btrfs_001: Sector size    : %u bytes\n", fs_info->sectorsize);
    pr_info("btrfs_001: Stripe size    : %u bytes\n", fs_info->stripesize);
    pr_info("btrfs_001: Generation     : %llu\n", btrfs_get_fs_generation(fs_info));
    pr_info("btrfs_001: FS UUID        : %p\n", fs_info->fs_devices->fsid);

    path_put(&sys_path);
    return 0;
}

static void __exit btrfs_sb_inspect_exit(void)
{
    pr_info("btrfs_001: Unloaded btrfs_sb_inspection\n");
}

module_init(btrfs_sb_inspect_init);
module_exit(btrfs_sb_inspect_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Karthick Kumaran");
MODULE_DESCRIPTION("Inspect Btrfs superblock and btrfs_fs_info");
