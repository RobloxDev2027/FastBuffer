local F, Old = require("./FastBuffer"), require("./RC28")
local T=F.Types
local seed=189719
local function random()
    seed=(1664525*seed+1013904223)%4294967296
    return seed
end
local cases, checks=0,0
local modes={}
local function check(ok)
    assert(ok,"case "..cases.." check "..checks)
    checks+=1
end
local function equal(a,b)
    if #a~=#b then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
for _,signed in {false,true} do
    for width=1,32 do
        local item=if signed then T.Int(width) else T.UInt(width)
        local oldItem=if signed then Old.Types.Int(width) else Old.Types.UInt(width)
        local span=2^width
        local low=if signed then -span/2 else 0
        local high=low+span-1
        for _,prefix in {0,8,16,32} do
            local bits=if prefix==0 then nil else prefix
            local c=F.codec(T.CompactArray(item,128,bits))
            local a=F.codec(T.AdaptiveArray(item,128,bits))
            local o=Old.codec(Old.Types.AdaptiveArray(oldItem,128,bits))
            local target=buffer.create(1024)
            for j=1,400 do
                cases+=1
                local n=random()%129
                local pattern=j%6
                local v={}
                local b=random()%span+low
                local step=if b+n<=high then 1 elseif b-n>=low then -1 else 0
                local palette={random()%span+low,random()%span+low,random()%span+low}
                for k=1,n do
                    v[k]=if pattern==0 then random()%span+low elseif pattern==1 then b elseif pattern==2 then palette[(k-1)//16%3+1] elseif pattern==3 then b+(k-1)*step elseif pattern==4 then palette[(k-1)%3+1] else if k%2==0 then low else high
                end
                local packed,legacy=c:encode(v),a:encode(v)
                local mode=buffer.readu8(packed,if prefix==0 then F.varUIntSize(n) else prefix/8)
                modes[mode]=(modes[mode] or 0)+1
                check(buffer.len(packed)==c:size(v))
                check(buffer.len(packed)<=buffer.len(legacy))
                check(equal(c:decode(packed),v))
                check(equal(c:decode(legacy),v))
                check(buffer.tostring(legacy)==buffer.tostring(o:encode(v)))
                local finish=c:writeAt(target,3,v)
                local decoded,nextOffset=c:readAt(target,3,finish)
                check(nextOffset==finish and equal(decoded,v))
                local cut=3+random()%buffer.len(packed)
                check(not pcall(c.readAt,c,target,3,cut))
            end
        end
    end
end
-- Max expansion is bounded by the declared count, including hostile packets.
for _,signed in {false,true} do
    local c=F.codec(T.CompactArray(if signed then T.Int(32) else T.UInt(32),4096))
    local values=table.create(4096,if signed then -2147483648 else 4294967295)
    check(equal(c:decode(c:encode(values)),values))
    local v={};for i=1,4096 do v[i]=i%2==0 and 2147483647 or (if signed then -2147483648 else 4294967295) end
    check(equal(c:decode(c:encode(v)),v))
end
print("PASS_COMPACT_STRESS",cases,checks,"initial-seed",189719)
for _,mode in {34,35,36} do print("MODE",mode,modes[mode]);assert((modes[mode] or 0)>0) end
