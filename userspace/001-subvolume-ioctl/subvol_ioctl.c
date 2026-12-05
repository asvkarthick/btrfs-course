#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <sys/ioctl.h>
#include <linux/btrfs.h>
#include <linux/btrfs_tree.h>

int main(int argc, char **argv)
{
    const char *mnt_dir;
    const char *subvol_name;
    int dir_fd, sub_fd;
    struct btrfs_ioctl_vol_args_v2 vol_args;
    struct btrfs_ioctl_ino_lookup_args ino_args;

    if (argc != 3) {
        fprintf(stderr, "Usage: %s <btrfs_mount_dir> <new_subvol_name>\n", argv[0]);
        return 1;
    }

    mnt_dir = argv[1];
    subvol_name = argv[2];

    dir_fd = open(mnt_dir, O_RDONLY | O_DIRECTORY);
    if (dir_fd < 0) {
        perror("open mount dir");
        return 1;
    }

    memset(&vol_args, 0, sizeof(vol_args));
    strncpy(vol_args.name, subvol_name, BTRFS_SUBVOL_NAME_MAX);

    if (ioctl(dir_fd, BTRFS_IOC_SUBVOL_CREATE_V2, &vol_args) < 0) {
        perror("BTRFS_IOC_SUBVOL_CREATE_V2");
        close(dir_fd);
        return 1;
    }
    printf("[+] Created subvolume '%s' inside %s\n", subvol_name, mnt_dir);

    /* Open newly created subvolume and query its B-tree root objectid */
    sub_fd = openat(dir_fd, subvol_name, O_RDONLY | O_DIRECTORY);
    if (sub_fd < 0) {
        perror("openat subvolume");
        close(dir_fd);
        return 1;
    }

    memset(&ino_args, 0, sizeof(ino_args));
    ino_args.objectid = BTRFS_FIRST_FREE_OBJECTID;

    if (ioctl(sub_fd, BTRFS_IOC_INO_LOOKUP, &ino_args) < 0) {
        perror("BTRFS_IOC_INO_LOOKUP");
    } else {
        printf("[+] Subvolume '%s' Root Tree ID: %llu\n",
               subvol_name, (unsigned long long)ino_args.treeid);
    }

    close(sub_fd);
    close(dir_fd);
    return 0;
}
