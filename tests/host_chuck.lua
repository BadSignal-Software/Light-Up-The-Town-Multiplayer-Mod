-- Real dialogue and scene modules with simulated player input and UE objects.
local now,keys,hooks,queue,calls,hints=0,{},{},{},0,0
os.clock=function() return now end
Key={E=1,GAMEPAD_FACE_BUTTON_LEFT=2}
function RegisterKeyBind(k,f) keys[k]=f end
function RegisterHook(path,f) hooks[path:match(":(.+)$")]=f end
local function actor(name,x)
    local a={x=x}
    function a:GetAddress() return self end
    function a:K2_GetActorLocation() return {X=self.x,Y=-10619,Z=7410} end
    function a:GetClass() return self end
    function a:GetFName() return {ToString=function() return name end} end
    return a
end
local pawn=actor("BP_HolidayCharacter_C",-17731)
local chuck=actor("Character_Chuck_C",-17836)
local trigger=actor("BP_CharacterInteractionTrigger_C",chuck.x)
trigger.InteractionEnabled,trigger.SphereRadius=true,180
local voice={CharacterInteractionTrigger=trigger}
chuck.DialogueComponent=voice
function voice:GetOwner() return chuck end
function trigger:GetAttachParentActor() return chuck end
function voice:CharacterInteracted(who)
    assert(who==pawn)
    calls=calls+1
    hooks.CharacterInteracted(self,who)
end
local actors={chuck}
function FindAllOf(id)
    if id=="Character_Chuck_C" then return actors end
    if id=="BP_CharacterInteractionTrigger_C" then return {trigger} end
end
local api={valid=function(v) return type(v)=="table" end,send=error,log=function() end,
    notify=function() hints=hints+1 end,actors=function() return pawn end,
    defer=function(f) queue[#queue+1]=f end}
api.canTalkToChuck=dofile("MultiplayerMod/scripts/scenes.lua")(api).canTalkToChuck
local d=dofile("MultiplayerMod/scripts/dialogue.lua")(api)
local host,key=true,"TutHome"
local function tick(dt)
    now=now+dt
    d.tick(now,key,host,pawn,nil,true)
end
local function press(k,before)
    tick(1)
    keys[k or 1]()
    tick(.06)
    assert(#queue==0)
    tick(.1)
    if before then before() end
    while #queue>0 do table.remove(queue,1)() end
end
press()
assert(calls==1 and hints==1)
pawn.SelectedInteractable=trigger
press(2)
assert(calls==2 and hints==1)
press(1,function() voice:CharacterInteracted(pawn) end)
assert(calls==3,"duplicate native interaction")
pawn.SelectedInteractable=actor("Other",chuck.x)
press()
pawn.SelectedInteractable=nil
trigger.InteractionEnabled=false
press()
trigger.InteractionEnabled=true
voice.IsSpeaking=true
press()
voice.IsSpeaking=false
pawn.CanMove=false
press()
pawn.CanMove=true
pawn["Cinematic Mode"]=true
press()
pawn["Cinematic Mode"]=false
pawn.GetValidStackableWidgetExists=function() return true end
press()
pawn.GetValidStackableWidgetExists=nil
pawn.x=0
press()
pawn.x=-17731
press(1,d.reset)
host=false
press()
pawn.SelectedInteractable=trigger
press()
host=true
key="Market"
press()
assert(calls==3,"unsafe or guest interaction")
key="TutHome"
press()
assert(calls==4,"host interaction lost after travel")
local sage=actor("Character_Sage_C",chuck.x)
sage.DialogueComponent=voice
function voice:GetOwner() return sage end
function trigger:GetAttachParentActor() return sage end
key="Sagebrush"
press()
assert(calls==5,"host missed the ordinary NPC interaction")
host=false
press()
assert(calls==6,"guest missed the ordinary NPC interaction")
press(1,function() voice:CharacterInteracted(pawn) end)
assert(calls==7,"native NPC dialogue replayed")
print("PASS host-only Chuck fallback, native deduplication, range, UI, travel and cancellation")
