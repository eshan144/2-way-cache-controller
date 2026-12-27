# Two-Way Set-Associative Cache Controller

[Verification tests (PDF)](cache_verification_tests.pdf) · [RTL](rtl/) · [Testbench](tb/)

A 32-bit cache controller implemented in SystemVerilog, verified with deterministic and randomized testbenches.

## 1. Project Overview

| Parameter        | Value         |
|------------------|---------------|
| Address Width    | 32 bits       |
| CPU Data Width   | 32 bits       |
| Cache Size       | 8 KB          |
| Block Size       | 32 bytes      |
| Associativity    | 2-way         |
| Number of Sets   | 128           |
| Memory Interface | 256-bit (full cache line) |

The cache sits between a 32-bit CPU interface (`cpu_valid`, `cpu_write`, `cpu_addr`, `cpu_wdata`, `cpu_ready`, `cpu_rdata`) and a 256-bit memory interface (`mem_valid`, `mem_write`, `mem_addr`, `mem_wdata`, `mem_ready`, `mem_rdata`).

## 2. Cache Architecture

### Address Breakdown

A 32-bit address is split into three fields by `rtl/address_decoder.sv`:

| Field  | Bits     | Width | Description                          |
|--------|----------|-------|--------------------------------------|
| Tag    | [31:12]  | 20    | Identifies the memory block          |
| Index  | [11:5]   | 7     | Selects one of 128 sets              |
| Offset | [4:0]    | 5     | Byte within the 32-byte block        |

### 2-Way Organization

Each of the 128 sets contains two ways (way 0 and way 1). On a cache miss, the controller selects a victim way using the LRU bit and replaces that entry. Compared with a direct-mapped cache of the same size, 2-way associativity reduces conflict misses by allowing two blocks with the same index to coexist.

### Tag Array (`rtl/tag_array.sv`)

Stores per-entry metadata for both ways across all 128 sets:

- **Tag**: 20-bit address tag.
- **Valid bit**: Indicates whether the entry holds meaningful data. Cleared on reset.
- **Dirty bit**: Indicates whether the entry has been modified since the last memory refill. Cleared on reset.

Reads are synchronous (registered on `posedge clk`). Writes are also synchronous and are gated by `wr_en`.

### Data Array (`rtl/data_array.sv`)

Stores the actual memory contents. Organized as 128 sets x 2 ways x 8 words per block (each word is 32 bits, totaling 256 bits per block).

- **Not initialized on reset** -- the valid bit in the tag array is the source of truth.
- Supports two access granularities:
  - **Word access** (32 bits): used for CPU reads/writes to individual words within a block.
  - **Block access** (256 bits): used for full cache-line refills from memory and write-backs to memory.

### LRU Array (`rtl/lru_array.sv`)

Stores one bit per set (128 bits total). For 2-way associativity, a single bit is sufficient:

- If way 0 was last accessed, the LRU bit is `1` (way 1 is the victim).
- If way 1 was last accessed, the LRU bit is `0` (way 0 is the victim).

The LRU bit is updated on every cache access (hit or fill) to point to the opposite way as the next victim.

## 3. Write Policy

The cache uses **write-back** with **write-allocate**.

| Scenario       | Behavior                                                                 |
|----------------|--------------------------------------------------------------------------|
| Read hit       | Data is read from the cache and returned to the CPU.                     |
| Write hit      | Data is written into the cache and the dirty bit is set. No memory write occurs. |
| Read miss      | The victim way is checked. If dirty, it is written back to memory first. The requested block is then fetched from memory, filled into the cache, and returned to the CPU. |
| Write miss     | The block is first allocated in the cache (fetched from memory), then the write word is merged into the block and the dirty bit is set. This is write-allocate behavior. |

## 4. Controller FSM

The cache controller (`rtl/cache_top.sv`) is a 10-state FSM:

| State             | Description                                                                                      |
|-------------------|--------------------------------------------------------------------------------------------------|
| `IDLE`            | Waits for a valid CPU request. Captures the request address, write flag, and write data.         |
| `CHECK_TAG`       | Reads the tag array for the indexed set and evaluates hit/miss. Selects a victim way on miss.    |
| `CACHE_HIT`       | On a write hit: updates the data word, sets the dirty bit, and proceeds to RESPOND. On a read hit: transitions to CACHE_HIT_READ. |
| `CACHE_HIT_READ`  | Reads the requested word from the data array for a read hit.                                     |
| `CACHE_MISS`      | If the victim way is valid and dirty, transitions to WRITE_BACK. Otherwise, skips to MEMORY_READ. |
| `WRITE_BACK`      | Initiates write-back of a dirty victim block to memory.                                         |
| `WRITE_BACK_READ` | Handles the required data-array/memory sequencing for the write-back before continuing to the memory refill. |
| `MEMORY_READ`     | Drives the memory interface with the new block address. Waits for `mem_ready` to receive the fetched block. |
| `CACHE_FILL`      | Writes the fetched block into the victim way. On a write, merges the CPU write word into the block and sets dirty. Updates the LRU bit. |
| `RESPOND`         | Asserts `cpu_ready` and drives `cpu_rdata`. Returns to IDLE.                                      |

