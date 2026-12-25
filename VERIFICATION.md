# FastBuffer v2.9.0-rc.1 verification

**Release candidate.** The saved FastBuffer v2.8.0 ZIP exactly matched the archive on GitHub, and the baseline module matched the public `RobloxDev2027/FastBuffer` main commit `b5aa2554a0089d1d032f80558627f8de27740d1f`. The RC.1 candidate was built locally from that source; GitHub was not modified.

## Fresh tests

| Check | Result |
|---|---|
| Native Check.luau | 10,371,072 counted checks, including exhaustive half patterns and mixed widths |
| Native CompactStress.luau | 102,400 seeded cases; 716,804 counted checks |
| Interpreted CompactStress.luau | Same 102,400 cases and 716,804 checks passed |
| New focused RC29 suite | 8 named cases passed in interpreter and native |
| Fuzz.luau | 100,000 seeded iterations + 50,000 pool leases passed |
| Boundary, memory and density scripts | Passed |
| All 11 inherited legacy QA scripts | Passed |
| Unified correctness suites via Lune 0.11.2 Roblox type bindings | 11 passed, 0 failed, including one million PackedArray and one million AdaptiveArray round trips |
| SpatialCheck | Passed |
| Module and unified test compilation | Passed |
| Standalone analyzer | 48 diagnostics in both baseline and candidate, unknown Roblox globals/types only |
| Studio model source equality and archive integrity | Verified |

The compact stress workload tests all signed and unsigned widths 1–32, VarUInt and 8/16/32-bit count prefixes, random values, constants, runs, ramps, repeating palettes, and extrema. It checks byte-exact old AdaptiveArray wire output, no increase in CompactArray payload size, lossless round trips, bounded stream offsets and truncation rejection. Mode selection counts in the final native run: 14,535 run, 13,584 ramp, 30,548 dictionary. Separate focused tests exercise 4096 items, 256-entry dictionaries and >256-entry fallback, 32-bit endpoints, malformed modes, nonzero padding, duplicate dictionary entries and out-of-range indices.

The 10,371,072 and 716,804 counted assertions are correlated cases, not separate unique scenarios. Repeating the same seed in interpreter/native verifies reproducibility rather than doubling unique coverage. The previous full 185-function benchmark and report remain historical; the current update adds paired workload measurements rather than claiming a new exhaustive sweep.

## Wire compatibility

Existing valid PackedArray, List, AdaptiveArray, schema, batch and delta encodings remain unchanged. The new `CompactArray` descriptor has a distinct schema fingerprint. Its new mode bytes (after the existing count) are:

- 34: pairs of canonical VarUInt run length and value (ZigZag for signed arrays), until the declared element count is satisfied; consecutive runs may not share a value.
- 35: first value (unsigned or ZigZag) and signed ZigZag step; the progression count is implicit. Range is checked before expansion.
- 36: canonical VarUInt distinct count (2–256), values in first appearance order, packed zero-based indices using ceil(log2(distinct count)) bits. All dictionary entries must appear in order of first use; duplicate values, unused entries, excess indices and nonzero final padding are rejected.

No insertions into existing AdaptiveArray mode space are accepted by the existing descriptor. Raw CompactArray can read old adaptive payloads, but older readers must never receive a new mode. Coordinate changes to both endpoints for tagged and headerless routes. See README for examples and Performance.md for measured tradeoffs.

## Reproduce

Run in a development environment using Luau CLI 0.750: copy root `FastBuffer.luau` to `qa/FastBuffer.luau`, change into qa, and run `luau -O2 --codegen Check.luau`, `Fuzz.luau`, `Boundary.luau`, `RC29.luau`, `CompactStress.luau`, `Memory.luau`, `Density.luau`, and `RC29Bench.luau`. Also run the two new suites without `--codegen`. The bundled RC28 module is the exact saved previous source. For the Lune suites copy `../UnifiedTest.server.luau` to `Studio.luau`, execute `python3 Lune.py`, and run `lune run Suite` and `lune run SpatialCheck`. Lune uses Roblox datatype bindings, seeded math.random adapter and no-op waits; it is **not** actual Roblox Studio.

See `results/rc29/` for new evidence, and [historical RC.1 2.8 verification](VERIFICATION-2.8.0-rc.1.md) for older logs. Production Studio, live replication, actual device performance and full strict Roblox type verification remain open.
