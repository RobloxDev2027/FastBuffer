--!native
--!optimize 2
local F = require("./FastBuffer")
local B = require("./V27")
local Z = require("./Z")
local function make(lib, options)
	local T = lib.Types
	return lib.schema({Health=T.UInt(8), Level=T.UInt(16), Coins=T.UInt(32), Team=T.UInt(8), Ready=T.Bool},options)
end
local current, prev = make(F), make(B)
local bare = make(F,{headerless=true})
local minimal = {}
local z = Z.schema({Health=Z.u8, Level=Z.u16, Coins=Z.u32, Team=Z.u8, Ready=Z.bool})
local values = {}
for i=1,256 do
	values[i] = {Health=i-1, Level=i*251, Coins=i*16000000, Team=255-i%256, Ready=i%2==0}
end
local function bench(label, names, fns)
	local times = {}
	for j in fns do times[j] = {} end
	for t=0,100 do
		for k=1,#fns do
			local j=(k+t)%#fns+1
			local fn=fns[j]
			local start=os.clock()
			for i=1,10000 do fn(i%256+1) end
			if t>0 then times[j][t]=(os.clock()-start)*100000 end
		end
	end
	for j,rows in times do
		table.sort(rows)
		print(string.format("| %s | %s | %.1f |", label,names[j],(rows[50]+rows[51])/2))
	end
end
local packets,zPackets={},{}
for i,v in values do
	local p = current:encode(v)
	local q = assert(Z.ser(z,v))
	assert(buffer.tostring(p)==buffer.tostring(prev:encode(v)))
	minimal[i]=bare:encode(v)
	assert(buffer.tostring(minimal[i])==buffer.readstring(p,4,9))
	local output = current:decode(p)
	local check = Z.des(z,q)
	for key,value in v do assert(check[key]==value and output[key]==value) end
	packets[i],zPackets[i]=p,q
end
print("Schema bytes",buffer.len(packets[1]),buffer.len(zPackets[1]))
local names = {"v2.7","rc1","rc1 headerless","Z"}
bench("Snapshot encode",names,{function(i) return prev:encode(values[i]) end,function(i) return current:encode(values[i]) end,function(i) return bare:encode(values[i]) end,function(i) return Z.ser(z,values[i]) end})
bench("Snapshot decode",names,{function(i) return prev:decode(packets[i]) end,function(i) return current:decode(packets[i]) end,function(i) return bare:decode(minimal[i]) end,function(i) return Z.des(z,zPackets[i]) end})
local a,b,c=buffer.create(13),buffer.create(13),buffer.create(9)
bench("Preallocated encode",names,{function(i) return prev:encodeInto(a,values[i]) end,function(i) return current:encodeInto(b,values[i]) end,function(i) return bare:encodeInto(c,values[i]) end,function(i) return Z.ser(z,values[i],c) end})
