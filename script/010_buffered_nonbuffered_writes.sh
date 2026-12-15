#!/usr/bin/env bash
set -e

TEST_DIR="/tmp/btrfs_mnt/test"
HTML_OUT="btrfs_io_guide.html"
mkdir -p "$TEST_DIR"

echo "=== Btrfs Buffered vs. Direct (Non-Buffered) I/O Demo ==="

# 1. Buffered Write (Standard write to Linux Page Cache)
echo "[1/3] Running Buffered Write (64MB)..."
BUF_TIME=$( { time dd if=/dev/zero of="$TEST_DIR/buffered.dat" bs=1M count=64 status=none; } 2>&1 | grep real | awk '{print $2}' )

# 2. Buffered Write + fsync (Forces flush from Page Cache to Btrfs storage)
echo "[2/3] Running Buffered Write + fsync (64MB)..."
SYNC_TIME=$( { time dd if=/dev/zero of="$TEST_DIR/buffered_sync.dat" bs=1M count=64 conv=fdatasync status=none; } 2>&1 | grep real | awk '{print $2}' )

# 3. Non-Buffered / Direct Write (Bypasses Page Cache via O_DIRECT)
# Note: bs=4k or 1M satisfies Btrfs 4096-byte sector alignment requirements
echo "[3/3] Running Non-Buffered Direct Write via O_DIRECT (64MB)..."
DIRECT_TIME=$( { time dd if=/dev/zero of="$TEST_DIR/direct.dat" bs=1M count=64 oflag=direct status=none; } 2>&1 | grep real | awk '{print $2}' )

# Verify Page Cache residency using Python mmap + mincore
CACHE_STATUS=$(python3 - "$TEST_DIR" << 'EOF'
import mmap, os, ctypes, sys

test_dir = sys.argv[1]

def check_cached(path):
    fd = os.open(path, os.O_RDWR)
    size = os.path.getsize(path)
    mm = mmap.mmap(fd, size, access=mmap.ACCESS_WRITE)
    libc = ctypes.CDLL("libc.so.6")
    libc.mincore.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_ubyte)]
    pages = (size + 4095) // 4096
    vec = (ctypes.c_ubyte * pages)()
    addr = ctypes.addressof(ctypes.c_char.from_buffer(mm))
    libc.mincore(addr, size, vec)
    cached_pages = sum(1 for b in vec if b & 1)
    mm.close()
    os.close(fd)
    return f"{cached_pages}/{pages} pages in RAM"

print(f"buffered.dat: {check_cached(os.path.join(test_dir, 'buffered.dat'))}<br>")
print(f"direct.dat: {check_cached(os.path.join(test_dir, 'direct.dat'))}")
EOF
)

# Clean up test files
rm -rf "$TEST_DIR"

# Export details and live results to HTML
cat <<EOF > "$HTML_OUT"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>Linux Btrfs: Buffered vs Non-Buffered Writes</title>
<style>
  body { font-family: system-ui, -apple-system, sans-serif; line-height: 1.6; max-width: 850px; margin: 40px auto; padding: 0 20px; color: #1f2937; }
  h1, h2 { color: #111827; border-bottom: 1px solid #e5e7eb; padding-bottom: 6px; }
  table { width: 100%; border-collapse: collapse; margin: 20px 0; }
  th, td { border: 1px solid #d1d5db; padding: 10px; text-align: left; }
  th { background-color: #f3f4f6; }
  code { background: #f3f4f6; padding: 2px 6px; border-radius: 4px; font-family: monospace; }
  pre { background: #1f2937; color: #f9fafb; padding: 16px; border-radius: 6px; overflow-x: auto; }
  .results { background: #ecfdf5; border-left: 4px solid #10b981; padding: 12px 16px; margin: 20px 0; }
</style>
</head>
<body>

<h1>Linux Btrfs: Buffered vs. Non-Buffered (<code>O_DIRECT</code>) Writes</h1>

<div class="results">
  <strong>Live Benchmark Results (64 MB Write):</strong><br>
  • Buffered Write (RAM Page Cache only): <code>$BUF_TIME</code><br>
  • Buffered Write + <code>fdatasync</code> (Flushed to disk): <code>$SYNC_TIME</code><br>
  • Non-Buffered Write (<code>oflag=direct</code>): <code>$DIRECT_TIME</code><br><br>
  <strong>Page Cache Verification:</strong><br>
  $CACHE_STATUS
</div>

<h2>1. How They Work in Btrfs</h2>
<table>
  <tr>
    <th>Attribute</th>
    <th>Buffered I/O (Default)</th>
    <th>Non-Buffered I/O (<code>O_DIRECT</code>)</th>
  </tr>
  <tr>
    <td><strong>Page Cache</strong></td>
    <td>Data is written to kernel RAM first and flushed asynchronously.</td>
    <td>Bypasses kernel RAM; transfers directly between user buffer and block device.</td>
  </tr>
  <tr>
    <td><strong>Btrfs Compression</strong></td>
    <td><strong>Active</strong> (compresses dirty pages before writing extents).</td>
    <td><strong>Bypassed</strong> (writes uncompressed blocks directly).</td>
  </tr>
  <tr>
    <td><strong>Alignment</strong></td>
    <td>Any byte size or memory alignment allowed.</td>
    <td>Must align to filesystem sector size (typically 4096 bytes).</td>
  </tr>
  <tr>
    <td><strong>CoW &amp; Checksums</strong></td>
    <td>Executed during background writeback.</td>
    <td>Executed synchronously per write (unless <code>nodatacow</code> is enabled).</td>
  </tr>
</table>

<h2>2. When to Use Each</h2>
<h3>Use Buffered Writes When:</h3>
<ul>
  <li>You want Btrfs transparent compression (<code>compress=zstd</code>) or delayed allocation.</li>
  <li>Your application performs frequent, small writes (e.g., logging, config files).</li>
  <li>Recently written files will be read again soon (hot cache hits).</li>
</ul>

<h3>Use Non-Buffered (<code>O_DIRECT</code>) Writes When:</h3>
<ul>
  <li>Running databases (PostgreSQL, InnoDB) that manage their own internal buffer pools to prevent double-caching.</li>
  <li>Performing large sequential transfers (backups, video rendering) that would otherwise pollute the OS page cache.</li>
  <li>Testing raw storage hardware throughput. <em>Note: Pair with <code>chattr +C</code> (NoCoW) for VM images or heavy random-write databases on Btrfs.</em></li>
</ul>

<h2>3. C / System Call Example</h2>
<pre>// Buffered Write
int fd_buf = open("file.dat", O_WRONLY | O_CREAT, 0644);
write(fd_buf, buffer, size);

// Non-Buffered Write (Requires 4096-byte aligned buffer, offset, and size)
void *aligned_buf;
posix_memalign(&amp;aligned_buf, 4096, 4096);
int fd_dir = open("file.dat", O_WRONLY | O_CREAT | O_DIRECT, 0644);
write(fd_dir, aligned_buf, 4096);</pre>

</body>
</html>
EOF

echo "Done! Exported report to: $(realpath "$HTML_OUT")"

