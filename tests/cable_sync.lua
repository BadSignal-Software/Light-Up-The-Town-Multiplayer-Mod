-- Run from the repository root with Lua 5.3+: lua tests/cable_sync.lua
-- Exercise the shipped locals without starting Unreal hooks or writing network files.
local file = assert(io.open("MultiplayerMod/scripts/main.lua", "r"))
local src = file:read("*a"):gsub("\r\n", "\n")
file:close()
assert(load(src, "@main.lua"))
local stop = assert(src:find("\ninstall_hooks()\n", 1, true))
package.loaded.UEHelpers = {}
Key = setmetatable({}, { __index = function() return 1 end })
ModifierKey = {}
RegisterKeyBind = function() end
StaticFindObject = function() return nil end
local tests = [=[

local function cable_tests()
    local id, parent = "1:2:3:4", "5:6:7:8"
    local clock, held, iterating, calls = 1, id, false, 0
    local sent, items = {}, {}
    local shape = "100,10,20|140,22,12|180,10,20"
    local function record(g, p)
        return {core=table.concat({g, "/Game/Blueprints/Cables/BP_Decoration_Cable.BP_Decoration_Cable_C",
            0,0,0,1,100,10,20,1,1,1,180,10,20,80,p,"-","-"},"\t"), points="-"}
    end
    local item = record(id,parent)
    local actor = {IsValid=function() return true end}
    function actor:UpdateDecorationInfoInManager()
        assert(not iterating and applying and held ~= id)
        calls = calls+1
        mark_dirty(nil,{get=function() return parseGuid(id) end})
        assert(not dirty[id])
        item.points=shape
    end
    item[F.actor]=actor
    items[id]=item
    local list={}
    function list:ForEach(fn)
        iterating=true
        for k,v in pairs(items) do
            fn({get=function() return parseGuid(k) end},{get=function() return v end})
        end
        iterating=false
    end
    os.clock=function() return clock end
    connected=true
    getPawn=function() return {CurrentHeldDecoration=parseGuid(held),K2_GetActorLocation=function() return {X=125,Y=80} end} end
    getMgr=function() return {MasterDecorationList=list} end
    core_of=function(v) return assert(v.core) end
    particles=function(v) return v.points end
    send=function(line) sent[#sent+1]=line end
    local function tick_after(t) clock=clock+t; flush_dirty() end
    dirty[id]=0
    tick_after(0)
    assert(#sent==0 and calls==0 and deferredHeld==id,"preview escaped")
    held=ZERO_GUID
    tick_after(0.1)
    tick_after(0.3)
    assert(calls==1 and #sent==0 and not applying and refreshing[id],"refresh missing")
    tick_after(0.3)
    assert(#sent==1 and cache[id][20]==shape and cache[id][17]==ZERO_GUID,"bad release")
    dirty[id]=0;tick_after(1)
    assert(#sent==1 and calls==1,"repeated send")
    item.points="-"; snapshot()
    assert(#sent==2 and sent[1]==sent[2],"F6 lost curve")
    items[parent]=record(parent,ZERO_GUID)
    items[parent].points=shape
    snapshot()
    assert(cache[id][17]==parent and sent[3]:find(parent,1,true)==3,"lost valid parent")
    items[id]=nil;dirty[id]=0;tick_after(1)
    assert(sent[#sent]=="D\t"..id)
    held=id;items[id]=item;dirty[id]=0;tick_after(1)
    held=ZERO_GUID;items[id]=nil;tick_after(0.1);tick_after(0.3)
    assert(#sent==5,"cancelled preview was sent")
    items[id]=item
    function actor:UpdateDecorationInfoInManager() calls=calls+1;error("mock failure") end
    dirty[id]=0;tick_after(1);tick_after(1);tick_after(1)
    assert(calls==2 and not applying and #sent==6 and cache[id][21]=="approx","unbounded retry")
    item.points=shape;dirty[id]=0;tick_after(1)
    assert(#sent==7 and cache[id][20]==shape,"upgrade failed")
    item.core=nil;dirty[id]=0;tick_after(1)
    assert(#sent==7 and cache[id],"read error deleted cable")
    print("PASS held, release, refresh, dedup, snapshot, parents, deletion, cancellation, failure recovery")
end
cable_tests()
]=]
assert(load(src:sub(1, stop) .. tests, "@cable_sync"))()
