# FastBuffer 2.8.0-rc.1 verification

Release candidate, December 23, 2026. The restored v2.7 source matched the module in the saved ZIP byte for byte. This build uses the standalone Luau CLI with -O2 --codegen and Lune with Roblox datatype bindings on Linux. Studio, live replication and device testing remain open.

## Executed

- Check.luau passed **10,371,072 counted checks**, zero failed and zero skipped. Seed 82317. Each of 65,536 half patterns received an independent arithmetic decode check and re-encoding check. All NaNs encode as 0x7E00. For each width 1 through 32, 20,000 cases received 16 checks across varints, bits, snapshots, deltas, arrays, batch rows, sizes and truncated input. Checks in one case are correlated.
- Fuzz.luau passed 100,000 seeded iterations including bad VarUInt, altered tags, nested data and truncated strings, plus 50,000 leases and targeted regressions. The first three lines of results/fuzz.log are golden v2.7 bytes. Assertions pin them in the script.
- Boundary.luau passed sign, optional, nonfinite, revision, fixed-point and quantization cases. SpatialCheck.luau reproduced the old partial write and verified the fix.
- All 11 additional legacy scripts completed, including 100,000 matching mixed snapshot/delta pairs and a million malformed rejections. Base was rebound to V27. Some inherited print labels name older versions. See extra.log.
- Lune ran the 10 correctness suites from the unified script. First run 9 passed and 1 failed due to the pool allocation expectation recorded in ISSUES.md. Final run 10 passed with no failures or skips. Maximum sampled position and angle errors were 0.005005 studs and 0.007065 degrees rounded up for the 0.01 step test, and 0.025025 studs and 0.007005 degrees for the 0.05 array test. Lune used a seeded math.random adapter and no-op waits.
- 185 of 185 source-declared public functions benchmarked with 1,000,000 calls each. 170 were timed in native standalone Luau and 15 in Lune. All candidate benchmark setups completed. The two earlier versions omit unavailable functions. Some operations include setup or paired work, including acquire/release cycles and cursor resets. Separate results are not guaranteed to be on identical CPU schedules.
- Luau compilation passed. Standalone analysis emitted 48 diagnostics about Roblox globals and types. No other diagnostics appeared. Studio type checking remains outstanding. XML source equality and archive integrity checked during packaging.

## Reproduce

Use the root FastBuffer.luau as a ModuleScript named FastBuffer beside UnifiedTest.server.luau in an empty Studio place. Run only in development. It performs heavy workloads. For standalone testing change into qa and copy ../FastBuffer.luau to FastBuffer.luau. Run luau -O2 --codegen Check.luau and repeat for Fuzz, Boundary, Memory, Paired and Density. Run luau -O2 --codegen Bench.luau -a FastBuffer and repeat with V27 and V26. Run lune run SpatialCheck. Copy ../UnifiedTest.server.luau to Studio.luau, then run python3 Lune.py and lune run Suite. Run lune run SpatialFastBuffer and the two other generated spatial runners for spatial benchmarks. The original qa/legacy tests reference the root module.

For CompareZ.luau download https://raw.githubusercontent.com/kohltastrophe/Z/cdee1e8c48f2a41303511c1b911c805b27cd11c2/src/init.luau as qa/Z.luau. Verified SHA-256 5c8ee044f05644b29199de5fcf5fc26f59feacc5c8fc51c97d845921005121fb. Z is only a benchmark dependency.

## Limits

The function index covers source declarations. A complete manual proof of each internal branch and exhaustive malformed-input coverage are outstanding. The performance goals apply to selected workloads only. Per-function allocation rates and GC pauses, full protocol-collision testing and broad platform coverage are incomplete. See ISSUES.md for behavior changes, Performance.md for regressions and results/ for raw evidence. No GitHub publish was performed.
