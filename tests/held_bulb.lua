local f=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=f:read("*a")
f:close()
local world,actors={},{}
local function noop() end
local function identity(x) return x end
local mesh={class="SkeletalMeshComponent",DoesSocketExist=function() return true end}
local env=setmetatable({
    puppet={Mesh=mesh,K2_GetActorLocation=function() return {X=10,Y=10,Z=10} end},
    throws={},anim={vx=0,vy=0},target={yaw=0},receive_throw=function() end,
    heldBadMesh={},heldLights="bundle",CFG={held_use_hand_bone=true,jiggle_lights=true,sync_animation=true},
    UEHelpers={GetWorld=function() return world end},log=error,vlog=noop,
    short=identity,FName=identity,StaticFindObject=identity,show_palette=noop,
    step=function(_,fn) return fn() end,isvalid=function(v) return v~=nil end,
    class_name=function(v) return v.class end,
    findObj=function(path) return {class=path=="bundle" and "SkeletalMesh" or "StaticMesh",path=path} end
},{__index=_G})
function world:SpawnActor(cls)
    local c={SetMobility=noop,SetSimulatePhysics=noop,SetSkeletalMesh=noop,SetVisibility=noop,SetHiddenInGame=noop}
    function c:SetStaticMesh(m) self.mesh=m.path end
    function c:SetCollisionEnabled(n) self.collision=n end
    local a={class=cls,StaticMeshComponent=c,SkeletalMeshComponent=c,SetActorHiddenInGame=noop,
        SetActorScale3D=noop,K2_SetActorRelativeLocation=noop,K2_SetActorRelativeRotation=noop}
    function a:IsValid() return not self.dead end
    function a:K2_DestroyActor() self.dead=true end
    function a:K2_AttachToComponent(p,bone) self.parent,self.bone=p,bone;return true end
    function a:SetActorEnableCollision(b) self.blocks=b end
    function a:GetActorBounds(_,origin,extent)
        extent.X,extent.Y,extent.Z=3,4,25
        origin.X,origin.Y,origin.Z=10,10,10
    end
    function a:K2_GetActorLocation() return {X=10,Y=10,Z=10} end
    function a:K2_SetActorRotation(r) self.rot=r end
    function a:K2_SetActorLocationAndRotation(p,r) self.pos,self.rot=p,r end
    function a:K2_SetActorLocation(p) self.pos=p end
    function a:K2_SetActorRelativeLocation(p) self.offset=p end
    function a:GetAddress() return self end
    actors[#actors+1]=a
    return a
end
function mesh:GetSocketLocation(name)
    assert(name=="LeftHand")
    return {X=0,Y=0,Z=50}
end
for _,name in ipairs({"destroy_held_visual","revealHeld","build_held_visual","swing_held"}) do
    local func=assert(src:match("local function "..name.."%b().-\nend"))
    env[name]=assert(load(func.."\nreturn "..name,name,"t",env))()
end
env.heldWanted={kind="K",mesh="bundle",attach="ObjectRight",socket="None",sx=1,sy=1,sz=1}
env.build_held_visual()
assert(actors[1].bone=="LeftHand")
assert(#actors==2 and actors[2].parent==mesh and actors[2].bone=="RightHand")
assert(actors[2].StaticMeshComponent.mesh=="/Game/Meshes/Decorations/bigbulb.bigbulb")
assert(actors[2].blocks==false and actors[2].StaticMeshComponent.collision==0)
env.swing_held(0)
assert(actors[1].pos.Z==28)
env.anim.vx,env.target.yaw=300,45
env.swing_held(.03)
local loop=actors[1]
assert(loop.rot.Roll>0 and loop.rot.Pitch<0)
assert(math.abs(loop.pos.X^2+loop.pos.Y^2+(loop.pos.Z-50)^2-22^2)<0.001,"pivot slid out of hand")
for _,name in ipairs({"land","launch","advance"}) do
    local func=assert(src:match("function throws%."..name.."%b().-\nend"))
    assert(load(func,name,"t",env))()
end
local t=env.throws
local f={"new",[13]="310",[14]="50",[15]="90"}
local dt=assert(t.launch(f,0))
assert(dt<=.21 and not t.launch(f,0),"overlapping duplicate")
t.advance(dt/2)
local bulb=actors[2]
assert(bulb.pos.X==160 and bulb.pos.Y==30 and bulb.pos.Z>50)
t.advance(dt)
assert(bulb.pos.X==310 and bulb.pos.Y==50 and bulb.pos.Z==90)
t.advance(dt+.04)
assert(not t.flight and bulb.offset.X==4 and bulb.offset.Z==3)
assert(t.launch(f,1))
t.advance(1.05,true)
assert(not t.flight)
env.heldWanted.palette="neon:ht"
env.build_held_visual()
assert(not t.grip)
assert(#actors==3 and actors[1].dead and actors[2].dead)
env.destroy_held_visual()
assert(actors[3].dead)
