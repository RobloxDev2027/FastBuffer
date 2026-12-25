# FastBuffer 2.9.0-rc.1 findings

| Priority | Area | Reproduced behavior in RC.1 (2.8) | Fix |
|---|---|---|---|
| Medium | Pool.acquire | When active leases made a requested size impossible, the eviction loop removed idle buffers before failing. | Check active byte and buffer feasibility before evicting any idle storage. |
| Medium | Schema.encodePooled | An invalid fixed snapshot could allocate, evict or borrow a pooled buffer, then return it. | Validate the complete fixed snapshot before acquisition; write the validated layout without further validation. |
| Density | AdaptiveArray | Existing modes were not ideal for long runs, ramps and small repeated dictionaries. | New opt-in CompactArray with exact candidate size comparisons and bounded decoders. Existing modes unchanged. |

The red RC29 fixture reproduced both pool defects against the saved source, and confirmed the new constructor was absent. The final portable fixture and generated stress workload passed. The additional modes are explicit opt-in because prior readers cannot decode them. A caller should not switch a mixed-version route without updating all endpoints.

Existing limitations are in [ISSUES-2.8.0-rc.1.md](ISSUES-2.8.0-rc.1.md). Full Roblox Studio, device/native type verification, live replication, every internal branch and allocation-failure path remain open. No broad memory or speed claim is made.
