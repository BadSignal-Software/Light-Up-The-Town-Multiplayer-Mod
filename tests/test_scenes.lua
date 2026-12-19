local make=dofile("MultiplayerMod/scripts/scenes.lua")
local sent,exits,rate,frame={},0,1,120
local level={}
local answers=0
function level:Interactable_DoneInBarn()
    exits=exits+1
    self.DoneDecoratingWidget={}
end
function level:PromptAnswered(yes) assert(yes);answers=answers+1 end
local ready=true
function FindFirstOf(name)
    if name=="Tutorial_Home_C" and ready then return level end
end
function StaticFindObject() return "interact" end
local pl={Sequence={GetFName=function() return {ToString=function() return "LS_TestScene" end} end}}
function pl:IsPlaying() return true end
function pl:GetFullName() return "test" end
function pl:GetPlayRate() return rate end
function pl:SetPlayRate(v) rate=v end
function pl:GetCurrentTime() return {Time={FrameNumber={Value=frame}},Rate={Numerator=30,Denominator=1}} end
function FindAllOf(name) if name=="LevelSequencePlayer" then return {pl} end end
local s=make({send=function(v) sent[v]=true end,log=print,valid=function(x) return x~=nil end})
local function pawn(x,y,z) return {K2_GetActorLocation=function() return {X=x,Y=y,Z=z} end} end
local barn=pawn(-20873.9,-10669.3,7297.3)
local out=pawn(-20264,-10124,7299)
local target={x=-20264,y=-10124,z=7299,t=1}
local k="TutHome"
assert(s.tick(0,k,true,out,nil,true))
assert(not sent["CAMP2\tbarn\tTutHome\toutside"])
s.reset()
local msg={"barn",k,"outside"}
s.receive(msg,true,k,k,1)
assert(s.tick(1,k,true,barn,target,true) and exits==0)
s.receive(msg,false,k,k,1)
assert(s.tick(1,k,false,barn,target,true) and exits==0)
-- Only an accepted prompt or departure camera authorizes the transition.
s.receive({"barn",k,"confirmed"},false,k,k,1)
assert(s.tick(1,k,false,barn,target,true) and exits==1)
assert(answers==0)
assert(s.tick(1.3,k,false,barn,target,true) and exits==1 and answers==1)
assert(s.tick(1.45,k,false,out,target,true))
target.x=target.x+110
assert(not s.tick(1.5,k,false,out,target,true) and exits==1)
s.receive({"scene",k,"LS_TestScene","1"},false,k,k,2)
s.tick(2,k,false,out,target,true)
assert(rate==1)
s.receive({"scene","Market","LS_TestScene","1"},false,"Market","Market",2.3)
s.tick(2.3,"Market",false,out,target,true)
assert(rate==0.5)
s.tick(3.5,"Market",false,out,target,true)
assert(rate==1)
s.reset()
target.t=4
assert(s.tick(4,k,false,barn,target,true) and exits==1)
assert(not s.tick(5,"Suburb01",false,barn,target,true))
s.reset()
target.x,target.y,target.z,target.t=-20873.9,-10669.3,7297.3,6
s.receive({"barn",k,"leaving"},false,k,k,6)
assert(s.tick(6,k,false,barn,target,true) and exits==2)
target.t=9
assert(s.tick(9,k,false,barn,target,true) and exits==2)
print("scene checks passed")

local plays,locks=0,0
local pc={GetFullName=function() return "local" end,K2_GetPawn=function() return nil end,
    SetIgnoreMoveInput=function(_,v) locks=locks+(v and 1 or -1) end}
pl.Sequence.GetFName=function() return {ToString=function() return "LS_EmileMeet" end} end
function pl:IsPlaying() return plays>0 end
function pl:IsPaused() return false end
function pl:Play() plays=plays+1 end
s=make({controller=function() return pc end,send=function() end,log=print,valid=function(x) return x~=nil end})
s.receive({"scene","Market","LS_EmileMeet","1"},false,"Market","Market",10)
s.tick(10,"Market",false,out,target,true)
s.tick(10.4,"Market",false,out,target,true)
assert(plays==1 and locks==1)
s.tick(12,"Market",false,out,target,true)
assert(locks==0)

-- Model the failed session: a guest with no selected NPC
-- receives repeated departure packets while their pawn stays at the mark.
local current="LS_01b_BarnScene"
pl.Sequence.GetFName=function() return {ToString=function() return current end} end
function pl:IsPlaying() return true end
s.reset()
local function update(t)
    target.t=t
    s.receive({"barn",k,"leaving"},false,k,k,t)
    s.tick(t,k,false,barn,target,true)
