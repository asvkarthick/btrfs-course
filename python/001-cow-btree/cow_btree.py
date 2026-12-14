#!/usr/bin/env python3
"""cow_btree.py: a toy copy-on-write B+tree that behaves like btrfs metadata.

It models, in ~300 lines, the ideas the real filesystem is built on:
  * every modification copies the whole root-to-leaf path (never overwrite in place)
    ... unless the block was already copied in THIS transaction (gen == transid)
  * a "superblock" pointing at the root is switched atomically at commit
    -> a crash before commit simply leaves the old, consistent tree
  * snapshots = a second root pointing at the same root block (refcount 2)
  * lazy reference counting: when a shared block is COWed, its children get +1 ref
    (btrfs: update_ref_for_cow), so sharing is pushed down only along modified paths
  * blocks are freed when their reference count drops to zero - but only at COMMIT:
    until then the old copies are "pinned" because the committed tree still uses them

usage: python3 cow_btree.py            run the guided demo
       python3 cow_btree.py --fanout 3  smaller nodes -> deeper trees
"""
import argparse
import bisect
import copy


class Block:
    def __init__(self, bid, gen, leaf):
        self.bid, self.gen, self.leaf = bid, gen, leaf
        self.keys = []          # leaf: item keys      node: first key of each child
        self.vals = []          # leaf: item values    node: child block ids
        self.refs = 1


class Store:
    """The 'disk': block id -> Block, plus an allocator and statistics."""

    def __init__(self):
        self.blocks, self.next_id = {}, 1
        self.allocated = self.freed = 0

    def alloc(self, gen, leaf):
        b = Block(self.next_id, gen, leaf)
        self.blocks[b.bid] = b
        self.next_id += 1
        self.allocated += 1
        return b

    def free(self, bid):
        b = self.blocks[bid]
        b.refs -= 1
        if b.refs == 0:
            if not b.leaf:
                for c in b.vals:
                    self.free(c)
            del self.blocks[bid]
            self.freed += 1


class FS:
    def __init__(self, fanout=4):
        self.store = Store()
        self.fanout = fanout
        self.transid = 1
        root = self.store.alloc(self.transid, leaf=True)
        self.roots = {"FS_TREE": root.bid}            # in-memory (running transaction)
        self.pinned = []                              # frees deferred until commit
        self.cow_count = 0
        self.commit()                                 # transaction 1 creates the empty tree

    # ---------------------------------------------------------------- CoW core
    def cow(self, bid):
        """Return a block id that may be modified in the current transaction."""
        b = self.store.blocks[bid]
        if b.gen == self.transid and b.refs == 1:
            return bid                                # already ours: modify in place
        new = self.store.alloc(self.transid, b.leaf)
        new.keys, new.vals = list(b.keys), list(b.vals)
        if not b.leaf:
            for c in b.vals:                          # children now have one more parent
                self.store.blocks[c].refs += 1
        self.pinned.append(bid)                       # drop the old copy AT COMMIT
        self.cow_count += 1
        return new.bid

    def insert(self, tree, key, val):
        """Insert/overwrite key in `tree`, COWing the path root->leaf."""
        root = self.cow(self.roots[tree])
        self.roots[tree] = root
        split = self._insert(root, key, val)
        if split:                                     # root split: tree grows by one level
            new_root = self.store.alloc(self.transid, leaf=False)
            new_root.keys = [self.store.blocks[root].keys[0], split[0]]
            new_root.vals = [root, split[1]]
            self.roots[tree] = new_root.bid

    def _insert(self, bid, key, val):
        b = self.store.blocks[bid]
        if b.leaf:
            i = bisect.bisect_left(b.keys, key)
            if i < len(b.keys) and b.keys[i] == key:
                b.vals[i] = val
                return None
            b.keys.insert(i, key)
            b.vals.insert(i, val)
        else:
            i = max(0, bisect.bisect_right(b.keys, key) - 1)
            child = self.cow(b.vals[i])               # path copy, one level down
            b.vals[i] = child
            b.keys[i] = min(b.keys[i], key)
            split = self._insert(child, key, val)
            if split:
                b.keys.insert(i + 1, split[0])
                b.vals.insert(i + 1, split[1])
        if len(b.keys) > self.fanout:                 # split in half
            right = self.store.alloc(self.transid, b.leaf)
            mid = len(b.keys) // 2
            right.keys, right.vals = b.keys[mid:], b.vals[mid:]
            b.keys, b.vals = b.keys[:mid], b.vals[:mid]
            return right.keys[0], right.bid
        return None

    def lookup(self, tree, key, committed=False):
        store = self.disk[1] if committed else self.store
        bid = (self.disk[0] if committed else self.roots)[tree]
        while True:
            b = store.blocks[bid]
            if b.leaf:
                i = bisect.bisect_left(b.keys, key)
                return b.vals[i] if i < len(b.keys) and b.keys[i] == key else None
            bid = b.vals[max(0, bisect.bisect_right(b.keys, key) - 1)]

    # ---------------------------------------------------------------- transactions
    def commit(self):
        """Atomically publish all roots (= write the superblock), start a new transaction."""
        for bid in self.pinned:                       # now nobody can see the old copies
            self.store.free(bid)
        self.pinned = []
        # "write the superblock": this snapshot of roots+blocks is what survives a crash
        self.disk = (dict(self.roots), copy.deepcopy(self.store))
        self.transid += 1

    def crash(self):
        """Power loss: everything not committed is gone; the old tree is intact."""
        self.roots = dict(self.disk[0])
        self.store = copy.deepcopy(self.disk[1])
        self.pinned = []

    def snapshot(self, src, name):
        root = self.roots[src]
        self.store.blocks[root].refs += 1              # O(1): share the whole tree
        self.roots[name] = root

    def delete_tree(self, name):
        self.pinned.append(self.roots.pop(name))      # freed at commit (btrfs: cleaner thread)

    # ---------------------------------------------------------------- display
    def show(self, title):
        print(f"\n=== {title}  (transid {self.transid}, live blocks {len(self.store.blocks)}, "
              f"allocated {self.store.allocated}, freed {self.store.freed}, pinned {len(self.pinned)})")
        seen = {}
        for name, root in self.roots.items():
            print(f"  {name}:")
            self._show(root, 2, seen, name)

    def _show(self, bid, depth, seen, tree):
        b = self.store.blocks[bid]
        tag = f"[{'leaf' if b.leaf else 'node'} #{bid} gen {b.gen} refs {b.refs}]"
        if bid in seen:
            print("  " * depth + f"{tag} == shared with {seen[bid]} (not expanded)")
            return
        seen[bid] = tree
        if b.leaf:
            print("  " * depth + f"{tag} " + " ".join(f"{k}:{v}" for k, v in zip(b.keys, b.vals)))
        else:
            print("  " * depth + f"{tag} keys {b.keys}")
            for c in b.vals:
                self._show(c, depth + 1, seen, tree)


