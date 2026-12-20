-- Simulate the guest's pause menu, outstanding callbacks and duplicate host clocks.
local make=dofile("MultiplayerMod/scripts/scenes.lua")
local now,pending,paused,started,playing,audio,host=0,nil,true,0,false,0,false
os.clock=function() return now end
local key,id="TutHome","LS_HomeTutEnd"
local pawn={CanOpenMap=true}
function pawn:K2_GetActorLocation() return {X=-17731,Y=-10421,Z=7383} end
function pawn:GetFullName() return "local pawn" end
function pawn:GetValidStackableWidgetExists() return paused end
local pc={K2_GetPawn=function() return pawn end}
local locks,errors=0,{}
function pc:SetIgnoreMoveInput(v) locks=locks+(v and 1 or -1) end
function pc:GetFullName() return "controller" end
local function player(name,live)
    return {
        Sequence={GetFName=function() return {ToString=function() return id end} end},
        GetFullName=function() return name end,
        IsPlaying=function() return live and playing end,IsPaused=function() return false end,
        GetCurrentTime=function() return {Time={FrameNumber={Value=now*30}},Rate={Denominator=1,Numerator=30}} end,
        GetPlayRate=function() return 1 end,
        Play=function() errors[#errors+1]="direct playback" end
    }
end
local dormant,real=player("old player",false),player("local player",true)
local manager={}
function manager:PlayCinematicSequence(seq,settings)
    assert(seq=="/Game/Sequences/02_HomeTutEnd/LS_HomeTutEnd.LS_HomeTutEnd")
    started=started+1
    self.CurrentSequencePlayer=real
    return real
end
function FindFirstOf(k) if k=="BP_CinematicManager_C" then return manager end end
function FindAllOf(k) if k=="LevelSequencePlayer" then return {dormant,real} end end
local s=make({
    controller=function() return pc end,valid=function(o) return o~=nil and o~=false end,
    asset=function(p) return p end,send=function() end,
    defer=function(f) assert(not pending);pending=f end,
    endingAudio=function(p) assert(p==pawn and playing); audio=audio+1;return true end,
    log=function(message) if message:match(": %%s") then errors[#errors+1]=message end end
})
local function packet(t)
    now=t
    s.receive({"scene",key,id,tostring(t)},host,key,key,t)
    s.tick(now,key,host,pawn,nil,true)
end
local function dispatch()
    local f=assert(pending)
    pending=nil
    f()
end
packet(0)
packet(.3)
assert(started==0 and pending)
dispatch()
assert(started==0 and locks==0)
paused=false
packet(.6)
s.reset()
dispatch()
assert(started==0)
packet(.9)
dispatch()
assert(started==1 and locks==0 and audio==0)
packet(1.2)
assert(not pending and audio==0)
playing=true
packet(1.5)
assert(audio==0)
dispatch()
for i=6,124 do packet(i*.3) end
assert(audio==1 and started==1 and locks==1 and not pending)
pawn.ForceLetPlayerOpenMap=true
packet(37.5)
assert(not pawn.CanOpenMap and not pawn.ForceLetPlayerOpenMap)
playing=false
packet(38.2)
assert(locks==0,"stale host clock kept guest locked")
playing=true
packet(38.6)
assert(locks==1)
s.reset()
assert(locks==0)
assert(pawn.CanOpenMap and pawn.ForceLetPlayerOpenMap)
playing=false
host=true
packet(38)
assert(not pending and started==1 and locks==0)
host=false
s.reset()
packet(39)
now=42
dispatch()
assert(started==1 and locks==0 and #errors==0,errors[1])
print("PASS Chuck guest scene, pause, deferred playback, audio, duplicates, map and disconnect")

