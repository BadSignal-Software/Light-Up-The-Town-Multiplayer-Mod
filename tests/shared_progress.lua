-- Run from the repository root with Lua 5.3+
local build = dofile("MultiplayerMod/scripts/progress.lua")
local function arr(values)
    return setmetatable(values,{__index={ForEach=function(self,cb)
        for i,v in ipairs(self) do cb(i,{get=function() return v end}) end
    end}})
end
local a,b,c = "1:2:3:4","2:3:4:5","3:4:5:6"
local data={Coins=arr({a,b}),SpentCoins=arr({}),OwnedDecorations=arr({}),OwnedClothing=arr({})}
data.GetClass=function() return {ForEachProperty=function() end} end
local unknown={}
local save=setmetatable({},{__index=function(_,k)
    if not data[k] then unknown[k]=true end
    return data[k]
end,__newindex=function(_,k,v) data[k]=arr(v) end})
function FindFirstOf() return {CurrentUserSave=save} end
local function name(n) return {GetFName=function() return {ToString=function() return n end} end} end
local pickup={CoinID=c,GetClass=function() return {ForEachProperty=function(_,cb)
    local pr=name("CoinID")
    pr.GetClass=function() return name("StructProperty") end
    cb(pr)
end} end, SetActorEnableCollision=function(self,v) self.collision=v end,
SetActorHiddenInGame=function(self,v) self.hidden=v end}
local refreshes=0
local panel={IsVisible=function() return true end,RefreshInventory=function() refreshes=refreshes+1 end}
panel.GetClass=function() return {ForEachFunction=function(_,cb)
    for _,n in ipairs({"Purchase","RefreshDecorations","RefreshInventory"}) do
        local fn=name(n)
        fn.ForEachProperty=function(_,visit) if n=="RefreshDecorations" then visit({}) end end
        cb(fn)
    end
end} end
function FindAllOf(class)
    if class=="BP_Coin_C" then return {pickup} end
    if class=="UI_DecorationEditor_V3_C" then return {panel} end
    return {}
end
local function id(v) return v end
local out={}
local function new()
    return build({guid=id,parse=id,asset=id,path=id,valid=id,log=print,
        send=function(line) table.insert(out,line) end})
end
local p=new()
local coat="/Game/Blueprints/Clothing/ClothingItems/Body/X/CL_X.CL_X"
local light="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Blue.DS_StringLight_Blue"
p.receive("Coins",c)
p.receive("Coins",c)
p.receive("Coins","invalid")
p.receive("SpentCoins",a)
p.receive("Coins",a)
p.receive("OwnedDecorations",light)
p.receive("OwnedClothing",coat)
p.receive("OwnedClothing","/Game/Other.Bad")
p.tick(0)
assert(#data.Coins==2 and data.Coins[1]==b and data.Coins[2]==c)
assert(data.SpentCoins[1]==a and pickup.hidden and pickup.collision==false)
assert(#data.OwnedClothing==1 and data.OwnedClothing[1]==coat)
assert(data.OwnedDecorations[1]==light)
p.tick(1)
assert(refreshes==1)
p.receive('OwnedDecorations',light)
local n=#out
p.tick(2)
assert(#out==n and refreshes==1 and #data.OwnedDecorations==1)
p.reset()
p.receive("Coins",a)
p.tick(3)
assert(#data.Coins==2 and #data.SpentCoins==1)
p.receive("SpentCoins",b)
p.receive("SpentCoins",c)
p.tick(4)
assert(#data.Coins==0 and #data.SpentCoins==3)
assert(not next(unknown),"unexpected save property read")
print("progress tests passed")
