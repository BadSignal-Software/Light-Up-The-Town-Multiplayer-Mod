-- Run from the repository root with Lua 5.3+ in a clean test process.
-- The only simulated I/O is in memory, including helper startup.
local scripts = arg and arg[1] or "MultiplayerMod/scripts/"
package.preload.native_rooms=assert(loadfile(scripts.."native_rooms.lua"))
local rooms = assert(loadfile(scripts.."rooms.lua"))()
local ui = assert(loadfile(scripts.."room_ui.lua"))()
assert(loadfile(scripts.."main.lua"))
local savedKey,unavailable
local files, now, launches, loaded, direct = {}, 1000, 0, false, false
os.time=function() return now end
os.execute=function(cmd)
    assert(cmd:find("Rooms.cmd",1,true))
    launches=launches+1
    return true
end
os.rename=function(a,b) files[b]=files[a];files[a]=nil;return true end
os.remove=function(a) files[a]=nil end
io.open=function(p,mode)
    if p:match("room.catalog$") then
        if unavailable then return nil end
        local lines={tostring(now),(savedKey or "-").."\t0\t0","-\t0\t0","-\t0\t0"}
        return {read=function() return table.remove(lines,1) end,close=function() end}
    end
    if mode=="rb" and not files[p] then return nil end
    return {
        read=function() return files[p]:match("^[^\n]*") end,
        write=function(_,...)
            files[p]=(mode=="ab" and files[p] or "")..table.concat({...})
            return true
        end,
        close=function() return true end
    }
end
local dir="C:/Test Mod/"
local r=rooms(dir,error,function() return loaded end,function() return direct end)
assert(not r.command("join","1"))
assert(not r.setName)
direct=true
assert(not r.command("host"))
direct=false
assert(launches==0)
assert(r.command("join","000043"))
local world=string.rep("a",32)
local id=assert(files[dir.."room.live"]:match("^(.-)\tmenu\n$"))
assert(files[dir.."room.command"]==id.."\tjoin\tprivate\t000043\n")
files[dir.."room.command"]=nil
files[dir.."room.status"]="previous\tplaying\tjoin\t000043\tBean 2\tH\t5\t6\t1\tplaying\ttoken\tprivate\t"..world.."\tnew"
r.poll()
assert(r.phase=="connecting")
loaded=false
now=now+1
files[dir.."room.status"]=id.."\tplaying\tjoin\t000043\tBean 2\tH\t5\t6\t1\tplaying\ttoken\tprivate\t"..world.."\tnew"
r.poll()
local root=(os.getenv("LOCALAPPDATA") or "").."/LightUpTheTown/Saved/SaveGames/LUTTSlots/"
assert(files[dir.."room.live"]==id.."\tmenu\n")
assert(files[root.."room.request"]:match(" restore "..world.." 0\tnew$"))
local restoreNonce=assert(files[root.."room.request"]:match("^%d+ (%d+)"))
files[root.."room.request"]=nil
files[root.."room.reply"]="old ok"
now=now+16
files[dir.."room.beat"]=id.."\t16000"
r.poll()
assert(not files[dir.."room.command"] and not files[root.."room.request"])
files[root.."room.reply"]=restoreNonce.." ok"
r.poll()
now=now+1;r.poll()
assert(files[dir.."room.live"]==id.."\topened\t"..world.."\n")
loaded=true
now=now+1;r.poll()
assert(files[dir.."room.live"]==id.."\tplay\t"..world.."\n")
assert(r.phase=="playing" and r.peer=="H" and r.ticket=="token" and r.remotePing=="6")
assert(not r.save(error),"guest could save")
r.rememberCheer(false)
assert(files[dir.."room.cheer-"..world]=="no\n")
r.onTitle=true
loaded=false
now=now+1;r.poll()
assert(not files[root.."room.request"],"brief loading screen triggered a leave")
r.onTitle=false
loaded=true
now=now+1;r.poll()
assert(r.command("EXIT") and launches==1)
assert(files[dir.."room.command"]==id.."\tEXIT\ttoken\n")
now=now+30
r.poll()
assert(r.phase=="idle" and files[dir.."luttnet_in.txt"]=="BYE\n")
local flush=assert(files[root.."room.request"])
assert(flush:match(" flush "..world.." 0$"))
files[root.."room.reply"]=flush:match("^%d+ (%d+)").." ok"
files[root.."room.request"]=nil
r.poll()

