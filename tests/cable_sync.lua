-- Run from the repository root with Lua 5.3+: lua tests/cable_sync.lua
-- Exercise the shipped locals without starting Unreal hooks or writing network files.
local file = assert(io.open("MultiplayerMod/scripts/main.lua", "r"))
local src = file:read("*a"):gsub("\r\n", "\n")
file:close()
assert(load(src, "@main.lua"))
local stop = assert(src:find("\ninstall_hooks()\n", 1, true))
package.loaded.UEHelpers = {}
package.path = "MultiplayerMod/scripts/?.lua;" .. package.path
LoopAsync = function() end
Key = setmetatable({}, { __index = function() return 1 end })
ModifierKey = {}
RegisterKeyBind = function() end
StaticFindObject = function() return nil end
io.open = function() return nil end  -- disable mod file I/O in the test process
-- Separate chunk so the cable tests' replacement serializers cannot mask errors.
local prop_tests = [=[
travel.map,travel.peer="TutHome","TutHome"
local function prop_tests()
    local cane = "/Game/Blueprints/Decorations/Props/CandyCane/DS_Prop_CandyCane.DS_Prop_CandyCane"
    local ice = "/Game/Blueprints/Decorations/Props/Icicles/DS_Prop_Icicles.DS_Prop_Icicles"
    local a,b = "1:2:3:4","5:6:7:8"
    local now,held,items,sent = 10,a,{},{}
    os.clock=function() return now end
    connected=true
    getPawn=function() return {CurrentHeldDecoration=parseGuid(held)} end
    send=function(line) sent[#sent+1]=line end
    local function asset(path)
        return {IsValid=function() return true end,GetFullName=function() return "Object "..path end}
    end
    local adj="1:0.7875:0:0:0.000:0.000:0.000:0|2:0.0000:0:0:0.000:26.235:180.000:0"
    local function record(id,style,parent)
        local t={Rotation={X=0.205,Y=-0.023,Z=0.978,W=0.033},Translation={X=50,Y=100,Z=200},
                 Scale3D={X=0.788,Y=0.788,Z=0.788}}
        local actor=asset("prop")
        actor.AttachmentFinalized=false
        local map={}
        function map:ForEach(fn)
            for i=1,2 do
                local v={[RAW.float]=i==1 and 0.7875 or 0,
                    [RAW.vec]={X=0,Y=i==2 and 26.235 or 0,Z=i==2 and 180 or 0}}
                fn({get=function() return i end},{get=function() return v end})
            end
        end
        return {[F.guid]=parseGuid(id),[F.class]=asset(PROP),[F.style]=asset(style),
            [F.start]=t,[F.endloc]={X=0,Y=0,Z=0},[F.len]=0,[F.parent]=parseGuid(parent),
            [F.adj]=map,[F.actor]=actor}
    end
    local mgr={MasterDecorationList={}}
    function mgr.MasterDecorationList:ForEach(cb)
        for g,v in pairs(items) do
            cb({get=function() return parseGuid(g) end},{get=function() return v end})
        end
    end
    getMgr=function() return mgr end
    local function advance(dt) now=now+dt;flush_dirty() end
    items[a]=record(a,cane,ZERO_GUID)
    watch_props()
    advance(0.3);advance(0.3)
    held=ZERO_GUID
    advance(0.3);snapshot()
    assert(#sent==0,"held or airborne prop escaped")
    items[a][F.actor].AttachmentFinalized=true
    advance(0.3)
    items[a][F.start].Translation.X=80
    advance(0.3)
    assert(#sent==0,"moving prop was sent")
    advance(0.3)
    assert(#sent==1 and cache[a][18]==cane and cache[a][19]==adj and cache[a][7]=="80.000")
    local first=sent[1]
    advance(0.3)
    assert(#sent==1,"duplicate placement")
    items[b]=record(b,ice,a)
    local actor=items[b][F.actor]
    actor.AttachmentFinalized=true
    local live=items[b][F.start]
    function actor:GetTransform() return live end
    items[b][F.start]={Rotation=live.Rotation,Translation={X=0,Y=0,Z=0},Scale3D=live.Scale3D}
    advance(3);advance(0.3)
    assert(#sent==2 and cache[b][18]==ice and cache[b][17]==a and cache[b][7]=="50.000")
    local second=sent[2]
    snapshot()
    assert(sent[3]==first and sent[4]==second,"snapshot lost parent or style")
    items[a][F.start].Scale3D.X=1.2
    mark_dirty(nil,{get=function() return parseGuid(a) end});advance(0.3)
    assert(#sent==5 and cache[a][10]=="1.200","size-only edit ignored")
    print("PASS prop discovery, hand and flight guards, stable placement, scale edits and F6")

    items,cache,lastCore,sent={},{},{},{}
    local built,adjusted={},0
    findObj=function(path) if path==PROP or path==cane or path==ice then return asset(path) end end
    function mgr:CreateDecorationFromSaveInfo(g,info)
        local id=guidStr(g)
        if id==b then assert(items[a],"child before parent") end
        local obj=asset("prop")
        function obj:K2_GetActorLocation() return info[F.start].Translation end
        function obj:ApplyUserAdjustment(kind,data)
            if kind==1 then assert(data[RAW.float]==0.7875) else assert(data[RAW.vec].Y==26.235) end
            adjusted=adjusted+1
        end
        info[F.actor]=obj
        items[id]=info
        built[#built+1]=id
    end
    function mgr:DestroyDecoration(g) items[guidStr(g)]=nil end
    handle(second);process_pending(2)
    assert(#built==0)
    handle(first);process_pending(2);process_pending(2)
    assert(#built==2 and objPath(items[a][F.style])==cane and objPath(items[b][F.style])==ice)
    assert(items[a][F.start].Rotation.W==0.033 and items[b][F.start].Scale3D.Z==0.788)
    advance(0.7);apply_adjustments();verify_placements()
    assert(adjusted==4 and #sent==2 and sent[1]:match("^ACK") and sent[1]:find("pivot offset 0.0",1,true))
    handle(first);process_pending(2)
    assert(#built==2)
    local missing=split_tab(first:sub(3));missing[18]="/Game/Missing"
    assert(not apply_upsert(missing) and items[a] and items[b])
    items[b]=nil
    mark_dirty(nil,{get=function() return parseGuid(b) end},true);advance(0.3)
    assert(sent[#sent]=="D\t"..b,"quick prop deletion was ignored")
    -- A candy cane removed without the native hook must still disappear.
    -- One incomplete/streaming read alone must never propagate a deletion.
    local keep=items[a]
    items[a]=nil
    local count=#sent
    advance(0.6)
    assert(#sent==count)
    items[a]=keep
    advance(0.16)
    items[a]=nil
    mgr.DecorationsFullyLoaded=false
    advance(0.6);advance(0.2)
    assert(#sent==count)
    mgr.DecorationsFullyLoaded=true
    advance(0.6);advance(0.16)
    assert(#sent==count+1 and sent[#sent]=="D\t"..a,"silent candy cane removal missed")
    handle(first);process_pending(2)
    assert(items[a])
    handle("D\t"..a)
    assert(not items[a] and not cache[a])
    -- The manager already registered a real present. Removing it before
    -- the delayed mesh check must still go through normal deletion sync.
    local gift="/Game/Blueprints/Decorations/Props/DS_Prop_Gift.DS_Prop_Gift"
    local lookup=findObj
    findObj=function(path) if path==gift then return asset(path) end return lookup(path) end
    local present=split_tab(first:sub(3))
    present[18]=gift
    queue_upsert(present,false,true)
    process_pending(1)
    assert(items[a] and checks[a])
    items[a]=nil
    advance(.61);verify_placements()
    advance(.6);advance(.16)
    assert(sent[#sent]=="D\t"..a and not cache[a],"quick silent gift deletion was lost")
    -- A late hand GUID alone must not erase anything. A real destroy
    -- followed by two loaded scans without this GUID can retire the gift.
    queue_upsert({table.unpack(present)},false,true)
    process_pending(1)
    held=a
    advance(.7);verify_placements()
    assert(items[a] and cache[a])
    mark_dirty(nil,{get=function() return parseGuid(a) end},true)
    items[a]=nil
    local before=#sent
    advance(.6)
    assert(#sent==before)
    advance(.6)
    assert(#sent==before+1 and sent[#sent]=="D\t"..a,"stale hand blocked a confirmed deletion")
    held=ZERO_GUID
    -- Run through the room protocol as both host and guest. Include a
    -- follow-up gift appearance packet just before the silent removal.
    for _,role in ipairs({"host","join"}) do
        local peerRole=role=="host" and "join" or "host"
        local peerWire,peerView={},{}
        local peer=require("town")({split=split_tab,log=function() end,
            send=function(s) peerWire[#peerWire+1]=s end,
            same=function(x,y) return x==y end,
            place=function(row) peerView[row[1]]=true end,
            remove=function(id) peerView[id]=nil;return true end})
        local function deliver(wire,to)
            while #wire>0 do assert(to.receive(table.remove(wire,1))) end
        end
        CFG.outgoing={batching=true}
        town.start(role);peer.start(peerRole)
        deliver(CFG.outgoing,peer);deliver(peerWire,town)
        assert(town.enter("Midtown",{}) and peer.enter("Midtown",{}))
        deliver(CFG.outgoing,peer);deliver(peerWire,town)
        peerView[a]=true
        peer.edit(a,table.concat(present,"\t"))
        deliver(peerWire,town);town.step();process_pending(1)
        deliver(CFG.outgoing,peer);peer.step()
        assert(items[a])
        peer.edit(a,table.concat(present,"\t").."\tmesh:1,2,1:-")
        deliver(peerWire,town);town.step();process_pending(1)
        items[a]=nil
        advance(.62);verify_placements();advance(.6);advance(.17)
        deliver(CFG.outgoing,peer);peer.step()
        deliver(peerWire,town);town.step()
        assert(not cache[a] and not peerView[a] and not pending[a],role.." gift survived on peer")
        town.start(nil)
    end
    findObj=lookup
    print("PASS prop receive, parent order, adjustments, duplicate, missing style and two-way delete")
    local function mockMesh(size,model)
        local m=asset("mesh")
        m.scale={X=size,Y=size,Z=size}
        m.StaticMesh=asset(iceMeshes[model])
        function m:K2_GetComponentScale() return self.scale end
        function m:SetWorldScale3D(v) self.scale=v end
        function m:SetStaticMesh(v) self.StaticMesh=v end
        return m
    end
    local src=record(b,ice,ZERO_GUID)
    local model=src[F.actor]
    model.AttachmentFinalized=true
    model.DecStaticMesh=mockMesh(2,"Icicle2Fix")
    local fields=capture(src,core_of(src,b))
    assert(fields[21]=="mesh:2.0000,2.0000,2.0000:Icicle2Fix")
    local dest=asset("prop")
    dest.DecStaticMesh=mockMesh(0.7,"Icicle1Fix")
    function dest:K2_GetActorLocation() return src[F.start].Translation end
    local original=findObj
    findObj=function(path)
        if path~=iceMeshes.Icicle2Fix then return original(path) end
        local m=asset(path)
        function m:GetClass() return {GetFName=function()
            return {ToString=function() return "StaticMesh" end}
        end} end
        return m
    end
    items[b]={[F.actor]=dest}
    cache[b],fields.received=fields,true
    checks[b]={f=fields,due=now}
    verify_placements()
    assert(dest.DecStaticMesh.scale.X==2 and objPath(dest.DecStaticMesh.StaticMesh)==iceMeshes.Icicle2Fix)
    assert(checks[b] and checks[b].scaleChecked and not applying)
    dest.DecStaticMesh.scale.X=0.7 -- delayed Blueprint reset
    now=now+1;verify_placements()
    assert(dest.DecStaticMesh.scale.X==2 and not checks[b] and sent[#sent]:find("mesh-scale-corrected",1,true))
    fields[21]="mesh:0.7,0.8,0.9:-"
    match_prop(dest,fields)
    assert(dest.DecStaticMesh.scale.X==0.7 and dest.DecStaticMesh.scale.Z==0.9)
    fields[21]=nil
    function dest:GetActorScale3D() return self.scale or {X=1,Y=1,Z=1} end
    function dest:SetActorScale3D(v) self.scale=v end
    match_prop(dest,fields)
    assert(dest.scale.X==0.788)
    assert(not prop_scale(0,1,1) and not prop_scale(100,1,1))
    local preview={table.unpack(fields)}
    preview[1]=a
    preview[19]="1:0.0000:0:0:0.000:0.000:0.000:1|2:0.0000:0:0:0.000:0.000:0.000:1"
    cache={}
    local pair={{fields=preview},{fields=fields}}
    assert(prop_duplicates(pair)[a])
    local twins={}
    assert(prop_duplicates(pair,twins)[a])
    assert(prop_duplicates({pair[1]},twins)[a],"deleted prop's preview reappeared")
    preview[7]="500.000"
    assert(not prop_duplicates({pair[1]},twins)[a] and not twins[a],"new placement was blocked")
    assert(not prop_duplicates(pair)[a])
    queue_adj(a,preview[19],preview)
    assert(adjQueue[a].list[1].float==0.788)
    print("PASS rendered prop scale, mesh variant, late reset, fallback and exact preview pairs")
end
prop_tests()
]=]
assert(load(src:sub(1, stop) .. prop_tests, "@prop_sync"))()

local tests = [=[
travel.map,travel.peer="TutHome","TutHome"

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
    local removals=0
    local enumerate=list.ForEach
    getMgr=function() return {MasterDecorationList=list, DestroyDecoration=function()
        removals=removals+1
        if removals==2 then list.ForEach=function() end end
    end} end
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
    assert(cache[g] and not checks[g],"a no-op was treated as successful removal")
    now=now+.2
    assert(apply_destroy(g) and removals==2)
    list.ForEach=enumerate
    assert(not cache[g] and not checks[g],"delete kept the remote light alive")
    -- Live throws animate, a snapshot or duplicate U must never restart one.
    local f={g,"BP_Decoration_Cable_C","0","0","0","1","100","20","50","1","1","1","200","20","50","100",ZERO_GUID,style,"-",shape}
    local line="U\t"..table.concat(f,"\t")
    handle(line)
    assert(not pending[g].thrown)
    handle(line.."\tthrow")
    assert(pending[g].thrown and not pending[g].f[21])
    pending[g]=nil
    place_lights(shape)
    checks[g].thrown=true
    actual[2].Y=5
    step()
    assert(checks[g].swing and actual[2].Y==45)
    now=now+0.07; verify_placements()
    assert(actual[2].Z<39 and bulbs[2].Z==actual[2].Z and actual[2].Y==45)
    assert(actual[1].Z==50 and actual[3].Z==50 and cache[g][20]==shape)
    now=now+0.15; verify_placements()
    assert(actual[2].Z>40 and bulbs[2].Z==actual[2].Z)
    step()
    assert(actual[2].Z==40 and bulbs[2].Z==40 and not checks[g].swing)
    step()
    assert(not checks[g] and replies[#replies]:find("curve%-corrected"))
    handle(line.."\tthrow")
    assert(not pending[g].thrown)
    pending[g]=nil
    place_lights(shape);checks[g].thrown=true;step()
    now=now+0.07;verify_placements()
    handle("BYE")
    assert(not checks[g] and actual[2].Z==40 and bulbs[2].Z==40)
    -- The next case models live packets again. A disconnected peer's edits
    -- are intentionally ignored until both clients are in the same level.
    connected=true
    travel.map,travel.peer="TutHome","TutHome"
    place_lights(shape);checks[g].thrown=true;step()
    now=now+0.07;verify_placements()
    suppress[g]=now+2
    mark_dirty(nil,{get=function() return parseGuid(g) end},true)
    assert(dirty[g],"a quick cut was suppressed during the bounce")
    local before=writes
    handle("D\t"..g);step()
    assert(not checks[g] and writes==before)
    assert(not dirty[g])
    place_lights(shape); checks[g].thrown=true
    actual={};step()
    assert(checks[g] and checks[g].waited)
    actual=decode_curve(shape);step()
    assert(checks[g].swing)
    handle("D\t"..g)
    print("PASS landing motion, anchors, bulb tracking, final shape, disconnect and delete")
    print("PASS bulb refresh order, drift, style guards, delayed retry and deletion")
    print("PASS curve comparison, correction, resampling, drift limit, signature and ownership guards")
end
shape_tests()

local function puppet_tests()
    local now, sent, played = 10, {}, {}
    os.clock=function() return now end
    send=function(line) sent[#sent+1]=line end
    connected=true
    CFG.held_trace=false
    FName=function(s) return s end
    local function object(c)
        return {IsValid=function() return true end, GetClass=function() return {
            GetFName=function() return {ToString=function() return c end} end} end}
    end
    local pawn=object("BP_HolidayCharacter_C")
    getPawn=function() return pawn end
    puppet=object("BP_HolidayCharacter_C")
    puppet.Mesh=object("SkeletalMeshComponent")
    function puppet.Mesh:DoesSocketExist(name) return name=="LeftHand" or name=="RightHand" end
    function puppet:K2_GetActorLocation() return {X=1,Y=2,Z=3} end
    local path, position
    local montage=object("AnimMontage")
    function montage:GetFullName() return "AnimMontage "..path end
    function pawn:GetCurrentMontage() return path and montage end
    pawn.Mesh={GetAnimInstance=function() return {
        Montage_GetPosition=function() return position end,
        Montage_GetPlayRate=function() return 1.25 end} end}
    pawn.LastThrownDecoration=parseGuid("1:2:3:4")
    function puppet:PlayAnimMontage(m,rate,section)
        assert(m==montage and section=="None")
        played[#played+1]=rate
        return 0.5
    end
    findObj=function(s) assert(s==path);return montage end
    observe_throw()
    assert(#sent==0)
    path,position=throw_path(2),0.02
    observe_throw()
    now=now+0.3; position=0.32; pawn.LastThrownDecoration=parseGuid("2:3:4:5")
    observe_throw()
    assert(#sent==1 and sent[1]=="T\t2\t1.250")
    handle(sent[1]);play_throw();play_throw()
    assert(#played==1 and played[1]==1.25)
    now=now+0.2;position=0.01;observe_throw()
    assert(#sent==2,"restarted montage ignored")
    handle("T\t4\t1");handle("T\t1\t50");handle("T\tbad\t1");play_throw()
    assert(#played==1)
    path=nil
    now=now+1; pawn.LastThrownDecoration=parseGuid("3:4:5:6");observe_throw()
    now=now+0.2;observe_throw()
    assert(#sent==3 and sent[3]=="T\t1\t1.000")
    handle(sent[3]);now=now+1;play_throw()
    assert(#played==1,"stale throw")
    print("PASS native throw selection, speed, repeat, release fallback and stale events")

    local visual=object("SkeletalMeshActor")
    local comp=object("SkeletalMeshComponent")
    local mat=object("MaterialInstanceDynamic")
    local colors={}
    function mat:K2_GetVectorParameterValue(name) return {R=1,G=0.25,B=0} end
    function mat:SetVectorParameterValue(key,value) colors[key]=value end
    function comp:GetMaterialIndex(s) assert(s=="M_Dec_Light");return 0 end
    function comp:GetMaterial() return mat end
    function comp:CreateDynamicMaterialInstance(i,source,name) return mat end
    function comp:SetMobility() end
    function comp:SetSkeletalMesh() end
    function comp:SetSimulatePhysics(value) self.sim=value end
    function comp:SetCollisionEnabled(value) self.collision=value end
    visual.SkeletalMeshComponent=comp
    function visual:SetActorEnableCollision(value) self.collision=value end
    function visual:SetActorScale3D(v) self.scale=v end
    function visual:K2_AttachToComponent(parent,bone)
        assert(parent==puppet.Mesh)
        self.bone=bone
        return true
    end
    function visual:K2_DestroyActor() self.deleted=true end
    local world=object("World")
    function world:SpawnActor() return visual end
    UEHelpers.GetWorld=function() return world end
    StaticFindObject=function() return object("Class") end
    findObj=function(s) return object(s==heldLights and "SkeletalMesh" or "Material") end
    local tool=object("BP_Item_Cable_StringLight_C")
    local lead=object("StaticMeshComponent")
    lead.StaticMesh=object("StaticMesh")
    function lead.StaticMesh:GetFullName() return "StaticMesh /Game/Meshes/Decorations/bigbulb.bigbulb" end
    function tool:K2_GetRootComponent() return lead end
    function tool:GetComponentByClass() return comp end
    function tool:K2_GetActorLocation() return {X=0,Y=0,Z=0} end
    function comp:K2_GetComponentScale() return {X=.639,Y=.639,Z=.639} end
    comp.SkeletalMesh=object("SkeletalMesh")
    function comp.SkeletalMesh:GetFullName() return "SkeletalMesh "..heldLights end
    pawn.EquippedItem=tool
    local desc=describe_held(pawn)
    assert(desc.mesh==heldLights and desc.sx==.639 and desc.palette==read_palette(comp))
    heldDesc=desc
    function tool:GetComponentByClass() return nil end
    assert(describe_held(pawn)==desc,"lost the bundle during a segment change")
    local light="H\tK\t"..heldLights.."\t0.639\t0.639\t0.639\tObjectLeft\tNone\t0\t0\t0\t0\t0\t0"
    handle(light.."\t"..read_palette(comp));update_held_visual()
    assert(heldVisual==visual and visual.bone=="LeftHand" and visual.scale.X==0.639)
    assert(comp.sim==false and comp.collision==0 and visual.collision==false)
    assert(colors.Color06.G==0.25)
    handle((light:gsub("ObjectLeft","ObjectRight")));update_held_visual()
    assert(visual.bone=="LeftHand","legacy hand estimate moved the loop to the throwing hand")
    visual.deleted=false
    handle("H\t-");update_held_visual()
    assert(visual.deleted and not heldVisual)
    print("PASS hand sockets, scale, collision, bulb palette, old H format and unequip")
end
puppet_tests()
]=]
assert(load(src:sub(1, stop) .. tests, "@cable_sync"))()
