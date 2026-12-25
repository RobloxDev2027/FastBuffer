# FastBuffer 2.9.0-rc.1

Use [FastBuffer.luau](FastBuffer.luau) or import [FastBuffer-v2.9.0-rc.1.rbxmx](FastBuffer-v2.9.0-rc.1.rbxmx). Only the FastBuffer module belongs in your game. Studio and live replication validation are outstanding. The [complete QA archive](qa/FastBuffer-v2.9.0-rc.1.zip) contains the QA scripts, results and historical modules. Read [changes](CHANGELOG.md), [API](API.md), [issues](ISSUES.md) and [verification](VERIFICATION.md) before migrating.

```luau
local F = require(game.ReplicatedStorage.FastBuffer)
local T = F.Types
local schema = F.schema({id=T.UInt(16), items=T.List(T.UInt(8), 32)})
local state = {id=1, items={1,2}}
local base = schema:snapshot(state)
state.items[1] = 3
local packet = schema:encodeDelta(base, state, 7)
local result = schema:decodeDelta(base, packet, 7)
assert(result.items[1] == 3 and base.items[1] == 1)
```

Use schema:decodeBatchRowInto(target, data, index, bytes?) for repeated queries on fixed batches. The same table is returned with stale keys removed. Pool:trim(targetBytes) returns payload bytes evicted and leaves live leases alone. Keep source references valid until all readers finish. Never mutate a buffer after releasing it.

The sections below describe the existing wire formats and APIs by introduction version. Use UnifiedTest.server.luau for Studio checks.

A dependency-free, typed Luau binary reader/writer for Roblox, designed for sustained workloads and caller-controlled memory reuse. It uses native `buffer` operations, little-endian fixed-width values, canonical unsigned LEB128 and signed ZigZag varints. Existing V1.0 public methods and valid wire encodings remain compatible.

## Smaller integer packets in 2.9

`Types.CompactArray` is an opt-in, lossless extension of AdaptiveArray. It compares the existing adaptive modes with run-length compression, exact arithmetic progressions and a bounded first-occurrence dictionary. It chooses a new mode only when the measured payload is strictly smaller. The existing PackedArray, AdaptiveArray, List and schema wire formats are unchanged.

```luau
local F = require(game.ReplicatedStorage.FastBuffer)
local T = F.Types
local Inventory = F.codec(T.CompactArray(T.UInt(16), 128))

local values = {}
for i = 1, 64 do
    values[i] = (i - 1) // 16 * 1000
end
local packet = Inventory:encode(values)
local decoded = Inventory:decode(packet)
assert(decoded[64] == 3000)
print(buffer.len(packet)) -- 13 bytes on this fixture

local State = F.schema({
    Id = T.UInt(16),
    Counts = T.CompactArray(T.UInt(16), 128),
})
local snapshot = State:encode({Id = 42, Counts = values})
```

| 64 Int16 values | AdaptiveArray | CompactArray | Reduction |
|---|---:|---:|---:|
| Four repeated runs | 99 B | 13 B | 86.9% |
| Arithmetic ramp | 52 B | 5 B | 90.4% |
| Four-value cycle | 99 B | 26 B | 73.7% |
| Nonzero constant | 4 B | 4 B | 0% |
| Random full-range sample | 130 B | 130 B | 0% |

The default cap is 64 items, configurable up to 4096 (255 with 8-bit count). The descriptor supports Int/UInt widths 1–32 with VarUInt counts by default or 8/16/32-bit counts. Choose ordinary AdaptiveArray for high-entropy data or predictable CPU cost. CompactArray may spend additional time considering modes and allocating a bounded temporary dictionary. All counts, signed ranges, run lengths, dictionary values/indices, and zero padding are validated.

**Protocol migration:** publish and update both endpoints first, then explicitly switch descriptors on a new schema/route. CompactArray changes the schema fingerprint; older clients reject new modes. An untagged CompactArray codec can read existing AdaptiveArray payloads, but the reverse is not guaranteed. Keep old tagged schemas for historical packets and use explicit migration.

**Pool reliability:** impossible acquisition no longer evicts idle buffers, and invalid fixed pooled snapshots are validated before borrowing. Valid fixed pooled encoding uses an extra preflight pass; see [performance measurements](Performance.md).

## Read one batch row in 2.7

If you know the one-based row index, use `schema:decodeBatchRow(data, index, bytes?)` to create only the record you need. The index is the position in the encoded array, independent of any ID stored in that row. Use `decodeBatch` when you need the whole array.

```luau
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local State = F.schema({Id=T.UInt(16), Health=T.UInt(7), Ready=T.Bool})
local rows = {{Id=27, Health=91, Ready=false}, {Id=43, Health=72, Ready=true}}
local packet = State:encodeBatch(rows)
local player = State:decodeBatchRow(packet, 2)
assert(player.Id == 43 and player.Health == 72 and player.Ready)

local scratch = buffer.create(256)
local used = State:encodeBatchInto(scratch, rows)
local first = State:decodeBatchRow(scratch, 1, used)
assert(first.Id == 27)
```

Supply the written byte count for oversized buffers. Invalid indices, bad tags on tagged packets, malformed counts, incorrect lengths and nonzero padding raise errors. To handle errors at the call site use `pcall(State.decodeBatchRow, State, packet, 2)`. The decoder validates the packet framing and jumps directly to the requested fixed-width row. It works with existing 2.6 batches. There is no per-packet index table.

Fixed snapshots now choose aligned or shifted reads at schema creation. Spatial arrays read XYZ and the optional rotation flag in two bit reads per entry. The precision, allowed ranges and wire formats remain unchanged. See [timings](Performance.md) and [test coverage](VERIFICATION.md).

## Packed positions and transforms in 2.6

Use local coordinates when objects share an origin. With 12 bits per axis and a 0.05-stud step, the representable grid runs from −102.4 through +102.35 studs. Add the origin back after decoding.

