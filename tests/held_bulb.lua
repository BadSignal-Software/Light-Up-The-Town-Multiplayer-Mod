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
    heldBadMesh={},heldLights="bundle",cache={},CFG={held_use_hand_bone=true,jiggle_lights=true,sync_animation=true},
    UEHelpers={GetWorld=function() return world end},log=error,vlog=noop,
    short=identity,FName=identity,StaticFindObject=function(p)
        if not p:find("CableActor") then return p end
    end,show_palette=function(c,palette) c.palette=palette end,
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
env.heldWanted={kind="K",mesh="bundle",attach="ObjectRight",socket="None",sx=1,sy=1,sz=1,palette="1,0,0|0,1,0"}
env.build_held_visual()
assert(actors[1].bone=="LeftHand")
assert(actors[2].parent==mesh and actors[2].bone=="RightHand")
assert(actors[2].scale.X==10.6/25)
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
local pool=#actors
local hand={X=0,Y=0,Z=50}
t.strand.update(t.wire,dt/2,hand,bulb.pos,true,0,true)
assert(t.wire.count>=2 and not t.wire.lamps[1].bHidden)
assert(t.wire.lamps[1].StaticMeshComponent.palette==string.rep("0,1,0",6,"|"))
assert(t.wire.lamps[2].StaticMeshComponent.palette==string.rep("1,0,0",6,"|"))
local x,y,z=0,0,50
local onWire={}
for _,a in ipairs(t.wire.parts) do
    assert(not a.bHidden and not a.blocks and a.scale.Z>0)
    local p,r=a.pos,a.rot
    local length=(a.scale.Z*100-.55)/2
    local h=-math.sin(math.rad(r.Pitch))*length
    local dx,dy,dz=h*math.cos(math.rad(r.Yaw)),h*math.sin(math.rad(r.Yaw)),length*math.cos(math.rad(r.Pitch))
    assert(math.abs(p.X-dx-x)+math.abs(p.Y-dy-y)+math.abs(p.Z-dz-z)<.001,"gap in wire")
    for i=1,t.wire.count do
        local lamp=t.wire.lamps[i].pos
        local function dist(x,y,z) return math.sqrt((lamp.X-x)^2+(lamp.Y-y)^2+(lamp.Z-z)^2) end
        if math.abs(dist(x,y,z)+dist(p.X+dx,p.Y+dy,p.Z+dz)-2*length)<.001 then onWire[i]=true end
    end
    x,y,z=p.X+dx,p.Y+dy,p.Z+dz
