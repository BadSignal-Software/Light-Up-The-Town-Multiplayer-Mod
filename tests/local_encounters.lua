-- Guest camera, independent Nora dialogue and host-owned coin transforms.
local scripts="MultiplayerMod/scripts/"
local now,keys,hooks,wire=0,{},{},{}
os.clock=function() return now end
Key={E=1}
function RegisterKeyBind(key,fn) keys[key]=fn end
function RegisterHook(path,fn) hooks[path:match(":(%w+)$")]=fn end
local function object(name)
    local a={name=name}
    function a:GetAddress() return self end
    function a:GetFullName() return self.name end
    function a:GetClass() return self end
    function a:GetFName() return self end
    function a:ToString() return self.name end
    function a:K2_GetActorLocation() return {X=100,Y=100,Z=10} end
    return a
end
local bean,nora,trigger=object("BP_HolidayCharacter_C"),object("Character_Nora_C"),object("BP_CharacterInteractionTrigger_C")
local calls,idle=0,0
local voice={CharacterInteractionTrigger=trigger}
nora.DialogueComponent=voice
function voice:GetOwner() return nora end
function trigger:GetAttachParentActor() return nil end
trigger.InteractionEnabled=true
function voice:CharacterInteracted(player)
    assert(player==bean)
    calls=calls+1
    hooks.CharacterInteracted(self,player)
end
function bean:RestartInactiveTimer() idle=idle+1 end
local prompt=object("tip")
prompt.opacity=0.72
function prompt:SetRenderOpacity(x) self.opacity=x end
function prompt:GetRenderOpacity() return self.opacity end
local dict={UI_PlayerHUD_C={UI_TutorialPromptBOX=prompt},Character_Nora_C=nora}
function FindFirstOf(name) return dict[name] end
function FindAllOf(name)
    if name=="BP_CharacterInteractionTrigger_C" then return {trigger} end
    return {}