```luau
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local positions = F.codec(T.Vector3Array(0.05, 12, 64))
local transforms = F.codec(T.CFrameArray(0.05, 12, 64))
local packet = positions:encode({Vector3.new(1, 2, 3), Vector3.new(-4, 5, 0)})
local points = positions:decode(packet)
local frames = transforms:encode({CFrame.new(2, 0, 1), CFrame.Angles(0, 0.2, 0)})
assert(buffer.len(packet) == 10 and buffer.len(frames) == 17)
```

Both descriptors take `(step?, axisBits?, maxItems?, prefixBits?)`. Defaults are 0.01 studs, 16 bits, 64 entries and a canonical VarUInt count. Choose 1–16 signed bits per axis and up to 4,096 entries. Fixed 8-, 16- or 32-bit counts are optional. An 8-bit count limits the array to 255 entries. Use dense arrays. Coordinates round to the nearest grid point, ties away from zero. Out-of-range results raise errors. Use a wider range or a different origin if needed.

After the count, XYZ values occupy consecutive low bits in two's complement. Frames add a flag after each XYZ triple. Unused high bits at the end must be zero. Each nonidentity orientation adds six bytes in the rotation tail, in array order. The payload after the count occupies `ceil(n * 3 * axisBits / 8)` bytes for positions or `ceil(n * (3 * axisBits + 1) / 8) + 6 * rotated` for transforms. With 16 bits and all entries rotated, the flags make the packet larger than a compressed list. Choose a regular list for full precision.

Both peers need matching descriptors. Changing a schema to these fields changes its tag. Keep the old decoder for stored packets. Existing descriptors retain their layouts. Direct adaptive array codecs now plan once per encode or writeAt. Nested schemas retain their sizing pass. Scalar compressed CFrames skip quaternion work for identity orientations. Three-word fixed records have a specialized write path.

See [Performance](Performance.md) for tradeoffs and [Verification](VERIFICATION.md) for reproduction steps.

## Choosing an array format in 2.5

Keep `Types.List` for existing packets. The new writer validates dense integer and Boolean lists once and uses byte operations in the element loop. The wire layout and fingerprint remain compatible with v2.4.

Use `Types.PackedArray` when each element has a known bit width. Use `Types.AdaptiveArray` when the array's range changes between packets. Both work in codecs, schemas and nested fields. Both endpoints must agree on the descriptor and options. Changing the descriptor changes the schema tag. For saved packets keep the old decoder during migration.

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local State = F.schema({
    Active = T.PackedArray(T.Bool, 64),
    IDs = T.AdaptiveArray(T.UInt(32), 64),
    Offsets = T.PackedArray(T.Int(7), 64)
})
local packet = State:encode({
    Active = {true, false, true},
    IDs = {1000001, 1000002, 1000003},
    Offsets = {-3, 0, 6}
})
local out = State:decode(packet)
assert(out.IDs[2] == 1000002 and out.Active[2] == false)

local Flags = F.codec(T.PackedArray(T.Bool, 64))
assert(buffer.len(Flags:encode(table.create(64, true))) == 9)
```

Both constructors take `(item, maxItems?, prefixBits?)`. The default maximum is 64 items. The upper limit is 4,096 or 255 with an 8-bit count. Counts use canonical VarUInt by default. Optional fixed counts use 8, 16 or 32 bits. Inputs must be plain dense arrays. An individual item cannot be optional. Wrap the array in `T.Optional` to omit the whole field in a schema. Nested descriptors also consume the existing schema budget.

| Descriptor | Elements | Body after the count |
|---|---|---|
| List | Existing supported fields | Each integer occupies whole bytes |
| PackedArray | Bool, UInt(1–32), Int(1–32) | Consecutive low-order bits, signed two's complement, zero high padding |
| AdaptiveArray | UInt(1–32), Int(1–32) | One mode byte plus the smallest of three candidate payloads |

### Adaptive integer format

The encoder scans the values to compare exact lengths. Signed VarUInt values use ZigZag. The mode byte follows the count. Mode 0 represents zeros and is also used for an empty array.

| Mode | Payload |
|---|---|
| 0–32 | Each unsigned value or ZigZag code uses that many bits |
| 33 | One canonical VarUInt per value or ZigZag code |
| 64–96 | Minimum encoded as VarUInt, ZigZag for signed arrays, followed by unsigned offsets using mode minus 64 bits each |

Direct packing wins ties, then minimum-relative packing, then individual VarUInts. A constant nonzero array can use just the minimum with zero offset bits. The decoder enforces declared widths, value bounds, counts, VarUInt rules and zero high padding. It accepts valid alternate modes without recomputing the cheapest one. The extra mode byte can make full-range data one byte larger than a fixed packed array. Use List or PackedArray when predictable CPU cost is the priority.

See [Performance.md](Performance.md) for measured sizes and timings. Run UnifiedTest.server.luau beside FastBuffer in a Studio test place to measure your device.

## Changes in 2.4

- Mixed snapshots and deltas read variable integers and strings directly from the packet. The decoder creates a reader only when another field needs one.
- The decoder keeps the first three pending byte fields and first two string literals in locals. Overflow uses packet-local tables. Records copy only required keys from the schema template, keeping sparse optional records small.
- The encoder can represent one reference to the first string with just a field index. Optional string presence and reference flags share a single write when both bits are present.
- The string and buffer writers share the short length prefix path. Bounded short string reads validate the configured cap directly. The unaligned batch writer chooses its loop once per batch.
- Packet format and public method signatures are unchanged. Invalid inputs can produce different error text. Mixed decodeInto retains a temporary result to protect the destination on failure. Keep schemas outside loops and use a separate buffer per concurrent operation.
- See [Performance.md](Performance.md) and [VERIFICATION.md](VERIFICATION.md). To test in Studio, place UnifiedTest.server.luau beside the module in ServerScriptService in a development place.

## Changes in 2.3

- Schemas with four through eight required UInt32 fields or four through eight required Int32 fields use a dedicated writer. Groups of four consecutive UInt8 fields can share one native write.
- Private batches validate and write in one pass. Caller-owned batches validate before writing. Small integer and Boolean rows can share one packed word. Larger layouts retain general bit packing.
- Two-byte VarUInt reads use a direct second-byte check. Fixed delta writes can combine a change bit with the value. Unaligned 8-bit fields read from two adjacent bytes.
- No API or wire changes are required. Keep constructing schemas outside hot loops. The module trades some code size for fewer calls inside the writer.
- See [Performance.md](Performance.md) for the measurements. Run UnifiedTest.server.luau beside the module in a development place for a shorter Studio benchmark.

## Changes in 2.2

- Signed and unsigned 24-bit values use two native loads or stores. Integer codecs use byte operations and retain padding checks.
- Fixed pooled snapshots call the schema writer directly. An invalid record can now affect pool activity counters. Acquired buffers are returned on failure.
- Fixed delta sizing uses known field widths. Decoding extracts mask bits directly from bytes.
- Repeated integer fields, integer codecs and the most recent enum descriptor reuse immutable objects. Avoid relying on unique descriptor identity. A bounded hash cache remembers up to 32 short field names, with weak references to their descriptors. Hex formatting reuses up to 256 byte strings.
- See [Performance.md](Performance.md) for the million-call sweep, paired follow-ups and limitations. Only FastBuffer.luau is needed in your game.

## Faster fixed snapshots in 2.1

Existing calls use the new path automatically. Construct each schema once so its field lookups and offsets can be reused. Use a separate scratch buffer per concurrent producer.

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local State = F.schema({Coins=T.UInt(32), Health=T.UInt(8), Level=T.UInt(16), Ready=T.Bool, Team=T.UInt(8)})
local data = buffer.create(assert(State:fixedSize()))
local output = {}
local n = State:encodeInto(data, {Coins=123, Health=90, Level=7, Ready=true, Team=2})
State:decodeInto(output, data, n)
assert(output.Level == 7)
```

