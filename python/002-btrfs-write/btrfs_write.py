import os
import mmap
import time

TEST_DIR = "/tmp/btrfs_mnt"
BLOCK_SIZE = 4096   # 4KB alignment required for O_DIRECT
NUM_BLOCKS = 25600  # 25600 * 4KB = 100 MB total data

def test_buffered_write(filepath):
    data = b"A" * BLOCK_SIZE

    start_time = time.perf_counter()

    fd = os.open(filepath, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o644)
    for _ in range(NUM_BLOCKS):
        os.write(fd, data)

    syscall_time = time.perf_counter() - start_time
    os.fsync(fd)
    total_time = time.perf_counter() - start_time
    os.close(fd)

    print(f"[Buffered] Syscall return time: {syscall_time:.4f}s | Total time (with fsync): {total_time:.4f}s")

def test_direct_write(filepath):
    buf = mmap.mmap(-1, BLOCK_SIZE)
    buf.write(b"B" * BLOCK_SIZE)

    start_time = time.perf_counter()

    fd = os.open(filepath, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_DIRECT, 0o644)
    for _ in range(NUM_BLOCKS):
        os.write(fd, buf)

    total_time = time.perf_counter() - start_time
    os.close(fd)
    buf.close()

    print(f"[Direct] Total write time (bypasses cache): {total_time:.4f}s")

if __name__ == "__main__":
    if not os.path.exists(TEST_DIR):
        print(f"Please update TEST_DIR to a valid Btrfs directory")
        exit(1)

    buf_file = os.path.join(TEST_DIR, "buffered.dat")
    dir_file = os.path.join(TEST_DIR, "direct.dat")

    print(f"Writing { (BLOCK_SIZE * NUM_BLOCKS) / (1024*1024):.0f} MB to {TEST_DIR}\n")
    test_buffered_write(buf_file)
    test_direct_write(dir_file)

    os.remove(buf_file)
    os.remove(dir_file)
