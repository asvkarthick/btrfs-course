obj-m += btrfs_sb_inspect.o

# Absolute path to your compiled kernel source directory
KDIR := /home/karacademy/workspace/LinuxKernel/linux

ccflags-y += -I$(KDIR)/fs/btrfs

all:
	make -C $(KDIR) M=$(PWD) modules

clean:
	make -C $(KDIR) M=$(PWD) clean