The default packet includes the four-byte schema tag. Keep the buffer and output table private until their consumers finish. Use `State:encode(row)` for independent storage.

FastBuffer groups adjacent required Bool, Int and UInt fields into at most eight byte-aligned words of up to 32 bits. Only the last word may need zero padding. The optimized writer handles at most 12 fields and 32 payload bytes. Schemas that cannot be grouped use the existing general writer. The module allocates closures once at schema creation. Each fixed write checks all values before changing caller-owned bytes. Invalid records can produce different error text in 2.1.

Read [Performance.md](Performance.md) for measurements and [VERIFICATION.md](VERIFICATION.md) for reproduction instructions.

## FastBuffer 2.0

Use a schema for versioned snapshots, deltas, bit packing and batches. Use a codec for one untagged value, a list, a map or a sequence of byte-aligned records. Create either once outside a hot loop. The standalone module has no dependencies.

### Inventory example

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local Item = T.Struct({
    Id = T.UInt(16),
    Count = T.UInt(8),
    Label = T.Optional(T.Text(32, 8))
})
local Items = T.List(Item, 64, 8)
local Player = F.schema({
    Level = T.UInt(12),
    Inventory = Items,
    Skills = T.Map(T.String(24), T.UInt(8), 32, 8)
}, {maxBytes = 4096})

local packet = Player:encode({
    Level = 23,
    Inventory = {{Id=12, Count=3, Label="Crystal"}, {Id=33, Count=2}},
    Skills = {Mining=5, Fishing=2}
})
local player, reason = Player:tryDecode(packet)
assert(player and player.Inventory[1].Count == 3, reason)
```

Struct members are sorted once and their size, write and read operations are resolved at definition time. Inside a struct, integers occupy whole bytes rounded up from their bit width. High padding must be zero. Int uses two's complement in the declared width. Bool is one byte. Optional members use a one-byte presence marker. Top-level schema fields retain the v1.9 bit layout. A codec and a headerless schema are distinct formats.

### Consecutive values in one buffer

```lua
local list = F.codec(Items, 4096)
local data = buffer.create(256)
local cursor = list:writeAt(data, 0, {{Id=12, Count=3}})
local stop = list:writeAt(data, cursor, {{Id=33, Count=2}})
local first, nextByte = list:readAt(data, 0, stop)
local second, finish = list:readAt(data, nextByte, stop)
assert(finish == stop and first[1].Id == 12 and second[1].Id == 33)
```

Offsets start at zero. The optional final argument to readAt is an exclusive end offset. Both methods return the next offset. The byte limit applies separately to each value. Do not send the unused tail of scratch storage. Ignore the destination after any write error, as late component errors can leave partial output. For a complete independent packet use encode and decode. The latter rejects trailing bytes. size, tryEncode and tryDecode are also available. Untagged values require the same format on both ends.

### New descriptors

| Descriptor | Meaning |
|---|---|
| T.Struct(fields) | Required named record with optional members |
| T.List(item, maxItems?, prefixBits?) | Dense sequence. No optional elements or holes |
| T.Map(key, value, maxItems?, prefixBits?) | Sorted string or integer keys. Duplicate and unordered wire keys are rejected |
| T.Text(maxBytes?, prefixBits?) | One binary string without a reference dictionary |
| T.Buffer(maxBytes?, prefixBits?) | Raw bytes with length. Decodes to an independent buffer |
| T.Table(maxEntries?, maxDepth?) | Bounded dynamic table, string or numeric keys. Use typed maps whenever possible |
| T.EnumItem(enum) | Validated member of one enum, stored by signed numeric value |
| T.Angle8 | Radians wrapped to one turn and rounded to 256 steps |
| T.UDim, T.Vector2int16, T.Vector3int16, T.Region3int16 | Native spatial values |
| T.BrickColor, T.NumberRange, T.Ray, T.Rect | Validated Roblox fields |
| T.ColorSequence, T.NumberSequence | 2–20 points with Float32 times. Colors use RGB8. Number values and envelopes use Float32 |

Count and length prefixes default to canonical VarUInt. Select 8, 16 or 32 for fixed-width little-endian lengths. Collections default to 64 entries with a maximum of 4096. Text and Buffer default to 65535 bytes or the smaller prefix capacity. Choose explicit limits for remote input. Each definition has a depth ceiling of 12 and a static budget of 65536 values calculated from declared maxima. Lower child limits if a nested layout exceeds this budget.

Dynamic tables default to 256 entries across the entire value and four levels. Cycles and excess depth fail. Supported values include booleans, numbers, strings, buffers, nested tables and the vector, CFrame, Color3, UDim, UDim2, NumberRange, Rect, Vector2int16, Vector3int16, Ray, BrickColor and Region3int16 types. String and buffer payloads inside a dynamic table are capped at 65535 bytes. Use raw data tables with no metatable.

### Migration and deltas

```lua
local Old = F.schema({Score=T.UInt(16)})
local New = F.schema({Coins=T.VarUInt})
local saved = Old:encode({Score=250})
local upgraded = F.migrate(Old, New, saved, function(record)
    return {Coins=record.Score}
end)
assert(New:decode(upgraded).Coins == 250)
```

Migration decodes a complete old snapshot, optionally applies your transform and encodes a new snapshot. Keep the original until the upgrade succeeds. This does not migrate Z packets. Existing FastBuffer v1.9 layouts retain their encodings. New fields require v2 on both endpoints.

Use schema:snapshot(record) before edits. Keep a separate baseline per acknowledged revision. Mutable containers are always sent and inherited legacy containers are copied. A snapshot is a detached, mutable copy. Treat it as immutable until the revision expires.

## Batches and optional headers in v1.9

The default snapshot and delta formats remain compatible with v1.8. Existing code benefits from faster validation and decoding of fixed records. Unsigned bit writes now clear the unused high bits as part of the same store whenever the padded field fits in 32 bits.

### Send many records together

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local fields = {Id=T.UInt(16), Health=T.UInt(7), Ready=T.Bool}
local State = F.schema(fields, {maxBytes=4096})
local rows = {}
for i = 1, 100 do
    rows[i] = {Id=i, Health=100, Ready=i%2==0}
end

local packet = State:encodeBatch(rows)
assert(buffer.len(packet) == 305)
local decoded, reason = State:tryDecodeBatch(packet)
assert(decoded and decoded[2].Ready, reason)

local scratch = buffer.create(4096)
local n = State:encodeBatchInto(scratch, rows)
local result = State:decodeBatch(scratch, n)
assert(result[100].Id == 100)
```