-- Simulate widget disposal, menu changes and clicks on both canvas and overlay roots.
local widgets, keys, loop, hover, clock, mode={}, {}, nil, nil, 20, "W_MainMenu_C"
local n=0
local function widget()
    n=n+1
    local id="widget"..n
    local w={Font={},Background={OutlineSettings={}},id=id}
    widgets[id]=w
    function w:IsValid() return widgets[id]==self end
    function w:GetFullName() return "Widget "..id end
    function w:GetFName() return {ToString=function() return id end} end
    function w:IsA(cls) return cls=="/Script/UMG.CanvasPanel" and mode=="W_MainMenu_C" or cls=="/Script/UMG.Overlay" and mode=="Widget_Pause_C" end
    function w:GetVisibility() return self.visibility or 0 end
    function w:SetVisibility(v) self.visibility=v end
    function w:IsActivated() return true end
    function w:IsHovered()
        if hover=="@bin" and self.child and not self.child.caption then return true end
        return hover~=nil and self.child and (self.child.caption==hover or (self.child.child and self.child.child.caption==hover))
    end
    function w:RemoveFromParent() widgets[id]=nil end
    function w:GetContent() return self.child end
    function w:SetContent(c) self.child=c end
    function w:SetText(s) self.caption=s end
    function w:SetColorAndOpacity(v)
        assert(not self.tint,"rewrote live text colour")
        self.tint=v
    end
    function w:SetBrushColor(v) self.fill=v end
    function w:AddChild(c) return widget() end
    return setmetatable(w,{__index=function(_,k) if k:match("^Set") then return function() end end end})
end
local host=widget()
host.WidgetTree=widget()
host.WidgetTree.RootWidget=widget()
local function titleChild(class,visibility)
    local w=widget()
    function w:GetClass()
        return {GetFName=function() return {ToString=function() return class end} end}
    end
    w.visibility=visibility
    return w
end
local native="UI_LUTT_Button_Generic_C"
local title={titleChild(native,4),titleChild(native,0),titleChild(native,1),titleChild("Image",4)}
function host.WidgetTree.RootWidget:GetChildrenCount() return #title end
function host.WidgetTree.RootWidget:GetChildAt(i) return title[i+1] end
FindAllOf=function(k) if k==mode then return {host} end end
StaticFindObject=function(s) return widgets[s] or (s:find("^/Script/") and s or nil) end
StaticConstructObject=widget
FText=function(s) return s end
Key={}
os.clock=function() return clock end
local nativeTimer=arg and arg[2]=="native"
if nativeTimer then
    LoopAsync=function() error("unexpected background menu poll") end
    LoopInGameThreadWithDelay=function(ms,f) assert(ms==100);loop=f;return 1 end
else
    LoopAsync=function(_,f) loop=f end
end
ExecuteInGameThread=function(f) f() end
RegisterKeyBind=function(k,f) keys[k]=f end
local saves=0
package.preload.cheat_ui=assert(loadfile(scripts.."cheat_ui.lua"))
r.controls={draft=false,keys={cancel=function() end},tick=function() end,
    owner=function() return r.role=="host" end,toggle=function() r.controls.draft=not r.controls.draft;r.revision=r.revision+1 end,
    rules={speed=1,sky="auto"},marks={marks={}}}
local loadingTick=ui(r,function(fmt,msg) if fmt=="rooms: %s" then error(msg) end end)
local function step(s)
    clock=clock+1
    if s then hover=s;keys[1]() end
    loop()
    hover=nil
end
step()
step("multiplayer")
assert(title[1].visibility==2 and title[2].visibility==2)
assert(title[3].visibility==1 and title[4].visibility==4)
title[1].visibility=4 -- mouse motion restores a native button
title[5]=titleChild(native,0) -- late Mods button
step()
assert(title[1].visibility==2 and title[5].visibility==2)
step("Close")
assert(title[1].visibility==4 and title[2].visibility==0 and title[5].visibility==0)
keys[0x74]();step()
assert(title[1].visibility==2)
keys[27]();step()
assert(title[1].visibility==4 and title[3].visibility==1)
step("multiplayer")
step("Cheats")
step("Cheats for your next room   OFF")
assert(r.controls.draft)
step("Multiplayer")
step("Host game")
assert(title[1].visibility==2)
local function checkFill(caption,green)
    for _,w in pairs(widgets) do
        if w.fill and w.child and w.child.caption==caption then
            assert((w.fill.G>w.fill.R)==green,caption)
            return
        end
    end
    error(caption)
