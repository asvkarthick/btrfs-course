/*
 * Module 003: Walking Root Tree Items in Kernel space
 * Iterates through BTRFS_ROOT_ITEM_KEY	entries in fs_info->tree_root
 * and release the path between steps
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/fs.h>
#include <linux/namei.h>
#include <linux/slab.h>
#include <uapi/linux/magic.h>

#include "ctree.h"
#include "fs.h"

static char *mnt_path = "/mnt/btrfs_test";
module_param(mnt_path, charp, 0444);
MODULE_PARM_DESC(mnt_path, "Mount path of the Btrfs filesystem");

static int __init btrfs_root_walk_init(void)
{
    struct path sys_path;
    struct btrfs_fs_info *fs_info;
    struct btrfs_path *bpath;
    struct btrfs_key key, found_key;
    int ret, count = 0;

    ret = kern_path(mnt_path, LOOKUP_FOLLOW, &sys_path);
    if (ret)
        return ret;

    if (sys_path.dentry->d_sb->s_magic != BTRFS_SUPER_MAGIC) {
        pr_err("btrfs_002: %s is not Btrfs\n", mnt_path);
        path_put(&sys_path);
        return -EINVAL;
    }

    fs_info = sys_path.dentry->d_sb->s_fs_info;
    bpath = kzalloc(sizeof(*bpath), GFP_KERNEL);
    if (!bpath) {
        path_put(&sys_path);
        return -ENOMEM;
    }

    key.objectid = 0;
    key.type = BTRFS_ROOT_ITEM_KEY;
    key.offset = 0;

    while (count < 16) {
        ret = btrfs_search_slot(NULL, fs_info->tree_root, &key, bpath, 0, 0);
        if (ret < 0) 
            break;

	if (bpath->slots[0] >= btrfs_header_nritems(bpath->nodes[0])) {
            btrfs_release_path(bpath);
            break;
        }

        btrfs_item_key_to_cpu(bpath->nodes[0], &found_key, bpath->slots[0]);
        pr_info("btrfs_003: Root item [%d] objectid=%llu type=%u offset=%llu\n",
                count++, found_key.objectid, found_key.type, found_key.offset);

        /* Always release locks before moving on to the next search */
        btrfs_release_path(bpath);

        if (found_key.objectid == (u64)-1)
            break;

        key.objectid = found_key.objectid + 1;
        key.type = BTRFS_ROOT_ITEM_KEY;
        key.offset = 0;
    }

    kfree(bpath);
    path_put(&sys_path);
    return 0;
}

static void __exit btrfs_root_walk_exit(void)
{
    pr_info("btrfs_003: Unloaded btrfs root walk\n");
}

module_init(btrfs_root_walk_init);
module_exit(btrfs_root_walk_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Karthick Kumaran");
MODULE_DESCRIPTION("Walk Btrfs root tree items using btrfs_release_path");