Batch methods accept dense arrays of plain records with required Bool, UInt and Int fields. Use ordinary snapshots or deltas for optional fields, strings, varints, floats and Roblox types. All rows are validated before a caller-owned target is modified. A batch can contain zero through 4,096 rows and at most 65,536 field values. The schema byte limit also applies. The decoder checks the count and length before allocating output records.

| Method | Result |
|---|---|
| decodeBatchRow(data, index, bytes?) | Read one record by its one-based position |
| batchSize(rows) | Exact encoded size including count |
| encodeBatch(rows) | Independent packet |
| encodeBatchInto(target, rows) | Number of bytes written at offset zero |
| decodeBatch(data, bytes?) | Array of decoded records |
| tryDecodeBatch(data, bytes?) | Records and nil on success, nil and a message on failure |

The default format uses one four-byte schema tag with bit 30 toggled, a canonical VarUInt record count, then all fields in schema order, least significant bit first. Only the final byte is padded. Its unused bits must be zero. Individual rows have no headers or padding. Use inspect() to identify a tagged batch before decoding. Never send trailing unused scratch capacity.

### Omit the tag only on an agreed route

```lua
local Compact = F.schema(fields, {headerless=true, maxBytes=4096})
local compactPacket = Compact:encodeBatch(rows)
assert(buffer.len(compactPacket) == 301)
```

Headerless mode removes four bytes per packet. A batch still contains the row count. A delta still contains its four-byte baseline revision. The receiver must already know the schema, version, options and whether the payload is a snapshot, delta or batch. A mismatched decoder can silently accept wrong data. Reserve this mode for routes that supply those details separately. inspect() reports headerless with headerOK false because it cannot verify a tag. Defaults remain tagged. For a staged rollout use a separate route or coordinate the switch on both ends.

UnifiedTest.server.luau exercises the new APIs in a Studio test place. VERIFICATION.md contains benchmarks and source pins.

## Fixed snapshots and reuse in v1.8

Schemas containing only required Bool, UInt and Int fields now compute offsets, bounds and padding at creation time. Existing encode, encodeInto, decode and decodeFrom calls use this path automatically for full snapshots. Schema tags, range checks and layouts are unchanged. Deltas and optional fields use the general path.

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local State = F.schema({Health=T.UInt(7), Alive=T.Bool, XP=T.UInt(32)})
local packet = buffer.create(assert(State:fixedSize()))
local target = {}
local bytes = State:encodeInto(packet, {Health=100, Alive=true, XP=12345})
State:decodeInto(target, packet, bytes)
assert(bytes == 9 and target.XP == 12345)
```

Create the schema, packet and target once for each independent workload. Reuse the source table too if its values change frequently.

- fixedSize() returns the full packet size including the four-byte tag when enabled for the optimized layouts above and nil otherwise. It does not override the configured packet limit. For other layouts, use size(record).
- decodeInto(target, data, count?) returns the same plain, mutable table. It validates the packet before replacing the destination and removes stale keys. Omitting count consumes the entire buffer. Supply count for a larger scratch buffer.
- General schemas decode into a temporary table before replacing target. The fixed path validates header, length and padding up front and writes directly into the table. Retain a separate immutable baseline for delta replication.
- Mixed schemas read masks using a local bit offset. The string dictionary stores its first entry in a local and delays allocating a lookup table for further unique strings.
- For independent output use decode(). Never transmit unused capacity, share mutable buffers across overlapping tasks, or reuse a table while another consumer still needs its old values.

Run UnifiedTest.server.luau beside the module in a Studio test place. See VERIFICATION.md for paired timings, memory observations, comparison sources and reproduction steps.

## Choosing storage in v1.7

Keep encode() when the result needs independent ownership. Use encodeInto() for one reusable workspace. Use a pool for overlapping jobs that need separate, exact-length buffers. Pooling is opt-in. This release keeps the v1.6 wire format.

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local state = F.schema({Health=T.UInt(7), Alive=T.Bool})
local record = {Health=100, Alive=true}
local scratch = buffer.create(64)
local n = state:encodeInto(scratch, record)
local decoded = state:decodeFrom(scratch, n)
assert(n == 5 and decoded.Health == 100)

local pool = F.pool(4096, 16)
local packet, ticket = state:encodePooled(pool, record)
local result, reason = state:tryDecode(packet)
assert(pool:release(packet, ticket))
assert(result and result.Alive, reason)
```