def pause(msg):
    print(f"\n--- {msg}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fanout", type=int, default=4, help="max items per block")
    a = ap.parse_args()
    fs = FS(a.fanout)

    pause("1) insert 12 keys in one transaction: blocks created in this transaction are "
          "modified in place (gen == transid), so few copies happen")
    for k in range(10, 130, 10):
        fs.insert("FS_TREE", k, f"v{k}")
    print(f"COW copies so far: {fs.cow_count}")
    fs.commit()
    fs.show("after commit 1")

    pause("2) update ONE key in a new transaction: the whole root->leaf path is copied, "
          "everything else is untouched")
    before = fs.cow_count
    fs.insert("FS_TREE", 50, "NEW")
    print(f"COW copies for one update: {fs.cow_count - before} (= tree height)")
    fs.show("uncommitted change")

    pause("3) crash before commit: the superblock still points at the old root")
    print(f"committed value of key 50: {fs.lookup('FS_TREE', 50, committed=True)}  "
          f"in-memory: {fs.lookup('FS_TREE', 50)}")
    fs.crash()
    print(f"after crash + remount, key 50 = {fs.lookup('FS_TREE', 50)}  (old, consistent)")

    pause("4) snapshot = share the root block (refs 2). O(1) no matter how big the tree is")
    fs.snapshot("FS_TREE", "SNAP")
    fs.commit()
    fs.show("after snapshot")

    pause("5) modify the original: shared blocks are COWed and their children gain a ref "
          "(lazy refcounting); unchanged subtrees stay shared")
    fs.insert("FS_TREE", 120, "CHANGED")
    fs.insert("FS_TREE", 125, "added")
    fs.commit()
    fs.show("original and snapshot diverge")
    print(f"\nlookup 120: FS_TREE={fs.lookup('FS_TREE', 120)}  SNAP={fs.lookup('SNAP', 120)}")

    pause("6) delete the snapshot: blocks whose refcount drops to 0 are freed, shared ones survive")
    fs.delete_tree("SNAP")
    fs.commit()
    fs.show("after deleting the snapshot")


if __name__ == "__main__":
    main()

