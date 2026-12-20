local f=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=f:read("*a")
f:close()
local world,actors={},{}
local function noop() end
local function identity(x) return x end
local mesh={class="SkeletalMeshComponent",DoesSocketExist=function() return true end}
local env=setmetatable({
    puppet={Mesh=mesh,K2_GetActorLocation=function() return {X=10,Y=10,Z=10} end},
    heldBadMesh={},heldLights="bundle",CFG={held_use_hand_bone=true},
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
    function a:GetActorBounds(_,origin,extent) extent.X,extent.Y,extent.Z=3,4,5 end
    actors[#actors+1]=a
    return a
end
for _,name in ipairs({"destroy_held_visual","revealHeld","build_held_visual"}) do
    local func=assert(src:match("local function "..name.."%b().-\nend"))
    env[name]=assert(load(func.."\nreturn "..name,name,"t",env))()
end
env.heldWanted={kind="K",mesh="bundle",attach="ObjectRight",socket="None",sx=1,sy=1,sz=1}
env.build_held_visual()
assert(#actors==2 and actors[2].parent==mesh and actors[2].bone=="RightHand")
assert(actors[2].StaticMeshComponent.mesh=="/Game/Meshes/Decorations/bigbulb.bigbulb")
assert(actors[2].blocks==false and actors[2].StaticMeshComponent.collision==0)
env.heldWanted.palette="neon:ht"
env.build_held_visual()
assert(#actors==3 and actors[1].dead and actors[2].dead)
env.destroy_held_visual()
assert(actors[3].dead)