### Reusing storage

| Method | Result |
|---|---|
| schema:encodeInto(target, record) | Bytes written starting at zero |
| schema:decodeFrom(target, count) | Decode exactly the first count bytes |
| schema:encodeDeltaInto(target, base, updated, revision) | Delta bytes written |
| schema:decodeDeltaFrom(base, target, count, revision) | New record using the specified prefix |
| schema:encodePooled(pool, record) | Packet and ticket |
| schema:encodeDeltaPooled(pool, base, updated, revision) | Delta packet and ticket |

A too-small target is rejected before writing. Ignore target contents if a later component check raises an error. Bytes after the returned length are untouched and can contain prior data. Never transmit an oversized scratch buffer as a packet. Use an exact-length packet for networking.

### Pool lifetime

F.pool(maxBytes?, maxBuffers?) defaults to 1 MiB and 64 buffers. Both limits include idle and borrowed buffers. They apply to buffer payloads and exclude Luau tables, engine copies and garbage awaiting collection. pool:acquire(size) returns a positive-sized buffer and numeric ticket. It reuses exact sizes, evicts idle buffers when necessary and raises an error on exhaustion. Use pcall around acquisition or pooled encoding if exhaustion is expected.

Return each successful borrow exactly once using pool:release(packet, ticket). It zeroes the contents and returns true. Stale, duplicate and foreign releases return false. A ticket guards release only. Discard all references, readers and writers that point at the packet when you release it. A raw buffer alias still permits access. Release only after all consumers are done. If code may fail during a borrow, use pcall around that work and release before propagating the error. Failed pooled encoding returns its own borrow automatically.

pool:clear() drops idle storage while active borrows remain valid. pool:stats() returns bytes, active, idle, hits, allocations and evictions. The counters are cumulative. Budget enough slots for the frequent packet sizes and concurrent users. Widely varying lengths can reduce reuse.

### Non-throwing methods and diagnostics

Schema tryEncode, tryDecode, tryEncodeDelta and tryDecodeDelta take the same arguments as their throwing counterparts. They return a value and nil on success, or nil and an error string on failure. Writer tryWrite and reader tryRead variants support UInt32, VarUInt, VarInt, Bool, String and Buffer. For example, writer:tryWriteVarUInt(n) returns a success boolean and an optional error. reader:tryReadBool() returns false for a valid false field, so check the error or compare the result with nil.

schema:inspect(packet) returns bytes, mode, tag, revision and headerOK. It checks only the header and size limit. Use tryDecode or tryDecodeDelta to validate the body. F.hex(packet, offset?, count?) formats uppercase hexadecimal with spaces, defaults to up to 32 bytes, and allows at most 256 bytes per call. Hex output exposes payload data. Keep private fields out of logs.

Run UnifiedTest.server.luau alongside the FastBuffer ModuleScript in a Studio test place. See VERIFICATION.md for allocation counts and timings.

## Schemas in 1.6

Create each layout once and reuse it. Fields are sorted by name, so declaration order does not affect the packet. The new schema format is opt-in. Existing byte, bit and spatial methods keep their v1.5 encodings.

```lua
local F = require(game:GetService("ReplicatedStorage").FastBuffer)
local T = F.Types
local PlayerState = F.schema({
    ID = T.VarUInt,
    Name = T.String(32),
    Title = T.Optional(T.String(32)),
    Health = T.UInt(7),
    Alive = T.Bool
}, {maxBytes = 512, deduplicate = true})

local initial = {ID = 10000, Name = "Long player name", Title = "Long player name", Health = 100, Alive = true}
local updated = {ID = 10000, Name = "Long player name", Health = 0, Alive = false}
local snapshot = PlayerState:encode(initial)
local baseline = PlayerState:decode(snapshot)
local revision = 37
local delta = PlayerState:encodeDelta(initial, updated, revision)
local state = PlayerState:decodeDelta(baseline, delta, revision)

assert(PlayerState:size(initial) == buffer.len(snapshot))
assert(PlayerState:deltaSize(initial, updated, revision) == buffer.len(delta))
assert(state.Title == nil and not state.Alive and state.Health == 0)
assert(baseline.Title == "Long player name")
print(buffer.len(snapshot), buffer.len(delta)) -- 26 and 10
```

The updated full snapshot in this example takes 25 bytes. A delta saves 15 bytes compared with sending that update in full. Tiny records can cost less as full snapshots. For example, a single four-bit ID takes 5 bytes in full and 9 bytes as a changed delta. Use size and deltaSize when choosing dynamically, and tell the receiver which decoder to use. Calling either sizing method is optional. Encoders measure internally, allocate one exact output buffer and do not require a final copy. Temporary tables are still allocated.

### Baseline rules for NetStreamV2

