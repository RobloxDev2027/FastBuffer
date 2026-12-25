--!native
--!optimize 2
local F = require("../../FastBuffer")
local T = F.Types
math.randomseed(160)
for trial = 1, 1000 do
	local n = math.random(1,60)
	local fields, generators = {}, {}
	for i = 1,n do
		local key = tostring(i)
		local width = math.random(1,32)
		local kind = math.random(1,5)
		local optional = math.random() < 0.5
		local f = ({T.UInt(width), T.Int(width), T.Bool, T.String(8), T.VarUInt})[kind]
		fields[key] = if optional then T.Optional(f) else f
		generators[key] = function()
			if optional and math.random() < 0.33 then return nil end
			local v = math.floor(math.random() * 2^width)
			if kind == 1 then return v end
			if kind == 2 then return v - 2^(width-1) end
			if kind == 3 then return math.random() < 0.5 end
			if kind == 4 then return string.rep("a",math.random(0,8)) end
			return v
		end
	end
	local layout = F.schema(fields, {headerless=true, deduplicate=trial%2 == 0})
	local prev
	for j = 1,100 do
		local state = {}
		for key, gen in generators do state[key] = gen() end
		local data = layout:encode(state)
		local out = layout:decode(data)
		assert(buffer.len(data) == layout:size(state))
		for key in fields do assert(out[key] == state[key]) end
		if prev then
			local change = layout:encodeDelta(prev,state,j)
			local result = layout:decodeDelta(prev, change,j)
			assert(buffer.len(change) == layout:deltaSize(prev,state,j))
			for key in fields do assert(result[key] == state[key]) end
		end
		prev = out
	end
end
print("1000 random layouts x 100 states passed")
