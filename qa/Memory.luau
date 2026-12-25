local F = require("./FastBuffer")
local s = F.schema({a=F.Types.UInt(8),b=F.Types.Bool})
local data = s:encodeBatch({{a=15,b=false}})
local target = {}
local function sample(name,fn)
	for i=1,2000 do fn() end
	collectgarbage("collect")
	local start = gcinfo()
	local peak,prev,drops = start,start,0
	local before = os.clock()
	for i=1,1000000 do
		fn()
		if i%100==0 then
			local x = gcinfo()
			peak=math.max(peak,x)
			if x<prev then drops+=1 end
			prev=x
		end
	end
	local stop = os.clock()
	collectgarbage("collect")
	print(name,"sampledPeakKiB",peak-start,"postGCKiB",gcinfo()-start,"heapDrops",drops,"forcedGCms",(os.clock()-stop)*1000,"sec",stop-before)
end
sample("fresh",function() return s:decodeBatchRow(data,1) end)
sample("reuse",function() return s:decodeBatchRowInto(target,data,1) end)