1. Send an initial full record. Track its revision and entity ID in your transport.
2. Keep an immutable snapshot for each acknowledged revision. The revision parameter is the unsigned 32-bit ID of the baseline. Never reuse that ID for a different baseline while packets may be in flight.
3. Pass the entire updated record to encodeDelta. Omitted optional fields are removed. A false boolean remains present. Use the same source values for unchanged lossy fields to avoid redundant updates.
4. On receipt, call decodeDelta with the locally held baseline and its revision. It returns a new table. A revision mismatch raises an error. Matching IDs cannot detect different contents under the same ID. If the baseline is missing or decoding fails, request a fresh snapshot. Track the new revision separately.
5. Validate gameplay values and ownership separately. For untrusted packets, use pcall around decoding and discard invalid packets. Layout fingerprints detect common mistakes and provide no authentication.

### Fields and limits

| Descriptor | Encoding |
|---|---|
| T.Bool | One bit |
| T.UInt(width), T.Int(width) | 1–32 bits, unsigned or two's complement |
| T.VarUInt, T.VarInt | Unsigned or ZigZag 32-bit varint |
| T.Float16, T.Float32, T.Float64 | Existing float encodings |
| T.String(maxBytes) | Binary string, 65,535-byte default per field |
| T.Vector2, T.Vector3, T.Color3, T.UDim2, T.CFrame | Existing spatial encodings |
| T.Vector3Quantized(step, 16), T.CFrameCompressed(step) | Compact spatial formats. Step defaults to 0.01 and the optional coordinate width must be 16. |
| T.Optional(field) | Presence bit for a single field. Nested optionals are rejected. |

Supply a plain record with declared string keys. Unknown keys, missing required values, invalid ranges, bad references, nonzero padding, truncation and trailing bytes are rejected. Use 1–4096 fields. The packet limit defaults to 16 MiB. Set maxBytes for the route. It limits encoded bytes per packet, including the header. It is independent of the in-memory size of decoded state. Size calculation checks layout and lengths. The actual spatial writer performs final component and rotation checks. Records use dynamic Luau field values with runtime validation.

### Wire layout

By default a full packet begins with a four-byte layout fingerprint. A delta toggles its high bit and appends a four-byte baseline revision. Both are little-endian. The bit section packs a change bit per delta field, presence for included optional fields, fixed integers, booleans and string reference selectors. Padding to the next byte is zero. Other values follow in sorted field order. A repeated string can reference an earlier literal in the same packet using a zero-based VarUInt. The decoder applies the destination field's byte limit even to references. No dictionary survives between packets. Disable deduplication on both ends when strings rarely repeat. Changing a layout or its deduplication setting requires coordinated rollout.

To test in Studio, place the FastBuffer ModuleScript beside UnifiedTest.server.luau in ServerScriptService in a test place. Run the scripts individually. See VERIFICATION.md for CLI reproduction and measurements.

## Spatial types in v1.5

Import the model into ReplicatedStorage, or use the source as a ModuleScript named FastBuffer. Existing methods keep their v1.4 layouts. The following fields have fixed sizes with no type tags or length prefixes. Both endpoints must agree on the format and step.

| Writer and matching reader | Bytes | Format |
|---|---:|---|
| writeVector2 / readVector2 | 8 | X, Y as Float32 |
| writeVector3 / readVector3 | 12 | X, Y, Z as Float32 |
| writeVector3Quantized / readVector3Quantized | 6 | Three signed Int16 coordinates |
| writeColor3 / readColor3 | 3 | RGB rounded to 8 bits per channel, input in [0,1] |
| writeUDim2 / readUDim2 | 16 | X then Y, each Float32 scale and Int32 offset |
| writeQuaternion / readQuaternion | 6 | Four numeric arguments or results in X, Y, Z, W order, normalized and compressed |
| writeCFrame / readCFrame | 48 | Twelve Float32 values in GetComponents order |
| writeCFrameCompressed / readCFrameCompressed | 12 | Quantized position followed by compressed rotation |

```lua
local FastBuffer = require(game:GetService("ReplicatedStorage").FastBuffer)
local writer = FastBuffer.writer(15)
local step = 0.01
local pose = CFrame.new(10, 2, -30) * CFrame.Angles(0, 0.75, 0)
writer:writeCFrameCompressed(pose, step)
writer:writeColor3(Color3.fromRGB(32, 180, 255))
local packet = writer:finish()
assert(buffer.len(packet) == 15)

local reader = FastBuffer.reader(packet)
local restored = reader:readCFrameCompressed(step)
local tint = reader:readColor3()
assert(reader:remaining() == 0)
print(restored, tint)
```

The optional step defaults to 0.01 studs. Each coordinate rounds to the nearest step with ties away from zero. Rounded counts outside −32768 through 32767 raise an error before writing. The default decoded range is −327.68 through 327.67 studs per axis. For large maps, use a shared cell origin and send a relative transform, increase the step, or use writeCFrame. The nominal rounding error is at most half a step plus Float32 conversion error. The 75% reduction compares the two field formats before network overhead or compression.

Rotations require a valid right-handed orthonormal basis within 0.001 tolerance. Quaternions must have finite components and nonzero magnitude. The largest absolute component is made positive and omitted. The other three components stay in XYZW order, scaled by 16383 times the square root of two, rounded, and biased by 16383. Three little-endian UInt16 words encode these values. The first two words use bits 1–15 for values and bit 0 for the low and high omitted-index bits respectively. The last word reserves bit 15 as zero. Decoding may return the opposite quaternion sign for the same rotation.

Run UnifiedTest.server.luau beside FastBuffer in a test place for spatial checks. The original regression suite is in UnifiedTest.server.luau. See VERIFICATION.md for local results and limitations.

## Installation

Paste `FastBuffer.luau` into a ModuleScript named `FastBuffer` in ReplicatedStorage. To run the Studio tests, place a copy of that module next to a Script containing `UnifiedTest.server.luau` in ServerScriptService. Run only in a development test place; the suite intentionally runs a million iterations and microbenchmarks.