end
for i=1,t.wire.count do assert(onWire[i],"bulb floated off the line") end
assert(math.abs(x-160)+math.abs(y-30)+math.abs(z-bulb.pos.Z)<.001)
t.advance(dt)
assert(bulb.pos.X==310 and bulb.pos.Y==50 and bulb.pos.Z==90)
t.advance(dt+.04)
assert(t.flight and bulb.parent==nil and bulb.pos.X==310,"returned before placement")
env.cache.new={confirmed=true}
t.advance(dt+.11)
assert(not t.flight and bulb.offset.X==4 and bulb.offset.Z==3 and bulb.bone=="RightHand")
t.strand.update(t.wire,dt+.11,hand,{X=0,Y=50,Z=50},true,0,false)
assert(#actors==pool and t.wire.count==0 and t.wire.lamps[1].bHidden)
for i=1,120 do
    t.strand.update(t.wire,.6+i/400,hand,{X=i*30,Y=80,Z=250},true,0,true)
end
assert(#actors==pool and t.wire.count==9)
t.strand.hide(t.wire,true)
for _,lamp in ipairs(t.wire.lamps) do assert(lamp.bHidden and not lamp.blocks) end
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
t.aim={at=3,p={X=390,Y=40,Z=150}}
t.advance(3)
t.advance(3.6)
t.advance(3.9)
assert(t.flight and not t.flight.id and bulb.pos.X==390 and not bulb.parent)
local late={"late",[13]=410,[14]=45,[15]=155}
assert(t.launch(late,3.9)<.1)
t.advance(3.94)
assert(bulb.pos.X>390 and bulb.pos.X<410)
t.advance(4.02)
assert(bulb.pos.X==410)
t.advance(7.2)
assert(not t.flight,"dropped placement locked the hand")
-- A second refinement reaches a cast already being corrected.
t.aim={at=7.3,p={X=230,Y=30,Z=60}}
t.advance(7.3)
t.launch({"edit",[13]=300,[14]=20,[15]=50},7.4)
t.advance(7.5)
local before=bulb.pos
t.launch({"edit",[13]=360,[14]=10,[15]=40},7.5)
t.advance(7.5)
assert(math.abs(bulb.pos.X-before.X)+math.abs(bulb.pos.Z-before.Z)<.001)
t.advance(7.85)
assert(bulb.pos.X==360 and bulb.pos.Z==40)
t.advance(7.9,true)
t.aim={at=8,p={X=420,Y=40,Z=100}}
t.advance(8)
local remaining=t.launch({"reverse",[7]=420,[8]=40,[9]=100,[13]=-500,[14]=10,[15]=100},8.12)
assert(remaining>0 and t.flight.id=="reverse")
t.advance(8.6)
assert(bulb.pos.X==420)
t.advance(8.7,true)
-- First socket remains anchored through the former 1.25 s timeout and
-- a long walk. Only the moving hand and the gravity sag should change.
local pin={id="1:2:3:4",X=700,Y=40,Z=120}
t.aim={at=9,p=pin}
t.advance(9)
env.heldWanted.pin=pin
t.advance(9.6)
t.advance(9.7)
assert(t.pinned==pin and not t.flight and bulb.parent==nil)
for i=1,600 do
    local now=9.7+i/30
    t.advance(now)
    t.strand.update(t.wire,now,{X=-i,Y=0,Z=50},bulb.pos,true,0,true,true)
    assert(bulb.pos.X==700 and bulb.pos.Z==120 and t.wire.count>0)
    assert(t.wire.parts[1].pos.X<(-i+150))
end
assert(t.wire.drop>100 and not t.wire.hidden)
assert(not t.launch({false,[13]=700,[14]=40,[15]=120},30))
assert(t.pinned and not t.flight,"duplicate cast from the fixed end")
local nextPin={id="5:6:7:8",X=1050,Y=40,Z=140}
assert(t.launch({pin.id,[13]=1050,[14]=40,[15]=140},30.1))
env.heldWanted.pin=nextPin
t.advance(30.7)
env.cache[pin.id]={confirmed=true}
t.advance(30.8)
assert(t.pinned==nextPin and not t.flight and bulb.parent==nil and bulb.pos.X==1050,
    "hand-off between adjacent spans flashed an empty lead")
-- Carry on through two more throws when the game has no new hand GUID.
-- A repeated previous socket must not steal a landing in progress.
for i=1,2 do
    local x=1050+i*400
    local start=31+i
    local id="span"..i
    assert(t.launch({id,[13]=x,[14]=40,[15]=140},start))
    t.advance(start+.6)
    t.advance(start+.61)
    assert(t.flight and bulb.pos.X==x)
    env.cache[id]={confirmed=true}
    env.heldWanted.pin={id="lead",X=x,Y=40,Z=140}
    t.advance(start+.65)
    assert(t.pinned and not t.flight and bulb.pos.X==x and not bulb.parent)
end
for i=1,1800 do
    local now=34+i/30
    t.advance(now)
    t.strand.update(t.wire,now,{X=i/2,Y=15,Z=40},bulb.pos,true,0,true,true)
    assert(not bulb.parent and bulb.pos.X==1850 and t.wire.count>0 and not t.wire.hidden)
end
env.heldWanted.pin=nil
t.advance(95)
assert(not t.pinned and bulb.parent==mesh)
env.heldWanted.palette="neon:ht"
env.build_held_visual()
assert(t.grip and env.gripBulb.StaticMeshComponent.mat=="neon" and not t.wire.lamps)
for i=1,pool do assert(actors[i].dead,"style switch leaked the old light") end
env.heldWanted.mesh,env.heldWanted.palette=t.strand.lantern,nil
env.build_held_visual()
assert(env.gripBulb.StaticMeshComponent.mesh:find("LanternLarge"))
assert(#t.wire.lamps==5 and t.wire.lamps[1].StaticMeshComponent.mesh:find("LanternLarge"))
env.heldWanted.style="LanternSmall"
env.build_held_visual()
assert(env.gripBulb.StaticMeshComponent.mesh:find("LanternSmall"))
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