end
checkFill("Nametags     ON",true)
checkFill("Nametags     OFF",false)
checkFill("Public room     Make private",true)
checkFill("Private room     Make public",false)
local built=n
for _=1,50 do
    step("Nametags     ON");assert(not r.tags)
    step("Private room     Make public");assert(r.visibility=="public")
    step("Nametags     OFF");assert(r.tags)
    step("Public room     Make private");assert(r.visibility=="private")
end
assert(n==built,"toggle created extra widgets")
step("Private room     Make public")
local instance=files[dir.."room.live"]:match("^(.-)\t")
files[dir.."room.status"]=instance.."\tidle\t-\t-\tBean 2\t-\t-\t-\t14\tidle\t-\tprivate\t-"
step()
assert(r.visibility=="public","stale helper status erased public selection")
step("Nametags     ON")
assert(not r.tags)
assert(not rooms(dir,error,function() end,function() end).tags,"nametag choice lost")
unavailable=true
step("Choose save")
unavailable=false
savedKey=string.rep("b",32)
step()
step("@bin")
step("Cancel")
assert(not files[root.."room.request"] or not files[root.."room.request"]:match("delete"))
step("@bin")
step("Delete")
assert(r.deleting)
local deletion=files[root.."room.request"]
assert(deletion:match(" delete "..savedKey.." 1$"))
step("Slot 2     Start fresh")
savedKey=nil
files[root.."room.reply"]=deletion:match("^%d+ (%d+)").." ok"
step()
assert(not r.deleting)
step("Slot 1     Start fresh")
step("Back")
local warmed=n
for i=1,40 do
    step("Slot 1     Start fresh")
    step("Back")
end
assert(n==warmed,"save navigation rebuilt widgets")
step("Slot 1     Start fresh")
savedKey=string.rep("c",32)
step("Create room")
assert(r.phase=="idle","stale selection started a game")
savedKey=nil
step("Back")
step("Slot 1     Start fresh")
step("Create room")
assert(launches==2 and r.phase=="connecting")
assert(files[dir.."room.command"]:find("\thost\tpublic\t",1,true),"host did not request a public room")
local new=files[dir.."room.live"]:match("^(.-)\t")
files[dir.."room.command"]=nil
files[dir.."room.status"]=new.."\task\thost\t123456\tBean 2\tOtter\t7\t-\t2\trequest\tabcd\tprivate\t-"
step()
step("Accept")
assert(files[dir.."room.command"]==new.."\tACCEPT\tabcd\n")
files[dir.."room.command"]=nil
files[root.."room.request"]=nil
files[dir.."room.status"]=new.."\tlobby\thost\t123456\tBean 2\tOtter\t7\t-\t3\tjoined\tabcd\tprivate\t-"
step()
assert(not files[root.."room.request"])
step("Private room     Make public")
assert(files[dir.."room.command"]==new.."\tpublic\tabcd\n")
assert(r.visibility=="private","changed privacy before relay confirmation")
files[dir.."room.command"]=nil
files[dir.."room.status"]=files[dir.."room.status"]:gsub("private","public")
step()
assert(r.visibility=="public")
-- Hold a two-player public lobby open while ping and input change.
local joined=files[dir.."room.status"]
local liveCount=n
for i=1,600 do
    files[dir.."room.status"]=joined:gsub("\t7\t%-\t","\t"..(i%80).."\t-\t")
    clock=clock+0.1
    loop()
end
assert(n==liveCount and not files[dir.."room.command"],"idle lobby rebuilt controls or sent a command")
-- A click on the old Start button must not apply to a replacement guest.
files[dir.."room.status"]=joined:gsub("abcd","bcde"):gsub("Otter","Fox")
step("Start game")
assert(not files[dir.."room.command"] and r.peer=="Fox","stale lobby click reached the helper")
files[dir.."room.status"]=joined
step()
step("Public room     Make private")
assert(files[dir.."room.command"]==new.."\tprivate\tabcd\n")
files[dir.."room.command"]=nil
files[dir.."room.status"]=files[dir.."room.status"]:gsub("public","private")
step()
assert(r.visibility=="private")
step("Start game")
assert(files[dir.."room.command"]==new.."\tGO\tabcd\n")
mode=nil
step()
assert(title[1].visibility==4 and title[2].visibility==0)
host=widget()
host.WidgetTree=widget()
host.WidgetTree.RootWidget=widget()
mode="Widget_Pause_C"
files[dir.."room.command"]=nil
step()
keys[0x74]()
step()
step("Copy code     123  456")
assert(files[dir.."room.command"]==new.."\tCOPY\tabcd\n", tostring(files[dir.."room.command"]).." "..r.phase.." "..r.notice)
keys[27]()

