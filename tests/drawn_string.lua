-- Exercise the actual held packet, manager scan, snapshots and release queue.
local file=assert(io.open("MultiplayerMod/scripts/main.lua","rb"))
local src=file:read("*a"):gsub("\r\n","\n")
file:close()
local stop=assert(src:find("\ninstall_hooks()\n",1,true))
package.loaded.UEHelpers={}
package.path="MultiplayerMod/scripts/?.lua;"..package.path
LoopAsync=function() end
Key=setmetatable({},{__index=function() return 1 end})
ModifierKey={}
Key.X=88
RegisterKeyBind=function(key,fn) if key==88 then cutKey=fn end end
StaticFindObject=function() end
io.open=function() end
local test=[=[
local function drawn_test()
    local id="1:2:3:4"
    local pawn={CurrentHeldDecoration=parseGuid(id),x=100}
    pawn.EquippedItem={IsValid=function() return true end,
        GetFName=function() return {ToString=function() return "StringLight" end} end}
    function pawn:K2_GetActorLocation() return {X=self.x,Y=20,Z=30} end
    local actor={IsValid=function() return true end,AttachmentFinalized=false}
    local class="/Game/Blueprints/Cables/BP_Decoration_Cable.BP_Decoration_Cable_C"
    local style="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_WarmWhite.DS_StringLight_WarmWhite"
    local info={[F.actor]=actor,[F.class]={IsValid=actor.IsValid,GetFullName=function() return "Class "..class end}}
    local list,completed={},{}
    function list:ForEach(fn)
        for g,record in pairs(completed) do
            fn({get=function() return parseGuid(g) end},{get=function() return record end})
        end
        if info then fn({get=function() return parseGuid(id) end},{get=function() return info end}) end
    end
    local fields={id,class,0,0,0,1,750,20,300,1,1,1,100,20,50,700,ZERO_GUID,style,"-"}
    local clock,sent=10,{}
    os.clock=function() return clock end
    connected,connectedAt=true,0
    travel.map,travel.peer="Midtown","Midtown"
    getPawn=function() return pawn end
    getMgr=function() return {MasterDecorationList=list} end
    core_of=function(v) return v.core or table.concat(fields,"\t") end
    particles=function() return "750,20,300|600,20,200|500,20,150" end
    send=function(line) sent[#sent+1]=line end
    heldDesc={kind="K",mesh=heldLights,sx=.639,sy=.639,sz=.639,attach="ObjectLeft",
        socket="None",lx=0,ly=0,lz=0,rp=0,ry=0,rr=0}
    local function broadcast()
        lastIdent=held_identity(pawn)
        throws.refreshAt=clock+1
        send_held(pawn)
        local line=table.remove(sent)
        assert(line and line:sub(1,2)=="H\t" and #sent==0,"expected held state at "..clock..", got "..tostring(line))
        handle(line)
        return line
    end
    flush_dirty()
    local first=broadcast()
    assert(heldWanted.pin.id==id and heldWanted.pin.X==750)
    local key=heldKey
    for i=1,20 do
        clock=clock+1
        pawn.x=100-i*25
        fields[13]=pawn.x
        dirty[id]=clock-.1
        flush_dirty()
        assert(broadcast()==first and heldKey==key and not cache[id])
    end
    pawn.CurrentHeldDecoration=parseGuid(ZERO_GUID)
    pawn.x=-880
    clock=clock+.2
    flush_dirty()
    clock=clock+.2
    flush_dirty()
    snapshot()
    assert(not cache[id] and #sent==0,"stale free end became a decoration")
    clock=clock+8
    assert(broadcast()==first,"walking with a temporarily empty held GUID dropped the line")
    fields[13],fields[15]=500,150
    actor.AttachmentFinalized=true
    clock=clock+.2
    flush_dirty()
    assert(#sent==1 and sent[1]:sub(1,2)=="U\t" and cache[id],"real placement was lost")
    sent={}
    broadcast()
    assert(not heldWanted.pin,"old socket survived a release")
    handle(first:gsub("750%.00","1e300"))
    assert(not heldWanted.pin,"invalid coordinate accepted")
    handle(first)
    handle("H\t-")
    assert(not heldWanted)
    completed[id]={[F.class]=info[F.class],core=core_of(info)}
    -- A new drag can precede the pawn GUID. Cancelling it sends no
    -- decoration, even when the player has walked away from that hand.
    id="5:6:7:8"
    actor.AttachmentFinalized=false
    fields[1],fields[13],fields[15],fields[19]=id,pawn.x,45,"0:1|1:1|3:0|4:0"
    dirty[id]=clock
    clock=clock+.2
    flush_dirty()
    broadcast()
    assert(heldWanted.pin.id==id)
    info=nil
    clock=clock+.2
    flush_dirty()
    clock=clock+1.2
    flush_dirty()
    broadcast()
    assert(not heldWanted.pin and not cache[id] and #sent==0)

    -- The second lamp completes a permanent span before the next hand
    -- record exists. The camera hit is a prediction, not the final socket.
    id="6:7:8:9"
    pawn.CurrentHeldDecoration=parseGuid(id)
    info={[F.actor]=actor,[F.class]={IsValid=actor.IsValid,GetFullName=function() return "Class "..class end}}
    fields[1],fields[7],fields[13],fields[19]=id,750,pawn.x,"-"
    clock=clock+2
    flush_dirty()
    broadcast()
    assert(heldWanted.pin.id==id)
    local montage={IsValid=actor.IsValid,GetFullName=function() return "AnimMontage "..throw_path(1) end}
    function pawn:GetCurrentMontage() return montage end
    pawn.CurrentMouseHit={bBlockingHit=true,ImpactPoint={X=492,Y=20,Z=148}}
    pawn.LastThrownDecoration=parseGuid(id)
    observe_throw()
    assert(table.remove(sent):sub(1,2)=="T\t")
    actor.AttachmentFinalized=true
    pawn.CurrentHeldDecoration=parseGuid(ZERO_GUID)
    fields[13],fields[15]=500,150
    clock=clock+.2
    flush_dirty()
    clock=clock+.2
    flush_dirty()
    assert(#sent==1 and sent[1]:sub(1,2)=="U\t" and cache[id])
    sent={}
    local lead=broadcast()
    assert(heldWanted.pin and heldWanted.pin.X==500 and heldWanted.pin.Z==150,
        "second lamp did not become the next socket")
    for i=1,60 do
        clock=clock+1
        pawn.x=pawn.x+10
        flush_dirty()
        assert(broadcast()==lead and cache[id],"continued string disappeared or placed twice")
    end
    -- Snipping while a new preview is still in the manager must not
    -- resurrect it on the following scan or remove the completed span.
    local placed=id
    completed[id]={[F.class]=info[F.class],core=core_of(info)}
    id="8:9:10:11"
    fields[1],fields[7],fields[9],fields[13],fields[15]=id,500,150,pawn.x,45
    actor.AttachmentFinalized=false
    pawn.CurrentHeldDecoration=parseGuid(id)
    clock=clock+1
    flush_dirty()
    broadcast()
    assert(heldWanted.pin.id==id)
    cutKey()
    throws.aim={at=clock+.5}
    throws.queue={{aim={X=25,Y=30,Z=45}}}
    clock=clock+.11
    local cut=broadcast()
    assert(heldWanted and not heldWanted.pin and cut:match("\tcut$"))
    assert(not throws.aim and not throws.queue[1].aim,"queued cast revived a snipped lead")
    clock=clock+6
    flush_dirty()
    assert(broadcast()==cut and not heldWanted.pin and not cache[id] and cache[placed])
    montage=nil
    observe_throw()
    clock=clock+.5
    montage={IsValid=actor.IsValid,GetFullName=function() return "AnimMontage "..throw_path(1) end}
    observe_throw()
    assert(table.remove(sent):sub(1,2)=="T\t")
    clock=clock+.6
    flush_dirty()
    broadcast()
    assert(heldWanted.pin and heldWanted.pin.id==id,"could not start another string after snipping")
    -- A transient omission can outlast the old timeout. A real destruction
    -- notification followed by an absent row still ends a controller cut.
    pawn.CurrentHeldDecoration=parseGuid(ZERO_GUID)
    info=nil
    for _=1,4 do
        clock=clock+1
        flush_dirty()
        broadcast()
        assert(heldWanted.pin and heldWanted.pin.id==id)
    end
    mark_dirty(nil,{get=function() return parseGuid(id) end},true)
    clock=clock+.15
    flush_dirty()
    assert(broadcast():match("\tcut$") and not heldWanted.pin and cache[placed])
    -- The next real held GUID can arrive without a visible montage.
    id="12:13:14:15"
    fields[1]=id
    pawn.CurrentHeldDecoration=parseGuid(id)
    throws.trackDraw(fields,id)
    clock=clock+.2
    broadcast()
    assert(heldWanted.pin and heldWanted.pin.id==id)
    reset_throws()
    assert(not throws.snipped and not throws.draw and not throws.cast)
    -- A cursor hit with no release can't make an imaginary lamp.
    pawn.CurrentHeldDecoration=parseGuid(ZERO_GUID)
    throws.startCast(clock,{X=20,Y=40,Z=60},throws.last,true)
    clock=clock+.5
    assert(not throws.drawPin(clock))
    throws.last="11:12:13:14"
    clock=clock+.1
    assert(throws.drawPin(clock).X==20)
    clock=clock+8
    assert(throws.drawPin(clock).X==20)
end
drawn_test()
]=]
assert(load(src:sub(1,stop)..test,"drawn_string"))()
