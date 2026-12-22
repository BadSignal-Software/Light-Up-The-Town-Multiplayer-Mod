-- Two independent game-thread controls, saves, positions, hotkeys and wire queues.
package.path="MultiplayerMod/scripts/?.lua;"..package.path
local sandbox=require("sandbox")
local callbacks={}
Key={}
ModifierKey={CONTROL=1,SHIFT=2}
function RegisterKeyBind(key,mods,fn)
    local id=key..":"..(fn and #mods or 0)
    callbacks[id]=fn or mods
end
local files={}
io.open=function(name,mode)
    if mode=="r" then
        if not files[name] then return end
        local nextLine=files[name]:gmatch("[^\n]+")
        return {read=function() return nextLine() end,close=function() end}
    end
    assert(mode=="w")
    files[name]=""
    return {write=function(_,... ) files[name]=files[name]..table.concat({...}) end,close=function() end}
end
local function arr(items)
    items=items or {}
    function items:ForEach(f) for i,v in ipairs(self) do f(i,{get=function() return v end}) end end
    return items
end
local function objects(name,fields)
    local t=fields or {}
    function t:GetAddress() return self end
    function t:GetFullName() return "Thing "..name end
    function t:IsValid() return true end
    return t
end
local client
function StaticFindObject(path) return client.objects[path] end
function FindFirstOf(c)
    if c=="GameInstance_LUTT_C" then return {CurrentUserSave=client.save} end
    if c=="BP_DecorationManager_C" then return client.objects.manager end
end
function FindAllOf(c)
    if c=="DirectionalLightComponent" then return {client.sun} end
    if c=="BP_Coin_C" then return {client.coin} end
    if c=="UI_MapLocation_C" then return client.buttons end
    return {}
end
local function side(role)
    local a={world="Midtown",out={},msgs={},fills=0}
    local pawn=objects("pawn",{CharacterMovement=objects("movement",{MaxWalkSpeed=420})})
    a.pawn=pawn
    function pawn:K2_GetActorLocation() return {X=30,Y=10,Z=50} end
    function pawn:K2_SetActorLocation(p) self.moved=p;return true end
    local manager=objects("manager",{MaxLights=450})
    function manager:GetClass()
        return {ForEachProperty=function(_,fn) fn({GetFName=function() return {ToString=function() return "MaxLights" end} end}) end}
    end
    local sun=objects("/Map:PersistentLevel.Sun",{Intensity=100,Mobility=2})
    function sun:GetLightColor() return {R=1,G=1,B=1} end
    function sun:SetLightColor(c) self.c=c end
    function sun:SetIntensity(n) self.Intensity=n end
    a.sun=sun
    a.objects={movement=pawn.CharacterMovement,manager=manager,["/Map:PersistentLevel.Sun"]=sun}
    a.coin={K2_GetActorLocation=function() return {X=512,Y=1,Z=0} end}
    local cam={GetCameraLocation=function() return {X=0,Y=0,Z=0} end,
        GetCameraRotation=function() return {Pitch=0,Yaw=0} end}
    local path=require("cheat_catalog")[1]
    a.item=objects(path,{Price=25})
    function a.item:GetClass()
        return {ForEachProperty=function(_,fn) fn({GetFName=function() return {ToString=function() return "Price" end} end}) end}
    end
    a.objects[path]=a.item
    local data={Coins=arr(),SpentCoins=arr(),OwnedDecorations=arr(),OwnedClothing=arr(),UnlockedLocations=arr({"Midtown"})}
    a.save=setmetatable({},{__index=data,__newindex=function(_,k,v) data[k]=arr(v) end})
    local R={phase="idle",role="-",world="-",revision=0,ticket="t",inSession=function() return a.active end,
        notify=function(s) a.msgs[#a.msgs+1]=s end}
    local api={base=role.."/",valid=function(o) return type(o)=="table" end,
        send=function(s) a.out[#a.out+1]=s end,notify=R.notify,log=function() end,
        host=function() return R.role=="host" end,linked=function() return a.active end,
        controller=function() return {PlayerCameraManager=cam} end,
        fill=function() a.fills=a.fills+1 end,player=function() return a.world,pawn,a.blocked end}
    local C=sandbox(R,api)
    function a.tick(t) client=a;C.tick(t,false,false) end
    function a.play()
        R.role,R.world,R.phase,a.active=role,"saved","playing",true
        a.tick(1)
    end
    function a.deliver(b,t)
        client=b
        for _,s in ipairs(a.out) do
            local f={}
            assert(s:match("^CAMP2\t"))
            for x in s:sub(7):gmatch("[^\t]+") do f[#f+1]=x end
            b.ctrl.receive(f,t,b.world,a.world)
        end
        a.out={}
    end
    a.ctrl,a.R=C,R
    return a
end
local h=side("host")
local g=side("join")
h.ctrl.toggle();h.ctrl.request(15);h.tick(0)
assert(#h.save.Coins==0 and not h.ctrl.enabled)
h.play();g.play();h.deliver(g,1);g.tick(1)
assert(h.ctrl.enabled and g.ctrl.enabled)
g.ctrl.toggle();g.ctrl.request(15);g.ctrl.request(18);g.tick(1.1)
assert(#g.save.Coins==0 and #g.out==0 and g.ctrl.enabled)
h.ctrl.receive({"sandbox","1","0","0","0","1","auto","0","0"},1,"Midtown","Midtown")
assert(h.ctrl.enabled)
g.ctrl.receive({"sandbox","1","1","0","0","999","night","0","0"},1,"Midtown","Midtown")
assert(g.ctrl.rules.speed==1)
h.ctrl.request(15);h.tick(2);h.tick(2.1);h.tick(2.2)
assert(#h.save.Coins==100)
h.ctrl.request(17);h.tick(2.3);assert(h.fills==1)
h.ctrl.request(22);h.tick(2.4);h.deliver(g,2.4);g.tick(2.4)
assert(g.pawn.CharacterMovement.MaxWalkSpeed==525)
h.ctrl.request(20);h.tick(2.45);h.deliver(g,2.45);g.tick(2.45)
assert(g.item.Price==0 and h.item.Price==0)
h.ctrl.request(21);h.tick(2.5);h.deliver(g,2.5);g.tick(2.5)
assert(g.objects.manager.MaxLights>450)
for i,sky in ipairs({"day","evening","night","snowy","auto"}) do
    h.ctrl.request(23,sky);h.tick(3+i);h.deliver(g,3+i);g.tick(3+i)
    assert(g.ctrl.rules.sky==sky and h.sun.Intensity==g.sun.Intensity)
    assert((g.sun.Intensity==100)==(sky=="auto"))
end
assert(g.objects.manager.MaxLights==1800,"light cap compounded over timers")
h.ctrl.request(18);h.tick(9);h.deliver(g,9);g.tick(9)
assert(g.pawn.moved.X==130 and not h.pawn.moved)
g.pawn.moved=nil
g.world="Avenue"
g.pawn.CanOpenMap=true
function g.pawn:SwitchPlayerMode(mode) assert(mode==2);self.open=true end
local map=objects("map")
function map:IsVisible() return true end
local button=objects("button",{MapLocationRow={RowName={ToString=function() return "Midtown" end}}})
function button:GetOuter() return {GetOuter=function() return map end} end
function button:GetIsEnabled() return true end
function map:LocationButtonPressed(b) assert(b==button);g.world="Midtown" end
g.pawn.MapRef={MapWidget=map}
g.buttons={button}
h.ctrl.request(18);h.tick(12);h.deliver(g,12);g.tick(12)
assert(g.pawn.open and not g.pawn.moved)
g.tick(12.1);g.tick(12.2)
assert(g.world=="Midtown" and g.pawn.moved.X==130)
callbacks["4:0"]();g.tick(13);g.deliver(h,13)
assert(h.ctrl.marks.marks.peer.label=="Coin")
h.ctrl.toggle();h.tick(14);h.deliver(g,14);g.tick(14)
assert(not h.ctrl.enabled and not g.ctrl.enabled and g.pawn.CharacterMovement.MaxWalkSpeed==420)
assert(g.objects.manager.MaxLights==450 and h.item.Price==25 and g.item.Price==25)
h.ctrl.toggle();h.tick(15);h.deliver(g,15);g.tick(15)
g.tick(24);assert(not g.ctrl.enabled,"lost host heartbeat left cheats enabled")
h.ctrl.request(16);h.active=false;h.tick(25);assert(#h.save.Coins==100 and not h.ctrl.enabled)
local keys=g.ctrl.keys
assert(not keys.choose(3,50))
keys.listen(3);callbacks["75:0"]();keys.take()
assert(keys.label(3)=="Ctrl + K" and h.ctrl.keys.label(3)=="Ctrl + 1")
local restored=side("join").ctrl.keys
assert(restored.label(3)=="Ctrl + K")
restored.reset()
assert(restored.label(3)=="Ctrl + 1")
print("Host-only actions, two-room controllers, map transfer, presets, wallet, pings and personal binds passed")
