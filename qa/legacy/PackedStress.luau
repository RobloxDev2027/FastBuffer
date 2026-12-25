--!strict
--!native
--!optimize 2
local F = require("../../FastBuffer")
local storage = buffer.create(24)
local writer = F.bitWriterInto(storage)
local reader = F.bitReader(storage)
math.randomseed(140)
for i = 1, 1000000 do
	local width = i % 32 + 1
	local signed = math.random(0,65535) * 65536 + math.random(0,65535) - 2147483648
	local u = signed % (2 ^ width)
	local q = math.random() * 200 - 100
	writer:reset()
	writer:writeUInt(u, width)
	writer:writeInt(signed, 32)
	writer:writeQuantized(q, -100, 100, width)
	writer:writeFixed(signed / 256, 32, 8)
	reader:reset(storage, writer:bitSize())
	assert(reader:readUInt(width) == u and reader:readInt(32) == signed)
	assert(math.abs(reader:readQuantized(-100,100,width) - q) <= 100 / (2 ^ width - 1) + 1e-12)
	assert(reader:readFixed(32,8) == signed / 256 and reader:remainingBits() == 0)
	local pad = writer:size() * 8 - writer:bitSize()
	if pad ~= 0 then assert(buffer.readbits(storage, writer:bitSize(), pad) == 0) end
end
print("1M sequential packets passed")
