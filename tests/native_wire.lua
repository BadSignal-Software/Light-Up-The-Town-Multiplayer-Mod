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
L.dispose(wire)
assert(actor.dead)
