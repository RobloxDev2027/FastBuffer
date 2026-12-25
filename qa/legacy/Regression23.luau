--!native
--!optimize 2
local F = require("../../FastBuffer")
local B = require("../V27")
math.randomseed(230)
local function schema(M, shape, bare)
	local def = {}
	for i,w in shape do def[string.char(64+i)] = if w==0 then M.Types.Bool elseif w<0 then M.Types.Int(-w) else M.Types.UInt(w) end
	return M.schema(def,{headerless=bare})
end
local function sample(shape, j)
	local row = {}
	for i,w in shape do
		local lo = if w<0 then -2^(-w-1) else 0
		local n = 2^math.abs(w)
		row[string.char(64+i)] = if w==0 then (i+j)%2==0 elseif j==1 then lo elseif j==2 then lo+n-1 else lo+math.floor(math.random()*n)
	end
	return row
end
local shapes = {{32},{-32},{0},{-31,0},{16,7,0},{16,8,0},{16,16,0},table.create(32,0)}
for n=1,12 do
	for _,width in {8,32,-32} do table.insert(shapes,table.create(n,width)) end
end
for i=1,456 do
	local remain = math.random(1,96)
	local shape = {}
	while remain>0 do
		local n = math.random(1,math.min(remain,32))
		table.insert(shape,if n==1 and i%3==0 then 0 elseif math.random()<0.5 then -n else n)
		remain -= n
	end
	table.insert(shapes,shape)
end
local total = 0
for _,shape in shapes do
	for _,bare in {true,false} do
		local f,b = schema(F,shape,bare),schema(B,shape,bare)
		local rows = {}
		local base = sample(shape,1)
		for j=1,130 do
			local row = sample(shape,j)
			rows[j] = row
			assert(buffer.tostring(f:encode(row))==buffer.tostring(b:encode(row)))
			assert(buffer.tostring(f:encodeDelta(base,row,j))==buffer.tostring(b:encodeDelta(base,row,j)))
		end
		local packet = b:encodeBatch(rows)
		local wire = buffer.tostring(packet)
		local dest = buffer.create(#wire+7)
		buffer.fill(dest,0,255)
		assert(f:batchSize(rows)==#wire)
		assert(buffer.tostring(f:encodeBatch(rows))==wire)
		assert(f:encodeBatchInto(dest,rows)==#wire and buffer.tostring(dest)==wire..string.rep("\255",7))
		local decoded = f:decodeBatch(dest,#wire)
		for j,row in rows do
			for key,v in row do assert(decoded[j][key]==v) end
			total += 1
		end
		local before = buffer.tostring(dest)
		rows[130][string.char(64+#shape)] = 0/0
		assert(not pcall(f.encodeBatchInto,f,dest,rows) and buffer.tostring(dest)==before)
		assert(not pcall(f.encodeBatch,f,rows))
		assert(not pcall(f.encodeInto,f,dest,rows[130]) and buffer.tostring(dest)==before)
		assert(buffer.tostring(f:encodeBatch({}))==buffer.tostring(b:encodeBatch({})))
	end
end
print(total,"snapshot, delta and batch rows across",#shapes*2,"layouts passed")
local s = schema(F,{32,32,32,32,32,32,32,32},false)
local row = sample(table.create(8,32),2)
local out = {}
local dst = buffer.create(s:fixedSize())
local start = gcinfo()
local peak = start
for i=1,1000000 do
	row.H = i
	assert(s:encodeInto(dst,row)==36 and s:decodeInto(out,dst)==out)
	assert(out.H==i and out.A==4294967295)
	if i%1000==0 then peak=math.max(peak,gcinfo()) end
end
print("1000000 reusable round trips passed, sampled heap growth KiB",peak-start)
local compact = schema(F,{16,7,0},false)
local rows = {sample({16,7,0},1),sample({16,7,0},2)}
local packet = compact:encodeBatch(rows)
local size = buffer.len(packet)
local malformed = buffer.create(5)
local r = F.reader(malformed)
for i=1,250000 do
	buffer.writeu32(malformed,0,bit32.bor(i*265443,0x80808080))
	buffer.writeu8(malformed,4,16+i%240)
	r:reset(malformed)
	assert(r:tryReadVarUInt()==nil and r:position()==0)
	buffer.writeu8(malformed,0,128+i%128)
	buffer.writeu8(malformed,1,0)
	assert(r:tryReadVarUInt()==nil and r:position()==0)
	assert(compact:tryDecodeBatch(packet,i%size)==nil)
	buffer.writeu32(packet,0,bit32.bxor(compact.tag,0x40000000,i))
	assert(compact:tryDecodeBatch(packet)==nil)
	buffer.writeu32(packet,0,bit32.bxor(compact.tag,0x40000000))
end
print("1000000 malformed input rejections passed")
