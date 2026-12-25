--!native
--!optimize 2
local F = require("../../FastBuffer")
local B = require("../V27")
local function reject(fn) assert(not pcall(fn)) end
local target = {old=true}
local function layout(module, width)
	local T = module.Types
	return module.schema({A=T.Bool, B=T.Int(width), C=T.UInt(width), D=T.Bool})
end
for width=1,32 do
	local s, old = layout(F,width), layout(B,width)
	local count = s:fixedSize()
	local dst=buffer.create(count+10)
	local state={A=false,B=-(2^(width-1)), C=2^width-1,D=true}
	for j=1,1000 do
		local p=old:encode(state)
		assert(buffer.len(p)==count and s:size(state)==count)
		buffer.fill(dst,0,255)
		assert(s:encodeInto(dst,state)==count)
		assert(buffer.readstring(dst,0,count)==buffer.tostring(p) and buffer.readu8(dst,count)==255)
		assert(s:decodeInto(target,dst,count)==target and target.old==nil)
		for key,val in state do assert(target[key]==val) end
		state.A = not state.A
		state.D = not state.D
		state.B = (state.B+2^(width-1)+12345)%2^width-2^(width-1)
		state.C = (state.C+56789)%2^width
	end
	local prior=target.C
	for length=0,count-1 do reject(function() s:decodeInto(target,dst,length) end) end
	reject(function() s:decodeInto(target,dst,count+1) end)
	reject(function() s:decodeInto(table.freeze({}),dst,count) end)
	assert(target.C==prior)
	state.C=2^width
	local original=buffer.tostring(dst)
	reject(function() s:encodeInto(dst,state) end)
	assert(buffer.tostring(dst)==original)
end
local bw,br=F.bitWriter(),F.bitReader(buffer.create(8))
for _,width in {0,-1,33,0/0,1.5,"8",false} do
	reject(function() bw:writeUInt(0,width) end)
	reject(function() br:readUInt(width) end)
end
assert(bw:bitSize()==0 and br:remainingBits()==64)
local function strings(M)
	local fields={}
	for i=1,300 do fields[string.format("%03d",i)] = M.Types.String(10) end
	return M.schema(fields)
end
local s,old=strings(F),strings(B)
local row={}
for i=1,300 do row[string.format("%03d",i)] = if i<=150 then tostring(i) elseif i==151 then "" elseif i%3==0 then "1" elseif i%3==1 then "" else "140" end
local p=s:encode(row)
assert(s:fixedSize()==nil and buffer.tostring(p)==buffer.tostring(old:encode(row)))
s:decodeInto(target,p)
for k,v in row do assert(target[k]==v) end
reject(function() s:decodeInto(target,p,buffer.len(p)-1) end)
assert(target["001"]=="1")
print("32000 fixed snapshots and boundary tests passed")
