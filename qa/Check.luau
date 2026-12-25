local F, V = require("./FastBuffer"), require("./V27")
local T = F.Types
local w,r = F.writer(32), F.reader(buffer.create(0))
local n = 0
local function check(x, i)
	if not x then error("check "..(n+1).." iteration "..i,2) end
	n += 1
end
for i=0,65535 do
	w:reset()
	w:writeUInt16(i)
	r:resetWriter(w)
	local x = r:readFloat16()
	local e,m = i//1024%32,i%1024
	local y = (if i>=32768 then -1 else 1)*(if e==31 then math.huge elseif e==0 then m*2^-24 else (1+m/1024)*2^(e-15))
	local nan = e==31 and m~=0
	check(if nan then x~=x else x==y and (x~=0 or 1/x==1/y),i)
	w:reset()
	w:writeFloat16(x)
	r:resetWriter(w)
	check(r:readUInt16()==(if nan then 32256 else i),i)
end
print("half",n)
local bw = F.bitWriter()
local seed = 82317
local function random()
	seed = (1664525*seed+1013904223)%4294967296
	return seed
end
local function make(M,width)
	return M.schema({a=M.Types.Int(width),b=M.Types.Bool,c=M.Types.UInt(width)})
end
for width=1,32 do
	local limit = 2^width
	local s,old = make(F,width),make(V,width)
	local array = F.codec(T.AdaptiveArray(T.Int(width)))
	local pack = F.codec(T.PackedArray(T.Int(width)))
	local dst,out = buffer.create(64),{}
	for j=1,20000 do
		local i = (width-1)*20000+j
		local x = random()
		local a,b = x%limit-limit/2,random()%limit
		local v = {a=a,b=x%3==0,c=b}
		w:reset()
		w:writeVarUInt(x)
		r:resetWriter(w)
		check(r:readVarUInt()==x and r:remaining()==0,i)
		local z = x
		for k=0,w:size()-1 do
			assert(buffer.readu8(w._data,k)==z%128+(if z>=128 then 128 else 0))
			z = z//128
		end
		check(z==0,i)
		w:reset()
		w:writeVarInt(a)
		r:resetWriter(w)
		check(r:readVarInt()==a,i)
		bw:reset()
		bw:writeInt(a,width)
		bw:writeUInt(b,width)
		local bits = bw:finish()
		local br = F.bitReader(bits,2*width)
		check(br:readInt(width)==a and br:readUInt(width)==b,i)
		check(buffer.readbits(bits,0,width)==a%limit and buffer.readbits(bits,width,width)==b,i)
		local p = old:encode(v)
		check(buffer.tostring(p)==buffer.tostring(s:encode(v)),i)
		check(s:encodeInto(dst,v)==buffer.len(p) and buffer.readstring(dst,0,buffer.len(p))==buffer.tostring(p),i)
		s:decodeInto(out,p)
		check(out.a==a and out.b==v.b and out.c==b,i)
		local base = {a=0,b=false,c=0}
		local d = s:encodeDelta(base,v,x)
		local applied = old:decodeDelta(base,d,x)
		check(applied.a==a and applied.b==v.b and applied.c==b,i)
		check(buffer.len(d)==s:deltaSize(base,v,x),i)
		local batch = old:encodeBatch({base,v})
		check(s:decodeBatchRowInto(out,batch,2)==out and out.a==a and out.b==v.b and out.c==b,i)
		check(s:decodeBatch(batch)[2].c==b,i)
		local values = {a,0,a,-1}
		local ac = array:encode(values)
		local ar = array:decode(ac)
		check(ar[1]==a and ar[2]==0 and ar[3]==a and ar[4]==-1,i)
		check(buffer.len(ac)==array:size(values),i)
		local pr = pack:decode(pack:encode(values))
		check(pr[1]==a and pr[2]==0 and pr[3]==a and pr[4]==-1,i)
		local cut = random()%buffer.len(p)
		check(not pcall(s.decodeFrom,s,p,cut),i)
	end
end
print("PASS",n,"seed",82317)
