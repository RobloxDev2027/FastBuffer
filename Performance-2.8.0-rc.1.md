# Measurements on a shared Linux host

Each paired row has 100 alternating batches of 10,000 calls per implementation after warm-up. Values are median ns per call computed from batch averages. Timing noise is visible in the independent sweeps. Use the alternating pairs for comparisons. The final row compares fresh v2.7 output with reused RC output.

| Workload | 2.7 | RC | Elapsed time change |
|---|---:|---:|---:|
| Random row, fresh | 760.7 | 762.7 | +0.3% |
| Delta encode | 1194.7 | 1298.6 | +8.7% |
| Delta decode | 903.7 | 1073.9 | +18.8% |
| Eight adaptive integers, encode | 978.4 | 891.2 | −8.9% |
| Nested dynamic table size | 1577.7 | 945.7 | −40.1% |
| Random row, reuse | 784.4 | 671.1 | −14.4% |

The delta path pays for validation and isolation. More fields can be included. Compare results/paired.log columns workload, implementation (1 old and 2 RC), median, p95 and p99. The full sweeps use separate processes and overlapped other jobs. Do not interpret small changes as reliable speedups. Full results include slower paths. Percentiles describe batch means, not individual requests.

## Z and native buffer comparisons

The rotated five-field workload uses 256 rows, one million calls per variant and 10,000 warm-up calls per variant. See results/z.log for the actual medians. RC tagged, RC headerless and Z payloads use 13, 9 and 9 bytes. Headerless encode took 282.7 ns versus 320.8 for Z. Decode took 347.0 versus 461.1 ns. Preallocated writes were effectively tied at 214.4 and 214.2 ns. Validation and wire formats differ. Native raw UInt32 write/read took 13.65/15.21 ns, compared with 49.25/41.60 ns for the checked RC wrappers including cursor reset. These measurements apply to these inputs only.

## Memory and packet size

Memory.luau sampled every 100 operations for a million selected rows on a two-field layout. Fresh output had a sampled peak increase of 825 KiB and 880 downward heap steps. Reuse showed 0 KiB sampled increase and zero drops. Both ended at zero incremental KiB after forced collection. Fresh clones one result table per call and reuse creates no result table. A final collection took 0.081 and 0.450 ms respectively. Heap drops are a proxy, not an exact GC count. Allocator bytes per call, automatic GC pause time and per-function retained memory were not measured.

Density.luau compares 64 Int16 values. Actual adaptive and packed sizes were 2 vs 129 bytes for zeroes, 52 vs 129 for a ramp, and 130 vs 129 for random data. Modeled run lengths used 12 bytes on four runs versus 99 adaptive. A modeled dictionary used 25 on a four-value cycle versus 99 adaptive. These alternative estimates omit mode tags and processing costs. No extra wire modes shipped. Relative coding and fixed packing remain available. Repeated array planning in nested codecs, sparse change masks, automatic snapshot selection and further caches remain follow-up work. Callers can compare deltaSize and size and explicitly identify the selected mode. Avoid caching mutable record contents.
