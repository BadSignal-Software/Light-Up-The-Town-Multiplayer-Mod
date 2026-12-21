local file=assert(io.open("MultiplayerMod/scripts/room_ui.lua"))
local src=file:read("*a")
file:close()
local block=assert(src:match("local function valid%(w%).-N.resolve=resolve"))
local N={}
local poll=assert(load("return function(N,menu,button) "..block.." return resolve end"))()
local id="/Engine/Transient.GameEngine:GameInstance_LUTT_C.Widget_Pause_C_12"
local function widget(path)
    return {IsValid=function() return true end,IsActivated=function() return true end,
        IsA=function(self,cls) return self.kind==cls end,GetChildrenCount={},
        GetVisibility=function() return 0 end,GetFullName=function() return "Widget "..path end}
end
local host,root,btn,caption=widget(id),widget(id..".Root"),widget("Injected"),widget(id..".Text")
local panel,user=widget("PanelWidget"),widget("UserWidget")
root.kind=panel
caption.WidgetTree={} -- a non-widget sentinel must not be traversed
host.WidgetTree={RootWidget=root}
function root:GetChildrenCount() return 2 end
function root:GetChildAt(i) return i==0 and btn or caption end
local current={host}
local scans=0
function FindAllOf() return current end
function StaticFindObject(name)
    if name=="/Script/UMG.PanelWidget" then return panel end
    if name=="/Script/UMG.UserWidget" then return user end
    scans=scans+1;error("unsafe pause lookup")
end
local resolve=poll(N,id,"Injected")
assert(resolve(id)==host and resolve("Injected")==btn and resolve(id..".Text")==caption)
host.IsActivated=function() return false end
resolve=poll(N,id,"Injected")
assert(not resolve(id) and not resolve("Injected"))
current={}
resolve=poll(N,id,"Injected")
assert(not resolve(id..".Text") and scans==0)
