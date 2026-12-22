-- A fresh threshold crossing should alert both players. Only the host can
-- ask the HUD about a missing reward, once, after native gameplay settles.
local campaign=dofile("MultiplayerMod/scripts/campaign.lua")
local key="Midtown"
local function array(...)
    local values={...}
    function values:ForEach(cb)
        for i,v in ipairs(self) do cb(i,{get=function() return v end}) end
    end
    return values
end
local function trial(prior,burst,complete,parameter)
    local count,notices,guestAlerts,wire=0,0,0,{}
    local save={UnlockedLocations=array(key),CompletedFlags=array()}
    local ui={CurrentCheerFraction=prior,IsVisible=function() return true end,
        GetRenderOpacity=function() return 1 end}
    function ui:GetClass()
        return {ForEachFunction=function(_,cb)
            cb({GetFName=function() return {ToString=function() return "CheckCheerEvent" end} end,
                ForEachProperty=function(_,prop) if parameter then prop({}) end end})
        end}
    end
    function ui:CheckCheerEvent() count=count+1 end
    function FindFirstOf(cls)
        if cls=="GameInstance_LUTT_C" then return {CurrentUserSave=save} end
        if cls=="UI_PlayerHUD_C" then return {UI_CheerMeter_v2=ui} end
    end
    local host=campaign({valid=function(x) return x~=nil end,send=function(s) wire[#wire+1]=s end,
        notify=function() notices=notices+1 end,rewardSeen=function() return burst end})
    local guest=campaign({valid=function(x) return x~=nil end,send=function() end,
        notify=function() guestAlerts=guestAlerts+1 end,rewardSeen=function() error("guest reward") end})
    host.receive({"meterstatus",key,"waiting"},true,key,key)
    local function tick(t)
        host.tick(t,key,key,false,true,true)
        for _,row in ipairs(wire) do
            local f={}
            for field in row:sub(7):gmatch("[^\t]+") do f[#f+1]=field end
            guest.receive(f,false,key,key)
            guest.receive(f,false,key,key)
        end
        wire={}
        guest.tick(t,key,key,false,false,true)
    end
    tick(1)
    ui.CurrentCheerFraction=1
    tick(2);tick(2.5)
    assert(count==0)
    if complete then save.CompletedFlags=array("Completed_"..key) end
    tick(4);tick(6)
    local events=prior<1 and 1 or 0
    assert(notices==events and guestAlerts==events)
    assert(count==((burst or complete or parameter) and 0 or events))
end
trial(.99,false,false,false)
trial(.99,true,false,false)
trial(.99,false,true,false)
trial(.99,false,false,true)
trial(1,false,false,false)
print("Full cheer threshold, native explosion, completion, rejoin and guest guards passed")
