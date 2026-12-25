local F, Old = require("./FastBuffer"), require("./RC28")
local T = F.Types
local passed, failed = 0, 0
local function test(name, callback)
    local ok, err = pcall(callback)
    if ok then passed += 1; print("PASS", name)
    else failed += 1; print("FAIL", name, err) end
end
local function same(a,b)
    if #a ~= #b then return false end
    for i=1,#a do if a[i] ~= b[i] then return false end end
    return true
end
local function unchanged(a,b)
    for k,v in a do if b[k] ~= v then return false end end
    for k,v in b do if a[k] ~= v then return false end end
    return true
end

test("Impossible pool acquisition does not evict reusable idle buffers",function()
    local pool = F.pool(64,4)
    local active, at = pool:acquire(48)
    local idle, it = pool:acquire(8)
    assert(pool:release(idle,it))
    local before = pool:stats()
    assert(not pcall(pool.acquire,pool,32))
    assert(unchanged(before,pool:stats()),"Failed acquisition changed cache")
    local again, ticket = pool:acquire(8)
    assert(again==idle and pool:release(again,ticket))
    assert(pool:release(active,at))
end)

test("Invalid fixed pooled snapshot has no pool side effects",function()
    local s = F.schema({a=T.UInt(8),b=T.UInt(8)})
    local pool = F.pool(100,4)
    local before = pool:stats()
    assert(not s:tryEncode({a=256,b=1}))
    assert(not pcall(s.encodePooled,s,pool,{a=256,b=1}))
    assert(unchanged(before,pool:stats()),"Invalid packet allocated a pooled buffer")
    local pkt,ticket=s:encodePooled(pool,{a=22,b=7})
    assert(s:decode(pkt).a==22 and pool:release(pkt,ticket))
end)

test("Compact integer array selects smaller lossless run, ramp and cycle packets",function()
    local normal, compact = F.codec(T.AdaptiveArray(T.Int(16),128)),F.codec(T.CompactArray(T.Int(16),128))
    for _,kind in {"runs","ramp","cycle","constant","random"} do
        local values = {}
        local state = 123
        for i=1,64 do
            state=(state*1664525+1013904223)%4294967296
            values[i] = if kind=="runs" then (i-1)//16*1000 elseif kind=="ramp" then 1000+i elseif kind=="cycle" then i%4*1000 elseif kind=="constant" then 3000 else state%65536-32768
        end
        local a,b = normal:encode(values),compact:encode(values)
        assert(same(compact:decode(b),values))
        assert(compact:size(values)==buffer.len(b))
        assert(buffer.len(b)<=buffer.len(a))
        if kind=="runs" or kind=="ramp" or kind=="cycle" then assert(buffer.len(b)<buffer.len(a)) end
        print("SIZE",kind,buffer.len(a),buffer.len(b),buffer.readu8(b,1))
    end
end)

test("Compact arrays preserve old adaptive payload reads and old schema tags",function()
    local old=Old.codec(Old.Types.AdaptiveArray(Old.Types.Int(16),128))
    local new=F.codec(T.AdaptiveArray(T.Int(16),128))
    local compact=F.codec(T.CompactArray(T.Int(16),128))
    local a={-32768,32767,1,-1,3}
    assert(buffer.tostring(old:encode(a))==buffer.tostring(new:encode(a)))
    assert(same(compact:decode(old:encode(a)),a))
    local before=Old.schema({a=Old.Types.AdaptiveArray(Old.Types.Int(16),128)})
    local after=F.schema({a=T.AdaptiveArray(T.Int(16),128)})
    local packed=F.schema({a=T.CompactArray(T.Int(16),128)})
    assert(buffer.tostring(before:encode({a=a}))==buffer.tostring(after:encode({a=a})))
    assert(not before:tryDecode(packed:encode({a=a})))
end)

test("Compact arrays validate preflight before modifying destination",function()
    local c=F.codec(T.CompactArray(T.UInt(8),8))
    local target=buffer.create(64);buffer.fill(target,0,0xA5)
    local before=buffer.tostring(target)
    for _,values in {{1,256},{[1]=1,[3]=2},{1,1,1,1,1,1,1,1,1}} do
        assert(not pcall(c.writeAt,c,target,0,values))
        assert(buffer.tostring(target)==before)
    end
end)

test("Compact-array malformed mode and expansion checks",function()
    local c=F.codec(T.CompactArray(T.UInt(8),8))
    for _,packet in {
        {4,34,0,1}, -- zero-length run
        {4,34,5,1}, -- overlong run
        {4,34,2,1,2,1}, -- duplicate neighboring runs
        {4,34,4,128}, -- truncated value
        {4,35,255,2}, -- progression overflow
        {1,35,1,2}, -- invalid progression count
        {4,36,2,1,1,0}, -- duplicate dictionary
        {4,36,3,1,2,3,255}, -- dictionary index out of range
        {3,36,2,1,2,255}, -- dictionary padding or first-use ordering
        {0,34}, -- forbidden empty mode
        {9,0}, -- count bound
    } do
        assert(c:tryDecode(buffer.fromstring(string.char(table.unpack(packet))))==nil)
    end
end)

test("Compact arrays nested snapshots, deltas and stream offsets",function()
    local field=T.CompactArray(T.Int(32),128,16)
    local codec=F.codec(field)
    local schema=F.schema({v=T.Struct({a=field}),name=T.String(16)})
    local data={};for i=1,100 do data[i]=i*1000-100000 end
    local record={v={a=data},name="ok"}
    local p=schema:encode(record)
    assert(same(schema:decode(p).v.a,data) and schema:size(record)==buffer.len(p))
    local base=schema:snapshot(record);record.v.a[1]=0
    local d=schema:encodeDelta(base,record,1)
    assert(same(schema:decodeDelta(base,d,1).v.a,record.v.a))
    local target=buffer.create(1000);buffer.fill(target,0,0xA5)
    local stop=codec:writeAt(target,5,data)
    local value,finish=codec:readAt(target,5,stop)
    assert(stop==finish and same(value,data) and buffer.readu8(target,4)==0xA5 and buffer.readu8(target,stop)==0xA5)
    for cut=5,stop-1 do assert(not pcall(codec.readAt,codec,target,5,cut)) end
end)
test("Compact modes respect maximum counts and 32-bit endpoints",function()
    local c = F.codec(T.CompactArray(T.UInt(32),4096))
    local a = F.codec(T.AdaptiveArray(T.UInt(32),4096))
    local dictionary = {}
    for i=1,4096 do dictionary[i]=((i-1)%256)*16777215 end
    local p=c:encode(dictionary)
    assert(buffer.readu8(p,2)==36 and buffer.len(p)<a:size(dictionary))
    assert(same(c:decode(p),dictionary))
    local tooMany={};for i=1,4096 do tooMany[i]=((i-1)%257)*16711680 end
    local fallback=c:encode(tooMany)
    assert(buffer.readu8(fallback,2)~=36 and same(c:decode(fallback),tooMany))
    local runs={};for i=1,4096 do runs[i]=if i<=2048 then 4294967295 else 0 end
    local r=c:encode(runs)
    assert(buffer.readu8(r,2)==34 and same(c:decode(r),runs))
    local signed=F.codec(T.CompactArray(T.Int(32),4096))
    local ramp={};for i=1,4096 do ramp[i]=-2147483648+(i-1)*1000000 end
    local e=signed:encode(ramp)
    assert(buffer.readu8(e,2)==35 and same(signed:decode(e),ramp))
end)
print("RC29",passed,failed)
assert(failed==0)
