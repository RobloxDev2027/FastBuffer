# Findings and disposition

Locations refer to the original 2.7.0 unless marked RC. The tests under qa use both versions.

| Priority | Function and lines | Evidence and cause | Change and verification |
|---|---|---|---|
| High | changed 1656, measure 2870, writePacket 2942 | Fuzz shallow-copies a record, edits its list and buffer and applies the old delta to an independent receiver. The receiver retains 1 instead of 9. This was a documented identity contract with a high risk of misuse. | Always include mutable fields. The 2.7 decoder receives 9 and the edited bytes. Snapshot before edits remains essential for scalar history. |
| High | valueSize 1613, writePacket 2932, writeColor3 898 | SpatialCheck passes red 1.5. Old size accepts it, then encodeInto overwrites the header before rejecting the channels. | Validate components before emission. Lune confirmed size rejection and byte-for-byte destination preservation. Other spatial paths share preflight checks. |
| High | measure 2842–2877 and decodeRecord 3042 | A changed baseline list containing an out-of-range unsigned value passed presence checks. | Validate old values even for replacements. Fuzz verifies both directions reject it. |
| Medium | decodeRecord 3050 | Mutating a legacy unchanged nested result modified its source through a shared reference. | Copy validated unchanged values within the schema's copy budget. Fuzz tests list and buffer isolation. |
| Medium | discardIdle 1395 | Iteration order selected the eviction size. This was a policy limitation. | Largest idle first, with O(distinct idle sizes) work per eviction. Pool tests and 50k leases pass. Large fragmented pools can be slower. |
| Performance | walk 2516, arrayPlan 2286 | Temporary key arrays during sizing and repeated array walks. | Skip sizing key lists and combine validation with statistics. Paired measurements in Performance.md. |
| Performance | decodeBatchRow 3256 | Every call cloned a result table. | New reusable path passed differential tests across all widths. |
| Low | Studio test 950 | Legacy assertion required an idle allocation on rejected color. | Initial run failed this assertion. Require zero live, idle and allocated buffers after rejection. All ten suites then passed. |
| QoL | Writer.clear 185 and writerInto 1184 | clear intentionally drops fixed storage under the original contract. | Retain behavior. Use reset to reuse the binding. |
| Design limit | fingerprint 1605 and schema 3451 | A 32-bit tag cannot guarantee unique layouts. No specific collision was reproduced. | Preserve compatibility. Bind version, schema and mode to the route. Headerless input needs external framing. |
| Design limit | Pool.release 1431 | Tickets protect returns. A raw buffer reference remains usable after release. | Never retain aliases across a return. Stale and duplicate returns were tested. |

## Open work

A detached baseline needs trustworthy revision management. A changed record sharing its entire top-level table with its baseline has already destroyed the old scalar history. Capture a snapshot first. Large mutable deltas can exceed maxBytes. Unchanged fields in legacy deltas also have a cumulative copy budget of maxBytes using estimated payload sizes. Recreate the layout with a larger, trusted limit for migration if an unusually large baseline needs it. The limit does not account for Luau object overhead. Full mutation fuzzing of every Roblox constructor, native Studio type analysis, exhaustive collision analysis and every allocation-failure path remain unverified. No known unresolved critical issue was reproduced in these runs.
