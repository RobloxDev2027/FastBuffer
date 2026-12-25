--!native
--!optimize 2
local F,B = require("../../FastBuffer"),require("../V27")
local function make(M,opts)
	local T = M.Types
	return M.schema({A=T.UInt(5),B=T.String(256),C=T.Optional(T.String(256)),D=T.VarInt,E=T.String(256),F=T.Optional(T.Bool),G=T.Float32,H=T.VarUInt,I=T.Optional(T.String(256)),J=T.Int(7),K=T.String(256)},opts)
end
local words = {"","a","\0a\255",string.rep("x",127),string.rep("y",128),string.rep("abc",80)}
local function row(i)
	local first = words[i%6+1]
	return {A=i%32,B=first,C=if i%3==0 then nil else words[(i//7)%6+1],D=if i%2==0 then -2147483648 else i,E=words[(i//13)%6+1],F=if i%5==0 then nil else i%2==0,G=i,H=4294967295-i,I=if i%4==0 then nil elseif i%4==1 then first else words[(i//19)%6+1],J=i%128-64,K=if i%7==0 then first else words[(i//29)%6+1]}
end
local function same(a,b)
	for k,v in a do assert(b[k]==v,k) end
	for k,v in b do assert(a[k]==v,k) end
end
local dst = buffer.create(4096)
local target = {}
for _,bare in {false,true} do
	for _,dedup in {false,true} do
		local opts = {headerless=bare,deduplicate=dedup}
		local s,old = make(F,opts),make(B,opts)
		local base = row(0)
		for i=1,25000 do
			local v = row(i)
			local wire = old:encode(v)
			local size = s:encodeInto(dst,v)
			assert(buffer.tostring(wire)==buffer.readstring(dst,0,size) and s:size(v)==size)
			same(s:decodeInto(target,dst,size),v)
			local delta = old:encodeDelta(base,v,i)
			assert(buffer.tostring(s:encodeDelta(base,v,i))==buffer.tostring(delta))
			same(s:decodeDelta(base,delta,i),v)
			if i%250==0 then
				local original = table.clone(target)
				for n=0,size-1 do assert(not pcall(s.decodeInto,s,target,dst,n)) end
				same(target,original)
			end
			base = v
		end
	end
end
print("100000 mixed snapshot and delta pairs passed with truncation and reuse checks")
local function many(M)
	local fields = {}
	for i=1,600 do fields[string.format("%03d",i)] = M.Types.String(12) end
	return M.schema(fields)
end
local f,b = many(F),many(B)
local strings = {}
for i=1,600 do
	strings[string.format("%03d",i)] = if i<=260 then tostring(i) elseif i<=520 then tostring(i-260) else ""
end
local data = f:encode(strings)
assert(buffer.tostring(data)==buffer.tostring(b:encode(strings)))
same(f:decode(data),strings)
local function sparse(M)
	local fields = {}
	for i=1,512 do fields[tostring(i)] = M.Types.Optional(M.Types.String(12)) end
	return M.schema(fields)
end
local empty = sparse(F)
for _,v in {{},{["512"]="value"}} do same(empty:decode(empty:encode(v)),v) end
local T = F.Types
local s = F.schema({A=T.String(8),B=T.Optional(T.String(3))},{headerless=true})
local padded = buffer.create(64)
local n = s:encodeInto(padded,{A="abc",B="abc"})
local sentinel = {ok=true}
for _,id in {1,2,127,128,255} do
	buffer.writeu8(padded,n-1,id)
	assert(not pcall(s.decodeInto,s,sentinel,padded,n) and sentinel.ok)
end
local invalid = buffer.fromstring("\7\0\0")
assert(s:tryDecode(invalid)==nil)
assert(s:tryDecode(buffer.fromstring("\6\4abcd\0"))==nil)
assert(s:tryDecode(buffer.fromstring("\0\128\0"))==nil)
for _,size in {0,1,126,127,128,129,16383,16384,16385} do
	local v = string.rep("A",size)
	local w = F.writer(0)
	w:writeString(v)
	local p = w:finish()
	local r = F.reader(p)
	if size>0 then assert(r:tryReadString(size-1)==nil and r:position()==0) end
	assert(r:readString(size)==v and r:remaining()==0)
	local short = F.writerInto(buffer.create(buffer.len(p)-1))
	assert(not short:tryWriteString(v) and short:size()==0)
end
print("Large reference IDs, sparse schemas, invalid references and string limits passed")
