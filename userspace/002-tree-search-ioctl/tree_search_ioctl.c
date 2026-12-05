/*
 * Querying Kernel B-Trees from userspace (BTRFS_IOC_TREE_SEARCH)
 * Demonstrates how tools like 'btrfs inspect-internal dump-tree' read B-tree
 * keys directly from the kernel without writing a kernel module
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/btrfs.h>
#include <linux/btrfs_tree.h>

int main(int argc, char **argv)
{
    int fd;
    struct btrfs_ioctl_search_args args;
    struct btrfs_ioctl_search_key *sk = &args.key;
    struct btrfs_ioctl_search_header *sh;
    unsigned long offset = 0;

    if (argc != 2) {
        fprintf(stderr, "Usage: %s <btrfs_mount_dir>\n", argv[0]);
        return 1;
    }

    fd = open(argv[1], O_RDONLY | O_DIRECTORY);
    if (fd < 0) {
        perror("open");
        return 1;
    }

    memset(&args, 0, sizeof(args));
    sk->tree_id = BTRFS_ROOT_TREE_OBJECTID;
    sk->min_objectid = 0;
    sk->max_objectid = (uint64_t)-1;
    sk->min_type = BTRFS_ROOT_ITEM_KEY;
    sk->max_type = BTRFS_ROOT_ITEM_KEY;
    sk->min_offset = 0;
    sk->max_offset = (uint64_t)-1;
    sk->min_transid = 0;
    sk->max_transid = (uint64_t)-1;
    sk->nr_items = 32;

    if (ioctl(fd, BTRFS_IOC_TREE_SEARCH, &args) < 0) {
        perror("BTRFS_IOC_TREE_SEARCH requires CAP_SYS_ADMIN / root");
        close(fd);
        return 1;
    }

    printf("[+] BTRFS_IOC_TREE_SEARCH returned %u root items:\n", sk->nr_items);
    for (uint32_t i = 0; i < sk->nr_items; i++) {
        sh = (struct btrfs_ioctl_search_header*)(args.buf + offset);
        printf("  Item %2u: objectid=%llu type=%u offset=%llu len=%u transid=%llu\n",
               i,
               (unsigned long long)sh->objectid,
               sh->type,
               (unsigned long long)sh->offset,
               sh->len,
               (unsigned long long)sh->transid);
        offset += sizeof(*sh) + sh->len;
    }

    close(fd);
    return 0;
}
