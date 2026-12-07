/*
 * Copy-On-Write Extent sharing (FICLONERANGE)
 * Demonstrates reflink cloning in userspace, sharing physical extents on Btrfs
 * without duplicating disk blocks until a write occurs
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/fs.h>

int main(int argc, char **argv)
{
    int src_fd, dst_fd;
    struct file_clone_range range;
    char buf[4096];

    if (argc != 3) {
        fprintf(stderr, "Usage: %s <src_file_on_btrfs> <dst_clone_file>\n", argv[0]);
        return 1;
    }

    src_fd = open(argv[1], O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (src_fd < 0) {
        perror("open src");
        return 1;
    }

    memset(buf, 'B', sizeof(buf));
    if (write(src_fd, buf, sizeof(buf)) != sizeof(buf)) {
        perror("write src");
        close(src_fd);
        return 1;
    }
    fsync(src_fd);

    dst_fd = open(argv[2], O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (dst_fd < 0) {
        perror("open dst");
        close(src_fd);
        return 1;
    }

    memset(&range, 0, sizeof(range));
    range.src_fd = src_fd;
    range.src_offset = 0;
    range.src_length = sizeof(buf);
    range.dest_offset = 0;

    if (ioctl(dst_fd, FICLONERANGE, &range) < 0) {
        perror("FICLONERANGE");
        close(dst_fd);
        close(src_fd);
        return 1;
    }

    printf("[+] Successfully clone %zu bytes from %s -> %s via CoW reflink!\n",
           sizeof(buf), argv[1], argv[2]);

    close(dst_fd);
    close(src_fd);
    return 0;
}
