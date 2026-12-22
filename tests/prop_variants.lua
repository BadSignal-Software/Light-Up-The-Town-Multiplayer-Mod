-- Test the running packet handlers, prop flight and strand guards without Unreal.
local file=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=file:read("*a"):gsub("\r\n","\n")
file:close()
package.path="MultiplayerMod/scripts/?.lua;"..package.path
local world,actors={},{}
function world:IsValid() return true end
package.loaded.UEHelpers={GetWorld=function() return world end}
LoopAsync=function() end
Key=setmetatable({},{__index=function() return 1 end})
RegisterKeyBind=function() end
ModifierKey={}
function FName(s) return s end
local assets={}
local function obj(kind,path)
    local o={path=path}
    function o:IsValid() return not self.dead end
    function o:GetFullName() return kind.." "..path end
    function o:GetAddress() return self end
    function o:GetClass() return {GetFName=function() return {ToString=function() return kind end} end} end
    return o
end
local function mesh(name)
    local path="/Game/Meshes/Decorations/Props/"..name.."."..name
    local o=obj("StaticMesh",path)
    assets[path]=o
    return o
end
local present,cane,other=mesh("Gift_Long"),mesh("CandyCane"),mesh("Gift_Short")
local base=obj("MaterialInstanceConstant","/Game/Meshes/Decorations/MI_Box.MI_Box")
assets[base.path]=base
function StaticFindObject(path)
    if path=="/Script/Engine.StaticMeshActor" then return obj("Class",path) end
    return assets[path]
end
local function comp(model)
    local c=obj("StaticMeshComponent","mesh")
    c.StaticMesh=model
    c.mat=obj("MaterialInstanceDynamic","/Engine/Transient.MID")
    c.mat.Parent=base
    c.mat.VectorParameterValues={ForEach=function(_,fn)
        local col={ParameterInfo={Name={ToString=function() return "RibbonColor" end}},
            ParameterValue={R=.25,G=.75,B=.1,A=1}}
        fn(0,{get=function() return col end})
    end}
    function c:GetNumMaterials() return 1 end
    function c:GetMaterial() return self.mat end
    function c:SetStaticMesh(asset) self.StaticMesh=asset end
    function c:SetMobility(v) assert(v==2) end
    function c:SetCollisionEnabled(v) assert(v==0) end
    function c:CreateDynamicMaterialInstance(i,m)
        assert(m==base and i==0)
        self.mat=obj("MaterialInstanceDynamic","/Engine/Transient.New")
        function self.mat:SetVectorParameterValue(k,v) self[k]=v end
        return self.mat
    end
    function c:K2_GetComponentScale() return self.scale or {X=1,Y=2,Z=.8} end
    function c:SetWorldScale3D(v) self.scale=v end
    return c
end
function world:SpawnActor(_,pos)
    local a=obj("StaticMeshActor","flight")
    a.pos=pos
    a.StaticMeshComponent=comp()
    function a:SetActorEnableCollision(v) assert(v==false) end
    function a:SetActorScale3D(s) self.scale=s end
    function a:K2_SetActorLocation(p) self.pos=p end
    function a:K2_DestroyActor() self.dead=true end
    actors[#actors+1]=a
    return a
end
local bean=obj("BP_HolidayCharacter_C","Peer")
function bean:IsPlayerControlled() return false end
function bean:GetController() return nil end
bean.Mesh={DoesSocketExist=function() return true end,GetSocketLocation=function() return {X=0,Y=0,Z=65} end}
local stop=assert(src:find("\ninstall_hooks()\n",1,true))
io.open=function() end
local test=[=[
local function variants(present,cane,other,comp,obj,bean,actors)
    local id="5:6:7:8"
    local source=obj("Prop","present")
    source.DecStaticMesh=comp(present)
    local style="/Game/Blueprints/Decorations/Props/DS_Prop_Gift.DS_Prop_Gift"
    local f={id,PROP,0,0,0,1,400,0,65,1,1,1,0,0,0,0,ZERO_GUID,style,"-","-"}
    f[21],f[22]=prop_visual(source,style)
    assert(f[22] and f[22]:find("RibbonColor"))
    local remote=obj("Prop","proxy")
    remote.DecStaticMesh=comp(other)
    match_prop(remote,f)
    assert(remote.DecStaticMesh.StaticMesh==present)
    assert(remote.DecStaticMesh.mat.RibbonColor.G==.75)
    local first=remote.DecStaticMesh.mat
    match_prop(remote,f)
    assert(first==remote.DecStaticMesh.mat)
    assert(not appearance.decode("/Game/../Unsafe.Unsafe"))
    assert(not appearance.decode("/Game/Meshes/Gift.Gift|0:-;vRibbonColor=1,2,3,10000"))
    puppet=bean
    local now=10
    os.clock=function() return now end
    source.DecStaticMesh=comp(cane)
    f[21],f[22]=prop_visual(source,"CandyCane")
    queue_upsert(f,false,true)
    local delay=pending[id].due-now
    assert(delay>.2 and delay<=.48 and #actors==1)
    queue_upsert(f,false,true)
    assert(#actors==1 and pending[id].due==now+delay)
    throws.props.tick(now+delay/2,false)
    local a=actors[1]
    assert(a.StaticMeshComponent.StaticMesh==cane and math.abs(a.pos.X-200)<.01 and a.pos.Z>65)
    assert(a.scale.Y==2)
    throws.props.tick(now+delay+.05,false)
    assert(a.pos.X==400 and a.pos.Z==65)
    forgetDecoration(id)
    assert(a.dead and not pending[id])
    queue_upsert(f,true,false)
    assert(#actors==1,"snapshot launched a prop")
    local curve={[7]=0,[8]=0,[9]=0,[13]=200,[14]=0,[15]=0,[16]=225}
    assert(stable_curve("200,0,0|100,0,-45|0,0,0",curve)=="0,0,0|100,0,-45|200,0,0")
    assert(not stable_curve("0,0,0|360,0,20|40,0,-200|200,0,0",curve))
    assert(not stable_curve("0,0,0|40,600,20|200,0,0",curve))
    local parent="1:1:1:1"
    local cable={id,"BP_Decoration_Cable_C",0,0,0,1,200,0,0,1,1,1,0,0,0,200,parent,
        "/Game/Blueprints/DecorationData/Cables/DS_Cable_Garland.DS_Cable_Garland","0:1|1:1|3:0|4:0","200,0,0|100,0,-20|0,0,0"}
    local actor=obj("Cable","c")
    actor.AttachmentFinalized=true
    assert(not hand_preview(cable,{K2_GetActorLocation=function() return {X=0,Y=0,Z=0} end},{[F.actor]=actor}))
    assert(strand_style(cable[18]))
    assert(throws.strand.trim(cable[18])=="Garland")
    for _,style in ipairs({"Garland","Tinsel"}) do
        local h={"S",cane.path,"1","1","1","ObjectRight","None","0","0","0","0","0","0","",style,id,10,20,30,f[22]}
        set_held_wanted(h)
        assert(throws.tool(heldWanted) and heldWanted.style==style and heldWanted.attach=="ObjectLeft")
        assert(heldWanted.pin.X==10 and heldWanted.look.mesh==cane.path)
        h[16]="cut";set_held_wanted(h)
        assert(not heldWanted.pin)
    end
    print("PASS prop look/flight, no duplicate or snapshot throws, cable shape, prop anchors, trim hand and snip")
end
return variants
]=]
assert(load(src:sub(1,stop)..test,"variants"))()(present,cane,other,comp,obj,bean,actors)
