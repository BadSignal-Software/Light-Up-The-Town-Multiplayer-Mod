-- Run with Lua 5.3+ from the repository root.
local town=dofile("MultiplayerMod/scripts/town.lua")
local campaign=dofile("MultiplayerMod/scripts/campaign.lua")
local function split(s)
    local f={}
    for part in (s.."\t"):gmatch("(.-)\t") do f[#f+1]=part end
    return f
end
local function entry(i,parent,x)
    local g=i..":1:2:3"
    local f={g,"/Game/Blueprints/Cables/Test",0,0,0,1,x or 10,0,0,1,1,1,30,0,0,20,parent or "0:0:0:0","style","adj"}
    return {g=g,fields=f,row=table.concat(f,"\t")}
end
local function client(role)
    local wire,ops={},{}
    local t=town({split=split,log=function() end,send=function(line) wire[#wire+1]=line end,
        same=function(a,b) return a==b end,
        place=function(f) ops[#ops+1]="+"..f[1] end,
        remove=function(g) ops[#ops+1]="-"..g; return true end})
    t.start(role)
    return t,wire,ops
end
local function deliver(wire,t)
    while #wire>0 do assert(t.receive(table.remove(wire,1))) end
end
local function finish(t)
    for i=1,20 do t.step() end
    assert(not t.busy())
end
local h,out,a=client("host")
local j,back,b=client("join")
deliver(out,j); deliver(back,h)
local p=entry(1)
local c=entry(2,p.g)
local private=entry(3)
local fresh=entry(4)
assert(j.enter("A",{private,c,entry(1,nil,99)}))
assert(h.enter("A",{p,c}))
assert(j.receive(table.remove(out,1)))
assert(j.receive(table.remove(out,1)))
assert(j.receive(table.remove(out))) -- missing row
finish(j)
assert(#b==0)
h.resend()
deliver(out,j)
finish(j)
assert(#b==5 and b[4]=="+"..p.g and b[5]=="+"..c.g)
assert(table.concat(b):find("-"..c.g,1,true)<table.concat(b):find("-"..p.g,1,true))
j.leave()
assert(j.enter("B",{private}))
j.edit(private.g,private.row)
assert(#back==0)
j.edit(fresh.g,fresh.row)
deliver(back,h)
finish(h)
assert(#a==0)
h.leave()
assert(h.enter("B",{p}))
finish(h)
assert(#a==1 and a[1]=="+"..fresh.g)
deliver(out,j); finish(j)
assert(#b==7)
j.edit(fresh.g,nil)
deliver(back,h); finish(h)
assert(a[2]=="-"..fresh.g)
h.leave(); assert(h.enter("A",{p,c})); finish(h)
assert(#a==2)
-- A local cut can race the host's queued or in-flight placement echo.
do
    local x,xwire,xops=client("host")
    local y,ywire,yops=client("join")
    deliver(xwire,y); deliver(ywire,x)
    x.enter("A",{}); y.enter("A",{}); deliver(xwire,y)
    for _,echoFirst in ipairs({true,false}) do
        y.edit(fresh.g,fresh.row)
        deliver(ywire,x);finish(x)
        if echoFirst then deliver(xwire,y) end
        y.edit(fresh.g,nil)
        deliver(xwire,y);finish(y)
        assert(#yops==0 and #ywire==1)
        deliver(ywire,x);finish(x)
        assert(xops[#xops]=="-"..fresh.g)
        deliver(xwire,y);finish(y)
        assert(#yops==0)
    end
end
-- Host removes a prop while an old guest physics edit is in flight.
do
    local x,xwire,xops=client("host")
    local y,ywire,yops=client("join")
    deliver(xwire,y);deliver(ywire,x)
    x.enter("A",{});y.enter("A",{});deliver(xwire,y)
    x.edit(p.g,p.row)
    deliver(xwire,y);finish(y)
    y.edit(p.g,entry(1,nil,50).row)
    x.edit(p.g,nil)
    deliver(ywire,x);finish(x)
    assert(#xops==0,"late guest edit restored the host prop")
    deliver(xwire,y);finish(y)
    assert(yops[2]=="-"..p.g and #ywire==1)
    deliver(ywire,x)
    y.edit(p.g,p.row);deliver(ywire,x);finish(x)
    assert(xops[1]=="+"..p.g,"acknowledged GUID should be reusable")
end
do
    local h,out=client("host")
    local j,back,ops=client("join")
    deliver(out,j);deliver(back,h)
    local orphan=entry(1)
    orphan.stale=true
    j.enter("A",{orphan,private})
    h.enter("A",{p})
    deliver(out,j);finish(j)
    assert(#ops==3 and ops[3]=="+"..p.g,"same GUID with missing actor was not rebuilt")
end
local function list(...)
    local values={...}
    values.ForEach=function(self,cb)
        for i,id in ipairs(self) do cb(i,{get=function() return id end}) end
    end
    return values
end
local function save(key)
    return {CurrentLocation=key,UnlockedLocations=list("A"),CompletedFlags=list("Quest"),
        AddUnlockedLocation=function(self,id) table.insert(self.UnlockedLocations,id) end,
        MarkLocationComplete=function(self,id) table.insert(self.CompletedFlags,"Completed_"..id) end}
end
local host,guest=save("A"),save("B")
local ui={CurrentCheerFraction=0.75,visible=true,
    IsVisible=function(self) return self.visible end,
    SetVisibility=function(self,v) assert(v==3); self.visible=true end}
local hud={UI_CheerMeter_v2=ui,IsInViewport=function() return true end,IsVisible=function() return true end}
ui.opacity=0
function ui:GetRenderOpacity() return self.opacity end
function ui:SetRenderOpacity(v) self.opacity=v end
function hud:IsInViewport() return false end
function hud:GetParent() return {} end
local direct,lookups=nil,0
function FindAllOf() error("no global HUD scan") end
local current=guest
function FindFirstOf(k)
    if k=="GameInstance_LUTT_C" then return {CurrentUserSave=current} end
    lookups=lookups+1
    if k=="UI_CheerMeter_v2_C" then return direct end
    return hud
end
local function sync(wire)
    return campaign({valid=function(v) return v~=nil end,send=function(s) wire[#wire+1]=s:sub(7) end})
end
local toHost,toGuest={},{}
local x,y=sync(toHost),sync(toGuest)
assert(x.location()=="B")
x.tick(1,"B","A",true,false)
assert(#toHost==0)
guest:AddUnlockedLocation("B")
guest:MarkLocationComplete("A")
x.tick(2,"B","A",true,false)
assert(#toHost==2)
current=host
for _,v in ipairs(toHost) do y.receive(split(v),true,"A","B") end
y.tick(3,"A","B",true,true)
assert(#host.UnlockedLocations==1 and #host.CompletedFlags==1)
y.tick(4,"A","A",true,true)
assert(lookups==0)
x.tick(3,"A","A",true,false)
assert(lookups==0)
y.receive(split(toHost[#toHost]),true,"A","A")
for now=5,9 do
    y.tick(now,"A","A",true,true)
    -- Lua tables assigned to UE arrays are exposed as TArrays on subsequent reads.
    host.UnlockedLocations=list(table.unpack(host.UnlockedLocations))
    host.CompletedFlags=list(table.unpack(host.CompletedFlags))
end
assert(#host.UnlockedLocations==2 and host.UnlockedLocations[2]=="B")
assert(#host.CompletedFlags==2 and host.CompletedFlags[2]=="Completed_A")
current=guest
ui.CurrentCheerFraction=0.2
for _,v in ipairs(toGuest) do x.receive(split(v),false,"A","A") end
x.tick(5,"A","A",true,false)
assert(ui.CurrentCheerFraction==0.75)
ui.CurrentCheerFraction=1
x.tick(7,"A","A",true,false)
assert(ui.CurrentCheerFraction==1)
x.reset()
ui.visible=false
hud.UI_CheerMeter_v2=nil
x.receive({"meter","A","0","show"},false,"A","A")
x.tick(10,"A","A",true,false)
hud.UI_CheerMeter_v2=ui
x.tick(11,"A","A",true,false)
assert(ui.visible and ui.CurrentCheerFraction==0)
ui.visible=false
x.tick(12,"A","A",true,false)
assert(not ui.visible)
x.travel()
x.receive({"meter","A","1","show"},false,"B","B")
x.tick(13,"B","B",true,false)
assert(not ui.visible)
x.receive({"meter","B","1","show"},false,"B","B")
x.tick(14,"B","B",true,false)
assert(ui.visible and ui.CurrentCheerFraction==1)
assert(ui.opacity==1)
hud.UI_CheerMeter_v2=nil
direct=ui
function ui:GetParent() return {} end
x.travel()
ui.visible=false
x.receive({"meter","B","0.42","show"},false,"B","B")
x.tick(15,"B","B",true,false)
assert(ui.visible and ui.CurrentCheerFraction==0.42)
assert(toHost[#toHost]=="meterstatus\tB\tvisible")
local before=lookups
x.tick(16,"B","B",true,false)
assert(lookups==before)
x.travel()
x.receive({"meter","B","0.9","show"},false,"B","B")
x.tick(17,"B","B",false,false)
assert(lookups==before)
-- Independent Nora unlocks. No scripted reward or forced early HUD for the guest.
current=guest
local hostWire,guestWire={},{}
local server,clientMeter=sync(hostWire),sync(guestWire)
local key="Suburb01"
ui.CurrentCheerFraction=0.65
ui.visible=false
clientMeter.tick(20,key,key,false,false,true)
assert(guestWire[1]=="meterstatus\tSuburb01\tlocked")
server.receive(split(guestWire[1]),true,key,key)
current=host
host.CompletedFlags=list("Has_CheerMeter")
server.tick(20.01,key,key,false,true,true)
for _,v in ipairs(hostWire) do clientMeter.receive(split(v),false,key,key) end
current=guest
ui.CurrentCheerFraction=0
clientMeter.tick(20.2,key,key,false,false,true)
assert(not ui.visible and ui.CurrentCheerFraction==0)
guest.CompletedFlags=list("Has_CheerMeter")
clientMeter.tick(20.6,key,key,false,false,true)
assert(ui.visible and ui.CurrentCheerFraction==0.65)
current=host
ui.CurrentCheerFraction=1
ui.visible=false
server.tick(20.65,key,key,false,true,true)
assert(hostWire[#hostWire]=="meter\tSuburb01\t1\tshow")
current=guest
ui.CurrentCheerFraction=0.65
clientMeter.receive(split(hostWire[#hostWire]),false,key,key)
clientMeter.tick(20.70,key,key,false,false,true)
assert(ui.CurrentCheerFraction==1 and clientMeter.full)
ui.CurrentCheerFraction=0.8
clientMeter.receive(split(hostWire[#hostWire]),false,key,key)
clientMeter.tick(20.9,key,key,false,false,true)
assert(ui.CurrentCheerFraction==1)
current=host
host.UnlockedLocations=list(key)
server.receive({"complete",key},true,key,key)
server.tick(22,key,key,true,true,true)
server.tick(26,key,key,true,true,true)
assert(#host.CompletedFlags==1 and host.CompletedFlags[1]=="Has_CheerMeter")
print("Town and campaign sync OK")
