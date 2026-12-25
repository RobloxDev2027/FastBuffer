--!native
--!optimize 2
local F,B = require("../../FastBuffer"),require("../V27")
local T = F.Types
local function same(a,b)
	assert(#a==#b)
	for i,v in a do assert(v==b[i],i) end
end
local function descriptor(M,width)
	return if width==0 then M.Types.Bool elseif width<0 then M.Types.Int(-width) else M.Types.UInt(width)
end
local function list(M,width,prefix)
	return M.Types.List(descriptor(M,width),160,prefix)
end
local function reject(c,values)
	local dst = buffer.fromstring(string.rep("\255",1024))
	local before = buffer.tostring(dst)
	assert(c:tryEncode(values)==nil and not pcall(c.writeAt,c,dst,1,values))
	assert(before==buffer.tostring(dst))
end
local function code(v,signed)
	return if not signed then v elseif v<0 then -v*2-1 else 2*v
end
local function bits(v)
	local n = 0
	while v>0 do n+=1; v=math.floor(v/2) end
	return n
end
local function expected(v,signed)
	if #v==0 then return 0 end
	local low,high,maximum,total = v[1],v[1],0,0
	for _,x in v do
		low,high = math.min(low,x),math.max(high,x)
		local raw = code(x,signed)
		total += B.varUIntSize(raw)
		maximum = math.max(maximum,raw)
	end
	return math.min(total,math.ceil(bits(maximum)*#v/8),B.varUIntSize(code(low,signed))+math.ceil(bits(high-low)*#v/8))
end
local function check(c,row)
	local data = c:encode(row)
	local n = buffer.len(data)
	assert(c:size(row)==n)
	same(row,c:decode(data))
	local dst = buffer.fromstring(string.rep("\255",n+4))
	assert(c:writeAt(dst,2,row)==n+2 and buffer.readstring(dst,2,n)==buffer.tostring(data))
	assert(buffer.readu16(dst,0)==65535 and buffer.readu16(dst,n+2)==65535)
	local v,offset = c:readAt(dst,2,n+2)
	same(row,v)
	assert(offset==n+2 and not pcall(c.readAt,c,dst,2,n+1))
	return data
end
math.randomseed(250)
local elements,rows = 0,0
for width=-32,32 do
	local w = math.max(1,math.abs(width))
	local low = if width<0 then -2^(w-1) else 0
	local high = low + 2^w - 1
	for _,p in {0,8,16,32} do
		local prefix = if p==0 then nil else p
		local packed = F.codec(T.PackedArray(descriptor(F,width),160,prefix))
		local adaptive = if width~=0 then F.codec(T.AdaptiveArray(descriptor(F,width),160,prefix)) else nil
		local legacy,old = F.codec(list(F,width,prefix)),B.codec(list(B,width,prefix))
		local a,b = F.schema({X=list(F,width,prefix)}),B.schema({X=list(B,width,prefix)})
		assert(a.tag==b.tag)
		for j=1,100 do
			local n = if j<=8 then ({0,1,2,7,8,127,128,160})[j] else math.random(0,160)
			local row = {}
			for i=1,n do
				row[i] = if width==0 then i%3==0 elseif j%5==0 then low elseif j%5==1 then high elseif j%5==2 then math.min(high,low+i%11) elseif j%5==3 then (if i==1 then high else low) else low+math.floor(math.random()*2^w)
			end
			local pre = if p==0 then B.varUIntSize(n) else p/8
			local pkt = check(packed,row)
			assert(buffer.len(pkt)==pre+math.ceil(n*w/8))
			local oracle = buffer.create(math.ceil(n*w/8))
			for i,v in row do buffer.writebits(oracle,(i-1)*w,w,if width==0 then (if v then 1 else 0) else v) end
			assert(buffer.readstring(pkt,pre,buffer.len(oracle))==buffer.tostring(oracle))
			if adaptive then
				local encoded = check(adaptive,row)
				assert(buffer.len(encoded)==pre+1+expected(row,width<0))
			end
			assert(buffer.tostring(check(legacy,row))==buffer.tostring(old:encode(row)))
			assert(buffer.tostring(a:encode({X=row}))==buffer.tostring(b:encode({X=row})))
			elements+=n
			rows+=1
		end
		for _,c in {packed,legacy,adaptive} do
			reject(c,{[1]=low,[3]=high})
			reject(c,{[1]=low,other=true})
			reject(c,{high+1})
			reject(c,{low-1})
			reject(c,{0/0})
			reject(c,{0.5})
			reject(c,table.create(161,low))
			reject(c,setmetatable({},{__index={}}))
		end
	end
end
print(rows,"array cases",elements,"source elements, independent packed bytes, adaptive sizes and v2.6 list comparisons passed")
local s = F.schema({Flags=T.PackedArray(T.Bool),Ids=T.AdaptiveArray(T.UInt(32)),Offsets=T.Optional(T.AdaptiveArray(T.Int(16)))})
local base = {Flags={true,false},Ids={0,4294967295}}
local nextRow = {Flags={false},Ids={500,501},Offsets={-3,0,2}}
local out = s:decodeDelta(base,s:encodeDelta(base,nextRow,99),99)
for key,v in nextRow do same(v,out[key]) end
assert(s:decodeDelta(nextRow,s:encodeDelta(nextRow,base,100),100).Offsets==nil)
local nested = F.codec(T.List(T.Struct({A=T.PackedArray(T.Int(5)),B=T.AdaptiveArray(T.UInt(16))}),5))
local packet = nested:encode({{A={-16,15},B={65535,0}},{A={},B={0,0}}})
local result = nested:decode(packet)
same(result[1].A,{-16,15})
same(result[2].B,{0,0})
local c = F.codec(T.AdaptiveArray(T.UInt(8),16))
local bad = {"\1\9\0\0","\1\34","\1\97","\1\1\255","\1\65\255\1\1","\1\33\128\2","\1\64\128\2","\17\0","\0\1","\1\33\128\0","\128\0\0","\1\0\0"}
for i,v in bad do assert(c:tryDecode(buffer.fromstring(v))==nil,i) end
for _,v in {"\1\128","\1\2","\1","\128\0","\0\0"} do assert(F.codec(T.PackedArray(T.Bool)):tryDecode(buffer.fromstring(v))==nil) end
for _,f in {T.VarUInt,T.Float32,T.Optional(T.UInt(8)),T.String(16),{}} do
	assert(not pcall(T.AdaptiveArray,f) and not pcall(T.PackedArray,f))
end
assert(not pcall(T.AdaptiveArray,T.Bool) and not pcall(T.PackedArray,T.Bool,256,8))
local limit = F.codec(T.PackedArray(T.UInt(32)),3)
assert(limit:tryEncode({2})==nil)
print("Nested codecs, deltas, bad counts, modes, padding, overflow, invalid descriptors and limits passed")
