local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
for _,version in {"V27","FastBuffer"} do
	local F = require("@lune/luau").load("local Color3 = require('@lune/roblox').Color3\n"..fs.readFile(version..".luau"),{environment={require=require}})()
	local s = F.schema({color=F.Types.Color3})
	local v = {color=roblox.Color3.new(1.5,0,0)}
	local dst = buffer.fromstring("abcdefgh")
	local valid = pcall(s.size,s,v)
	local ok = pcall(s.encodeInto,s,dst,v)
	local intact = buffer.tostring(dst)=="abcdefgh"
	print(version,valid,ok,intact)
	assert(not ok and valid==(version=="V27") and intact==(version=="FastBuffer"))
end
