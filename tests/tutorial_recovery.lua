-- Run from the repository root with Lua 5.3+. No game files or logs needed.
local scenes=dofile("MultiplayerMod/scripts/scenes.lua")
local key="TutHome"
local manager,level,player,pawn,packets,logs
local opens,answers,cameras,walks,unlocks
local pos={X=-20873.9,Y=-10669.3,Z=7297.3}
local target={x=-20264,y=-10124,z=7299}
local function reset()
    opens,answers,cameras,walks,unlocks=0,0,0,0,0
    manager,level,player,pawn,packets,logs={},{},{},{CanMove=false},{},{}
    function pawn:K2_GetActorLocation() return pos end
    function pawn:SetMovementEnabled(value) unlocks=unlocks+1;self.CanMove=value end
    function level:Interactable_DoneInBarn()
        opens=opens+1
        self.DoneDecoratingWidget={GetFullName=function() return "done" end}
    end
    function level:PromptAnswered(value) assert(value);answers=answers+1 end
    function level:SendMessage(s)
        assert(s=="OutOfBarnCamMoveDone")
        walks=walks+1
    end
    player.Sequence={GetFName=function() return {ToString=function() return player.id end} end}
    player.rate,player.time=1,0
    function player:GetFullName() return "player" end
    function player:IsPlaying() return self.id~=nil and not self.paused end
    function player:IsPaused() return self.paused==true end
    function player:GetPlayRate() return self.rate end
    function player:SetPlayRate(rate) self.rate=rate end
    function player:GetCurrentTime()
        return {Time={FrameNumber={Value=math.floor(self.time*30)},SubFrame=(self.time*30)%1},
            Rate={Numerator=30,Denominator=1}}
    end
    function manager:PlayCinematicSequence(asset,settings,skip,create)
        assert(asset=="/Game/Sequences/01_BarnTutorial/LS_01_CamMoveFromBarn.LS_01_CamMoveFromBarn")
        assert(not skip and not create)
        cameras=cameras+1
        player.id="LS_01_CamMoveFromBarn"
        return player
    end
    manager.CurrentSequencePlayer=player
    return scenes({
        send=function(v) packets[v]=(packets[v] or 0)+1 end,
        log=function(...) logs[#logs+1]=string.format(...) end,
        valid=function(x) return x~=nil and x~=false end,
        asset=function(path) return path end
    })
end
function FindFirstOf(name)
    if name=="BP_UI_Manager_C" then return {UI_Base={UI_StackBase_Menu=pawn}} end
    if name=="BP_CinematicManager_C" then return manager end
    if name=="Tutorial_Home_C" then return level end
end
function FindAllOf(name)
    if name=="LevelSequencePlayer" then return {player} end
    return {}
end

local s=reset()
local function update(now,stage)
    if stage then s.receive({"barn",key,stage},false,key,key,now) end
    s.tick(now,key,false,pawn,target,true)
    for _,line in ipairs(logs) do assert(not line:match("^barn departure:") and not line:match("^scene clock:"),line) end
end
-- Host left normally. Guest received 115 departure packets but never
-- entered the camera or moved from the locked barn mark.
update(0,"confirmed")
update(0.2,"confirmed")
for i=1,115 do
    local t=i*0.25+1
    if t>=17 then player.id=nil end
    update(t,i<40 and "leaving" or "walk")
    if t<17 then assert(not pawn.CanMove and walks==0) end
end
assert(opens==1 and answers==1 and cameras==1)
assert(walks==1 and unlocks==1 and pawn.CanMove)
assert(packets["CAMP2\tbarn\tTutHome\twalking"]==1)

-- Normal camera and movement are never replayed, including a slow guest.
s=reset()
update(0,"confirmed");update(0.25,"leaving")
player.id="LS_01_CamMoveFromBarn"
update(0.6);update(4,"walk");update(12,"walk")
assert(cameras==0 and walks==0 and not pawn.CanMove)
pawn.CanMove=true
player.id=nil
update(14,"walk");update(30,"walk")
assert(cameras==0 and walks==0 and unlocks==0 and answers==1)

-- Neither an unrelated widget, an unconfirmed prompt, nor a guest
-- reporting that it can walk should unlock the host.
s=reset()
s.receive({"barn",key,"walk"},true,key,key,0)
s.tick(0,key,true,pawn,target,true)
update(0.5,"outside")
assert(opens==0 and not pawn.CanMove)
pawn.ActiveStackableWidget={GetFullName=function() return "pause" end}
update(1,"walk");update(24,"walk")
assert(opens==0 and unlocks==0)
s.reset()
pawn.ActiveStackableWidget=nil
update(26)
assert(opens==0)
-- A surviving Done dialog must release its own UI stack entry, even if
-- the native callback did not remove it. Leave other menus untouched.
s=reset()
update(0,"confirmed")
pawn.ActiveStackableWidget=level.DoneDecoratingWidget
function level.DoneDecoratingWidget:RemoveSelfWidgetFromStack() pawn.ActiveStackableWidget=nil end
update(0.2,"leaving");update(1.5)
assert(answers==1 and pawn.ActiveStackableWidget==nil)
-- If the camera asset never becomes available the game's normal Walk
-- transition can still recover movement without forcing any other input.
s=reset()
manager=nil
function level:SendMessage(msg) assert(msg=="OutOfBarnCamMoveDone");walks=walks+1;pawn.CanMove=true end
update(0,"leaving");update(0.2);update(4);update(7);update(15,"walk");update(16)
assert(walks==1 and pawn.CanMove and unlocks==0)

-- Verify handoff based on actual host camera and regained movement.
s=reset()
player.id="LS_01_CamMoveFromBarn"
s.tick(0,key,true,pawn,nil,true)
s.tick(0.3,key,true,pawn,nil,true)
assert(packets["CAMP2\tbarn\tTutHome\tleaving"] and not packets["CAMP2\tbarn\tTutHome\twalk"])
pawn.CanMove=true
s.tick(10,key,true,pawn,nil,true)
assert(packets["CAMP2\tbarn\tTutHome\twalk"]==1)
s.receive({"barn",key,"walking"},true,key,key,11)
s.tick(13,key,true,pawn,nil,true)
assert(packets["CAMP2\tbarn\tTutHome\twalk"]==1)
print("PASS missed marker and Walk cue, native recovery, host-only approval, slow guest, travel and acknowledgement")

for _,id in ipairs({"LS_01a_ArrivingHome","LS_01b_BarnScene"}) do
    s=reset()
    player.id=id
    for i=0,12 do
        player.time=i*0.25
        s.receive({"scene",key,id,"0"},false,key,key,i*0.25)
        assert(s.opening(i*0.25,true) and player.rate==1)
    end
    -- A render hitch loses 180 ms while the audio keeps advancing.
    player.time=3.07;s.opening(3.25,true)
    assert(player.rate==1)
    player.time=3.32;s.opening(3.5,true)
    assert(player.rate>1 and player.rate<=1.04)
    for i=1,24 do
        player.time=player.time+player.rate*0.25
        s.opening(3.5+i*0.25,true)
    end
    assert(player.rate==1 and math.abs(player.time-9.5)<0.04)
    player.time=player.time+0.4;s.opening(9.75,true)
    player.time=player.time+0.25;s.opening(10,true)
    assert(player.rate>=0.96 and player.rate<1)
    player.paused=true
    assert(not s.opening(10.25,true) and player.rate==1)
    player.paused=false
    player.time=17;s.opening(13,true)
    player.time=26;s.opening(13.25,true)
    assert(player.rate==1)
    player.rate=1.25;s.opening(13.5,true);s.opening(13.6,false)
    assert(player.rate==1.25)
    assert(not next(packets))
end
print("PASS both opening sequences, local drift, lagging peer, hitch, pause, skip and external rate")
