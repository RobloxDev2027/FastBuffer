local A,B = require("./V27"),require("./FastBuffer")
local function cases(F)
	local t = F.Types
	local s = F.schema({A=t.UInt(32),B=t.UInt(8),C=t.UInt(16),D=t.Bool,E=t.UInt(8)})
	local v = {A=999999,B=127,C=1024,D=true,E=9}
	local b = {A=999999,B=125,C=1024,D=false,E=9}
	local batch = s:encodeBatch({b,v})
	local d = s:encodeDelta(b,v,1)
	local arr = F.codec(t.AdaptiveArray(t.UInt(16)))
	local values = {50,51,52,53,54,55,56,57}
	local target = {}
	local tab = F.codec(t.Table())
	local input = {a={1,2,3},b=false}
	return {
		function() return s:decodeBatchRow(batch,2) end,
		function() return s:encodeDelta(b,v,1) end,
		function() return s:decodeDelta(b,d,1) end,
		function() return arr:encode(values) end,
		function() return tab:size(input) end,
		if s.decodeBatchRowInto then function() return s:decodeBatchRowInto(target,batch,2) end else function() return s:decodeBatchRow(batch,2) end
	}
end
local a,b = cases(A),cases(B)
local function time(fn,n)
	local result
	local start = os.clock()
	for i=1,n do result=fn() end
	assert(result)
	return (os.clock()-start)*1e9/n
end
for i,name in {"row","deltaEncode","deltaDecode","adaptive8","dynamicSize","rowReuse"} do
	local x,y={},{}
	time(a[i],500)
	time(b[i],500)
	for j=1,100 do
		if j%2==0 then x[j]=time(a[i],10000) y[j]=time(b[i],10000)
		else y[j]=time(b[i],10000) x[j]=time(a[i],10000) end
	end
	for k,v in {x,y} do
		table.sort(v)
		print(name,k,(v[50]+v[51])/2,v[95],v[99])
	end
end
