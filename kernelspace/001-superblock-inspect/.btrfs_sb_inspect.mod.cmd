savedcmd_btrfs_sb_inspect.mod := printf '%s\n'   btrfs_sb_inspect.o | awk '!x[$$0]++ { print("./"$$0) }' > btrfs_sb_inspect.mod
