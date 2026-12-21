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
RegisterKeyBind=function() end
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
    local list={}
    function list:ForEach(fn)
        if info then fn({get=function() return parseGuid(id) end},{get=function() return info end}) end
    end
    local fields={id,class,0,0,0,1,750,20,300,1,1,1,100,20,50,700,ZERO_GUID,style,"-"}
    local clock,sent=10,{}
    os.clock=function() return clock end
    connected,connectedAt=true,0
    travel.map,travel.peer="Midtown","Midtown"
    getPawn=function() return pawn end
    getMgr=function() return {MasterDecorationList=list} end
    core_of=function() return table.concat(fields,"\t") end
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
end
drawn_test()
]=]
assert(load(src:sub(1,stop)..test,"drawn_string"))()
