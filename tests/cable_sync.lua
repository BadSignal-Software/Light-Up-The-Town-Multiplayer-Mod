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

local function client_tests()
    local now, records, replies, attempts = 0, {}, {}, 0
    local actor = {IsValid=function() return true end}
    local mgr={MasterDecorationList={}}
    function mgr.MasterDecorationList:ForEach(fn)
        for g,v in pairs(records) do
            fn({get=function() return parseGuid(g) end},{get=function() return v end})
        end
    end
    function mgr:DestroyDecoration(g) records[guidStr(g)]=nil end
    function mgr:CreateDecorationFromSaveInfo(g, info)
        attempts=attempts+1
        if attempts>1 then info[F.actor]=actor end
        records[guidStr(g)]=info
    end
    getMgr=function() return mgr end
    findObj=function() return {} end
    send=function(line) replies[#replies+1]=line end
    os.clock=function() return now end
    local id="7:7:7:7"
    local f={id,"BP_Decoration_Cable_C","0","0","0","1","10","30","20","1","1","1","200","30","20","180",ZERO_GUID,"-","-","10,30,20|90,40,10|200,30,20"}
    local line="U\t"..table.concat(f,"\t")
    local function step()
        now=now+1
        process_pending(2)
        verify_placements()
    end
    handle(line); step(); step()
    assert(attempts==1 and #replies==0 and pending[id],"expected one scheduled retry")
    step();step();step()
    assert(attempts==2 and replies[1]:find("curve-unreadable",1,true))
    handle(line);step();step()
    assert(attempts==2,"duplicate rebuilt actor")
    handle("D\t"..id); handle(line);step()
    handle("D\t"..id);step();step()
    assert(not records[id] and not checks[id] and #replies==2,"late check after delete")
    function mgr:CreateDecorationFromSaveInfo() attempts=attempts+1 end
    handle(line);step();step();step()
    assert(attempts==5 and replies[3]=="ACK\t"..id.."\tcreate-failed")
    local comp={IsValid=actor.IsValid}
    function comp:GetCableParticleLocations(out)
        out[1]={get=function() return {X=10,Y=30,Z=20} end}
        out[2]={X=200,Y=30,Z=20}
    end
    function actor:GetComponentByClass() return comp end
    StaticFindObject=function() return actor end
    assert(anchored(live_curve({[F.actor]=actor}),f),"wrapped points")
    local pawn={K2_GetActorLocation=function() return {X=198,Y=30,Z=20} end}
    assert(not hand_preview(f,pawn))
    f[19]="0:1|1:1|3:0|4:0"
    assert(hand_preview(f,pawn))
    f[13]="600"
    assert(not hand_preview(f,pawn))
    print("PASS peer feedback, bounded retry, deletion, deduplication, direct and wrapped vectors, previews")
end
client_tests()

local function shape_tests()
    local function named(name) return {ToString=function() return name end} end
    local supported = true
    local fn = {IsValid=function() return true end}
    function fn:ForEachProperty(cb)
        for i, name in ipairs({"Locations","bResetVelocities","bPreserveFixedEnds","ReturnValue"}) do
            cb({
                GetFName=function() return named(name) end,
                GetClass=function() return {GetFName=function() return named(i==1 and "ArrayProperty" or "BoolProperty") end} end,
                GetInner=function() return {GetStruct=function() return {
                    GetFName=function() return named(supported and "Vector" or "Vector2D") end} end} end
            })
        end
    end
    StaticFindObject=function() return fn end
    local writes, sleeps, now, replies = 0, 0, 0, {}
    local comp = {IsValid=fn.IsValid}
    local actor = {IsValid=fn.IsValid, GetComponentByClass=function() return comp end,
        ForceSetAsleep=function() sleeps=sleeps+1 end}
    local actual, iterating
    function comp:GetCableParticleLocations(out)
        for i,v in ipairs(actual) do out[i]=v end
    end
    function comp:SetCableParticleLocations(points, reset, fixed)
        assert(not iterating and applying and reset and fixed)
        assert(#points==#actual)
        writes=writes+1
        actual=points
        return true
    end
    local g="4:5:6:7"
    local list={}
    function list:ForEach(cb)
        iterating=true
        cb({get=function() return parseGuid(g) end},{get=function() return {[F.actor]=actor} end})
        iterating=false
    end
    getMgr=function() return {MasterDecorationList=list, DestroyDecoration=function() end} end
    send=function(line) replies[#replies+1]=line end
    os.clock=function() return now end
    local function step()
        now=now+1
        verify_placements()
        assert(not applying)
    end
    local function install(curve)
        local f={[1]=g,[2]="BP_Decoration_Cable_C",[20]=curve,received=true}
        local points=decode_curve(curve)
        local a,b=points[1],points[#points]
        f[7],f[8],f[9]=a.X,a.Y,a.Z
        f[13],f[14],f[15]=b.X,b.Y,b.Z
        cache[g],checks[g]=f,{f=f,due=now}
        actual=points
    end
    local shape="100,20,50|150,45,40|200,20,50"
    install(shape);step()
    assert(writes==0 and replies[1]:find("curve%-matched"))
    install(shape)
    actual[2].Y=5
    step()
    assert(writes==1 and actual[2].Y==45 and #replies==1)
    step()
    assert(replies[2]:find("curve%-corrected"))
    install(shape)
    actual=decode_curve("100,20,50|110,10,40|115,0,40|120,10,40|200,20,50")
    step()
    assert(actual[1].X==100 and actual[3].X==150 and actual[5].X==200)
    actual[3].Y=0;step()
    actual[3].Y=0;step();step()
    assert(writes==3 and sleeps==1 and replies[3]:find("curve%-drift"))
    supported=false
    install(shape);actual[2].Y=0;step()
    assert(writes==3 and replies[4]:find("curve%-setter%-unavailable"))
    supported=true
    install(shape);cache[g].received=nil;actual[2].Y=0;step()
    install(shape);cache[g][21]="approx";actual[2].Y=0;step()
    assert(writes==3 and #replies==6)
    -- Updating the cable must move the existing bulbs, including after a
    -- second write. The mock bulbs keep their old positions until refreshed.
    local style="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Vintage01.DS_StringLight_Vintage01"
    local updates, bulbs = 0, {}
    function actor:UpdateMeshTransforms()
        assert(applying and not iterating)
        updates=updates+1
        bulbs={}
        for i,v in ipairs(actual) do bulbs[i]={X=v.X,Y=v.Y,Z=v.Z} end
    end
    local function place_lights(curve)
        install(curve)
        cache[g][18]=style
    end
    place_lights(shape)
    actual[2].Y=5
    step()
    assert(updates==1 and bulbs[2].Y==45,"bulbs refreshed before the cable was corrected")
    step()
    assert(updates==1 and replies[#replies]:find("mesh-update-called",1,true))
    place_lights(shape);step()
    assert(updates==2,"a settled string still needs its mesh update")
    place_lights(shape);actual[2].Y=5;step()
    actual[2].Y=5;step();step()
    assert(updates==4 and bulbs[2].Y==45,"bulbs did not follow the second correction")
    install(shape);cache[g][18]="/Game/Blueprints/DecorationData/Cables/Garland/Other"
    actual[2].Y=5;step();step()
    place_lights(shape);cache[g].received=nil;step()
    place_lights(shape);cache[g][21]="approx";step()
    assert(updates==4,"local, approximate or unrelated decoration was modified")
    local update=actor.UpdateMeshTransforms
    actor.UpdateMeshTransforms=function() error("mock mesh not ready") end
    place_lights(shape);actual[2].Y=5;step()
    assert(checks[g] and checks[g].meshStatus=="mesh-update-failed")
    actor.UpdateMeshTransforms=update
    step()
    assert(updates==5 and replies[#replies]:find("mesh-update-called",1,true))
    handle("D\t"..g)
    assert(not cache[g] and not checks[g],"delete kept the remote light alive")
    print("PASS bulb refresh order, drift, style guards, delayed retry and deletion")
    print("PASS curve comparison, correction, resampling, drift limit, signature and ownership guards")
end
shape_tests()
]=]
assert(load(src:sub(1, stop) .. tests, "@cable_sync"))()