```lua
local FastBuffer = require(game:GetService("ReplicatedStorage").FastBuffer)
local writer = FastBuffer.writer(256, 4096)
local reader = FastBuffer.reader(buffer.create(0), 4096)

writer:writeVarUInt(100)
writer:writeString("Player")
writer:writeBool(true)
local packet = writer:finish()
reader:reset(packet)
print(reader:readVarUInt(), reader:readString(), reader:readBool())
```

## New in 1.4

### Pack fields in sequence

```lua
local bits = FastBuffer.bitWriter(2, 64)
bits:writeUInt(100, 7)
bits:writeUInt(25, 5)
bits:writeBool(true)
bits:writeBool(false)
bits:writeUInt(3, 2)
local packet = bits:finish()
assert(buffer.len(packet) == 2)
local input = FastBuffer.bitReader(packet, bits:bitSize())
assert(input:readUInt(7) == 100 and input:readUInt(5) == 25)
assert(input:readBool() and not input:readBool())
assert(input:readUInt(2) == 3 and input:remainingBits() == 0)
```

Fields start at the low bit. Widths are 1–32 bits. Both ends must agree on order, widths, alignment and numeric settings. No field tags or bit length are stored. Pass the exact bit length if the last byte contains padding. Otherwise the reader sees every bit in the supplied buffer. The bit reader borrows the buffer, so enforce a packet size limit before constructing it.

| Write | Read | Meaning |
|---|---|---|
| `writeUInt(value, width)` | `readUInt(width)` | Unsigned integer |
| `writeInt(value, width)` | `readInt(width)` | Signed two's complement |
| `writeBool(value)` | `readBool()` | One bit |
| `writeFixed(value, width, fractionalBits)` | `readFixed(width, fractionalBits)` | Signed integer scaled by 2^fractionalBits. Use 0 through width − 1 fractional bits. Ties round away from zero and overflow is rejected. |
| `writeQuantized(value, low, high, width)` | `readQuantized(low, high, width)` | Inclusive finite range with finite positive span. Out-of-range values are rejected. Maximum rounding error is half a step plus floating-point error. |
| `align()` | `align()` | Advance to the next byte boundary. Reader rejects nonzero padding and stops at its logical end. |

The bit writer accepts initial capacity and maximum in bytes. It automatically zero-pads the final partial byte, including after reset. Use bitSize() for the logical length and size() for rounded bytes. finish() creates an independent snapshot. finishInto(target, offset?) returns bytes copied. reset() reuses storage. Reader reset() rewinds, reset(data, bitLength?) changes input and remainingBits() reports unread bits.

### Write directly into reusable buffers

```lua
local target = buffer.create(64)
local writer = FastBuffer.writerInto(target, 32)
writer:writeFloat16(1.25)
writer:writeUInt16Array({7, 12, 65535})
local reader = FastBuffer.reader(buffer.create(0))
reader:resetRange(target, 0, writer:size())
assert(reader:readFloat16() == 1.25)
local values = reader:readUInt16Array(3)
assert(values[3] == 65535)
```

writerInto(target, maxBytes?) and bitWriterInto(target, maxBytes?) start at byte zero, with a fixed limit defaulting to target length. Writes update target immediately. Reset retains the binding. On a direct byte writer trim does nothing and clear releases the binding, leaving a growable writer with the same limit. Only bytes up to size() belong to the packet. Use finish() for sending when the target has unused bytes. A buffer sent through Roblox may be copied.

writeFloat16 and readFloat16 use two little-endian bytes, IEEE binary16 round-to-nearest ties-to-even. Overflow rounds to infinity. NaN writes use 0x7E00. Use Float32 or Float64 where precision matters.

### Bulk arrays

Byte writers provide writeUInt8Array, writeUInt16Array, writeUInt32Array, writeInt16Array, writeInt32Array and writeFloat32Array. Supply one dense plain numeric array. The writer validates every entry before writing. Arrays have no count prefix. Either agree on a fixed count or write the count separately.

Corresponding read methods, such as readInt16Array(count, reuse?), accept a count and optional writable plain table. A successful call clears and refills that table. Cap untrusted counts before decoding since a table may occupy considerably more memory than the encoded bytes.

### Compatibility

Existing public method signatures and v1.3 packet layouts are unchanged. resetWriter now rejects lengths outside the backing buffer before replacing the reader's current window. This version also handles short string reads without the general prefix parser when no field limit was supplied.

## New in 1.3

The existing byte format stays compatible. Use the new encodings only when both ends agree on the packet layout. Bit fields and 24-bit numbers use Luau's native buffer.readbits and buffer.writebits.

| Method | Behavior |
|---|---|
| `writeUInt24(n)` / `readUInt24()` | Three little-endian bytes, 0 through 16,777,215 |
| `writeInt24(n)` / `readInt24()` | Three bytes, −8,388,608 through 8,388,607 |
| `writeFlags(a,b,c,d,e,f,g,h)` / `readFlags()` | Exactly eight booleans in one byte, first argument in bit zero. Returns eight booleans in order. |
| `writeZeros(count)` | Append zero-filled bytes even after reset or truncation |
| `writeBits(offset, width, value)` / `readBits(offset, width)` | Access 1–32 bits at a zero-based bit offset, least significant bit first. Unsigned values must fit. Neither operation moves the byte cursor. |
| `writeAt(offset, data)` | Overwrite existing bytes from a buffer without changing size |
| `truncate(size)` | Shorten the packet to this many bytes and retain capacity |
| `clear()` on a writer | Drop the storage reference and reset size and capacity to zero |

Bit offsets start at the beginning of the writer or the reader's current window. Allocate space with writeZeros before packing. reserve only changes capacity. Skipping the packed section when reading is explicit. Unused bits stay zero when you start from zero-filled bytes.

```lua
local writer = FastBuffer.writer(6)
writer:writeZeros(2)
writer:writeBits(0, 5, 17)
writer:writeBits(5, 9, 300)
writer:writeFlags(true, false, true, false, false, false, false, false)
writer:writeUInt24(500000)
assert(writer:size() == 6)

local reader = FastBuffer.reader(writer:finish())
assert(reader:readBits(0, 5) == 17 and reader:readBits(5, 9) == 300)
reader:skip(2)
local active, hidden, ready = reader:readFlags()
assert(active and not hidden and ready)
assert(reader:readUInt24() == 500000 and reader:remaining() == 0)
```

