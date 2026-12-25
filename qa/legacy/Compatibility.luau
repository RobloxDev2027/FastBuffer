--!optimize 2
--!native
local function build(F)
	local T = F.Types
	return F.schema({Name=T.String(12),Tag=T.String(12),Score=T.VarInt,HP=T.UInt(7),Ready=T.Optional(T.Bool)})
end
local old = build(require("../V27"))
local new = build(require("../../FastBuffer"))
local a = {Name="Sample",Tag="Sample",Score=0,HP=0,Ready=true}
local scratch = buffer.create(128)
for i=1,100000 do
	local state = {Name="Sample",Tag=if i%2==0 then "Sample" else "Other",Score=i-50000,HP=i%128,Ready=if i%3==0 then nil else i%5==0}
	local full = buffer.tostring(old:encode(state))
	local delta = buffer.tostring(old:encodeDelta(a,state,i))
	assert(buffer.tostring(new:encode(state)) == full)
	assert(buffer.tostring(new:encodeDelta(a,state,i)) == delta)
	local bytes = new:encodeInto(scratch,state)
	assert(buffer.readstring(scratch,0,bytes) == full)
	local count = new:encodeDeltaInto(scratch,a,state,i)
	assert(buffer.readstring(scratch,0,count) == delta)
end
print("100000 snapshot and delta pairs matched")
