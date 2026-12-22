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
    c.class=cls:find("CableActor") and "CableComponent" or "StaticMeshComponent"
    function c:SetAttachEndToComponent(tip,socket)
        assert(socket=="None")
        self.tip=tip
    end
    function c:GetCableParticleLocations(out) for i=1,9 do out[i]={} end end
    function c:SetCableParticleLocations(points) self.points=points end
    function c:SetStaticMesh(m) self.mesh=m.path end
    function c:SetMaterial(_,m) self.mat=m end
    function c:SetCollisionEnabled(n) self.collision=n end
    local a={class=cls,StaticMeshComponent=c,SkeletalMeshComponent=c,SetActorHiddenInGame=noop,
        SetActorScale3D=noop,K2_SetActorRelativeLocation=noop,K2_SetActorRelativeRotation=noop}
    function a:IsValid() return not self.dead end
    function a:K2_GetRootComponent() return c end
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
    function a:K2_GetActorLocation() return self.pos or {X=10,Y=10,Z=10} end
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
for _,name in ipairs({"land","launch","advance","render"}) do
    local func=assert(src:match("function throws%."..name.."%b().-\nend"))
    assert(load(func,name,"t",env))()
end
local t=env.throws
local feed=t.handBulb
assert(feed.parent==mesh and feed.bone=="RightHand" and feed~=env.gripBulb)
assert(feed.StaticMeshComponent.palette==actors[2].StaticMeshComponent.palette)
assert(feed.scale.X==actors[2].scale.X and not feed.blocks)
t.render(0,false)
assert(not feed.bHidden and actors[2].bHidden and not t.bridge.hidden and t.wire.hidden and t.span.hidden)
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
assert(not t.launch({false,[13]=10,[14]=10,[15]=950},30.01) and t.pinned==pin)
local reverse={pin.id,[7]=1050,[8]=40,[9]=140,[13]=700,[14]=40,[15]=120}
local duration=assert(t.launch(reverse,30.1))
assert(t.flight.previous==pin and t.flight.x==10 and t.flight.toX==1050)
local half=30.1+duration/2
t.advance(half)
t.render(half,false)
assert(feed.bone=="RightHand" and not feed.bHidden and not bulb.bHidden)
assert(not t.bridge.hidden and t.wire.count>0 and t.span.count>0 and #actors==pool)
-- Reconstruct the actual endpoints from the segmented meshes.
local function endpoint(wire,first,expected)
    local a=wire.parts[first and 1 or #wire.parts]
    local half=(a.scale.Z*100-.55)*(first and -.5 or .5)
    local h=-math.sin(math.rad(a.rot.Pitch))*half
    local dx,dy,dz=h*math.cos(math.rad(a.rot.Yaw)),h*math.sin(math.rad(a.rot.Yaw)),half*math.cos(math.rad(a.rot.Pitch))
    assert(math.abs(a.pos.X+dx-expected.X)+math.abs(a.pos.Y+dy-expected.Y)+math.abs(a.pos.Z+dz-expected.Z)<.001,
        string.format("endpoint %.1f %.1f %.1f expected %.1f %.1f %.1f",a.pos.X+dx,a.pos.Y+dy,a.pos.Z+dz,expected.X,expected.Y,expected.Z))
end
endpoint(t.bridge,true,hand)
endpoint(t.bridge,false,feed:K2_GetActorLocation())
endpoint(t.wire,true,feed:K2_GetActorLocation())
endpoint(t.wire,false,bulb.pos)
endpoint(t.span,true,pin)
endpoint(t.span,false,bulb.pos)
env.heldWanted.pin=nextPin
t.advance(30.7)
t.render(30.7,false)
endpoint(t.span,true,pin)
endpoint(t.span,false,nextPin)
env.cache[pin.id]={confirmed=true}
t.advance(30.8)
t.render(30.8,false)
assert(t.span.hidden and not t.wire.hidden and not t.bridge.hidden)
assert(not t.launch(reverse,30.81) and t.pinned==nextPin)
feed.pos={X=-40,Y=-80,Z=70}
t.render(30.9,false)
endpoint(t.bridge,false,feed.pos)
endpoint(t.wire,true,feed.pos)
endpoint(t.wire,false,nextPin)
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
t.render(95,false)
assert(t.wire.hidden and t.span.hidden and bulb.bHidden and not feed.bHidden and not t.bridge.hidden)
t.render(95.1,true)
assert(feed.bHidden and t.bridge.hidden)
t.render(95.2,false)
-- New held position before placement, with a vertical wall-to-roof throw.
pin={id="lead",X=700,Y=40,Z=120}
env.heldWanted.pin=pin
t.advance(96)
assert(t.pinned==pin)
local roof={id="lead",X=700,Y=40,Z=870}
t.aim={at=96.1,p=roof}
t.advance(96.1)
env.heldWanted.pin=roof
t.advance(96.8)
t.advance(96.9)
t.render(96.9,false)
assert(not t.span.hidden and t.span.count>0)
endpoint(t.span,true,pin)
endpoint(t.span,false,roof)
assert(t.launch({"roof",[7]=700,[8]=40,[9]=120,[13]=700,[14]=40,[15]=870},97)==0)
env.cache.roof={confirmed=true}
t.advance(97.1)
t.render(97.1,false)
assert(t.span.hidden and t.pinned==roof and #actors==pool)
endpoint(t.wire,false,roof)
assert(not t.launch({"roof",[7]=700,[8]=40,[9]=120,[13]=700,[14]=40,[15]=870},97.2))
env.heldWanted.pin=nil
t.advance(97.3)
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
-- Check both ends of the native components as well as the mesh fallback.
env.StaticFindObject=identity
env.cable_setter_supported=function() return true end
env.build_held_visual()
assert(t.bridge.native and t.wire.native and t.span.native)
local function checkCable(wire,parent,bone,tip)
    local a=wire.parts[1]
    assert(a.parent==parent and a.bone==bone and a:K2_GetRootComponent().tip==tip.StaticMeshComponent)
end
checkCable(t.bridge,mesh,"LeftHand",t.handBulb)
checkCable(t.wire,t.handBulb.StaticMeshComponent,"None",env.gripBulb)
checkCable(t.span,t.anchor.StaticMeshComponent,"None",env.gripBulb)
env.heldWanted.pin=roof
t.advance(98)
assert(t.launch({false,[13]=-350,[14]=600,[15]=50},98.1))
t.advance(98.3)
t.render(98.3,false)
assert(t.anchor.pos.Z==roof.Z and t.anchor.blocks==false and t.span.count>0)
local leg=t.span.parts[1]:K2_GetRootComponent().points
assert(leg[1].Z==roof.Z and math.abs(leg[9].X-env.gripBulb.pos.X)<.001)
assert(math.abs(leg[5].X-(leg[1].X+leg[9].X)/2)<.001,"world span bowed around the coat")
env.heldWanted.pin=nil
t.land()
t.render(98.4,false)
assert(t.span.hidden and t.wire.hidden and not t.bridge.hidden and not t.handBulb.bHidden)
env.destroy_held_visual()
for _,a in ipairs(actors) do assert(a.dead,"orphaned visual") end
-- The right-hand bulb, moving projectile and both lamp pools use the
-- captured shape, including when switching styles on the same bundle.
for _,style in ipairs({"Icicle","Stars","Love"}) do
    local path="/Game/Meshes/Decorations/Lights/"..style.."."..style
    env.heldWanted.style,env.heldWanted.mesh=style,"bundle"
    env.heldWanted.lamp={mesh=path,slots={}}
    env.build_held_visual()
    assert(t.handBulb.StaticMeshComponent.mesh==path and env.gripBulb.StaticMeshComponent.mesh==path)
    assert(t.span.lamps[1].StaticMeshComponent.mesh==path)
    env.heldWanted.pin=roof
    t.advance(99)
    t.render(99,false)
    assert(t.wire.count>0 and t.wire.lamps[1].StaticMeshComponent.mesh==path)
    env.heldWanted.pin=nil
    t.advance(100)
    t.render(100,false)
    for _,a in ipairs(t.wire.lamps) do assert(a.bHidden) end
    env.destroy_held_visual()
    env.heldWanted.lamp=nil
end
-- Trim uses the same two-hand path, with a wider fabric cable and no bulbs.
for _,style in ipairs({"Garland","Tinsel"}) do
    env.heldWanted.style=style
    env.heldWanted.mesh="bundle"
    env.heldWanted.pin=nil
    env.build_held_visual()
    assert(t.wire.native and t.span.native and t.bridge.native)
    assert(t.wire.parts[1]:K2_GetRootComponent().CableWidth==(style=="Garland" and 13 or 14))
    assert(not t.wire.lamps and not t.span.lamps)
    env.heldWanted.pin=roof
    t.advance(101)
    t.render(101,false)
    assert(not t.wire.hidden and not t.bridge.hidden)
    if style=="Tinsel" then assert(t.wire.parts[1]:K2_GetRootComponent().TileMaterial>1) end
    env.heldWanted.pin=nil
    t.advance(102)
    t.render(102,false)
    assert(t.wire.hidden and t.span.hidden)
    env.destroy_held_visual()
end
-- A tiny equip scale grows uniformly without turning a long box into a cube.
local spawn=world.SpawnActor
function world:SpawnActor(cls)
    local actor=spawn(self,cls)
    function actor:GetActorBounds(_,__,ext) ext.X,ext.Y,ext.Z=5,3,4 end
    return actor
end
env.heldWanted={kind="S",mesh="Gift",attach="ObjectRight",socket="None",style="Present",
    sx=.2,sy=.1,sz=.15}
env.build_held_visual()
assert(math.abs(env.heldVisual.scale.X-.6)<.0001 and math.abs(env.heldVisual.scale.Y-.3)<.0001)
env.destroy_held_visual()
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
