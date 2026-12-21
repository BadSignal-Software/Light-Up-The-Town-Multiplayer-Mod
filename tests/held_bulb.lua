local f=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=f:read("*a")
f:close()
local world,actors={},{}
local function noop() end
local function identity(x) return x end
local mesh={class="SkeletalMeshComponent",DoesSocketExist=function() return true end}
local env=setmetatable({
    puppet={Mesh=mesh,K2_GetActorLocation=function() return {X=10,Y=10,Z=10} end},
    throws={strand=dofile("MultiplayerMod/scripts/strand.lua")},anim={vx=0,vy=0},target={yaw=0},
    heldBadMesh={},heldLights="bundle",CFG={held_use_hand_bone=true,jiggle_lights=true,sync_animation=true},
    UEHelpers={GetWorld=function() return world end},log=error,vlog=noop,
    short=identity,FName=identity,StaticFindObject=function(p)
        if not p:find("CableActor") then return p end
    end,show_palette=noop,
    step=function(_,fn) return fn() end,isvalid=function(v) return v~=nil end,
    class_name=function(v) return v.class end,
    neon_material=function() return "neon" end,
    findObj=function(path) return {class=(path=="bundle" or path:find("LanternHeldItem")) and "SkeletalMesh" or "StaticMesh",path=path} end
},{__index=_G})
assert(load(src:match("function throws%.tool%b().-\nend"),"tool","t",env))()
assert(load(src:match("function throws%.hold%b().-\nend"),"hold","t",env))()
function world:SpawnActor(cls)
    local c={SetMobility=noop,SetSimulatePhysics=noop,SetSkeletalMesh=noop,SetVisibility=noop,SetHiddenInGame=noop}
    function c:SetStaticMesh(m) self.mesh=m.path end
    function c:SetMaterial(_,m) self.mat=m end
    function c:SetCollisionEnabled(n) self.collision=n end
    local a={class=cls,StaticMeshComponent=c,SkeletalMeshComponent=c,SetActorHiddenInGame=noop,
        SetActorScale3D=noop,K2_SetActorRelativeLocation=noop,K2_SetActorRelativeRotation=noop}
    function a:IsValid() return not self.dead end
    function a:K2_DestroyActor() self.dead=true end
    function a:K2_AttachToComponent(p,bone) self.parent,self.bone=p,bone;return true end
    function a:K2_DetachFromActor(x,y,z)
        assert(x==1 and y==1 and z==1)
        self.parent,self.bone=nil,nil
    end
    function a:SetActorEnableCollision(b) self.blocks=b end
    function a:GetActorBounds(_,origin,extent)
        extent.X,extent.Y,extent.Z=3,4,25
        origin.X,origin.Y,origin.Z=10,10,10
    end
    function a:K2_GetActorLocation() return {X=10,Y=10,Z=10} end
    function a:K2_SetActorRotation(r) self.rot=r end
    function a:K2_SetActorLocationAndRotation(p,r) self.pos,self.rot=p,r end
    function a:K2_SetActorLocation(p)
        assert(self.parent==nil,"bulb still attached during flight")
        self.pos=p
    end
    function a:K2_SetActorRelativeLocation(p) self.offset=p end
    function a:GetAddress() return self end
    function a:SetActorScale3D(s) self.scale=s end
    function a:SetActorHiddenInGame(b) self.bHidden=b end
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
assert(#actors==7 and actors[2].parent==mesh and actors[2].bone=="RightHand")
assert(actors[2].scale.X==9.5/25)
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
assert(dt>.24 and dt<.55 and not t.launch(f,0),"overlapping duplicate")
t.advance(dt/2)
local bulb=actors[2]
assert(bulb.pos.X==160 and bulb.pos.Y==30 and bulb.pos.Z>50)
t.strand.update(t.wire,dt/2,{X=0,Y=0,Z=50},bulb.pos,true)
local x,y,z=0,0,50
for _,a in ipairs(t.wire.parts) do
    assert(not a.bHidden and not a.blocks and a.scale.Z>0)
    local p,r=a.pos,a.rot
    local length=(a.scale.Z*100-.55)/2
    local h=-math.sin(math.rad(r.Pitch))*length
    local dx,dy,dz=h*math.cos(math.rad(r.Yaw)),h*math.sin(math.rad(r.Yaw)),length*math.cos(math.rad(r.Pitch))
    assert(math.abs(p.X-dx-x)+math.abs(p.Y-dy-y)+math.abs(p.Z-dz-z)<.001,"gap in wire")
    x,y,z=p.X+dx,p.Y+dy,p.Z+dz
end
assert(math.abs(x-160)+math.abs(y-30)+math.abs(z-bulb.pos.Z)<.001)
t.advance(dt)
assert(bulb.pos.X==310 and bulb.pos.Y==50 and bulb.pos.Z==90)
t.advance(dt+.04)
assert(not t.flight and bulb.offset.X==4 and bulb.offset.Z==3 and bulb.bone=="RightHand")
assert(t.launch(f,1))
t.advance(1.05,true)
assert(not t.flight)
t.aim={at=1.2,p={X=10,Y=10,Z=800}}
t.advance(1.2)
assert(not t.flight,"predicted hit directly above hand")
assert(t.launch({"wall",[13]=10,[14]=10,[15]=800},1.3))
t.advance(1.4,true)
t.aim={at=2,p={X=220,Y=0,Z=33}}
t.advance(2)
t.advance(2.15)
assert(bulb.pos.X>10 and bulb.pos.X<220 and t.flight and not t.flight.id)
local mid=bulb.pos
assert(t.launch(f,2.15)<dt)
t.advance(2.15)
assert(bulb.pos.X==mid.X and bulb.pos.Y==mid.Y and bulb.pos.Z==mid.Z,"correction jumped")
t.advance(2.6)
assert(bulb.pos.X==310,"landing must use confirmed target")
t.advance(2.65)
assert(not t.flight and bulb.bone=="RightHand")
env.heldWanted.palette="neon:ht"
env.build_held_visual()
assert(t.grip and actors[9].StaticMeshComponent.mat=="neon")
assert(#actors==14 and actors[1].dead and actors[2].dead and actors[7].dead)
env.heldWanted.mesh,env.heldWanted.palette=t.strand.lantern,nil
env.build_held_visual()
assert(actors[16].StaticMeshComponent.mesh:find("LanternLarge"))
env.heldWanted.style="LanternSmall"
env.build_held_visual()
assert(actors[23].StaticMeshComponent.mesh:find("LanternSmall"))
env.destroy_held_visual()
for _,a in ipairs(actors) do assert(a.dead,"orphaned visual") end
local colors=t.strand.colors({Colors={ForEach=function(_,visit)
    for _,v in ipairs({{R=1,G=0,B=0},{R=0,G=1,B=0}}) do
        visit(0,{get=function() return v end})
    end
end}})
assert(select(2,colors:gsub("|",""))==5)
for _,s in ipairs({0,.001,.12,.639,1,8}) do
    local w={mesh="bundle",sx=s}
    t.strand.scale(w)
    assert(w.sx==.639 and w.sz==w.sx)
end