## Heavy-use paths

### Borrowed, zero-copy local decoding

```lua
local writer = FastBuffer.writer(256, 4096)
local reader = FastBuffer.reader(buffer.create(0), 4096)
for i = 1, 100000 do
    writer:reset()
    writer:writeVarUInt(i)
    reader:resetWriter(writer)
    assert(reader:readVarUInt() == i)
end
reader:clear()
```

`resetWriter` borrows the writer's storage and limits reads to its written length. Consume the reader before modifying, resetting, trimming or otherwise reusing the writer. Do not yield to competing users of either object. No new buffers or copies are required by this path when the writer has sufficient capacity and only scalar values are used. Strings and `readBuffer()` may still allocate. Use `finish()` whenever the packet must survive writer mutation or be sent through a RemoteEvent.

### Reuse caller-owned destination buffers

```lua
local scratch = buffer.create(4096)
writer:reset()
writer:writeVarUInt(42)
local length = writer:finishInto(scratch)
reader:resetRange(scratch, 0, length)
assert(reader:readVarUInt() == 42)
```

`resetRange` uses a logical window over existing storage; `position()`, `seek()` and `reset()` are relative to that window. Do not mutate the borrowed storage until reading is complete. `finishInto` performs a copy, but does not create a new buffer. Never transmit an entire oversized scratch buffer as a packet: trailing bytes may contain old data.

### Control retained memory

```lua
writer:reserve(2048) -- reserves additional bytes without changing logical size
writer:reset() -- retains capacity for reuse
reader:clear() -- releases the reader's reference to its previous input
writer:trim(256) -- shrinks, if possible, without discarding written bytes
```

`trim()` without a minimum shrinks to the written length. A minimum is a retention floor for shrinking, not a request to grow. Use `reserve()` to grow. Trimming can allocate and copy; do not call it on every packet. Reset and trim are not secure erasure. The garbage collector reclaims released storage only when no other references remain.

## API

| API | Behavior |
|---|---|
| `writer(initialCapacity?, maxBytes?)` | Create writer (default 64 bytes) |
| `reader(data, maxBytes?)` | Borrow input buffer |
| `varUIntSize(value)` | Return canonical unsigned varint size (1–5 bytes) |
| `writer:writeUInt8/16/32(value)` | Unsigned fixed-width integer |
| `writer:writeInt8/16/32(value)` | Signed fixed-width integer |
| `writer:writeFloat32/64(value)` | Native IEEE-754 float |
| `writer:writeBool(value)` | One canonical byte (0 or 1) |
| `writer:writeVarUInt(value)` / `writeVarInt(value)` | Unsigned / ZigZag signed 32-bit varint |
| `writer:writeString(value)` / `writeBuffer(value)` | VarUInt length-prefixed payload |
| `writer:writeRaw(value, offset?, count?)` | Copy a buffer region without prefix (offset 0; count remaining by default) |
| `writer:size()` / `capacity()` | Used and allocated bytes |
| `writer:reset()` | Reset cursor, retain allocation |
| `writer:reserve(count)` | Ensure capacity for additional bytes |
| `writer:trim(minimumCapacity?)` | Shrink retained capacity without dropping written bytes |
| `writer:finish()` | Return independent exact-length snapshot |
| `writer:finishInto(target, offset?)` | Copy to caller storage; return bytes copied |
| `reader:readUInt8/16/32()` / `readInt8/16/32()` | Read fixed-width integers |
| `reader:readFloat32/64()` / `readBool()` | Read float or canonical boolean |
| `reader:readVarUInt()` / `readVarInt()` | Read canonical 32-bit varint |
| `reader:readString(maxBytes?)` / `readBuffer(maxBytes?)` | Read length-prefixed payload |
| `reader:readRawInto(target, count, offset?)` | Copy exact raw count; return bytes copied |
| `reader:readBufferInto(target, offset?, maxBytes?)` | Read prefixed payload into reusable storage; return bytes copied |
| `reader:position()` / `remaining()` | Window-relative cursor and remaining bytes |
| `reader:seek(position)` / `skip(count)` | Move cursor within logical bounds |
| `reader:reset(data?)` | Borrow new full buffer or rewind current window |
| `reader:resetRange(data, offset, length)` | Borrow a bounded region |
| `reader:resetWriter(writer)` | Borrow current written bytes without copying |
| `reader:clear()` | Release input reference and reset to empty |

All offsets are zero-based. Default writer/reader limit is 16 MiB, configurable up to the engine's 1 GiB maximum; choose a much smaller application limit for remote messages. A limit is a logical bound, not a guarantee of available memory or a global allocation budget. Invalid reads leave the cursor unchanged. Invalid destination sizes are rejected before copying. Floating point values use native IEEE-754 semantics (including NaN, infinities and Float32 rounding); reject non-finite numbers in gameplay-specific validation as needed.

## Concurrency and networking

Use one reader/writer pair per independently active workload. Do not share mutable objects across overlapping jobs, yields or Actors. The module is not a synchronization primitive or a security/authentication layer. Roblox may copy buffers when passing through engine APIs, so local zero-copy does not imply network zero-copy. Enforce server authorization, packet sizes, rate limits and gameplay semantics separately. Internal underscore fields are not public API.

## Changes in v1.2

- Multi-byte varints write pairs of seven-bit groups in one little-endian store. A single trailing byte stays a single byte.
- The writer skips the size calculation when five prefix bytes fit. Near capacity it checks the exact size before writing anything.
- Raw copies validate only supplied range arguments. Growth and trimming share one resize routine.
- Existing methods, boolean widths and packet layouts remain unchanged. Reset retains storage. Only the written range belongs to the next packet.

See VERIFICATION.md for test results and CLI benchmarks.
