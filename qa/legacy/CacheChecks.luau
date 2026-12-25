local F = require("../../FastBuffer")
local B = require("../V27")
local T = F.Types
for width=1,32 do
	assert(table.isfrozen(T.UInt(width)) and table.isfrozen(T.Int(width)))
	assert(T.UInt(width) ~= T.Int(width))
end
local def, prior = {},{}
for i=1,64 do
	local name = string.format("Field%03d",i)
	def[name] = T.UInt(i%32+1)
	prior[name] = B.Types.UInt(i%32+1)
end
local function compare(dedup)
	local opts = {deduplicate=dedup}
	assert(F.schema(def,opts).tag == B.schema(prior,opts).tag)
	assert(F.Types.Struct(def).arg == B.Types.Struct(prior).arg)
end
for i=1,1000 do
	local k = string.format("Field%03d",i%64+1)
	def[k],prior[k] = T.Int(i%31+1),B.Types.Int(i%31+1)
	compare(i%3==0)
	if i%50==0 then collectgarbage("collect") end
end
local s = F.schema({A=T.UInt(8),B=T.Bool})
local pool = F.pool(32,1)
local b,t = s:encodePooled(pool,{A=255,B=true})
assert(pool:release(b,t))
for _,row in {{A=256,B=false},{A=0,B=0},{A=0,B=true,C=true},{A=0}} do
	assert(not pcall(s.encodePooled,s,pool,row))
	assert(pool:stats().active==0)
end
local clean,t2 = pool:acquire(6)
assert(buffer.tostring(clean)==string.rep("\0",6) and pool:release(clean,t2))
print("1000 mutated 64-field schemas, structs and pool recovery passed")
