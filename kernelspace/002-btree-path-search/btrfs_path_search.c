/*
 * Module 002: B-tree traversal with btrfs_search_slot() and btrfs_release_path()
 * Requires EXPORT_SYMBOL(btrfs_search_slot) and EXPORT_SYMBOL(btrfs_release_path)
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

static int __init btrfs_path_search_init(void)
{
    struct path sys_path;
    struct btrfs_fs_info *fs_info;
    struct btrfs_path *bpath;
    struct btrfs_key key;
    int ret;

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

    /* Search 1: First chunk item in the chunk tree */
    key.objectid = BTRFS_FIRST_CHUNK_TREE_OBJECTID;
    key.type = BTRFS_CHUNK_ITEM_KEY;
    key.offset = 0;

    ret = btrfs_search_slot(NULL, fs_info->chunk_root, &key, bpath, 0, 0);
    if (ret >= 0 && bpath->nodes[0]) {
        pr_info("btrfs_002: Search 1 ret=%d, leaf=%llu, slot=%d, nritems=%u\n",
                ret, bpath->nodes[0]->start, bpath->slots[0],
                btrfs_header_nritems(bpath->nodes[0]));
    }

    /* Unlock extent buffers and drop references before reusing bpath */
    btrfs_release_path(bpath);
    pr_info("btrfs_002: Path released; nodes[0]=%p\n", bpath->nodes[0]);

    /* Search 2: Reuse the same bpath to locate the highest chunk offset */
    key.offset = (u64)-1;
    ret = btrfs_search_slot(NULL, fs_info->chunk_root, &key, bpath, 0, 0);
    if (ret >= 0 && bpath->nodes[0]) {
        pr_info("btrfs_002: Search 2 ret=%d, leaf=%llu, slot=%d\n",
                ret, bpath->nodes[0]->start, bpath->slots[0]);
    }

    btrfs_release_path(bpath);
    kfree(bpath);
    path_put(&sys_path);
    return 0;
}

static void __exit btrfs_path_search_exit(void)
{
    pr_info("btrfs_002: Unloaded btrfs_path_search\n");
}

module_init(btrfs_path_search_init);
module_exit(btrfs_path_search_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Karthick Kumaran");
MODULE_DESCRIPTION("Demonstrate btrfs_search_slot and btrfs_release_path");
