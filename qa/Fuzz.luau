local F,V = require("./FastBuffer"),require("./V27")
local T = F.Types
local function spec(M)
	local t = M.Types
	return M.schema({a=t.List(t.UInt(8),8),b=t.Buffer(8),c=t.Optional(t.String(8))})
end
local function state()
	return {a={1,2},b=buffer.fromstring("ab"),c="hi"}
end
local s,old = spec(F),spec(V)
local original = state()
local current = table.clone(original)
current.a[1] = 9
buffer.writeu8(current.b,0,99)
local legacy = old:encodeDelta(original,current,4)
assert(old:decodeDelta(state(),legacy,4).a[1]==1)
local fixed = s:encodeDelta(original,current,4)
local value = old:decodeDelta(state(),fixed,4)
assert(value.a[1]==9 and buffer.tostring(value.b)=="cb")
local baseline = state()
local copied = s:decodeDelta(baseline,legacy,4)
copied.a[1]=7
assert(baseline.a[1]==1 and copied.b~=baseline.b)
local snap = s:snapshot(current)
assert(snap.a~=current.a and snap.b~=current.b)
local invalid = {a={-1},b=buffer.create(0)}
assert(pcall(old.encodeDelta,old,invalid,current,4))
assert(not pcall(s.encodeDelta,s,invalid,current,4))
assert(not pcall(s.decodeDelta,s,invalid,fixed,4))
local function golden(name,p)
	print(name,F.hex(p))
end
golden("snapshot",old:encode(state()))
assert(F.hex(old:encode(state()))=="36 84 B8 9D 01 02 01 02 02 61 62 02 68 69" and F.hex(legacy)=="36 84 B8 1D 04 00 00 00 00")
golden("delta",legacy)
local packed = V.schema({a=V.Types.Int(5),b=V.Types.Bool})
local new = F.schema({a=T.Int(5),b=T.Bool})
local batch = packed:encodeBatch({{a=-16,b=true},{a=15,b=false}})
golden("batch",batch)
assert(F.hex(batch)=="57 7D 2D 34 02 F0 03")
assert(new:decodeBatchRow(batch,2).a==15)
local output = {keep=true}
assert(not pcall(new.decodeBatchRowInto,new,output,batch,3) and output.keep)
local pool = F.pool(64,4)
local live,ticket = pool:acquire(8)
for i=1,50000 do
	local b,t = pool:acquire(i%32+1)
	assert(buffer.readu8(b,0)==0)
	buffer.writeu8(b,0,123)
	assert(pool:release(b,t) and not pool:release(b,t))
	assert(pool:stats().bytes<=64)
end
pool:trim(0)
assert(pool:stats().bytes==8 and pool:release(live,ticket))
local tab = F.codec(T.Table(15,4))
local loop = {}
loop.self=loop
assert(not pcall(tab.encode,tab,loop))
local map = F.codec(T.Map(T.UInt(8),T.UInt(8)))
assert(not map:tryDecode(buffer.fromstring("\2\1\2\1\3")))
local arr = F.codec(T.AdaptiveArray(T.UInt(8)))
local function reject(codec,bytes)
	assert(not codec:tryDecode(buffer.fromstring(bytes)))
end
reject(arr,"\1\34")
reject(arr,"\1\1\128")
reject(tab,"\255\255\255\255\15")
local w = F.writer()
local r = F.reader(buffer.create(0))
local seed = 271828
math.randomseed(seed)
for i=1,100000 do
	local x = math.random(0,255)
	local bad = buffer.fromstring(string.char(128+x%128,128,128,128,16+x%240))
	r:reset(bad)
	assert(r:tryReadVarUInt()==nil and r:position()==0,"var "..i)
	local p = buffer.fromstring(buffer.tostring(batch))
	local at = math.random(0,31)
	buffer.writebits(p,at,1,1-buffer.readbits(p,at,1))
	assert(new:tryDecodeBatch(p)==nil,"tag "..i)
	local v = {a={k=i},b={false,"abc"},[10]=buffer.fromstring("abc")}
	local decoded = tab:decode(tab:encode(v))
	assert(decoded.a.k==i and decoded.b[1]==false and buffer.tostring(decoded[10])=="abc","table "..i)
	w:reset()
	w:writeString(string.rep("a",x))
	local raw = w:finish()
	r:resetRange(raw,0,math.random(0,buffer.len(raw)-1))
	assert(r:tryReadString()==nil and r:position()==0,"string "..i)
end
print("PASS 100000 seeded cases, 50000 leases",seed)
