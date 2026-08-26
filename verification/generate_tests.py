#!/usr/bin/env python3
"""Generate randomized cache test operations for the two-way set-associative cache."""

import random

SEED = 42
NUM_TESTS = 500

# Cache parameters (matching RTL)
BLOCK_SIZE = 32
NUM_SETS = 128
OFFSET_BITS = 5
INDEX_BITS = 7
TAG_BITS = 20

def make_addr(tag, index, offset):
    return (tag << (INDEX_BITS + OFFSET_BITS)) | (index << OFFSET_BITS) | offset

def random_tag(rng):
    return rng.getrandbits(TAG_BITS)

def random_index(rng):
    return rng.getrandbits(INDEX_BITS)

def random_offset(rng):
    return rng.getrandbits(OFFSET_BITS) & 0x1C  # 4-byte aligned (bottom 2 bits cleared)

def random_word_offset(rng):
    return rng.getrandbits(3)  # 8 words per block (32 bytes / 4 bytes)

def random_data(rng):
    return rng.getrandbits(32)

def main():
    rng = random.Random(SEED)
    tests = []
    used_addrs = []
    set_map = {}  # index -> list of addresses

    while len(tests) < NUM_TESTS:
        r = rng.random()
        addr = 0

        if r < 0.15 and used_addrs:
            # 15%: Repeated address (read or write a previously used address)
            addr = rng.choice(used_addrs)
            if rng.random() < 0.3:
                tests.append(f"W {addr:08X} {random_data(rng):08X}")
            else:
                tests.append(f"R {addr:08X}")

        elif r < 0.30 and used_addrs:
            # 15%: Multiple words within the same 32-byte block
            base_addr = rng.choice(used_addrs)
            tag = base_addr >> (INDEX_BITS + OFFSET_BITS)
            index = (base_addr >> OFFSET_BITS) & ((1 << INDEX_BITS) - 1)
            word_off = random_word_offset(rng)
            addr = make_addr(tag, index, word_off * 4)
            if rng.random() < 0.4:
                tests.append(f"W {addr:08X} {random_data(rng):08X}")
            else:
                tests.append(f"R {addr:08X}")

        elif r < 0.50 and set_map:
            # 20%: Different tags mapping to the same cache set
            idx = rng.choice(list(set_map.keys()))
            tag = random_tag(rng)
            addr = make_addr(tag, idx, random_offset(rng))
            if rng.random() < 0.3:
                tests.append(f"W {addr:08X} {random_data(rng):08X}")
            else:
                tests.append(f"R {addr:08X}")

        elif r < 0.80:
            # 30%: Random addresses
            tag = random_tag(rng)
            idx = random_index(rng)
            addr = make_addr(tag, idx, random_offset(rng))
            if rng.random() < 0.25:
                tests.append(f"W {addr:08X} {random_data(rng):08X}")
            else:
                tests.append(f"R {addr:08X}")

        else:
            # 20%: Write followed by conflicting address (different tag, same set)
            idx = random_index(rng)
            tag1 = random_tag(rng)
            addr = make_addr(tag1, idx, random_offset(rng))
            tests.append(f"W {addr:08X} {random_data(rng):08X}")
            tag2 = random_tag(rng)
            while tag2 == tag1:
                tag2 = random_tag(rng)
            addr2 = make_addr(tag2, idx, random_offset(rng))
            tests.append(f"R {addr2:08X}")
            used_addrs.append(addr2)
            idx_key = (addr2 >> OFFSET_BITS) & ((1 << INDEX_BITS) - 1)
            set_map.setdefault(idx_key, []).append(addr2)
            continue

        used_addrs.append(addr)
        idx_key = (addr >> OFFSET_BITS) & ((1 << INDEX_BITS) - 1)
        set_map.setdefault(idx_key, []).append(addr)

    tests = tests[:NUM_TESTS]

    with open("verification/tests.txt", "w") as f:
        for t in tests:
            f.write(t + "\n")

    num_reads = sum(1 for t in tests if t.startswith("R "))
    num_writes = sum(1 for t in tests if t.startswith("W "))
    print(f"Generated {len(tests)} test operations -> verification/tests.txt")
    print(f"  Reads:  {num_reads}")
    print(f"  Writes: {num_writes}")
    print("\nFirst 10 operations:")
    for t in tests[:10]:
        print(t)

if __name__ == "__main__":
    main()