## 5. Randomized Verification

The randomized verification flow chains three components and uses a **fixed seed of 42** for full reproducibility. Rerunning the generator with the same seed produces the same 500-operation workload.

1. **`verification/generate_tests.py`** -- Python script that produces randomized cache operations.
   - Generates exactly **500 operations** (reads and writes mixed).
   - All addresses are **4-byte aligned**.
   - Uses `SEED = 42` so rerunning produces identical output.
   - Intentionally exercises:
     - Repeated addresses (15% target previously used addresses).
     - Same-block accesses (15% access different words within the same 32-byte block).
     - Same-set conflicts (20% use different tags that map to the same cache set).
     - Random addresses (30%).
     - Write-then-conflict patterns (20%: a write followed by a read to a conflicting address in the same set).
   - Output: `verification/tests.txt`.

2. **`verification/tests.txt`** -- Plain-text file containing the 500 generated operations, one per line (`R <address>` or `W <address> <data>`).

3. **`tb/cache_top_tb.sv`** -- File-driven verification testbench.
   - Reads operations from `verification/tests.txt` and drives them through the cache controller against a simulated backing memory with configurable latency (default: 3 cycles).
   - This is **not** a deterministic testbench; its behavior is entirely determined by the file contents.
   - Reports a PASS/FAIL summary: 500 operations issued, 500 completed, 0 failures.

**Current result**: 500 operations issued, 500 completed, 0 failures -- PASS.

## 6. Waveform Verification

`tb/cache_waveform_tb.sv` is a deterministic testbench containing **9 hand-written transactions** across **6 scenarios**:

| # | Scenario | Transactions |
|---|---|---|
| 1 | Read miss / refill | 1 |
| 2 | Read hit | 1 |
| 3 | Write hit / dirty | 1 |
| 4 | Write miss / write-allocate | 1 |
| 5 | LRU replacement | 2 |
| 6 | Dirty write-back + refill | 3 |

The testbench generates `cache_waveform.vcd` via `$dumpfile`/`$dumpvars`. Open it in GTKWave to inspect signal waveforms:

```
gtkwave cache_waveform.vcd
```

## 7. Running the Project

All commands assume Icarus Verilog (`iverilog`, `vvp`), Python 3, and GTKWave are on your PATH.

### Generate the 500 randomized tests

```powershell
python verification\generate_tests.py
```

### Run the file-driven randomized testbench

```powershell
iverilog -o cache_tb.out -g2012 rtl/address_decoder.sv rtl/tag_array.sv rtl/data_array.sv rtl/lru_array.sv rtl/cache_top.sv tb/cache_top_tb.sv
vvp cache_tb.out
```

### Run the deterministic waveform testbench

```powershell
iverilog -o cache_waveform_tb.out -g2012 rtl/address_decoder.sv rtl/tag_array.sv rtl/data_array.sv rtl/lru_array.sv rtl/cache_top.sv tb/cache_waveform_tb.sv
vvp cache_waveform_tb.out
```

### Open the waveform in GTKWave

```powershell
gtkwave cache_waveform.vcd
```

## 8. Verification Results

| Test Suite | Scope | Completed | Failures | Result |
|---|---|---:|---:|---|
| Randomized verification | 500 Python-generated operations | 500 | 0 | PASS |
| Waveform verification | 9 deterministic transactions / 6 scenarios | Complete | 0 | OK |

## 9. Project Structure

```
twoway-cache-controller/
├── rtl/
│   ├── address_decoder.sv    # Splits 32-bit address into tag, index, offset
│   ├── cache_top.sv          # Top-level cache controller with 10-state FSM
│   ├── tag_array.sv          # Tag, valid, and dirty storage per set/way
│   ├── data_array.sv         # Block and word data storage per set/way
│   └── lru_array.sv          # 1-bit LRU per set
├── tb/
│   ├── cache_top_tb.sv       # File-driven testbench (reads verification/tests.txt)
│   └── cache_waveform_tb.sv  # Deterministic waveform testbench (generates VCD)
├── verification/
│   ├── generate_tests.py     # Python script: generates 500 randomized operations
│   └── tests.txt             # Generated test file consumed by the testbench
└── README.md
```
