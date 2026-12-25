--!native
--!optimize 2
local F,B = require("../../FastBuffer"),require("../V27")
local function make(M,width,bare)
	local T = M.Types
	return M.schema({A=T.UInt(width),B=T.Bool,C=T.Int(width),D=T.UInt(8)},{headerless=bare})
end
local function same(x,y)
	assert(x.A==y.A and x.B==y.B and x.C==y.C and x.D==y.D)
end
local total = 0
for width=1,32 do
	for _,bare in {false,true} do
		local s,b = make(F,width,bare),make(B,width,bare)
		local function reject(p,i,n) assert(not pcall(s.decodeBatchRow,s,p,i,n)) end
		for _,n in {0,1,7,127,128,257} do
			local rows = {}
			for i=1,n do
				rows[i] = {A=2^width-i%2-1,B=i%2==0,C=if i%2==1 then -2^(width-1) else 2^(width-1)-1,D=i%256}
			end
			local p = b:encodeBatch(rows)
			assert(buffer.tostring(p)==buffer.tostring(s:encodeBatch(rows)))
			local all = s:decodeBatch(p)
			for i,row in rows do
				same(row,s:decodeBatchRow(p,i))
				same(row,all[i])
				same(row,s:decode(b:encode(row)))
				total += 1
			end
			reject(p,0) reject(p,n+1) reject(p,1.5) reject(p,0/0) reject(p,1,buffer.len(p)-1)
			if n>0 then
				local dst = buffer.create(buffer.len(p)+10)
				local used = s:encodeBatchInto(dst,rows)
				same(rows[n],s:decodeBatchRow(dst,n,used))
				reject(dst,1)
				if not bare then buffer.writeu8(dst,0,bit32.bxor(buffer.readu8(dst,0),1)) reject(dst,1,used) end
				if n%8~=0 then buffer.writeu8(p,buffer.len(p)-1,255) reject(p,1) end
			end
		end
	end
end
print(total,"selected rows and snapshots passed")
local s = make(F,12,false)
local rows = table.create(64,{A=123,B=true,C=-45,D=254})
local p = s:encodeBatch(rows)
local full,one = {},{}
for k=0,10 do
	local function bench(single)
		local start = os.clock()
		local sum = 0
		for i=1,3000 do
			local j = i%64+1
			local row = if single then s:decodeBatchRow(p,j) else s:decodeBatch(p)[j]
			sum += row.A
		end
		assert(sum==369000)
		if k>0 then table.insert(if single then one else full,(os.clock()-start)*1e9/3000) end
	end
	bench(k%2==0) bench(k%2~=0)
end
table.sort(full) table.sort(one)
print("64 rows, full then selected median ns",(full[5]+full[6])/2,(one[5]+one[6])/2)
