local mode,changes=2,0
local s={}
function s:GetFullscreenMode() return mode end
function s:SetFullscreenMode(v) mode=v end
function s:ApplyResolutionSettings(cmd) assert(cmd==false); changes=changes+1 end
local display=dofile("MultiplayerMod/scripts/display.lua")(function() return {GameUserSettings=s} end,
    function(v) return v~=nil end)
local before=display.capture()
mode=0
display.restore(before)
assert(mode==2 and changes==1)
display.restore(before)
assert(changes==1)
mode=1
before=display.capture()
mode=0
display.restore(before)
assert(mode==1 and changes==2)
mode=0
before=display.capture()
mode=2
display.restore(before)
assert(mode==2 and changes==2,"never switch a player into fullscreen")
function s:GetFullscreenMode() error("settings unavailable") end
assert(display.capture()==nil)
display.restore(2)
assert(changes==2)
