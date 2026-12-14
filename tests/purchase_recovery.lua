local create=dofile("MultiplayerMod/scripts/progress.lua")
local function arr(t)
    t.ForEach=function(self,cb)
        for i,v in ipairs(self) do cb(i,{get=function() return v end}) end
    end
    return t
end
local function save()
    local data={}
    for _,k in ipairs({"OwnedDecorations","OwnedClothing","Coins","SpentCoins"}) do data[k]=arr({}) end
    return setmetatable({},{__index=data,__newindex=function(_,k,v) data[k]=arr(v) end})
end
local current
function FindFirstOf() return {CurrentUserSave=current} end
function FindAllOf() return {} end
local function client(out)
    local function identity(x) return x end
    return create({valid=identity,guid=identity,parse=identity,path=identity,asset=identity,
        log=function() end,send=function(s) out[#out+1]=s end})
end
local function deliver(lines,p)
    for _,s in ipairs(lines) do p.receive(s:match("^OWN\t(%w+)\t(.+)$")) end
end
local a,b=save(),save()
local out,back={},{}
local host,guest=client(out),client(back)
local neon="/Game/Blueprints/DecorationData/Cables/StringLights/DS_StringLight_Neon.DS_StringLight_Neon"
b.OwnedDecorations={neon}
current=b
guest.tick(1)
assert(#back==1)
back[1]=nil -- lost during travel
guest.tick(12)
deliver(back,host)
current=a
host.testCoin()
host.tick(13)
assert(a.OwnedDecorations[1]==neon and #a.Coins==1)
host.tick(14)
current=b
deliver(out,guest)
deliver(out,guest)
guest.tick(15)
assert(#b.Coins==1 and #b.OwnedDecorations==1)
b.SpentCoins={b.Coins[1]}
guest.tick(16)
assert(#b.Coins==0)
print("purchase recovery and test coin passed")
