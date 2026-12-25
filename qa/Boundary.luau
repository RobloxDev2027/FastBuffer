local F = require("./FastBuffer")
local T = F.Types
local schema = F.schema({a=T.Optional(T.Float64),b=T.Float32,c=T.Bool})
local base = {a=0,b=1,c=true}
for _,revision in {0,4294967295} do
	for _,v in {{a=-1/math.huge,b=0/0,c=false},{b=math.huge,c=true},{a=1/3,b=-math.huge,c=false}} do
		local d = schema:encodeDelta(base,v,revision)
		local out = schema:decodeDelta(base,d,revision)
		assert(out.a==v.a and out.c==v.c)
		if v.a==0 then assert(1/out.a==-math.huge) end
		assert(out.b==v.b or (v.b~=v.b and out.b~=out.b))
		assert(not schema:tryDecodeDelta(base,d,4294967295-revision))
	end
end
local bw=F.bitWriter()
for width=1,32 do
	for _,n in {0,2^width-1} do
		bw:reset()
		bw:writeUInt(n,width)
		assert(F.bitReader(bw:finish(),width):readUInt(width)==n)
	end
	local half=2^(width-1)
	for _,n in {-half,0,half-1} do
		bw:reset()
		bw:writeFixed(n/half,width,width-1)
		assert(F.bitReader(bw:finish(),width):readFixed(width,width-1)==n/half)
	end
	for j=0,1000 do
		local x = j/500-1
		bw:reset()
		bw:writeQuantized(x,-1,1,width)
		local y = F.bitReader(bw:finish(),width):readQuantized(-1,1,width)
		assert(math.abs(y-x)<=1/(2^width-1)+1e-15)
	end
end
local w=F.writer()
for _,x in {0,1,-1,2^-149,2^-126,2^-24,2^-14,65504,65520,1+2^-11,1+3*2^-11,math.huge,-math.huge,0/0} do
	w:reset()
	w:writeFloat16(x)
	w:writeFloat32(x)
	w:writeFloat64(x)
	local r = F.reader(w:finish())
	local a,b,c = r:readFloat16(),r:readFloat32(),r:readFloat64()
	if x~=x then assert(a~=a and b~=b and c~=c)
	else
		assert(b==x and c==x)
		if x==65520 then assert(a==math.huge)
		elseif x==1+2^-11 then assert(a==1)
		elseif x==1+3*2^-11 then assert(a==1+2^-9)
		elseif math.abs(x)<2^-24 then assert(a==0)
		else assert(a==x) end
	end
end
print("PASS revision endpoints, optional removal, signed zero, nonfinite, fixed, quantization and float edges")