step()
files[dir.."room.status"]=new.."\tloading\thost\t123456\tBean 2\tOtter\t7\t-\t4\tloading\tabcd\tprivate\t"..world.."\tnew"
step()
assert(r.phase=="loading")
local count=n
keys[0x74]()
step()
assert(n==count,"created widgets during loading")

local queued=0
ExecuteInGameThread=function(f) queued=queued+1;f() end
for i=1,20 do
    clock=clock+0.1
    loadingTick(clock)
    loop()
end
assert(queued==0 and n==count)
clock=clock+2
loop()
assert(queued==(nativeTimer and 0 or 1),"stopped ticks must not stall the helper")
files[dir.."room.status"]=new.."\tready\thost\t123456\tBean 2\tOtter\t7\t-\t5\tready\tabcd\tprivate\t"..world.."\tnew"
loadingTick(clock)
assert(r.phase=="ready")
loop()
assert(queued==(nativeTimer and 0 or 2),"menu timer should resume")
local opening=assert(files[root.."room.request"])
files[dir.."room.command"]=nil -- the mock helper consumed Copy
local saveEvent="BndEvt__Widget_Pause_button_continue_1_K2Node_ComponentBoundEvent_1_CommonButtonBaseClicked__DelegateSignature"
local continueEvent="BndEvt__Widget_Pause_button_continue_K2Node_ComponentBoundEvent_11_CommonButtonBaseClicked__DelegateSignature"
host.button_save=widget()
function host:GetClass() return self end
function host:ForEachFunction(fn)
    for _,event in ipairs({saveEvent,continueEvent}) do
        fn({GetFName=function() return {ToString=function() return event end} end})
    end
end
host[continueEvent]=error
host[saveEvent]=function(obj,button)
    assert(obj==host and button==host.button_save)
    saves=saves+1
end
assert(opening:match(" open "..world.." 1$"))
files[root.."room.reply"]=opening:match("^%d+ (%d+)").." ok"
files[root.."room.request"]=nil
files[dir.."room.status"]=new.."\tplaying\thost\t123456\tBean 2\tOtter\t7\t-\t6\tplaying\tabcd\tprivate\t"..world.."\tnew"
step()
keys[0x74]();step()
step("Save to multiplayer slot 1")
assert(saves==1 and not files[root.."room.request"])
assert(not r.save(error),"saved twice while waiting")
step()
local manual=assert(files[root.."room.request"])
assert(manual:match(" flush "..world.." 1$"))
files[root.."room.request"]=nil
files[root.."room.reply"]="old ok"
step()
assert(r.notice~="Multiplayer game saved")
files[root.."room.reply"]=manual:match("^%d+ (%d+)").." ok"
step()
assert(r.notice=="Multiplayer game saved" and r.phase=="playing" and not files[dir.."room.command"],r.notice)
assert(r.save(function() return true end))
step()
manual=assert(files[root.."room.request"])
files[root.."room.request"]=nil
files[root.."room.reply"]=manual:match("^%d+ (%d+)").." failed"
step()
assert(r.phase=="playing" and not files[dir.."room.command"] and r.notice:find("unavailable"))

-- Simulate a reconnect with the host ahead of a guest on Nora's conversation.
local other=rooms(dir,error,function() return false end,function() return false end)
assert(other.command("join","123456"))
local session=files[dir.."room.live"]:match("^(.-)\t")
local checkpoint="Suburb01|"..string.rep("0",48).."|"
files[dir.."room.status"]=session.."\tloading\tjoin\t123456\tBean\tFriend\t7\t-\t7\tloading\tabc\tprivate\t"..world.."\t"..checkpoint.."Has_CheerMeter,Other|TutHome,Suburb01"
other.poll()
assert(files[root.."room.request"]:find(checkpoint.."Other|TutHome,Suburb01",1,true))