end
update(20)
assert(exits==2)
ready=false
current="LS_Unrelated"
update(21)
assert(exits==2)
ready=true
for i=1,131 do update(21+i*0.25) end
assert(exits==3)
s.reset()
current="LS_01_CamMoveFromBarn"
update(60)
update(61)
assert(exits==3)
s.reset()
current="LS_Unrelated"
target.t=62
s.receive({"barn",k,"leaving"},false,k,k,62)
s.reset() -- travel cancels outstanding requests
s.tick(64,k,false,barn,target,true)
assert(exits==3)

-- Host camera alone authorizes departure, even before a new position.
local presses=0
local input={InjectInputVectorForAction=function() presses=presses+1 end}
function FindFirstOf(name)
    if name=="EnhancedInputLocalPlayerSubsystem" then return input end
    if name=="Tutorial_Home_C" then return level end
end
s=make({controller=function() return pc end,world=function()
    level.GetFullName=function() return "Tutorial_Home_C map" end
    return {PersistentLevel={LevelScriptActor=level}}
end,send=function() end,log=print,valid=function(x) return x~=nil end})
local function camera(t)
    s.receive({"scene",k,"LS_01_CamMoveFromBarn","0.2"},false,k,k,t)
    s.tick(t,k,false,barn,nil,true)
end
camera(65)
assert(exits==4 and presses==0)
camera(66.6)
camera(68.6)
assert(exits==4 and presses==0)
s.reset()
camera(70)
current="LS_01_CamMoveFromBarn"
camera(70.4)
camera(72)
assert(exits==5 and presses==0)

local door=pawn(10,20,30)
function door:GetFullName() return "garage" end
local function node(child)
    return {GetOwner=function() return door end,AttachChildren={ForEach=function(_,fn)
        if child then fn(1,{get=function() return child end}) end
    end}}
end
local mesh=node()
door.RootComponent=node(node(mesh))
mesh.AttachParent=door.RootComponent
mesh.Mobility=2
mesh.GetFName=function() return {ToString=function() return "StaticMesh" end} end
mesh.RelativeLocation={X=0,Y=0,Z=0}
mesh.RelativeRotation={Pitch=0,Yaw=0,Roll=0}
local height
function mesh:K2_SetRelativeLocationAndRotation(p) height=p.Z;self.RelativeLocation=p end
local prompt=pawn(10,20,30)
function prompt:GetClass() return {GetFName=function() return {ToString=function() return "BP_InteractionTrigger_C" end} end} end
function prompt:GetFullName() return "door.prompt" end
prompt.InteractionEnabled=true
function prompt:ToggleInteractionEnabled(enabled) self.InteractionEnabled=enabled end
function prompt:TogglePromptVisible(visible) self.visible=visible end
function FindAllOf(name)
    if name=="BP_AnimObject_GarageDoor_C" then return {door} end
    if name=="BP_InteractionTrigger_C" then return {prompt} end
end
s=make({controller=function() return pc end,send=function() end,log=print,valid=function(x) return x~=nil end})
s.receive({"garage",k,"10_20_StaticMesh","0","0","150","0","0","0"},false,k,k,30)
s.tick(30,k,false,out,target,true)
assert(height==150)

local function client()
    local packets={}
    return make({controller=function() return pc end,send=function(v) if v:match("^CAMP2\tgarage\t") then packets[#packets+1]=v end end,
        log=print,valid=function(x) return x~=nil end}),packets
end
local guest,requests=client()
local host,snapshots=client()
local function deliver(to,packet,isHost,t)
    local f={}
    for part in packet:gmatch("[^\t]+") do f[#f+1]=part end
    assert(table.remove(f,1)=="CAMP2")
    to.receive(f,isHost,k,k,t)
end
mesh.RelativeLocation.Z=0
host.tick(31,k,true,out,target,true)
deliver(guest,snapshots[1],false,31)
guest.tick(31,k,false,out,target,true)
mesh.RelativeLocation.Z=274.3
deliver(guest,snapshots[1],false,31.3)
guest.tick(31.3,k,false,out,target,true)
assert(#requests==1 and mesh.RelativeLocation.Z==274.3)
mesh.RelativeLocation.Z=0
deliver(host,requests[1],true,31.4)
host.tick(31.4,k,true,out,target,true)
assert(mesh.RelativeLocation.Z==274.3 and #snapshots==2)
deliver(guest,snapshots[2],false,31.7)
guest.tick(31.7,k,false,out,target,true)
assert(#requests==1)
mesh.RelativeLocation.Z=0
host.tick(32,k,true,out,target,true)
mesh.RelativeLocation.Z=274.3
deliver(guest,snapshots[3],false,32)
guest.tick(32,k,false,out,target,true)
assert(mesh.RelativeLocation.Z==0 and #requests==1)
print("garage round trip passed")

-- The prompt lives on a separate trigger beside the moving garage mesh.
mesh.RelativeLocation.Z=274.3
host.tick(33,k,true,out,target,true)
assert(not prompt.InteractionEnabled and prompt.visible==false)
mesh.RelativeLocation.Z=0
host.tick(34,k,true,out,target,true)
assert(prompt.InteractionEnabled)