end
local api={valid=function(a) return type(a)=="table" and not a.dead end,
    log=function() end,send=function(s) wire[#wire+1]=s end}
local scenes=dofile(scripts.."scenes.lua")(api)
scenes.presentation(0,false,true,bean)
assert(idle==0 and prompt.opacity==0.72)
scenes.presentation(1,true,true,bean)
scenes.presentation(1.5,true,true,bean)
assert(idle==1 and prompt.opacity==0)
scenes.presentation(1.8,true,false,bean)
assert(prompt.opacity==0.72)
bean["Cinematic Mode"]=true
scenes.presentation(3,true,false,bean)
assert(prompt.opacity==0 and idle==2)
scenes.reset()
assert(prompt.opacity==0.72)
bean["Cinematic Mode"]=false
local dialogue=dofile(scripts.."dialogue.lua")(api)
local key="Suburb01"
local warmed={}
api.asset=function(path) warmed[path]=true end
dialogue.tick(0,key,false,bean,nil,true)
keys[Key.E]()
now=.25
dialogue.tick(now,key,false,bean,nil,true)
assert(calls==1)
hooks.PlayDialogueFromID(voice,object("nora_interact_heybean"))
voice.IsSpeaking=true
assert(#wire==0 and dialogue.private(now,key,bean,false))
assert(warmed["/Game/WwiseAudio/Events/Default_Work_Unit/Play_nora_interact_heybean.Play_nora_interact_heybean"])
voice.IsSpeaking=false
assert(scenes.tick(now,key,false,bean,nil,true,true))
assert(#wire==1 and wire[1]=="CAMP2\tpresence\tSuburb01\taway")
local remote=dofile(scripts.."scenes.lua")(api)
remote.receive({"presence",key,"away"},true,key,key,now)
assert(remote.tick(now,key,true,bean,nil,true,false))
assert(not remote.tick(2,key,true,bean,nil,true,false))
assert(not dialogue.private(2,key,bean,true))
assert(not scenes.tick(2,key,false,bean,nil,true,false))
assert(wire[2]=="CAMP2\tpresence\tSuburb01\tback")
now=3
hooks.CharacterInteracted(voice,bean)
hooks.PlayDialogueFromID(voice,object("nora_interact_otis"))
assert(wire[3]:match("CAMP2\tvoice\tSuburb01"))
now=5
hooks.PlayDialogueFromID(voice,object("nora_interact_iwouldlovethat"))
bean.CanMove=false
bean.DialogueComponent={}
function bean:GetValidStackableWidgetExists() return self.menu end
function bean:SetMovementEnabled(v) self.CanMove=v end
voice.InConversation=true
dialogue.private(15,key,bean,false)
assert(not bean.CanMove)
voice.InConversation=false
bean.menu=true
dialogue.private(16,key,bean,false)
assert(not bean.CanMove)
bean.menu=false
dialogue.private(17,key,bean,false)
assert(bean.CanMove)
bean.CanMove=false
dialogue.private(18,key,bean,false)
assert(not bean.CanMove,"recovery ran twice")

local picked,spawned,actors={},0,{}
local localGuest=true
api.guest=function() return localGuest end
api.guid=function(v) return v end
api.collected=function(id) return picked[id] end
api.asset=function(path) assert(path=="/Game/Blueprints/Props/Coins/Coins1.Coins1");return {} end
local world,cls={},{}
api.world=function() return world end
function StaticFindObject(path) assert(path=="/Script/Engine.StaticMeshActor");return cls end
function world:SpawnActor(c,p,r)
    assert(c==cls)
    local comp={}
    local a={StaticMeshComponent=comp,p=p}
    function a:SetActorEnableCollision(v) self.blocks=v end
    function comp:SetCollisionEnabled(v) assert(v==0) end
    function comp:SetMobility(v) assert(v==2) end
    function comp:SetStaticMesh(v) assert(v) end
    function a:SetActorScale3D(s) self.scale=s.X end
    function a:K2_SetActorLocationAndRotation(pos) self.p=pos end
    function a:K2_DestroyActor() self.dead=true end
    spawned=spawned+1
    actors[spawned]=a
    return a
end
local part={RelativeScale3D={X=0.6},x=99}
function part:K2_GetComponentLocation() return {X=self.x,Y=-54,Z=834} end
function part:K2_GetComponentRotation() return {Pitch=-10,Yaw=30,Roll=75} end
local coin={UsePhysics=true,CoinGUID="1:2:3:4",StaticMesh=part}
function FindAllOf(name)
    assert(name=="BP_Coin_C")
    return {coin,{UsePhysics=false}}
end
local make=dofile(scripts.."rewards.lua")
local h,g=make(api),make(api)
local burst=object("BP_CoinExplosion_C World:PersistentLevel.BP_CoinExplosion_C_5")
burst["Number Of Coins"]=15
localGuest=false
h.explosion(burst)
assert(burst["Number Of Coins"]==15)
localGuest=true
g.explosion(burst)
assert(burst["Number Of Coins"]==0)
local function sample(t)
    h.tick(t,key,true,true)
    local data=assert(wire[#wire]:match("^CAMP2\tburst\tSuburb01\t(.*)$"))
    return {"burst",key,data}
end
local msg=sample(1)
g.receive(msg,true,key,key,1)
g.receive(msg,false,key,"Other",1)
g.receive({"burst",key,"1:2:3:4,1,2,3,0,0,0,999"},false,key,key,1)
g.tick(1,key,false,false)
assert(spawned==0)
g.receive(msg,false,key,key,1)
g.tick(1,key,false,false)
assert(spawned==1 and actors[1].blocks==false and actors[1].scale==0.6)
-- The real full-cheer log had nil Pitch (format argument 6). A settling
-- pickup stays visible after physics switches off, even beside a stale actor.
function part:K2_GetComponentRotation() return {Yaw=30} end
coin.UsePhysics=false
function FindAllOf()
    return {{UsePhysics=true,CoinGUID="9:9:9:9",StaticMesh={}},coin}
end
part.x=212
local settled=sample(1.1)
assert(settled[3]:find(",0.0,30.0,0.0,0.600",1,true))
g.receive(settled,false,key,key,1.1)
coin.UsePhysics=true
g.tick(1.1,key,false,false)
assert(actors[1].p.X==212 and spawned==1)
picked[coin.CoinGUID]=true
g.tick(1.2,key,false,false)
assert(actors[1].dead and sample(1.3)[3]=="-")
picked={}
g.receive(sample(1.5),false,key,key,1.5)
g.tick(1.5,key,false,false)
g.tick(4.1,key,false,false)
assert(actors[2].dead)
g.receive(sample(5),false,key,key,5)
g.tick(5,key,false,false)
g.reset()
assert(actors[3].dead)
