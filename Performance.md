# FastBuffer 2.9.0-rc.1 measurements

Actual encoded 64-element Int16 packets with a VarUInt count:

| Pattern | RC.1 2.8 adaptive | New CompactArray | Reduction |
|---|---:|---:|---:|
| Four runs | 99 B | 13 B | 86.9% |
| Arithmetic ramp | 52 B | 5 B | 90.4% |
| Four-value cycle | 99 B | 26 B | 73.7% |
| Constant | 4 B | 4 B | 0% |
| Full-range random fixture | 130 B | 130 B | 0% |

All integer values are lossless. The new encoder uses the same adaptive candidates and only chooses a smaller mode, so the array payload never expands relative to the same AdaptiveArray descriptor. Tagged schema overhead is unchanged in length, but the tag changes.

## Paired local timing

Native Luau 0.750, shared Linux host, 20 alternating batches per variant after warm-up, 3,000 calls per array benchmark and 10,000 calls per pool benchmark. Median of batch means, ns/op, rounded. These are directional microbenchmarks, not network time.

| Workload | RC.1 2.8 adaptive | CompactArray 2.9 |
|---|---:|---:|
| Runs encode | 3,656 | 2,459 |
| Runs decode | 3,800 | 1,236 |
| Ramp encode | 2,405 | 2,438 |
| Ramp decode | 1,429 | 868 |
| Cycle encode | 3,749 | 8,976 |
| Cycle decode | 3,793 | 4,351 |
| Constant encode | 1,510 | 1,443 |
| Constant decode | 538 | 550 |
| Random encode | 2,063 | 7,358 |
| Random decode | 1,630 | 1,624 |

Ordinary AdaptiveArray random encode (same descriptor): 2,163 → 2,114 ns. Fixed pooled snapshot + release: 457 → 564 ns, the cost of validation before borrowing. The optional dictionary and candidate scan have CPU/allocation costs; AdaptiveArray is preferable for high-entropy data and when bandwidth savings are not useful. Small timing differences are not statistically significant.

The retained historical `Benchmarks.tsv` is for v2.8.0-rc.1, not a new full function sweep. New benchmark details are in `results/rc29/bench.log` and `qa/RC29Bench.luau`. Earlier full measurements are archived in [Performance-2.8.0-rc.1.md](Performance-2.8.0-rc.1.md).
