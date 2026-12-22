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

local scans,hidden=0,0
local function coin(id)
    return {CoinGUID=id,GetClass=function() error("unexpected reflection") end,
        SetActorEnableCollision=function(self,v) self.collision=v end,
        SetActorHiddenInGame=function(self,v) self.bHidden=v; hidden=hidden+1 end}
end
local one,two=coin("1:2:3:4"),coin("5:6:7:8")
local actors={one,two}
function FindAllOf(class)
    if class=="BP_Coin_C" then scans=scans+1; return actors end
    return {}
end
current=save()
guest.reset()
guest.receive("Coins",one.CoinGUID)
guest.tick(20)
assert(one.bHidden and one.collision==false and not two.bHidden)
for t=21,34 do guest.tick(t) end
assert(scans==2 and hidden==1)
guest.receive("Coins",two.CoinGUID)
guest.tick(35)
assert(two.bHidden and hidden==2)
guest.reset()
actors={}
guest.tick(36)
local late=coin(one.CoinGUID)
actors={late}
guest.tick(38)
assert(late.bHidden and late.collision==false)
local before=scans
for i=1,1330 do guest.tick(38+i*0.5) end
assert(scans-before==44 and hidden==3)
print("coin travel and 665 seconds idle passed",scans-before)

local coat="/Game/Blueprints/Clothing/ClothingItems/Body/CI_Body_DEFAULT.CI_Body_DEFAULT"
local hat="/Game/Blueprints/Clothing/ClothingItems/Head/CL_Hat.CL_Hat"
local shop=save()
local sent={}
local buyer=client(sent)
current=shop
buyer.tick(100)
shop.OwnedClothing={false,hat}
buyer.tick(100.10)
assert(sent[1]=="OWN\tOwnedClothing\t"..hat and #shop.OwnedClothing==2)
buyer.receive("OwnedClothing",coat)
buyer.tick(100.11)
assert(#shop.OwnedClothing==2 and not shop.OwnedClothing[1],"partial clothing array was overwritten")
shop.OwnedClothing={hat}
buyer.tick(100.4)
assert(#shop.OwnedClothing==2 and shop.OwnedClothing[2]==coat)
print("New clothing sent during a partial load and pending clothing merged after recovery")
