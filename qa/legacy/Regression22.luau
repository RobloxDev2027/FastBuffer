--!native
--!optimize 2
local F = require("../../FastBuffer")
local B = require("../V27")
local w = F.writer(6)
local r = F.reader(buffer.create(0))
local expect = buffer.create(6)
math.randomseed(220)
for i = 1,1000000 do
	local x = if i==1 then 0 elseif i==2 then 16777215 else math.random(0,16777215)
	local y = x-8388608
	w:reset()
	w:writeUInt24(x)
	w:writeInt24(y)
	r:resetWriter(w)
	buffer.writebits(expect,0,24,x)
	buffer.writebits(expect,24,24,y)
	assert(buffer.tostring(w:finish())==buffer.tostring(expect))
	assert(r:readUInt24()==x and r:readInt24()==y and r:remaining()==0)
end
print("1000000 signed and unsigned 24-bit pairs passed")
local all = buffer.create(256)
for i=0,255 do buffer.writeu8(all,i,i) end
for i=0,256 do
	assert(F.hex(all,256-i,i)==B.hex(all,256-i,i))
end
local function make(M, width, sign)
	local T = M.Types
	local f = if sign then T.Int(width) else T.UInt(width)
	return M.codec(f), M.codec(T.Struct({A=f,B=T.Optional(f),C=T.Bool}))
end
for width=1,32 do
	for _,signed in {false,true} do
		local a,c = make(F,width,signed)
		local b,d = make(B,width,signed)
		local low = if signed then -2^(width-1) else 0
		local high = low+2^width-1
		for i=1,1600 do
			local x = if i==1 then low elseif i==2 then high else low+math.floor(math.random()*2^width)
			local row = {A=x,B=if i%2==0 then x else nil,C=i%3==0}
			local p,q = a:encode(x),c:encode(row)
			assert(buffer.tostring(p)==buffer.tostring(b:encode(x)) and a:decode(p)==x)
			assert(buffer.tostring(q)==buffer.tostring(d:encode(row)))
			local out = c:decode(q)
			assert(out.A==x and out.B==row.B and out.C==row.C)
		end
		assert(a:tryEncode(high+1)==nil and a:tryEncode(low-1)==nil)
		if width%8~=0 then
			local bad = a:encode(0)
			buffer.writebits(bad,width,1,1)
			assert(a:tryDecode(bad)==nil)
		end
	end
end
print("102400 scalar and struct codec pairs passed")
local pool = F.pool(128,4)
local function layout(M, i, key, opts)
	local T = M.Types
	return M.schema({A=T.UInt(32),[key]=T.Int(1+i%32),C=T.Bool,D=T.UInt(7)},opts)
end
for i=1,1000 do
	local key = if i%13==0 then string.rep("b",80) else "B"..i%5
	local opts = {headerless=i%2==0,deduplicate=i%3==0}
	local a,b = layout(F,i,key,opts),layout(B,i,key,opts)
	assert(a.tag==b.tag)
	local base = {A=4294967295,[key]=-1,C=false,D=5}
	local dst = buffer.create(40)
	for j=1,100 do
		local row = {A=if j%2==0 then base.A else j,[key]=if j%3==0 then -1 else 0,C=j%7==0,D=j%128}
		local wire = b:encodeDelta(base,row,j)
		local n = a:encodeDeltaInto(dst,base,row,j)
		assert(n==a:deltaSize(base,row,j) and buffer.readstring(dst,0,n)==buffer.tostring(wire))
		local out = a:decodeDeltaFrom(base,dst,n,j)
		for k,v in row do assert(out[k]==v) end
		local p,t = a:encodePooled(pool,row)
		assert(buffer.tostring(p)==buffer.tostring(b:encode(row)) and pool:release(p,t))
	end
	assert(not pcall(a.encodePooled,a,pool,{}) and pool:stats().active==0)
	assert(not pcall(a.encodeDeltaInto,a,dst,base,{},0))
end
print("100000 fixed delta and pooled pairs passed")
