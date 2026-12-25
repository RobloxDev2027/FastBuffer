# 2.9.0-rc.1 from 2.8.0-rc.1

- Added opt-in `Types.CompactArray` with bounded run-length, exact arithmetic progression, and dictionary modes, plus all existing AdaptiveArray modes; no changes to existing descriptor wire formats.
- Failed pool acquisitions caused by active leases preserve idle buffers and counters.
- Invalid fixed pooled snapshots fail before borrowing, avoiding allocation, eviction and activity side effects.
- Added exact-size and malformed-packet coverage, 102,400 seeded compact-array cases across signed and unsigned widths/prefixes, and Roblox datatype-bound tests through Lune.
- Updated the API and migration guidance. Native Roblox Studio/live replication testing remains pending.

# 2.8.0-rc.1 from 2.7.0

- Schema.snapshot validates a record and copies its containers and buffers. Delta writers include mutable fields even when the baseline and new record share a reference. Delta readers copy unchanged legacy containers. Changed baseline values now undergo range and type validation.
- Preflight checks include Color3 channels, finite vectors and scales, valid rotation matrices, ranges, rays, rectangles and sequence points. Invalid spatial input can now fail before borrowing pool space.
- Schema.decodeBatchRowInto reuses a plain destination, checks packet framing and index before clearing it and reads only one row.
- Pool.trim releases idle storage to a byte target. Pressure evicts the largest idle size first. Pool.clear drops all idle buckets in one pass.
- Adaptive integer arrays combine validation and statistics. Dynamic table size calculation avoids temporary key lists. Sorting remains in emission.
- No new packet modes. Deltas with mutable fields may grow and exceed an existing limit. Use a fresh snapshot on an explicitly identified snapshot route when necessary. A delta cannot reconstruct previously lost changes.
