local L=dofile("MultiplayerMod/scripts/strand.lua")
local function noop() end
local hand,tip={class="SkeletalMeshComponent"},{class="StaticMeshComponent"}
local c={class="CableComponent",SetMaterial=noop,SetCollisionEnabled=noop,SetMobility=noop}
local actor={IsValid=function() return true end,K2_GetRootComponent=function() return c end}
function actor:K2_AttachToComponent(parent,socket)
    assert(parent==hand and socket=="LeftHand")
    self.attached=true
end
function actor:SetActorEnableCollision(value) self.collide=value end
function actor:SetActorHiddenInGame(value) self.hidden=value end
function actor:K2_DestroyActor() self.dead=true end
function c:SetAttachEndToComponent(comp,sock)
    assert(comp==tip and sock=="None")
    self.tip=comp
end
local api={valid=function(v) return v~=nil end,class=function(v) return v.class end,
    asset=function() return {} end,cable="CableActor",tip=tip,start=hand,socket="LeftHand",none="None"}
local world={SpawnActor=function(_,cls) assert(cls=="CableActor");return actor end}
local origin={X=420,Y=-1320,Z=8}
local wire=assert(L.make(world,origin,false,api))
assert(wire.native and actor.attached and not actor.collide and c.tip==tip)
assert(c.EndLocation.X==0 and c.EndLocation.Y==0 and c.EndLocation.Z==0)
assert(c.bAttachStart and c.bAttachEnd and not c.bEnableCollision)
L.update(wire,0,origin,{X=420,Y=-1270,Z=8},true)
assert(c.CableLength>50 and c.CableLength<70 and not actor.hidden)
L.update(wire,.1,origin,{X=120,Y=-920,Z=8},true)
assert(c.CableLength>500 and c.CableLength<520)
L.update(wire,.8,origin,{X=420,Y=-1270,Z=8},true)
assert(c.CableLength<70)
assert(c.CableWidth>=3.8)
-- Simulate the game's extended component with a fixed particle count.
local samples,writes=0,0
function c:GetCableParticleLocations(out)
    samples=samples+1
    for i=1,11 do out[i]={} end
end
function c:SetCableParticleLocations(points,reset,pin)
    assert(#points==11 and reset and pin)
    writes=writes+1
    self.points=points
end
wire.drive=true
local endPoint={X=420,Y=-1270,Z=8}
L.update(wire,1.1,origin,endPoint,true,0,false)
local mid=c.points[6]
assert(mid.X>origin.X+20 and mid.Z<origin.Z,"lead crosses the coat")
L.update(wire,1.13,{X=420,Y=-1300,Z=8},{X=420,Y=-1250,Z=8},true,0,false)
assert(c.points[6].Y<mid.Y+20,"lead did not lag the hand")
for i=1,120 do
    L.update(wire,1.13+i/60,origin,{X=420+i*10,Y=-1270,Z=8+i},true,0,true)
    assert(c.points[1].X==420 and c.points[11].X==420+i*10 and c.points[11].Z==8+i)
end
L.update(wire,3.15,origin,endPoint,true,180,false)
assert(c.points[6].X<origin.X-20 and c.points[6].Z==mid.Z,"old cast pulled the hand lead")
assert(samples==1 and writes==123)
for i=1,90 do
    local hand={X=420-i*5,Y=-1320,Z=8}
    L.update(wire,3.15+i/60,hand,{X=920,Y=-1320,Z=108},true,0,true,true)
    assert(c.points[1].X==hand.X and c.points[11].X==920 and c.points[11].Z==108)
end
assert(c.points[6].Z < -60 and c.CableLength>960,"pinned cable did not sag")
function c:SetCableParticleLocations() return false end
L.update(wire,4.68,origin,endPoint,true,0,false)
assert(not wire.drive and not actor.hidden)
local lamp={IsValid=actor.IsValid,SetActorHiddenInGame=actor.SetActorHiddenInGame,
    K2_DestroyActor=actor.K2_DestroyActor,K2_SetActorLocation=function(self,p) self.pos=p end}
wire.lamps,wire.count,wire.spacing={lamp},0,65
function c:GetCableParticleLocations(out)
    out[1],out[3]=origin,{X=620,Y=-1320,Z=8}
    out[2]={get=function() return {X=520,Y=-1330,Z=-25} end}
end
L.update(wire,4.72,origin,{X=620,Y=-1320,Z=8},true,0,true)
assert(lamp.pos.Y==-1330 and lamp.pos.Z==-25 and not lamp.hidden)
-- Stock physics can be a frame behind after a large player movement.
L.update(wire,4.76,{X=920,Y=-1320,Z=8},{X=1120,Y=-1320,Z=8},true,0,true)
assert(lamp.pos.X>920 and lamp.pos.X<1120,"lamp stayed at the previous hand pose")
function c:GetCableParticleLocations(out)
    out[1],out[3]=origin,{X=620,Y=-1320,Z=8}
    out[2]={X=-4000,Y=-1320,Z=8}
end
L.update(wire,4.80,origin,{X=620,Y=-1320,Z=8},true,0,true)
assert(lamp.pos.X>420 and lamp.pos.X<620,"lamp followed a stale middle particle")
L.dispose(wire)
assert(actor.dead and lamp.dead and lamp.hidden)
