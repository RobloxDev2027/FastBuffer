local A,B=require("./RC28"),require("./FastBuffer")
local function median(t)
    table.sort(t);return (t[#t//2]+t[#t//2+1])/2
end
local function bench(fn,n)
    local t=os.clock()
    local last
    for _=1,n do last=fn() end
    assert(last~=nil)
    return (os.clock()-t)*1e9/n
end
local function compare(name,old,new,n)
    bench(old,500);bench(new,500)
    local a,b={},{}
    for i=1,20 do
        if i%2==0 then a[i]=bench(old,n);b[i]=bench(new,n)
        else b[i]=bench(new,n);a[i]=bench(old,n) end
    end
    print("BENCH",name,median(a),median(b))
end
local old=A.codec(A.Types.AdaptiveArray(A.Types.Int(16),128))
local current=B.codec(B.Types.AdaptiveArray(B.Types.Int(16),128))
local compact=B.codec(B.Types.CompactArray(B.Types.Int(16),128))
for _,kind in {"runs","ramp","cycle","constant","random"} do
    local values,state={},123
    for i=1,64 do
        state=(state*1664525+1013904223)%4294967296
        values[i]=if kind=="runs" then (i-1)//16*1000 elseif kind=="ramp" then 1000+i elseif kind=="cycle" then i%4*1000 elseif kind=="constant" then 3000 else state%65536-32768
    end
    local a,b=old:encode(values),compact:encode(values)
    compare(kind.."-encode-old-vs-compact",function() return old:encode(values) end,function() return compact:encode(values) end,3000)
    compare(kind.."-decode-old-vs-compact",function() return old:decode(a) end,function() return compact:decode(b) end,3000)
    if kind=="random" then compare("adaptive-legacy-encode",function() return old:encode(values) end,function() return current:encode(values) end,3000) end
end
local function pooled(F)
    local schema=F.schema({a=F.Types.UInt(32),b=F.Types.UInt(8),c=F.Types.Bool})
    local pool=F.pool(1024,8)
    local row={a=199999,b=27,c=true}
    return function()
        local data,ticket=schema:encodePooled(pool,row)
        assert(pool:release(data,ticket))
        return true
    end
end
compare("fixed-pooled",pooled(A),pooled(B),10000)
