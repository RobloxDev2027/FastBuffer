local F = require("./FastBuffer")
local T = F.Types
local c = F.codec(T.AdaptiveArray(T.Int(16)))
local p = F.codec(T.PackedArray(T.Int(16)))
local function zig(x) return F.varUIntSize(if x<0 then -2*x-1 else 2*x) end
print("pattern fixed adaptive varint RLE delta delta2 dictionary")
for _,kind in {"zeros","constant","ramp","runs","cycle","random"} do
	math.randomseed(125)
	local values = {}
	local last,step,count = 0,0,0
	local dict,unique = {},0
	local var,rle,d,dd,dic = 1,1,1,1,2
	for i=1,64 do
		local x = if kind=="zeros" then 0 elseif kind=="constant" then 3000 elseif kind=="ramp" then 1000+i elseif kind=="runs" then (i-1)//16*1000 elseif kind=="cycle" then i%4*1000 else math.random(-32768,32767)
		values[i]=x
		if not dict[x] then dict[x]=true unique+=1 dic+=zig(x) end
		if i==1 or x~=last then rle+=1+zig(x) end
		var+=zig(x)
		d+=zig(x-last)
		dd+=zig(x-last-step)
		step,last=x-last,x
	end
	dic+=math.ceil(64*(32-bit32.countlz(unique-1))/8)
	print(kind,p:size(values),c:size(values),var,rle,d,dd,dic)
end
