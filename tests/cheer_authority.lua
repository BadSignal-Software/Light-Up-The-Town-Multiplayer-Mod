-- Start at 98%, simulate a guest prediction during a save restore, finish
-- on the host, then verify a late join backfills a tick without a new reward.
local campaign=dofile("MultiplayerMod/scripts/campaign.lua")
local current
local function list(t)
    function t:ForEach(f) for i,v in ipairs(self) do f(i,{get=function() return v end}) end end
    return t
end
local function side(host)
    local a={host=host,wire={},payout=0,flash=0}
    local store={UnlockedLocations=list({"A"}),CompletedFlags=list({"Quest","Has_CheerMeter"})}
    a.save=setmetatable({},{__index=store,__newindex=function(_,k,v) store[k]=list(v) end})
    local ui={CurrentCheerFraction=.98,IsVisible=function() return true end,GetRenderOpacity=function() return 1 end}
    function ui:GetClass()
        return {ForEachFunction=function(_,fn)
            fn({GetFName=function() return {ToString=function() return "CheckCheerEvent" end} end,ForEachProperty=function() end})
        end}
    end
    function ui:CheckCheerEvent() a.payout=a.payout+1 end
    a.ui=ui
    local c=campaign({valid=function(o) return o~=nil end,notify=function() a.flash=a.flash+1 end,
        rewardSeen=function() return a.payout>0 end,send=function(line) a.wire[#a.wire+1]=line end})
    function a.tick(t)
        current=a
        c.tick(t,"A","A",true,host,true)
    end
    function a.deliver(b)
        for _,s in ipairs(a.wire) do
            local f={}
            for x in s:sub(7):gmatch("[^\t]+") do f[#f+1]=x end
            b.c.receive(f,b.host,"A","A")
        end
        a.wire={}
    end
    a.c=c
    return a
end
function FindFirstOf(kind)
    if kind=="GameInstance_LUTT_C" then return {CurrentUserSave=current.save} end
    if kind=="UI_PlayerHUD_C" then return {UI_CheerMeter_v2=current.ui} end
end
local a,b=side(true),side(false)
a.tick(1);a.deliver(b);b.tick(1)
b.ui.CurrentCheerFraction=1
b.save.UnlockedLocations[2]="B"
b.save.CompletedFlags[3]="Completed_A"
b.tick(2.1)
assert(b.ui.CurrentCheerFraction==.98 and #b.save.UnlockedLocations==1)
assert(#b.save.CompletedFlags==2 and b.save.CompletedFlags[2]=="Has_CheerMeter" and b.flash==0)
a.c.receive({"unlock","B"},true,"A","A")
a.c.receive({"complete","A"},true,"A","A")
a.tick(6);a.tick(10)
assert(#a.save.CompletedFlags==2 and #a.save.UnlockedLocations==1)
a.ui.CurrentCheerFraction=1
a.tick(11);a.deliver(b);b.tick(11)
assert(a.flash==1 and b.flash==1 and a.payout==0)
a.c.peerTravel(true)
a.save.UnlockedLocations[2]="B"
for i=12,18 do a.tick(i);a.deliver(b);b.tick(i);b.deliver(a) end
assert(a.payout==1 and b.payout==0 and #b.save.UnlockedLocations==2)
assert(b.save.CompletedFlags[3]=="Completed_A" and #a.save.CompletedFlags==3)
local late=side(true)
late.ui.CurrentCheerFraction=1
late.tick(1);late.tick(4)
assert(late.payout==0 and late.flash==0 and late.save.CompletedFlags[3]=="Completed_A")
print("Host meter fencing, predicted guest unlock, persistence and one reward passed")
