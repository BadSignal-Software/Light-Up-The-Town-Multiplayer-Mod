-- Simulate both players pressing E, with independent dialogue state.
local now,keys,busy=1,{},false
os.clock=function() return now end
Key={E=1}
function RegisterKeyBind(k,fn) keys[k]=fn end
function RegisterHook() end
function FName(s) return s end
function FindAllOf() return {} end
local function actor(x)
    local a={x=x,DialogueComponent={}}
    function a:GetAddress() return self end
    function a:K2_GetActorLocation() return {X=self.x,Y=0,Z=0} end
    function a.DialogueComponent:PlayDialogueFromID(id) self[#self+1]=id end
    return a
end
local function side(host)
    local pawn,proxy=actor(0),actor(250)
    local sent={}
    local d=dofile("MultiplayerMod/scripts/dialogue.lua")({
        valid=function(v) return type(v)=="table" end,
        send=function(s) sent[#sent+1]=s end,
        log=function(msg,err) if msg:find("interaction:") or msg:find("playback:") then error(err) end end,
        notify=error,actors=function() return pawn,proxy end,
        defer=function(f) f() end,busy=function() return busy end
    })
    local press=keys[Key.E]
    local function tick(dt)
        now=now+dt
        d.tick(now,"Midtown",host,pawn,proxy,true)
    end
    local function receive(packet)
        local map,n=packet:match("^CAMP2\thello\t(%w+)\t(%d+)$")
        assert(n)
        d.receive({"hello",map,n},"Midtown","Midtown",now)
        tick(.01)
    end
    tick(0)
    return {pawn=pawn,proxy=proxy,sent=sent,receive=receive,
        press=function(dt) tick(dt or 2);press();tick(.13) end}
end
local a,b=side(true),side(false)
a.press()
assert(a.pawn.DialogueComponent[1]=="greeting_bean_hello")
b.receive(a.sent[1])
assert(b.proxy.DialogueComponent[1]==a.pawn.DialogueComponent[1] and #b.sent==0)
b.press(.55)
assert(#b.sent==0)
b.press()
a.receive(b.sent[1])
assert(a.proxy.DialogueComponent[1]=="greeting_bean_hello")
now=now+2
a.receive(b.sent[1])
assert(#a.proxy.DialogueComponent==1,"duplicate replay")
a.pawn.SelectedInteractable=actor(1)
a.press()
a.pawn.SelectedInteractable=nil
busy=true
a.press()
busy=false
a.proxy.x=251
a.press()
assert(#a.sent==1)
a.proxy.x=100
a.press()
assert(a.pawn.DialogueComponent[2]=="greeting_bean_hi1")
b.proxy.x=300
b.receive(a.sent[2])
assert(#b.proxy.DialogueComponent==1,"heard greeting across the map")
