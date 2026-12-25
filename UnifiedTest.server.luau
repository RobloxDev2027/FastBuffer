--!native
--!optimize 2
-- FastBuffer v2.9.0-rc.1 unified Studio benchmark. Run in an empty test place.
local F = require(script.Parent:WaitForChild("FastBuffer"))
local CALLS = 1000000
local BATCH = 10000
local ACCURACY = 1000000
local passed, failed, measured, timedCalls = 0, 0, 0, 0
local started = os.clock()
local initialHeap = gcinfo()
local function suite(name, fn)
    task.wait()
    local t = os.clock()
    local ok, err = pcall(fn)
    if ok then passed += 1; print(string.format("[PASS] %s | %.3f s", name, os.clock()-t))
    else failed += 1; warn("[FAIL] " .. name .. " | " .. tostring(err)) end
end
local function run(name, fn)
    local samples = {}
    local last
    local ok, err = pcall(function()
        for i=1,500 do last = fn(i) end
        local remaining = CALLS
        while remaining > 0 do
            task.wait()
            local count = math.min(BATCH, remaining)
            local t = os.clock()
            for i=1,count do last = fn(i) end
            samples[#samples+1] = (os.clock()-t)*1e9/count
            timedCalls += count
            remaining -= count
        end
    end)
    if not ok then failed += 1; warn("[BENCH FAIL] " .. name .. " | " .. tostring(err)); return last end
    table.sort(samples)
    local n = #samples
    local median = (samples[math.floor((n+1)/2)] + samples[math.ceil((n+1)/2)])/2
    measured += 1
    print(string.format("%s | %d | %.2f | %.2f | %.2f | %.2f",name,CALLS,median,median/1000,samples[math.ceil(n*.95)],samples[math.ceil(n*.99)]))
    return last
end
print("========== FASTBUFFER " .. tostring(F.Version) .. " ==========")
assert(F.Version == "2.9.0-rc.1", "Expected FastBuffer 2.9.0-rc.1")
print("========== ACCURACY ==========")

suite("FastBufferTest", function()
local F = require(script.Parent.FastBuffer)

local w = F.writer(0, 4096)
local r = F.reader(buffer.create(0), 4096)
local function fails(callback: () -> ())
	local ok = pcall(callback)
	assert(not ok, "Expected rejection")
end

w:writeUInt8(255)
w:writeUInt16(65535)
w:writeUInt32(4294967295)
w:writeInt8(-128)
w:writeInt16(-32768)
w:writeInt32(-2147483648)
w:writeFloat32(1.25)
w:writeFloat64(1 / 3)
w:writeBool(true)
w:writeBool(false)
w:writeString("hello\0world")
w:writeString("")
w:writeBuffer(buffer.fromstring("abc"))
w:writeBuffer(buffer.create(0))
r:reset(w:finish())
assert(r:readUInt8() == 255)
assert(r:readUInt16() == 65535)
assert(r:readUInt32() == 4294967295)
assert(r:readInt8() == -128)
assert(r:readInt16() == -32768)
assert(r:readInt32() == -2147483648)
assert(r:readFloat32() == 1.25)
assert(r:readFloat64() == 1 / 3)
assert(r:readBool())
assert(not r:readBool())
assert(r:readString() == "hello\0world")
assert(r:readString() == "")
assert(buffer.tostring(r:readBuffer()) == "abc")
assert(buffer.len(r:readBuffer()) == 0)
assert(r:remaining() == 0)
fails(function() r:readUInt8() end)

for _, value in {0, 1, 127, 128, 16383, 16384, 2097151, 2097152, 268435455, 268435456, 4294967295} do
	w:reset()
	w:writeVarUInt(value)
	assert(w:size() == F.varUIntSize(value))
	r:reset(w:finish())
	assert(r:readVarUInt() == value and r:remaining() == 0)
end

for _, value in {-2147483648, -129, -128, -1, 0, 1, 127, 128, 2147483647} do
	w:reset()
	w:writeVarInt(value)
	r:reset(w:finish())
	assert(r:readVarInt() == value and r:remaining() == 0)
end

for _, bytes in {"\128", "\128\0", "\255\255\255\255\16", "\255\255\255\255\128"} do
	r:reset(buffer.fromstring(bytes))
	fails(function() r:readVarUInt() end)
	assert(r:position() == 0)
end
r:reset(buffer.fromstring("\5ab"))
fails(function() r:readString() end)
assert(r:position() == 0)
r:reset(buffer.fromstring("\2ab"))
fails(function() r:readString(1) end)
assert(r:position() == 0)
assert(r:readString(2) == "ab")
r:reset(buffer.fromstring("\2"))
fails(function() r:readBool() end)
assert(r:position() == 0)

w:reset()
fails(function() w:writeUInt8(256) end)
fails(function() w:writeUInt8(0 / 0) end)
fails(function() w:writeInt32(-2147483649) end)
fails(function() w:writeVarUInt(1.5) end)
fails(function() w:writeString(string.rep("x", 4096)) end)
assert(w:size() == 0)
w:writeUInt8(123)
local snapshot = w:finish()
w:reset()
w:writeUInt8(45)
assert(buffer.readu8(snapshot, 0) == 123)
local target = buffer.create(16)
assert(w:finishInto(target, 2) == 1 and buffer.readu8(target, 2) == 45)
fails(function() w:finishInto(target, 16) end)

local function equalBytes(data: buffer, expected: string)
	assert(buffer.tostring(data) == expected, "Wire bytes mismatch")
end

local wireValues = {0, 127, 128, 16383, 16384, 2097151, 2097152, 268435455, 268435456, 4294967295}
local wireBytes = {"\0", "\127", "\128\1", "\255\127", "\128\128\1", "\255\255\127", "\128\128\128\1", "\255\255\255\127", "\128\128\128\128\1", "\255\255\255\255\15"}
for i = 1, #wireValues do
	w:reset()
	w:writeVarUInt(wireValues[i])
	equalBytes(w:finish(), wireBytes[i])
	for n = 0, #wireBytes[i] - 1 do
		r:reset(buffer.fromstring(string.sub(wireBytes[i], 1, n)))
		fails(function() r:readVarUInt() end)
		assert(r:position() == 0)
	end
end
w:reset()
w:writeUInt32(0x12345678)
w:writeVarInt(-1)
w:writeVarInt(1)
equalBytes(w:finish(), "\120\86\52\18\1\2")

local bounded = F.writer(0, 8)
bounded:reserve(8)
assert(bounded:size() == 0 and bounded:capacity() == 8)
bounded:writeUInt32(123)
fails(function() bounded:writeFloat64(1) end)
assert(bounded:size() == 4 and bounded:capacity() == 8)
bounded:trim()
assert(bounded:capacity() == 4 and bounded:size() == 4)
r:resetWriter(bounded)
assert(r:readUInt32() == 123 and r:remaining() == 0)
r:clear()
bounded:reset()
bounded:trim()
assert(bounded:capacity() == 0)
bounded:writeUInt8(9)
assert(bounded:capacity() <= 8 and bounded:size() == 1)
local zero = F.writer(0, 0)
fails(function() zero:writeBool(true) end)
assert(zero:size() == 0 and zero:capacity() == 0)

local wrong: any = {}
w:reset()
w:trim()
fails(function() w:writeString(wrong) end)
fails(function() w:writeFloat32(wrong) end)
fails(function() w:writeFloat64(wrong) end)
assert(w:size() == 0 and w:capacity() == 0)

local framed = buffer.fromstring("X\2abY")
r:resetRange(framed, 1, 3)
assert(r:position() == 0 and r:remaining() == 3)
assert(r:readString() == "ab" and r:position() == 3)
fails(function() r:readUInt8() end)
r:reset()
assert(r:position() == 0 and r:remaining() == 3)
r:seek(2)
assert(r:readUInt8() == 98)
fails(function() r:resetRange(framed, 2, 9) end)
assert(r:position() == 3)
r:clear()
assert(r:position() == 0 and r:remaining() == 0)
r:resetRange(framed, 1, 2)
fails(function() r:readString() end)
assert(r:position() == 0)

local payload = buffer.fromstring("abcdef")
local dest = buffer.fromstring("........")
w:reset()
w:writeRaw(payload, 1, 3)
w:writeBuffer(payload)
r:resetWriter(w)
assert(r:readRawInto(dest, 3, 1) == 3)
equalBytes(dest, ".bcd....")
local saved = r:position()
fails(function() r:readBufferInto(dest, 3) end)
fails(function() r:readBufferInto(dest, 0, 5) end)
assert(r:position() == saved)
equalBytes(dest, ".bcd....")
assert(r:readBufferInto(dest, 2) == 6 and r:remaining() == 0)
equalBytes(dest, ".babcdef")
r:clear()
local tiny = F.reader(buffer.create(0), 1)
fails(function() tiny:resetWriter(w) end)
assert(tiny:position() == 0 and tiny:remaining() == 0)
fails(function() tiny:resetRange(framed, 0, 2) end)
assert(tiny:remaining() == 0)
local oldSize = w:size()
fails(function() w:writeRaw(payload, -1) end)
fails(function() w:writeRaw(payload, 1, 6) end)
assert(w:size() == oldSize)
for _, value in wireValues do
	local width = F.varUIntSize(value)
	local exact = F.writer(0, width + 1)
	exact:writeUInt8(42)
	exact:writeVarUInt(value)
	local before = buffer.tostring(exact:finish())
	fails(function() exact:writeVarUInt(0) end)
	assert(buffer.tostring(exact:finish()) == before)
	local short = F.writer(width, width)
	short:writeUInt8(42)
	fails(function() short:writeVarUInt(value) end)
	assert(buffer.tostring(short:finish()) == "*")
end

for _, n in {0, 1, 127, 128, 16383, 16384} do
	local bytes = string.rep("x", n)
	local data = buffer.fromstring(bytes)
	local size = n + F.varUIntSize(n)
	local exact = F.writer(0, size)
	exact:writeString(bytes)
	local packetCopy = exact:finish()
	local payloadReader = F.reader(packetCopy)
	assert(payloadReader:readString(n) == bytes and payloadReader:remaining() == 0)
	payloadReader:reset()
	assert(buffer.tostring(payloadReader:readBuffer(n)) == bytes)
	payloadReader:reset()
	local output = buffer.create(n + 1)
	assert(payloadReader:readBufferInto(output, 1, n) == n)
	assert(buffer.readstring(output, 1, n) == bytes)
	exact:reset()
	exact:writeBuffer(data)
	assert(buffer.tostring(exact:finish()) == buffer.tostring(packetCopy))
	exact:reset()
	exact:writeUInt8(42)
	fails(function() exact:writeString(bytes) end)
	fails(function() exact:writeBuffer(data) end)
	assert(buffer.tostring(exact:finish()) == "*")
	exact:reset()
	exact:writeRaw(data)
	assert(buffer.tostring(exact:finish()) == bytes)
end
local packed = F.writer(0, 16)
local view = F.reader(buffer.create(0), 16)
for mask = 0, 255 do
	packed:reset()
	packed:writeFlags(bit32.btest(mask, 1), bit32.btest(mask, 2), bit32.btest(mask, 4), bit32.btest(mask, 8), bit32.btest(mask, 16), bit32.btest(mask, 32), bit32.btest(mask, 64), bit32.btest(mask, 128))
	equalBytes(packed:finish(), string.char(mask))
	view:resetWriter(packed)
	local flags = {view:readFlags()}
	for i = 1, 8 do assert(flags[i] == bit32.btest(mask, 2 ^ (i - 1))) end
	assert(view:remaining() == 0)
end
packed:clear()
assert(packed:size() == 0 and packed:capacity() == 0)
packed:writeUInt24(0x123456)
packed:writeInt24(-8388608)
packed:writeInt24(8388607)
packed:writeInt24(-1)
equalBytes(packed:finish(), "\86\52\18\0\0\128\255\255\127\255\255\255")
view:resetWriter(packed)
assert(view:readUInt24() == 0x123456 and view:readInt24() == -8388608)
assert(view:readInt24() == 8388607 and view:readInt24() == -1)
fails(function() view:readInt24() end)
fails(function() packed:writeUInt24(-1) end)
fails(function() packed:writeUInt24(16777216) end)
fails(function() packed:writeInt24(-8388609) end)
fails(function() packed:writeInt24(8388608) end)
assert(view:position() == 12 and packed:size() == 12)
view:clear()
packed:truncate(2)
packed:writeZeros(4)
packed:writeAt(0, buffer.fromstring("AB"))
equalBytes(packed:finish(), "AB\0\0\0\0")
fails(function() packed:writeAt(5, buffer.create(2)) end)
fails(function() packed:truncate(7) end)
fails(function() packed:writeZeros(11) end)
fails(function() packed:writeBits(47, 2, 0) end)
fails(function() packed:writeBits(0, 1, 2) end)
fails(function() packed:writeBits(0, 0, 0) end)
fails(function() packed:writeBits(0, 33, 0) end)
equalBytes(packed:finish(), "AB\0\0\0\0")
for width = 1, 32 do
	for offset = 0, 7 do
		packed:reset()
		packed:writeZeros(6)
		local mask = 2 ^ width - 1
		packed:writeBits(8 + offset, width, mask)
		view:resetRange(packed:finish(), 1, 5)
		assert(view:readBits(offset, width) == mask and view:position() == 0)
		for bit = 0, 39 do
			assert(view:readBits(bit, 1) == (if bit >= offset and bit < offset + width then 1 else 0))
		end
		packed:writeBits(8 + offset, width, 0)
		equalBytes(packed:finish(), string.rep("\0", 6))
	end
end
fails(function() view:readBits(-1, 1) end)
fails(function() view:readBits(39, 2) end)
assert(view:position() == 0)
local tight = F.writer(0, 2)
fails(function() tight:writeUInt24(1) end)
assert(tight:size() == 0)

do
	local dst = buffer.create(9)
	buffer.fill(dst, 0, 255)
	local direct = F.writerInto(dst, 8)
	direct:writeUInt16Array({1, 65535, 3, 4})
	direct:trim()
	fails(function() direct:writeBool(true) end)
	assert(buffer.readu16(dst, 2) == 65535 and buffer.readu8(dst, 8) == 255)
	local input = F.reader(dst)
	input:resetWriter(direct)
	local reuse = {8, 9, 10, 11, 12}
	fails(function() input:readUInt16Array(5, reuse) end)
	assert(#reuse == 5 and input:position() == 0)
	assert(input:readUInt16Array(4, reuse) == reuse and #reuse == 4 and reuse[2] == 65535)
	fails(function() input:resetWriter(({_data = dst, _pos = 99} :: any)) end)
	assert(input:position() == 8 and input:remaining() == 0)
	direct:reset()
	local before = buffer.tostring(dst)
	fails(function() direct:writeUInt8Array({4, 5, 256}) end)
	fails(function() direct:writeUInt8Array({[1] = 2, [3] = 4}) end)
	assert(direct:size() == 0 and buffer.tostring(dst) == before)
	direct:writeUInt32Array({4294967295, 42})
	assert(buffer.readu32(dst, 0) == 4294967295)
	direct:reset()
	direct:trim()
	direct:writeUInt8(9)
	assert(buffer.readu8(dst, 0) == 9)
	local x = F.writer(0)
	x:writeUInt8Array({0, 255})
	x:writeInt16Array({-32768, 32767})
	x:writeInt32Array({-2147483648, 2147483647})
	x:writeFloat32Array({-1.25, 0, 16.5})
	x:writeUInt32Array({42})
	input:resetWriter(x)
	assert(input:readUInt8Array(2)[2] == 255)
	assert(input:readInt16Array(2)[1] == -32768)
	assert(input:readInt32Array(2)[2] == 2147483647)
	assert(input:readFloat32Array(3)[1] == -1.25)
	assert(input:readUInt32Array(1)[1] == 42 and input:remaining() == 0)

	local bits = F.bitWriterInto(dst, 2)
	bits:writeUInt(100, 7)
	bits:writeUInt(25, 5)
	bits:writeBool(true)
	bits:writeBool(false)
	bits:writeUInt(3, 2)
	assert(bits:bitSize() == 16 and buffer.readu16(dst, 0) == 0xDCE4)
	fails(function() bits:writeBool(true) end)
	local br = F.bitReader(dst, 16)
	assert(br:readUInt(7) == 100 and br:readUInt(5) == 25 and br:readBool() and not br:readBool() and br:readUInt(2) == 3)
	bits:reset()
	bits:writeBool(true)
	assert(buffer.readu8(dst, 0) == 1 and bits:size() == 1)
	bits:align()
	bits:writeInt(-5, 4)
	br:reset(bits:finish(), 12)
	assert(br:readBool())
	br:align()
	assert(br:readInt(4) == -5 and br:remainingBits() == 0)
	fails(function() br:readBool() end)
	br:reset(buffer.fromstring("\255"))
	br:readBool()
	fails(function() br:align() end)
	assert(br:remainingBits() == 7)
	local stream = F.bitWriter(0)
	for width = 1, 32 do
		for offset = 0, 7 do
			stream:reset()
			if offset > 0 then stream:writeUInt(0, offset) end
			local bound = 2 ^ (width - 1)
			stream:writeInt(-bound, width)
			stream:writeInt(bound - 1, width)
			stream:writeUInt(2 ^ width - 1, width)
			stream:writeQuantized(1, -1, 1, width)
			stream:writeFixed(-0.5, 16, 8)
			br:reset(stream:finish(), stream:bitSize())
			if offset > 0 then assert(br:readUInt(offset) == 0) end
			assert(br:readInt(width) == -bound and br:readInt(width) == bound - 1)
			assert(br:readUInt(width) == 2 ^ width - 1 and br:readQuantized(-1, 1, width) == 1)
			assert(br:readFixed(16, 8) == -0.5 and br:remainingBits() == 0)
		end
	end
	stream:reset()
	fails(function() stream:writeFixed(1000, 8, 4) end)
	fails(function() stream:writeQuantized(2, -1, 1, 8) end)
	fails(function() stream:writeUInt(4, 2) end)
	assert(stream:bitSize() == 0)
	local half = buffer.create(2)
	local hw = F.writerInto(half)
	local hr = F.reader(half)
	for code = 0, 65535 do
		buffer.writeu16(half, 0, code)
		hr:reset()
		local value = hr:readFloat16()
		hw:reset()
		hw:writeFloat16(value)
		local expected = if code % 32768 > 31744 then 0x7E00 else code
		assert(buffer.readu16(half, 0) == expected, tostring(code))
	end
	for _, pair in {{65520, 31744}, {65504, 31743}, {2^-25, 0}, {3*2^-25, 2}, {1+2^-11, 15360}, {1+2^-11+2^-40, 15361}} do
		hw:reset()
		hw:writeFloat16(pair[1])
		assert(buffer.readu16(half, 0) == pair[2])
	end
end
print("FastBuffer 1.4 regressions passed")

print("FastBuffer fixed regressions passed")

local rng = Random.new(271828)
local cases = 1000000
local start = os.clock()
local scratch = buffer.create(32)
w:reset()
w:reserve(32)
local capacity = w:capacity()
local upperBounds = {127, 16383, 2097151, 268435455, 4294967295}
for i = 1, cases do
	if i % 1000 == 0 then task.wait() end
	local width = i % 5
	local upper = upperBounds[width + 1]
	local unsigned = (rng:NextInteger(0, 65535) * 65536 + rng:NextInteger(0, 65535)) % (upper + 1)
	local signed = if i % 2 == 0 then bit32.rshift(unsigned, 1) else -bit32.rshift(unsigned, 1) - 1
	w:reset()
	w:writeVarUInt(unsigned)
	w:writeVarInt(signed)
	w:writeUInt32(unsigned)
	w:writeInt32(signed)
	local u24 = unsigned % 16777216
	local s24 = u24 - 8388608
	w:writeUInt24(u24)
	w:writeInt24(s24)
	local bitStart = w:size() * 8
	local bits = i % 32 + 1
	local field = unsigned % (2 ^ bits)
	w:writeZeros(5)
	w:writeBits(bitStart + i % 7, bits, field)
	r:resetWriter(w)
	assert(r:readVarUInt() == unsigned and r:readVarInt() == signed)
	assert(r:readUInt32() == unsigned and r:readInt32() == signed)
	assert(r:readUInt24() == u24 and r:readInt24() == s24)
	assert(r:readBits(bitStart + i % 7, bits) == field)
	r:skip(5)
	assert(r:remaining() == 0)
	assert(w:capacity() == capacity)
	if i % 10000 == 0 then task.wait() end
end
r:clear()
print(string.format("FastBuffer correctness: %d mixed integer round trips passed in %.3f s (includes yields)", cases, os.clock() - start))

local iterations = 200000
local function benchmark(name: string, callback: (number) -> ())
	local timings = {}
	for i = 1, 5000 do callback(i) end
	for trial = 1, 5 do
		local began = os.clock()
		for i = 1, iterations do callback(i) end
		timings[trial] = (os.clock() - began) * 1e9 / iterations
		task.wait()
	end
	table.sort(timings)
	print(string.format("%-29s | %9.2f ns/op median | %8.2f ms/trial", name, timings[3], timings[3] * iterations / 1e6))
end
benchmark("Native writeu32", function(i) buffer.writeu32(scratch, 0, i) end)
benchmark("UInt32 reset/write", function(i) w:reset(); w:writeUInt32(i) end)
benchmark("VarUInt small reset/write", function(i) w:reset(); w:writeVarUInt(i % 128) end)
benchmark("VarUInt mixed reset/write", function(i) w:reset(); w:writeVarUInt(i * 10000) end)
benchmark("Snapshot round trip", function(i) w:reset(); w:writeUInt32(i); r:reset(w:finish()); r:readUInt32() end)
benchmark("Borrowed round trip", function(i) w:reset(); w:writeUInt32(i); r:resetWriter(w); r:readUInt32() end)
benchmark("Scratch round trip", function(i) w:reset(); w:writeUInt32(i); local n = w:finishInto(scratch); r:resetRange(scratch, 0, n); r:readUInt32() end)
r:clear()
local block = buffer.create(16)
benchmark("Raw 16 reset/write", function() w:reset(); w:writeRaw(block) end)
benchmark("Buffer 16 reset/write", function() w:reset(); w:writeBuffer(block) end)
benchmark("String 16 reset/write", function() w:reset(); w:writeString("0123456789abcdef") end)

end)

suite("FixedTest", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
for _, bare in {false, true} do
	local schema = F.schema({Coins=T.UInt(32), Health=T.UInt(8), Level=T.Int(16), Ready=T.Bool, Team=T.UInt(8)}, {headerless=bare})
	local n = assert(schema:fixedSize())
	local dst = buffer.create(n+1)
	local row = {Coins=4294967295, Health=255, Level=-32768, Ready=true, Team=255}
	local out: F.Record = {}
	for i=1,10000 do
		row.Team = i%256
		row.Ready = i%2==0
		buffer.fill(dst,0,255)
		assert(schema:encodeInto(dst,row)==n and buffer.readu8(dst,n)==255)
		assert(buffer.readu16(dst,n-2)==row.Team*2+(if row.Ready then 1 else 0))
		assert(buffer.tostring(schema:encode(row))==buffer.readstring(dst,0,n))
		schema:decodeInto(out,dst,n)
		for key,value in row do assert(out[key]==value) end
	end
	local before = buffer.tostring(dst)
	row.Team = 256
	assert(not pcall(function() schema:encodeInto(dst,row) end))
	assert(buffer.tostring(dst)==before)
end
print("FastBuffer 2.1 fixed writes passed")

end)

suite("NestedTest", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
local function reject(fn: () -> ())
	assert(not pcall(fn), "Expected error")
end
local Item = T.Struct({Id=T.UInt(16), Count=T.UInt(8), Note=T.Optional(T.Text(64,8)), Locked=T.Optional(T.Bool)})
local inventory = T.List(Item,64,8)
local tags = T.Map(T.String(12),T.Int(13),16,8)
local S = F.schema({Items=inventory, Tags=tags, Blob=T.Buffer(256,16), Active=T.Bool})
local items = {{Id=65535,Count=0,Note="x\0y",Locked=false},{Id=1,Count=250}}
local state = {Items=items, Tags={A=-4096,Z=4095}, Blob=buffer.fromstring("x\0y"), Active=false}
local wire = S:encode(state)
local out = S:decode(wire)
assert(S:size(state)==buffer.len(wire) and not out.Active and out.Items[1].Note=="x\0y" and out.Items[1].Locked==false)
assert(out.Items[2].Locked==nil and out.Items[2].Count==250 and out.Tags.A==-4096 and out.Tags.Z==4095)
assert(buffer.tostring(out.Blob)=="x\0y" and out.Blob~=state.Blob)
local update = {Items={},Tags={Z=10},Blob=state.Blob,Active=true}
local delta = S:encodeDelta(state,update,88)
local applied = S:decodeDelta(out,delta,88)
assert(applied.Active and #applied.Items==0 and applied.Tags.Z==10 and applied.Tags.A==nil and #out.Items==2)
for n=0,buffer.len(wire)-1 do reject(function() S:decodeFrom(wire,n) end) end
local pool = F.pool(512,2)
local leased,id = S:encodePooled(pool,state)
assert(buffer.tostring(leased)==buffer.tostring(wire) and pool:release(leased,id))
local map = F.codec(tags)
assert(buffer.tostring(map:encode({A=1,B=2}))==buffer.tostring(map:encode({B=2,A=1})))
local integers = F.codec(T.Map(T.UInt(8),T.Bool,3,8))
for _,bad in {"\2\1\1\1\0", "\2\2\1\1\0", "\1\0\2", "\4", "\1"} do
	assert(integers:tryDecode(buffer.fromstring(bad))==nil)
end
local list = F.codec(inventory)
local scratch = buffer.create(512)
buffer.fill(scratch,0,255)
local p = list:writeAt(scratch,3,items)
local stop = map:writeAt(scratch,p,state.Tags)
local decoded, nextByte = list:readAt(scratch,3)
local decodedMap, finish = map:readAt(scratch,nextByte,stop)
assert(p==nextByte and finish==stop and decodedMap.A==-4096 and decoded[2].Id==1)
assert(buffer.readu8(scratch,2)==255 and buffer.readu8(scratch,stop)==255)
reject(function() list:readAt(scratch,3,p-1) end)
reject(function() list:writeAt(scratch,511,items) end)
reject(function() list:encode({[2]=items[1]}) end)
reject(function() F.codec(T.List(T.UInt(8),1)):encode({1,2}) end)
reject(function() F.codec(T.List(T.UInt(8),1)):encode({256}) end)
reject(function() F.codec(T.List(T.UInt(8),1)):decode(buffer.fromstring("\128\0")) end)
reject(function() F.codec(T.Struct({A=T.Bool})):encode({A=false,B=true}) end)
reject(function() F.codec(T.Struct({A=T.Bool})):encode({}) end)
reject(function() F.codec(T.Text(3,8)):encode("abcd") end)
reject(function() T.Map(T.Float32,T.UInt(8)) end)
reject(function() T.List(T.Optional(T.Bool)) end)
reject(function() T.List(T.List(T.Bool,4096),4096) end)
reject(function()
	local f=T.Bool
	for i=1,13 do f=T.List(f,1) end
end)
reject(function() T.List(T.UInt(8),256,8) end)
reject(function() F.codec(T.UInt(3)):decode(buffer.fromstring("\8")) end)
local old = F.schema({Score=T.UInt(8)})
local new = F.schema({Coins=T.VarUInt, Name=T.Optional(T.String(32))})
local initial = old:encode({Score=250})
local migrated = F.migrate(old,new,initial,function(v) return {Coins=v.Score+100, Name="Player"} end)
assert(new:decode(migrated).Coins==350 and old:decode(initial).Score==250)
reject(function() F.migrate(old,new,initial) end)
reject(function() F.migrate(old,new,buffer.fromstring(buffer.tostring(initial).."x")) end)
for _,width in {8,16,32} do
	local blob = F.codec(T.Buffer(255,width))
	local txt = F.codec(T.Text(255,width))
	local bytes = string.rep("x",255)
	assert(blob:size(buffer.fromstring(bytes))==255+width/8)
	assert(txt:decode(txt:encode(bytes))==bytes)
	assert(buffer.tostring(blob:decode(blob:encode(buffer.fromstring(bytes))))==bytes)
end
local nested = F.codec(T.List(T.Struct({Items=inventory,Tags=tags,XP=T.VarUInt}),10,16))
for i=1,100000 do
	if i % 1000 == 0 then task.wait() end
	if i%500==0 then task.wait() end
	local record = {{Items=items, Tags=state.Tags,XP=i}}
	local data = nested:encode(record)
	local restored = nested:decode(data)
	assert(buffer.len(data)==nested:size(record) and restored[1].XP==i and restored[1].Items[1].Locked==false)
end
print("100000 nested round trips plus collection, offset and migration checks passed")
local dyn = F.codec(T.Table(10,3))
local dictionary: any = {coins=42,settings={volume=0.5,active=false},blob=buffer.fromstring("abc"),[1]="a"}
local plain = dyn:decode(dyn:encode(dictionary))
assert(plain.coins==42 and plain.settings.active==false and plain[1]=="a" and buffer.tostring(plain.blob)=="abc")
dictionary.self=dictionary
reject(function() dyn:encode(dictionary) end)
reject(function() dyn:encode({a={b={c={d=1}}}}) end)
reject(function() dyn:encode({[true]=4}) end)
reject(function() dyn:decode(buffer.fromstring("\1\3\255\0\0")) end)
reject(function() F.codec(T.Table(1)):encode({a={b=1}}) end)
local e = F.codec(T.Table(1))
assert(e:decode(e:encode({[""]=false}))[""]==false)
print("Dynamic table limits and cycles passed")

end)

suite("PoolTest", function()
local F = require(script.Parent.FastBuffer)
local function reject(fn: () -> ())
	assert(not pcall(fn), "Expected rejection")
end

local pool = F.pool(64, 2)
local other = F.pool(64, 2)
local first, old = pool:acquire(32)
buffer.fill(first, 0, 255)
assert(not other:release(first, old))
assert(pool:release(first, old) and not pool:release(first, old))
local same, newer = pool:acquire(32)
assert(first == same and newer ~= old and not pool:release(first, old))
assert(buffer.tostring(same) == string.rep("\0", 32))
local second, t = pool:acquire(32)
assert(second ~= first)
reject(function() pool:acquire(1) end)
pool:clear()
assert(pool:stats().active == 2 and pool:stats().bytes == 64)
assert(pool:release(second, t))
local small, st = pool:acquire(16)
assert(pool:stats().bytes == 48 and pool:stats().evictions == 1)
assert(pool:release(small, st) and pool:release(same, newer))
pool:clear()
assert(pool:stats().bytes == 0 and pool:stats().active == 0)
reject(function() pool:acquire(65) end)
reject(function() pool:acquire(0) end)
local T = F.Types
local schema = F.schema({Id=T.VarUInt, Name=T.String(25), Flag=T.Optional(T.Bool), Label=T.String(25), X=T.UInt(7)}, {maxBytes=64})
local a = {Id=123, Name="Sample", Label="Sample", X=60, Flag=true}
local b = {Id=123, Name="Sample", Label="Sample", X=5}
local dst = buffer.create(256)
buffer.fill(dst, 0, 255)
local n = schema:encodeInto(dst,a)
local packet = schema:encode(a)
assert(buffer.readstring(dst,0,n) == buffer.tostring(packet) and buffer.readu8(dst,n) == 255)
assert(schema:decodeFrom(dst,n).Flag == true)
reject(function() schema:decodeFrom(dst,n+1) end)
reject(function() schema:decodeFrom(dst,n-1) end)
local dn = schema:encodeDeltaInto(dst,a,b,44)
local delta = schema:encodeDelta(a,b,44)
assert(buffer.readstring(dst,0,dn) == buffer.tostring(delta) and schema:decodeDeltaFrom(a,dst,dn,44).Flag == nil)
local tooSmall = buffer.fromstring("ABC")
reject(function() schema:encodeInto(tooSmall,a) end)
assert(buffer.tostring(tooSmall) == "ABC")
local ok, reason = schema:tryDecodeDelta(a,delta,43)
assert(ok == nil and reason ~= nil and a.Flag == true)
assert(schema:tryDecode(buffer.create(0)) == nil)
assert(schema:tryEncode({}) == nil and schema:tryEncodeDelta(a,{},44) == nil)
local encoded = schema:tryEncode(a)
assert(encoded and schema:tryDecode(encoded) ~= nil)
local info = schema:inspect(delta)
assert(info.headerOK and info.revision == 44 and info.mode == "delta" and info.bytes == dn)
assert(schema:inspect(packet).mode == "snapshot" and not schema:inspect(buffer.create(3)).headerOK)
assert(F.hex(buffer.fromstring("x\0\255")) == "78 00 FF")
reject(function() F.hex(buffer.create(512),0,257) end)
local writer = F.writer(0,6)
assert(writer:tryWriteBool(false) and writer:tryWriteUInt32(4294967295))
assert(not writer:tryWriteVarUInt(128) and not writer:tryWriteVarInt(1000))
assert(not writer:tryWriteString("a") and not writer:tryWriteBuffer(buffer.create(1)))
assert(writer:size() == 5)
local reader = F.reader(writer:finish())
local flag, failure = reader:tryReadBool()
assert(flag == false and failure == nil and reader:tryReadUInt32() == 4294967295)
assert(reader:tryReadVarUInt() == nil and reader:tryReadVarInt() == nil and reader:position() == 5)
assert(reader:tryReadString() == nil and reader:tryReadBuffer() == nil and reader:position() == 5)
local flags = F.schema({A=T.Bool})
local pad = buffer.fromstring("\255\255\255\255\255")
flags:encodeInto(pad,{A=false})
assert(buffer.readu8(pad,4) == 0 and flags:decode(pad).A == false)
local pos = F.schema({P=T.Color3})
reject(function() pos:encodePooled(pool,{P=1}) end)
assert(pool:stats().active == 0)
local reuse = F.pool(128, 3)
local cases = 100000
for i = 1, cases do
	if i % 1000 == 0 then task.wait() end
	if i % 1000 == 0 then task.wait() end
	a.X = i % 128
	local full, id = schema:encodePooled(reuse,a)
	local diff, token = schema:encodeDeltaPooled(reuse,a,b,i)
	assert(schema:decode(full).X == a.X)
	assert(schema:decodeDelta(a,diff,i).X == 5)
	assert(reuse:release(full,id) and reuse:release(diff,token))
end
local stats = reuse:stats()
assert(stats.active == 0 and stats.bytes <= 128 and stats.allocations == 3 and stats.hits == 2 * cases - 3)
print("Pool tests passed",cases,stats.allocations,stats.hits,stats.bytes)

end)

suite("ReuseTest", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
local state = F.schema({Health=T.UInt(7), XP=T.UInt(32), Offset=T.Int(12), Alive=T.Bool})
local size = assert(state:fixedSize())
local data = buffer.create(size)
local target: F.Record = {}
local source = {Health=100, XP=0, Offset=0, Alive=true}
for i = 1,100000 do
	if i % 1000 == 0 then task.wait() end
	source.XP = i * 256
	source.Offset = i % 4096 - 2048
	source.Alive = i % 2 == 1
	local n = state:encodeInto(data, source)
	assert(n == size and state:decodeInto(target, data, n) == target)
	assert(target.Health == 100 and target.XP == source.XP and target.Offset == source.Offset and target.Alive == source.Alive)
	if i % 5000 == 0 then task.wait() end
end
local xp = target.XP
assert(not pcall(function() state:decodeInto(target, data, size - 1) end))
assert(target.XP == xp)
print("FastBuffer 1.8 reuse checks passed")

end)

suite("SchemaTest", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
local function reject(fn: () -> ())
	assert(not pcall(fn), "Expected rejection")
end
local s = F.schema({A=T.String(32), B=T.String(32), C=T.Optional(T.Bool), D=T.Int(32), E=T.UInt(32), F=T.VarInt, G=T.VarUInt, H=T.Optional(T.String(32))})
local copy = F.schema({H=T.Optional(T.String(32)), G=T.VarUInt, F=T.VarInt, E=T.UInt(32), D=T.Int(32), C=T.Optional(T.Bool), B=T.String(32), A=T.String(32)})
local a = {A="alpha\0beta",B="alpha\0beta",C=false,D=-2147483648,E=4294967295,F=-2147483648,G=4294967295,H=""}
local b = {A="alpha\0beta", B="alpha\0beta",D=2147483647,E=0,F=2147483647,G=0}
local p = s:encode(a)
local baseline = copy:decode(p)
assert(baseline.C == false and baseline.D == a.D and baseline.E == a.E and baseline.F == a.F and baseline.G == a.G and baseline.H == "")
assert(buffer.tostring(p) == buffer.tostring(copy:encode(a)) and buffer.len(p) == s:size(a))
local d = s:encodeDelta(a, b, 4294967295)
assert(s:deltaSize(a,b,4294967295) == buffer.len(d))
local result = copy:decodeDelta(baseline, d, 4294967295)
assert(result.C == nil and result.H == nil and result.D == b.D and result.E == 0)
assert(baseline.C == false and baseline.H == "")
reject(function() s:decodeDelta(baseline,d,0) end)
reject(function() s:decode(d) end)
reject(function() s:decodeDelta(a,p,4294967295) end)
reject(function() s:decode(buffer.fromstring(buffer.tostring(p) .. "x")) end)
reject(function() s:encode({A="a"}) end)
reject(function() s:encodeDelta(a,b,-1) end)
reject(function() F.schema({X=T.Int(33)}) end)
reject(function() F.schema({X=T.Optional(T.Optional(T.Bool))}) end)
reject(function() F.schema({X=T.Bool}, {maxBytes=4}):encode({X=true}) end)
reject(function() F.schema({X=T.Bool}):encode({X=true,Y=true}) end)
reject(function() F.schema({X=T.UInt(1)}):decode(p) end)
for _, data in {p,d} do
	for n = 0, buffer.len(data)-1 do
		local slice = buffer.fromstring(buffer.readstring(data,0,n))
		if data == p then reject(function() s:decode(slice) end)
		else reject(function() s:decodeDelta(a,slice,4294967295) end) end
	end
end
local flags = F.schema({A=T.Bool})
local bad = flags:encode({A=false})
buffer.writeu8(bad,4,128)
reject(function() flags:decode(bad) end)
local names = F.schema({A=T.String(), B=T.String()})
local plain = F.schema({A=T.String(), B=T.String()}, {deduplicate=false})
local pair = {A=string.rep("a",128),B=string.rep("a",128)}
local ref = names:encode(pair)
assert(names:decode(ref).B == pair.A and names:size(pair) < plain:size(pair))
assert(plain:decode(plain:encode(pair)).B == pair.B)
buffer.writeu8(ref,buffer.len(ref)-1,1)
reject(function() names:decode(ref) end)
local limited = F.schema({A=T.String(8), B=T.String(1)})
local over = limited:encode({A="long", B=""})
buffer.writebits(over,33,1,1)
reject(function() limited:decode(over) end)
local floats = F.schema({H=T.Float16, S=T.Float32, D=T.Float64})
local fp = {H=0.5,S=1.25,D=0.0}
local nextFP = floats:decodeDelta(fp,floats:encodeDelta(fp,{H=0.5,S=1.25,D=-0.0},1),1)
assert(1/nextFP.D == -math.huge)
local values = floats:decode(floats:encode(fp))
assert(values.H == fp.H and values.S == fp.S and values.D == fp.D)
local tiny = F.schema({ID=T.UInt(4)})
assert(tiny:deltaSize({ID=0},{ID=1},1) > tiny:size({ID=1}))
print("Schema regressions passed")
local function make(i: number): F.Record
	local n = "player" .. tostring(i % 71)
	local state: F.Record = {A=n, B=if i%3 == 0 then n else "team",D=i*137%4294967296-2147483648,E=i*7919%4294967296,F=i%4031-2015,G=i}
	if i%4 ~= 0 then state.C = i%2 == 1 end
	if i%5 ~= 0 then state.H = if i%3 == 0 then n else "" end
	return state
end
local previous = make(0)
local begin = os.clock()
local cases = 10000
for i = 1, cases do
	if i % 1000 == 0 then task.wait() end
	local state = make(i)
	local full = s:encode(state)
	local delta = s:encodeDelta(previous,state,i)
	assert(buffer.len(full) == s:size(state) and buffer.len(delta) == s:deltaSize(previous,state,i))
	local decoded = s:decode(full)
	local applied = s:decodeDelta(previous,delta,i)
	for key, v in state do assert(decoded[key] == v and applied[key] == v) end
	assert(decoded.C == state.C and applied.C == state.C and decoded.H == state.H and applied.H == state.H)
	previous = applied
	if i % 1000 == 0 then task.wait() end
end
print("Full and delta cases",cases,os.clock()-begin)

end)

suite("SpatialTest", function()
local F = require(script.Parent.FastBuffer)
local w = F.writer(0, 256)
local r = F.reader(buffer.create(0))
local function rejects(f: () -> ())
	assert(not pcall(f))
end

local v2 = Vector2.new(-2.5, 3.25)
local v3 = Vector3.new(1000, -3, 0.25)
local color = Color3.fromRGB(13, 42, 255)
local ui = UDim2.new(0.5, -40000, 0.25, 70000)
w:writeVector2(v2)
w:writeVector3(v3)
w:writeVector3Quantized(v3, 0.125)
w:writeColor3(color)
w:writeUDim2(ui)
assert(w:size() == 45)
r:resetWriter(w)
assert(r:readVector2() == v2 and r:readVector3() == v3)
assert(r:readVector3Quantized(0.125) == v3 and r:readColor3() == color)
assert(r:readUDim2() == ui and r:remaining() == 0)
w:reset()
w:writeVector3Quantized(Vector3.new(-32768, 0, 32767), 1)
r:resetWriter(w)
assert(r:readVector3Quantized(1) == Vector3.new(-32768, 0, 32767))
rejects(function() w:writeVector3Quantized(v3, 0) end)
rejects(function() w:writeQuaternion(0,0,0,0) end)
rejects(function() w:writeQuaternion(0/0,1,0,0) end)
assert(w:size() == 6)
local dst = buffer.create(12)
buffer.fill(dst, 0, 255)
local direct = F.writerInto(dst, 11)
rejects(function() direct:writeCFrameCompressed(CFrame.new()) end)
rejects(function() direct:writeVector3(v3) end)
assert(direct:size() == 0 and buffer.tostring(dst) == string.rep("\255", 12))
r:reset(dst)
rejects(function() r:readCFrameCompressed() end)
assert(r:position() == 0)
for length = 0, 47 do
	r:reset(buffer.create(length))
	rejects(function() r:readCFrame() end)
	if length < 12 then rejects(function() r:readCFrameCompressed() end) end
	assert(r:position() == 0)
end
direct = F.writerInto(dst)
rejects(function() direct:writeCFrameCompressed(CFrame.new(500,0,0)) end)
assert(direct:size() == 0 and buffer.tostring(dst) == string.rep("\255", 12))
for _, scale in {1, -1, 1e-250, 1e250} do
	w:reset()
	w:writeQuaternion(scale,scale,scale,scale)
	r:resetWriter(w)
	local a,b,c,d = r:readQuaternion()
	assert(math.abs(a+b+c+d-2) < 1e-6)
end
local maxPosition, maxAngle = 0, 0
local function verify(cf: CFrame)
	w:reset()
	w:writeCFrameCompressed(cf)
	w:writeCFrame(cf)
	assert(w:size() == 60)
	r:resetWriter(w)
	local compact = r:readCFrameCompressed()
	local full = r:readCFrame()
	assert(r:remaining() == 0)
	local p = {cf:GetComponents()}
	local q = {compact:GetComponents()}
	local f = {full:GetComponents()}
	local sum = 0
	for j = 1, 12 do
		assert(math.abs(p[j] - f[j]) < 0.000001)
		local delta = math.abs(p[j] - q[j])
		if j <= 3 then maxPosition = math.max(maxPosition, delta) else sum += delta * delta end
	end
	local degrees = math.deg(2 * math.asin(math.sqrt(sum / 8)))
	maxAngle = math.max(maxAngle, degrees)
	assert(maxPosition <= 0.00503 and maxAngle < 0.012)
end
verify(CFrame.new())
verify(CFrame.Angles(math.pi, 0, 0))
verify(CFrame.Angles(0, math.pi, 0))
verify(CFrame.Angles(0, 0, math.pi))
local rng = Random.new(150)
for i = 1, 100000 do
	if i % 1000 == 0 then task.wait() end
	local x,y,z = rng:NextNumber(-300,300),rng:NextNumber(-300,300),rng:NextNumber(-300,300)
	local a,b,c = rng:NextNumber(-math.pi,math.pi),rng:NextNumber(-math.pi,math.pi),rng:NextNumber(-math.pi,math.pi)
	verify(CFrame.new(x,y,z) * CFrame.Angles(a,b,c))
	if i % 2000 == 0 then task.wait() end
end
print("100004 CFrames passed. Max per-axis studs and angular degrees", maxPosition, maxAngle)
local T = F.Types
local layout = F.schema({uv=T.Vector2, pos=T.Vector3, offset=T.Vector3Quantized(0.125,16), tint=T.Color3, ui=T.UDim2, full=T.CFrame, compact=T.Optional(T.CFrameCompressed(0.01))})
local pose = CFrame.new(10,2,-30) * CFrame.Angles(0,0.75,0)
local fields = {uv=v2, pos=v3, offset=v3, tint=color, ui=ui, full=pose, compact=pose}
local snapshot = layout:encode(fields)
assert(layout:size(fields) == buffer.len(snapshot))
local decoded = layout:decode(snapshot)
assert(decoded.uv == v2 and decoded.pos == v3 and decoded.offset == v3 and decoded.tint == color and decoded.ui == ui)
assert((decoded.compact.Position - pose.Position).Magnitude < 0.01)
local update = {uv=v2, pos=v3, offset=v3, tint=color, ui=ui, full=pose}
local delta = layout:encodeDelta(fields,update,12)
local applied = layout:decodeDelta(decoded, delta,12)
assert(applied.compact == nil and decoded.compact ~= nil and applied.full == pose)
print("Spatial schema snapshot and delta bytes",buffer.len(snapshot),buffer.len(delta))
local colorLayout = F.schema({Color=T.Color3})
local pool = F.pool(16,1)
local invalid = {Color=Color3.new(1.5,0,0)}
rejects(function() colorLayout:encodePooled(pool, invalid) end)
assert(pool:stats().active == 0 and pool:stats().idle == 0 and pool:stats().allocations == 0)
local packet,ticket = colorLayout:encodePooled(pool,{Color=color})
assert(colorLayout:decode(packet).Color == color)
assert(pool:release(packet,ticket))
print("Pool recovered after spatial write failure")
local noTag = F.schema({uv=T.Vector2, pos=T.Vector3, offset=T.Vector3Quantized(0.125,16), tint=T.Color3, ui=T.UDim2, full=T.CFrame, compact=T.Optional(T.CFrameCompressed(0.01))},{headerless=true})
local barePacket = noTag:encode(fields)
assert(buffer.tostring(barePacket)==buffer.readstring(snapshot,4,buffer.len(snapshot)-4))
local bareDelta = noTag:encodeDelta(fields,update,12)
assert(buffer.tostring(bareDelta)==buffer.readstring(delta,4,buffer.len(delta)-4))
assert(noTag:decodeDelta(noTag:decode(barePacket),bareDelta,12).compact==nil)
local Spatial = T.Struct({u=T.UDim,v2=T.Vector2int16,v3=T.Vector3int16,region=T.Region3int16,brick=T.BrickColor,range=T.NumberRange,ray=T.Ray,rect=T.Rect,angle=T.Angle8})
local region = Region3int16.new(Vector3int16.new(-3,-2,-1),Vector3int16.new(3,2,1))
local test = {
	u=UDim.new(.5,-7), v2=Vector2int16.new(-1,3), v3=Vector3int16.new(1,2,3),
	region=region, brick=BrickColor.new(23), range=NumberRange.new(1,9),
	ray=Ray.new(Vector3.new(0,1,2),Vector3.new(1,0,0)), rect=Rect.new(0,1,2,3),angle=-math.pi/2
}
local codec = F.codec(Spatial)
local restored = codec:decode(codec:encode(test))
assert(restored.u.Offset==-7 and restored.v2.X==-1 and restored.v3.Z==3)
assert(restored.region.Min.X==-3 and restored.range.Max==9 and restored.brick.Number==23)
assert(restored.ray.Direction.X==1 and restored.rect.Max.X==2 and math.abs(restored.angle-3*math.pi/2)<1e-6)
local effects = F.schema({points=T.List(T.Vector3Quantized(0.125),8),settings=Spatial})
local output = effects:decode(effects:encode({points={v3},settings=test}))
assert(output.points[1]==v3 and output.settings.v2.Y==3)
print("Extended spatial codecs passed")
local appearance = F.schema({material=T.EnumItem(Enum.Material),gradient=T.ColorSequence,scale=T.NumberSequence,extra=T.Table()})
local style = {material=Enum.Material.Grass,gradient=ColorSequence.new(Color3.fromRGB(255,0,0),Color3.fromRGB(0,0,255)),scale=NumberSequence.new(0,1),extra={v=v3}}
local styleOut = appearance:decode(appearance:encode(style))
assert(styleOut.material==style.material and styleOut.gradient.Keypoints[2].Value.B==1 and styleOut.scale.Keypoints[2].Value==1 and styleOut.extra.v==v3)
print("Enums and sequences passed")

end)

suite("Spatial26", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
local function rejected(fn) assert(not pcall(fn)) end
local function distance(a,b)
	local x,y,z = a.X-b.X,a.Y-b.Y,a.Z-b.Z
	return math.max(math.abs(x),math.abs(y),math.abs(z))
end
local function angle(a,b)
	local p,q = {a:GetComponents()},{b:GetComponents()}
	local sum = 0
	for i=4,12 do sum += (p[i]-q[i])^2 end
	return math.deg(2*math.asin(math.sqrt(sum/8)))
end
local maximum,rotation,total = 0,0,0
math.randomseed(26)
for bits=1,16 do
	local half = 2^(bits-1)
	local unit = 0.05
	for _,prefix in {0,8,16,32} do
		local p = if prefix==0 then nil else prefix
		local points = F.codec(T.Vector3Array(unit,bits,160,p))
		local frames = F.codec(T.CFrameArray(unit,bits,160,p))
		local dst = buffer.create(4096)
		for _,n in {0,1,2,7,8,63,64,127,128,160} do
			local vs,cs = {},{}
			local rotated = 0
			local function axis()
				return (-half+math.random()*(2*half-1))*unit
			end
			for i=1,n do
				local v = Vector3.new(axis(),axis(),axis())
				local cf = CFrame.new(v.X,v.Y,v.Z)
				if i%3~=0 then
					cf = cf*CFrame.Angles(0.4+math.random(),math.random()*5,math.random()*6)
					rotated += 1
				end
				vs[i],cs[i] = v,cf
			end
			local pre = if p then p/8 else F.varUIntSize(n)
			for j,c in {points,frames} do
				local values = if j==1 then vs else cs
				local packet = c:encode(values)
				local length = pre + (if j==1 then math.ceil(3*bits*n/8) else math.ceil((3*bits+1)*n/8)+6*rotated)
				assert(buffer.len(packet)==length and c:size(values)==length)
				buffer.fill(dst,0,255)
				local stop = c:writeAt(dst,3,values)
				assert(stop==length+3 and buffer.readstring(dst,3,length)==buffer.tostring(packet))
				assert(buffer.readu8(dst,2)==255 and buffer.readu8(dst,stop)==255)
				local out,offset = c:readAt(dst,3,stop)
				assert(#out==n and offset==stop)
				rejected(function() c:readAt(dst,3,stop-1) end)
				for k,v in out do
					local delta = distance(vs[k],if j==1 then v else v.Position)
					maximum = math.max(maximum,delta)
					if j==2 then rotation = math.max(rotation,angle(cs[k],v)) end
					total += 1
				end
				assert(maximum<0.0252 and rotation<0.012)
			end
		end
		task.wait()
	end
end
print("Spatial elements, peak per-axis studs, peak degrees",total,maximum,rotation)
local c = F.codec(T.CFrameArray(1,4,4))
local vec = F.codec(T.Vector3Array(1,4,4))
local good = CFrame.new(-8,7,0)
local dst = buffer.fromstring(string.rep("x",80))
local before = buffer.tostring(dst)
for _,row in {{good,CFrame.new(8,0,0)},{good,false},{good,good,good,good,good},{[1]=good,[3]=good},{good,CFrame.new(0/0,0,0)}} do
	rejected(function() c:writeAt(dst,0,row) end)
	assert(buffer.tostring(dst)==before)
end
assert(vec:tryEncode({Vector3.new(0,-9,0)})==nil)
assert(vec:tryEncode({Vector3.new(0,math.huge,0)})==nil)
assert(vec:tryDecode(buffer.fromstring("\1\0\128"))==nil)
assert(c:tryDecode(buffer.fromstring("\1\0\16"))==nil)
assert(c:tryDecode(buffer.fromstring("\1\0\16"..string.rep("\255",6)))==nil)
assert(c:tryDecode(buffer.fromstring("\5"))==nil)
assert(c:tryDecode(buffer.fromstring("\1\0\128"))==nil)
assert(c:tryDecode(buffer.fromstring("\128\0"))==nil)
local function schema(bits,unit)
	return F.schema({A=T.Vector3Array(unit,bits,8),B=T.Optional(T.CFrameArray(unit,bits,8)),C=T.VarUInt})
end
local s = schema(12,0.05)
local row = {A={Vector3.new(1,2,3)},B={good,CFrame.Angles(0.5,0,0)},C=127}
local later = {A={},C=128}
local wire = s:encode(row)
assert(schema(11,0.05):tryDecode(wire)==nil and schema(12,0.1):tryDecode(wire)==nil)
local dp = s:encodeDelta(row,later,4)
local after = s:decodeDelta(row,dp,4)
assert(after.B==nil and #after.A==0 and after.C==128)
local target = {safe=true}
for n=0,buffer.len(wire)-1 do
	rejected(function() s:decodeInto(target,wire,n) end)
	assert(target.safe)
end
s:decodeInto(target,wire)
assert(target.C==127 and #target.B==2 and target.safe==nil)
local nested = F.codec(T.List(T.Struct({Parts=T.CFrameArray(1,4,4)}),4))
local decoded = nested:decode(nested:encode({{Parts={good}},{Parts={good,good}}}))
assert(#decoded[2].Parts==2)
for _,bits in {0,-1,1.5,17,math.huge,0/0} do rejected(function() T.Vector3Array(1,bits) end) end
print("Spatial bounds, corruption, offsets, schema tags, deltas and nesting passed")

end)

suite("BatchTest", function()
local F = require(script.Parent.FastBuffer)
local T = F.Types
local function rejects(f: () -> ())
	assert(not pcall(f))
end
local function tail(p: buffer): string
	return buffer.readstring(p,4,buffer.len(p)-4)
end
local fields = {Id=T.UInt(16), Health=T.UInt(7), Ready=T.Bool}
local schema = F.schema(fields)
local compact = F.schema(fields,{headerless=true})
local rows: {F.Record} = {}
for i = 1,100 do rows[i] = {Id=i,Health=i,Ready=i%2==1} end
local batch = schema:encodeBatch(rows)
local raw = compact:encodeBatch(rows)
assert(buffer.len(batch)==305 and buffer.len(raw)==301 and buffer.tostring(raw)==tail(batch))
assert(schema:inspect(batch).mode=="batch" and compact:inspect(raw).mode=="headerless")
assert(schema:fixedSize()==7 and compact:fixedSize()==3)
local saved = buffer.tostring(batch)
rows[100].Health=128
rejects(function() schema:encodeBatchInto(batch,rows) end)
assert(buffer.tostring(batch)==saved)
rows[100].Health=100
rejects(function() schema:encodeBatchInto(buffer.create(304),rows) end)
rejects(function() schema:encodeBatch({[1]=rows[1],[3]=rows[2]}) end)
rejects(function() schema:decode(batch) end)
rejects(function() schema:decodeBatch(schema:encode(rows[1])) end)
rejects(function() schema:decodeBatch(buffer.fromstring(saved.."x")) end)
rejects(function() F.schema({X=T.String()}):encodeBatch({}) end)
rejects(function() F.schema({X=T.Optional(T.Bool)}):encodeBatch({}) end)
rejects(function() F.schema(fields,{headerless=1 :: any}) end)
for n=0,buffer.len(batch)-1 do assert(schema:tryDecodeBatch(batch,n)==nil) end
local flag = F.schema({A=T.Bool},{headerless=true})
local tiny = F.schema({A=T.Bool},{headerless=true,maxBytes=1})
assert(tiny:decode(tiny:encode({A=false})).A==false)
assert(#tiny:decodeBatch(tiny:encodeBatch({}))==0)
rejects(function() tiny:encodeBatch({{A=true}}) end)
for _,bad in {"", "\1\255","\128\0","\129\32","\255\255\255\255\15","\1","\0\0"} do
	assert(flag:tryDecodeBatch(buffer.fromstring(bad))==nil)
end
for _,count in {0,1,7,8,9,127,128,129,4096} do
	local list: {F.Record} = {}
	for i=1,count do list[i]={A=i%2==0} end
	local data = flag:encodeBatch(list)
	local output = flag:decodeBatch(data)
	assert(#output==count and flag:batchSize(list)==buffer.len(data))
	for i=1,count do assert(output[i].A==list[i].A) end
end
local item = {A=true}
local large: {F.Record} = table.create(4097, item) :: any
rejects(function() flag:encodeBatch(large) end)
local mixed = {A=T.UInt(7),B=T.Optional(T.Bool),C=T.VarInt,D=T.String(),E=T.String()}
local tagged = F.schema(mixed)
local bare = F.schema(mixed,{headerless=true})
local pool = F.pool(512,8)
local dst = buffer.create(128)
local previous: F.Record = {A=0,B=true,C=0,D="",E=""}
for i=1,10000 do
	if i%500 == 0 then task.wait() end
	local row: F.Record = {A=i%128,C=i-5000,D="test",E=if i%2==0 then "test" else ""}
	if i%3~=0 then row.B=i%2==0 end
	local full = bare:encode(row)
	local delta = bare:encodeDelta(previous,row,i)
	assert(tail(tagged:encode(row))==buffer.tostring(full))
	assert(tail(tagged:encodeDelta(previous,row,i))==buffer.tostring(delta))
	local n = bare:encodeDeltaInto(dst,previous,row,i)
	local out = bare:decodeDeltaFrom(previous,dst,n,i)
	assert(out.A==row.A and out.B==row.B and out.C==row.C and out.D==row.D and out.E==row.E)
	assert(bare:tryDecodeDelta(previous,delta,i+1)==nil)
	local data, ticket = bare:encodePooled(pool,row)
	assert(buffer.tostring(data)==buffer.tostring(full) and pool:release(data,ticket))
	previous=row
end
local checked = 0
for width=1,32 do
	task.wait()
	local def = {A=T.Int(width),B=T.Bool,C=T.UInt(width)}
	for _,skip in {true,false} do
		local s = F.schema(def,{headerless=skip})
		local list: {F.Record} = {}
		local half = 2^(width-1)
		for i=1,2048 do
			list[i]={A=if i%2==0 then -half else half-1,B=i%3==0,C=if i%2==0 then 2*half-1 else 0}
		end
		local size = s:batchSize(list)
		local storage = buffer.create(size+8)
		buffer.fill(storage,0,255)
		assert(s:encodeBatchInto(storage,list)==size and buffer.readu8(storage,size)==255)
		local result = s:decodeBatch(storage,size)
		for i,v in list do
			assert(result[i].A==v.A and result[i].B==v.B and result[i].C==v.C)
			checked+=1
		end
	end
end
local memory = buffer.create(5)
local bits = F.bitWriterInto(memory)
for offset=0,7 do
	for width=1,32 do
	task.wait()
		for _,v in {0,2^width-1} do
			buffer.fill(memory,0,255)
			bits:reset()
			if offset>0 then bits:writeUInt(2^offset-1,offset) end
			bits:writeUInt(v,width)
			assert(buffer.readbits(memory,offset,width)==v)
			local pad = (-bits:bitSize())%8
			if pad>0 then assert(buffer.readbits(memory,bits:bitSize(),pad)==0) end
		end
	end
end
print("FastBuffer 1.9 batch rows",checked,"headerless mixed packets",10000)

end)

suite("Packed + adaptive million", function()
local T = F.Types
local packed = F.codec(T.PackedArray(T.Int(7),8))
local adaptive = F.codec(T.AdaptiveArray(T.Int(32),8))
local dst = buffer.create(64)
local values = table.create(8,0)
for i=1,ACCURACY do
	if i % 1000 == 0 then task.wait() end
	for j=1,8 do values[j] = (i*j)%128-64 end
	local stop = packed:writeAt(dst,1,values)
	local check,nextPos = packed:readAt(dst,1,stop)
	assert(nextPos==stop)
	for j=1,8 do assert(check[j]==values[j]) end
	if i%4==1 then
		for j=1,8 do values[j] += 1000000000 end
	elseif i%4==2 then
		values[8] = -2147483648
	elseif i%4==3 then
		for j=1,8 do values[j] = i end
	end
	local data = adaptive:encode(values)
	local decoded = adaptive:decode(data)
	for j=1,8 do assert(decoded[j]==values[j]) end
end
print(string.format("%d packed and %d adaptive round trips passed", ACCURACY, ACCURACY))

end)

suite("Compact integer arrays and pool failure isolation", function()
    local T = F.Types
    local legacy = F.codec(T.AdaptiveArray(T.Int(16), 128))
    local dense = F.codec(T.CompactArray(T.Int(16), 128))
    for _, pattern in {"runs", "ramp", "cycle"} do
        local values = {}
        for i = 1, 64 do
            values[i] = if pattern == "runs" then (i - 1) // 16 * 1000 elseif pattern == "ramp" then 1000 + i else i % 4 * 1000
        end
        local packet = dense:encode(values)
        assert(buffer.len(packet) < legacy:size(values))
        assert(buffer.len(packet) == dense:size(values))
        local output = dense:decode(packet)
        for i = 1, #values do assert(output[i] == values[i]) end
        assert(dense:tryDecode(buffer.fromstring(buffer.readstring(packet, 0, buffer.len(packet) - 1))) == nil)
        print("CompactArray", pattern, legacy:size(values), buffer.len(packet))
    end
    local pool = F.pool(64, 4)
    local active, a = pool:acquire(48)
    local idle, b = pool:acquire(8)
    assert(pool:release(idle, b))
    local before = pool:stats()
    assert(not pcall(pool.acquire, pool, 32))
    local after = pool:stats()
    assert(before.bytes == after.bytes and before.idle == after.idle and before.evictions == after.evictions)
    local schema = F.schema({id = T.UInt(8)})
    assert(not pcall(schema.encodePooled, schema, pool, {id = 256}))
    assert(pool:stats().allocations == before.allocations)
    assert(pool:release(active, a))
end)

print("========== SPEED ==========")
print("Function | Calls | Median ns | Median us | P95 ns | P99 ns")

suite("Core benchmark setup", function()
local T = F.Types
local data, dst = buffer.create(16), buffer.create(128)
local values, reuse = {1,2,3,4,5,6,7,8}, {}
local w, r = F.writer(128), F.reader(data)
local bw, br = F.bitWriter(16), F.bitReader(data)
local text = "0123456789abcdef"
local pool = F.pool()
local def = {A=T.UInt(32),B=T.UInt(8),C=T.UInt(16),D=T.Bool,E=T.UInt(8)}
local s = F.schema(def)
local row = {A=999999,B=127,C=1024,D=true,E=9}
local base = {A=999999,B=125,C=1024,D=false,E=9}
local rows = {base,row}
local full, delta, batch = s:encode(row), s:encodeDelta(base,row,1), s:encodeBatch(rows)
local output = {}
local codec = F.codec(T.Struct(def))
local packet = codec:encode(row)
local field = T.UInt(16)
local other = F.schema(def)

run("Writer.size",function() w._pos=16; return w:size() end)
run("Writer.capacity",function() w._pos=16; return w:capacity() end)
run("Writer.reset",function() w._pos=16; return w:reset() end)
run("Writer.clear",function() return w:clear() end)
w = F.writer(128)
run("Writer.truncate",function() w._pos=16; return w:truncate(8) end)
run("Writer.writeZeros",function() w._pos=16; return w:writeZeros(16) end)
run("Writer.writeAt",function() w._pos=16; return w:writeAt(0,data) end)
run("Writer.finish",function() w._pos=16; return w:finish() end)
run("Writer.finishInto",function() w._pos=16; return w:finishInto(dst) end)
run("Writer.reserve",function() w._pos=16; return w:reserve(8) end)
run("Writer.trim",function() w._pos=16; return w:trim() end)
run("Reader.position",function() return r:position() end)
run("Reader.remaining",function() return r:remaining() end)
run("Reader.seek",function() return r:seek(4) end)
run("Reader.skip",function() r._pos=0; return r:skip(4) end)
run("Reader.reset",function() return r:reset(data) end)
run("Reader.resetRange",function() return r:resetRange(data,0,16) end)
run("Reader.resetWriter",function() return r:resetWriter(w) end)
run("Reader.clear",function() return r:clear() end)
run("Writer.writeUInt8",function() w._pos=0; return w:writeUInt8(42) end)
w:reset(); w:writeUInt8(42); r:resetWriter(w)
run("Reader.readUInt8",function() r._pos=0; return r:readUInt8() end)
run("Writer.writeUInt16",function() w._pos=0; return w:writeUInt16(42) end)
w:reset(); w:writeUInt16(42); r:resetWriter(w)
run("Reader.readUInt16",function() r._pos=0; return r:readUInt16() end)
run("Writer.writeUInt24",function() w._pos=0; return w:writeUInt24(42) end)
w:reset(); w:writeUInt24(42); r:resetWriter(w)
run("Reader.readUInt24",function() r._pos=0; return r:readUInt24() end)
run("Writer.writeUInt32",function() w._pos=0; return w:writeUInt32(42) end)
w:reset(); w:writeUInt32(42); r:resetWriter(w)
run("Reader.readUInt32",function() r._pos=0; return r:readUInt32() end)
run("Writer.writeInt8",function() w._pos=0; return w:writeInt8(42) end)
w:reset(); w:writeInt8(42); r:resetWriter(w)
run("Reader.readInt8",function() r._pos=0; return r:readInt8() end)
run("Writer.writeInt16",function() w._pos=0; return w:writeInt16(42) end)
w:reset(); w:writeInt16(42); r:resetWriter(w)
run("Reader.readInt16",function() r._pos=0; return r:readInt16() end)
run("Writer.writeInt24",function() w._pos=0; return w:writeInt24(42) end)
w:reset(); w:writeInt24(42); r:resetWriter(w)
run("Reader.readInt24",function() r._pos=0; return r:readInt24() end)
run("Writer.writeInt32",function() w._pos=0; return w:writeInt32(42) end)
w:reset(); w:writeInt32(42); r:resetWriter(w)
run("Reader.readInt32",function() r._pos=0; return r:readInt32() end)
run("Writer.writeFloat16",function() w._pos=0; return w:writeFloat16(42) end)
w:reset(); w:writeFloat16(42); r:resetWriter(w)
run("Reader.readFloat16",function() r._pos=0; return r:readFloat16() end)
run("Writer.writeFloat32",function() w._pos=0; return w:writeFloat32(42) end)
w:reset(); w:writeFloat32(42); r:resetWriter(w)
run("Reader.readFloat32",function() r._pos=0; return r:readFloat32() end)
run("Writer.writeFloat64",function() w._pos=0; return w:writeFloat64(42) end)
w:reset(); w:writeFloat64(42); r:resetWriter(w)
run("Reader.readFloat64",function() r._pos=0; return r:readFloat64() end)
run("Writer.writeBool",function() w._pos=0; return w:writeBool(true) end)
w:reset(); w:writeBool(true); r:resetWriter(w)
run("Reader.readBool",function() r._pos=0; return r:readBool() end)
run("Writer.writeBits",function() w._pos=16; return w:writeBits(1,7,85) end)
w:reset(); w:writeZeros(16); r:resetWriter(w)
run("Reader.readBits",function() r._pos=0; return r:readBits(1,7) end)
run("Writer.writeFlags",function() w._pos=0; return w:writeFlags(true,false,true,false,true,false,true,false) end)
w:reset(); w:writeFlags(true,false,true,false,true,false,true,false); r:resetWriter(w)
run("Reader.readFlags",function() r._pos=0; return r:readFlags() end)
run("Writer.writeVarUInt",function() w._pos=0; return w:writeVarUInt(123456) end)
w:reset(); w:writeVarUInt(123456); r:resetWriter(w)
run("Reader.readVarUInt",function() r._pos=0; return r:readVarUInt() end)
run("Writer.writeVarInt",function() w._pos=0; return w:writeVarInt(-123456) end)
w:reset(); w:writeVarInt(-123456); r:resetWriter(w)
run("Reader.readVarInt",function() r._pos=0; return r:readVarInt() end)
run("Writer.writeString",function() w._pos=0; return w:writeString(text) end)
w:reset(); w:writeString(text); r:resetWriter(w)
run("Reader.readString",function() r._pos=0; return r:readString() end)
run("Writer.writeBuffer",function() w._pos=0; return w:writeBuffer(data) end)
w:reset(); w:writeBuffer(data); r:resetWriter(w)
run("Reader.readBuffer",function() r._pos=0; return r:readBuffer() end)
run("Writer.writeRaw",function() w._pos=0; return w:writeRaw(data) end)
w:reset(); w:writeRaw(data); r:resetWriter(w)
run("Reader.readRawInto",function() r._pos=0; return r:readRawInto(dst,16) end)
w:reset(); w:writeBuffer(data); r:resetWriter(w)
run("Reader.readBufferInto",function() r._pos=0; return r:readBufferInto(dst) end)
run("Writer.writeUInt8Array",function() w._pos=0; return w:writeUInt8Array(values) end)
w:reset(); w:writeUInt8Array(values); r:resetWriter(w)
run("Reader.readUInt8Array",function() r._pos=0; return r:readUInt8Array(8,reuse) end)
run("Writer.writeUInt16Array",function() w._pos=0; return w:writeUInt16Array(values) end)
w:reset(); w:writeUInt16Array(values); r:resetWriter(w)
run("Reader.readUInt16Array",function() r._pos=0; return r:readUInt16Array(8,reuse) end)
run("Writer.writeUInt32Array",function() w._pos=0; return w:writeUInt32Array(values) end)
w:reset(); w:writeUInt32Array(values); r:resetWriter(w)
run("Reader.readUInt32Array",function() r._pos=0; return r:readUInt32Array(8,reuse) end)
run("Writer.writeInt16Array",function() w._pos=0; return w:writeInt16Array(values) end)
w:reset(); w:writeInt16Array(values); r:resetWriter(w)
run("Reader.readInt16Array",function() r._pos=0; return r:readInt16Array(8,reuse) end)
run("Writer.writeInt32Array",function() w._pos=0; return w:writeInt32Array(values) end)
w:reset(); w:writeInt32Array(values); r:resetWriter(w)
run("Reader.readInt32Array",function() r._pos=0; return r:readInt32Array(8,reuse) end)
run("Writer.writeFloat32Array",function() w._pos=0; return w:writeFloat32Array(values) end)
w:reset(); w:writeFloat32Array(values); r:resetWriter(w)
run("Reader.readFloat32Array",function() r._pos=0; return r:readFloat32Array(8,reuse) end)
run("Writer.writeQuaternion",function() w._pos=0; return w:writeQuaternion(0,0,0,1) end)
w:reset(); w:writeQuaternion(0,0,0,1); r:resetWriter(w)
run("Reader.readQuaternion",function() r._pos=0; return r:readQuaternion() end)
run("Writer.tryWriteUInt32",function() w._pos=0; return assert(w:tryWriteUInt32(42)) end)
w:reset(); w:writeUInt32(42); r:resetWriter(w)
run("Reader.tryReadUInt32",function() r._pos=0; return assert(r:tryReadUInt32()) end)
run("Writer.tryWriteVarUInt",function() w._pos=0; return assert(w:tryWriteVarUInt(123456)) end)
w:reset(); w:writeVarUInt(123456); r:resetWriter(w)
run("Reader.tryReadVarUInt",function() r._pos=0; return assert(r:tryReadVarUInt()) end)
run("Writer.tryWriteVarInt",function() w._pos=0; return assert(w:tryWriteVarInt(-123456)) end)
w:reset(); w:writeVarInt(-123456); r:resetWriter(w)
run("Reader.tryReadVarInt",function() r._pos=0; return assert(r:tryReadVarInt()) end)
run("Writer.tryWriteBool",function() w._pos=0; return assert(w:tryWriteBool(true)) end)
w:reset(); w:writeBool(true); r:resetWriter(w)
run("Reader.tryReadBool",function() r._pos=0; return assert(r:tryReadBool()) end)
run("Writer.tryWriteString",function() w._pos=0; return assert(w:tryWriteString(text)) end)
w:reset(); w:writeString(text); r:resetWriter(w)
run("Reader.tryReadString",function() r._pos=0; return assert(r:tryReadString()) end)
run("Writer.tryWriteBuffer",function() w._pos=0; return assert(w:tryWriteBuffer(data)) end)
w:reset(); w:writeBuffer(data); r:resetWriter(w)
run("Reader.tryReadBuffer",function() r._pos=0; return assert(r:tryReadBuffer()) end)
run("FastBuffer.writer",function() return F.writer(64) end)
run("FastBuffer.reader",function() return F.reader(data) end)
run("FastBuffer.varUIntSize",function() return F.varUIntSize(123456) end)
run("FastBuffer.writerInto",function() return F.writerInto(dst) end)
run("BitWriter.writeUInt",function() bw:reset(); return bw:writeUInt(42,12) end)
run("BitReader.readUInt",function() br._bits=0; return br:readUInt(12) end)
run("BitWriter.writeInt",function() bw:reset(); return bw:writeInt(-42,12) end)
run("BitReader.readInt",function() br._bits=0; return br:readInt(12) end)
run("BitWriter.writeBool",function() bw:reset(); return bw:writeBool(true) end)
run("BitReader.readBool",function() br._bits=0; return br:readBool() end)
run("BitWriter.writeFixed",function() bw:reset(); return bw:writeFixed(1.5,12,4) end)
run("BitReader.readFixed",function() br._bits=0; return br:readFixed(12,4) end)
run("BitWriter.writeQuantized",function() bw:reset(); return bw:writeQuantized(0.5,0,1,12) end)
run("BitReader.readQuantized",function() br._bits=0; return br:readQuantized(0,1,12) end)
run("BitWriter.align",function() bw._bits=5; bw._writer._pos=1; return bw:align() end)
run("BitReader.align",function() br._bits=5; return br:align() end)
run("BitWriter.bitSize",function() bw._bits=5; bw._writer._pos=1; return bw:bitSize() end)
run("BitWriter.size",function() bw._bits=5; bw._writer._pos=1; return bw:size() end)
run("BitWriter.reset",function() bw._bits=5; bw._writer._pos=1; return bw:reset() end)
run("BitWriter.finish",function() bw._bits=5; bw._writer._pos=1; return bw:finish() end)
run("BitWriter.finishInto",function() bw._bits=5; bw._writer._pos=1; return bw:finishInto(dst) end)
run("BitReader.remainingBits",function() return br:remainingBits() end)
run("BitReader.reset",function() return br:reset(data) end)
run("FastBuffer.bitWriter",function() return F.bitWriter(16) end)
run("FastBuffer.bitWriterInto",function() return F.bitWriterInto(dst) end)
run("FastBuffer.bitReader",function() return F.bitReader(data) end)
run("Pool.acquire",function() local buf,ticket = pool:acquire(16); assert(pool:release(buf,ticket)) end)
local item, token = pool:acquire(16)
run("Pool.release",function() assert(pool:release(item,token)); item,token = pool:acquire(16) end)
assert(pool:release(item,token))
run("Pool.clear",function() return pool:clear() end)
run("Pool.stats",function() return pool:stats() end)
run("FastBuffer.pool",function() return F.pool() end)
run("FastBuffer.hex",function() return F.hex(data) end)
run("Types.UInt",function() return T.UInt(16) end)
run("Types.Int",function() return T.Int(16) end)
run("Types.String",function() return T.String(32) end)
run("Types.Vector3Quantized",function() return T.Vector3Quantized(0.1) end)
run("Types.CFrameCompressed",function() return T.CFrameCompressed(0.1) end)
run("Types.Optional",function() return T.Optional(field) end)
run("Types.Buffer",function() return T.Buffer(32) end)
run("Types.Text",function() return T.Text(32) end)
run("Types.Struct",function() return T.Struct(def) end)
run("Types.List",function() return T.List(field,8) end)
run("Types.Map",function() return T.Map(field,field,8) end)
run("Types.Table",function() return T.Table(8,3) end)
run("Schema.batchSize",function() return s:batchSize(rows) end)
run("Schema.encodeBatch",function() return s:encodeBatch(rows) end)
run("Schema.encodeBatchInto",function() return s:encodeBatchInto(dst,rows) end)
run("Schema.decodeBatch",function() return s:decodeBatch(batch) end)
if s.decodeBatchRow then run("Schema.decodeBatchRow",function() return s:decodeBatchRow(batch,2) end) end
if s.snapshot then
	run("Schema.snapshot",function() return s:snapshot(row) end)
	run("Schema.decodeBatchRowInto",function() return s:decodeBatchRowInto(output,batch,2) end)
	run("Pool.trim",function() return pool:trim(0) end)
end
run("Schema.tryDecodeBatch",function() return assert(s:tryDecodeBatch(batch)) end)
run("Schema.fixedSize",function() return s:fixedSize() end)
run("Schema.decodeInto",function() return s:decodeInto(output,full) end)
run("Schema.size",function() return s:size(row) end)
run("Schema.encode",function() return s:encode(row) end)
run("Schema.decode",function() return s:decode(full) end)
run("Schema.deltaSize",function() return s:deltaSize(base,row,1) end)
run("Schema.encodeDelta",function() return s:encodeDelta(base,row,1) end)
run("Schema.decodeDelta",function() return s:decodeDelta(base,delta,1) end)
run("Schema.encodeInto",function() return s:encodeInto(dst,row) end)
run("Schema.encodeDeltaInto",function() return s:encodeDeltaInto(dst,base,row,1) end)
run("Schema.encodePooled",function() local buf,ticket = s:encodePooled(pool,row); assert(pool:release(buf,ticket)) end)
run("Schema.encodeDeltaPooled",function() local buf,ticket = s:encodeDeltaPooled(pool,base,row,1); assert(pool:release(buf,ticket)) end)
run("Schema.tryEncode",function() return assert(s:tryEncode(row)) end)
run("Schema.tryDecode",function() return assert(s:tryDecode(full)) end)
run("Schema.tryEncodeDelta",function() return assert(s:tryEncodeDelta(base,row,1)) end)
run("Schema.tryDecodeDelta",function() return assert(s:tryDecodeDelta(base,delta,1)) end)
run("Schema.inspect",function() return s:inspect(full) end)
run("Schema.decodeFrom",function() return s:decodeFrom(full,buffer.len(full)) end)
run("Schema.decodeDeltaFrom",function() return s:decodeDeltaFrom(base,delta,buffer.len(delta),1) end)
run("FastBuffer.schema",function() return F.schema(def) end)
run("Codec.size",function() return codec:size(row) end)
run("Codec.writeAt",function() return codec:writeAt(dst,0,row) end)
run("Codec.encode",function() return codec:encode(row) end)
run("Codec.readAt",function() return codec:readAt(packet,0) end)
run("Codec.decode",function() return codec:decode(packet) end)
run("Codec.tryDecode",function() return assert(codec:tryDecode(packet)) end)
run("Codec.tryEncode",function() return assert(codec:tryEncode(row)) end)
run("FastBuffer.codec",function() return F.codec(field) end)
run("FastBuffer.migrate",function() return F.migrate(s,other,full) end)
if T.PackedArray then
	run("Types.PackedArray",function() return T.PackedArray(field,64) end)
	run("Types.AdaptiveArray",function() return T.AdaptiveArray(field,64) end)
end
if T.Vector3Array then
	run("Types.Vector3Array",function() return T.Vector3Array(0.05,12,64) end)
	run("Types.CFrameArray",function() return T.CFrameArray(0.05,12,64) end)
end

end)

suite("Spatial benchmark setup", function()
local w = F.writer(64)
local inputs = {Vector2=Vector2.new(2,3), Vector3=Vector3.new(1,2,3), Vector3Quantized=Vector3.new(1,2,3), Color3=Color3.new(1,0,0), UDim2=UDim2.new(0.5,2,0.25,3), CFrame=CFrame.new(1,2,3), CFrameCompressed=CFrame.new(1,2,3)}
for _,name in {"Vector2","Vector3","Vector3Quantized","Color3","UDim2","CFrame","CFrameCompressed"} do
	local v = inputs[name]
	local put = w["write"..name]
	run("Writer.write"..name,function() w._pos=0; put(w,v) end)
	local r = F.reader(w:finish())
	local get = r["read"..name]
	assert(run("Reader.read"..name,function() r._pos=0; return get(r) end) ~= nil)
	assert(r:remaining()==0)
end
run("Types.EnumItem",function() return F.Types.EnumItem(Enum.Axis) end)
end)

print("========== SUMMARY ==========")
print(string.format("Suites passed: %d | Failures: %d | Benchmarks completed: %d",passed,failed,measured))
print(string.format("Timed calls: %d | Elapsed: %.2f s | Lua heap delta: %.2f KiB",timedCalls,os.clock()-started,gcinfo()-initialHeap))
print(if failed == 0 then "ALL EXECUTED CHECKS PASSED" else "FAILURES DETECTED")
