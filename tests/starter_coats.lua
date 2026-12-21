local build=dofile("MultiplayerMod/scripts/coats.lua")
function StaticFindObject(x) return x end
function FName(x) return x end
local function list(x)
    return {ForEach=function(_,cb) cb(1,{get=function() return x end}) end}
end
local root="/Game/Blueprints/Clothing/ClothingItems/Body/"
local function asset(n) return root.."0Default/"..n.."."..n end
local function actor(id)
    local a={GetAddress=function() return id end}
    local c={GetOwner=function() return a end,GetAddress=a.GetAddress,
        mesh=asset("DefaultOutfitBody"),GetNumMaterials=function() return 1 end}
    c.mat={Parent=asset("MI_CL_BodyDefault"),GetAddress=function() return 10 end,
        VectorParameterValues=list({ParameterInfo={Name={ToString=function() return "Color1" end}},ParameterValue={R=1,G=0,B=0}})}
    function c:GetSkeletalMeshAsset() return self.mesh end
    function c:SetSkeletalMesh(m) self.mesh=m end
    function c:GetMaterial() return self.mat end
    function c:CreateDynamicMaterialInstance(_,base)
        self.mat={Parent=base,GetAddress=function() return 20 end,
            SetVectorParameterValue=function(self,n,v) self[n]=v end}
        return self.mat
    end
    function a:GetComponentsByClass() return id==1 and {c} or list(c) end
    return a,c
end
local open=false
function FindAllOf() return {{IsVisible=function() return open end,IsInViewport=function() return true end}} end
local pawn,localBody=actor(1)
local proxy,remote=actor(2)
local sent={}
local swaps,closes=0,0
local C=build({refreshHands=function(closed)
    if closed then closes=closes+1 else swaps=swaps+1 end
end,log=function() end,valid=function(x) return x~=nil end,
    safe=function() return true end,asset=StaticFindObject,path=StaticFindObject,
    send=function(x) sent[#sent+1]=x end})
C.receive({"sweater","Color1=0,0,1"})
C.tick(1,pawn,proxy)
assert(sent[1]:find("coat") and sent[1]:find("1.00000,0.00000,0.00000",1,true))
assert(remote.mesh:find("DefaultCoat_SweaterVersion") and remote.mat.Color1.B==1)
remote.mat=localBody.mat
remote.mesh=localBody.mesh
C.tick(2,pawn,proxy)
assert(remote.mat.Color1.B==1 and not localBody.mat.Color1)
C.receive({"coat","Color1=0,1,0"})
C.tick(3,pawn,proxy)
assert(remote.mesh==localBody.mesh and remote.mat.Color1.G==1)
C.receive({"sweater","Color1=0,0,1"})
C.tick(4,pawn,pawn)
assert(localBody.mesh==asset("DefaultOutfitBody") and not localBody.mat.Color1)
C.reset()
C.tick(5,pawn,proxy)
assert(remote.mat.Color1.G==1)
print("PASS")

function proxy:SetActorHiddenInGame(value) self.hidden=value end
open=true
C.tick(6,pawn,proxy)
assert(proxy.hidden and not pawn.hidden)
open=false
C.tick(7,pawn,proxy)
assert(proxy.hidden==false)
print("wardrobe passed")

-- No discoverable local mesh. Exercise both reflected and plain save maps.
local entry={ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76=asset("CI_Body_DEFAULT")}
local keys={"CustomColor1_5_87122BFA4224797534E40DAD772824E5","CustomColor2_7_3AC69886451E7083673AC499A1522894","CustomColor3_9_8E64F3EE4947C5324EEFFA873C424850"}
for i,k in ipairs(keys) do entry[k]={R=0,G=0,B=1} end
local save={ClothingSectionToSlotMap=list(entry)}
function FindFirstOf() return {CurrentUserSave=save} end
function pawn:GetComponentsByClass() return {} end
C.reset()
C.tick(8,pawn,proxy)
assert(sent[#sent]=="COAT\tcoat\tColor1=0.00000,0.00000,1.00000\tColor2=0.00000,0.00000,1.00000\tColor3=0.00000,0.00000,1.00000")
entry[keys[1]]={R=1,G=0,B=0}
save.ClothingSectionToSlotMap={[0]=entry}
entry.ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76=root.."Default_SweaterVersion/CL_DefaultCoatSweaterVersion.CL_DefaultCoatSweaterVersion"
C.tick(9,pawn,proxy)
assert(sent[#sent]:find("COAT\tsweater\tColor1=1.00000,0.00000,0.00000",1,true))
local packet={}
for field in sent[#sent]:gmatch("[^\t]+") do packet[#packet+1]=field end
table.remove(packet,1)
C.receive(packet)
C.tick(10,pawn,proxy)
assert(remote.mesh:find("DefaultCoat_SweaterVersion") and remote.mat.Color1.R==1 and remote.mat.Color2.B==1)
print("both saved forms passed")

-- Reproduce the live failure: the save slot stays at its default, while
-- the per-item selection changes. The root mesh has no coat material.
local function map(key,value)
    return {ForEach=function(_,cb)
        cb({get=function() return key end},{get=function() return value end})
    end}
end
local coat=asset("CI_Body_DEFAULT")
entry.ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76=coat
local selection={
    Color1_7_2CA0666F490B1E8092E29194D9C91D4C=33,
    Color2_8_F88F4BC7459DD31F68F9D7A6346474DB=0,
    Color3_9_D5BC757044E0DDA65F5748BFEFB88955=0
}
save.ClothingCustomizations=map(coat,selection)
save.ColorPalette={Colors={ForEach=function(_,cb)
    for i=0,34 do
        local col={R=i==33 and 0.0812049 or 0,G=i==33 and 0.739583 or 0,B=i==0 and 1 or 0}
        cb(i+1,{get=function() return col end})
    end
end}}
local rootMesh={GetSkeletalMeshAsset=function() return "/Game/Meshes/Characters/Player/NoFur/Playerv18_NoFur.Playerv18_NoFur" end}
function proxy:GetComponentsByClass() return {rootMesh} end
proxy.Mesh=rootMesh
proxy.CustomClothingManager={SectionToMeshMap=map(0,remote)}
C.reset()
C.tick(11,pawn,proxy)
local green=sent[#sent]
assert(green:find("Color1=0.08120",1,true) and green:find("0.73958",1,true))
assert(green:find("Color2=0.00000,0.00000,1.00000",1,true))
selection.Color1_7_2CA0666F490B1E8092E29194D9C91D4C=0
C.tick(12,pawn,proxy)
assert(sent[#sent]~=green and sent[#sent]:find("Color1=0.00000,0.00000,1.00000",1,true))
function remote.mat:K2_GetVectorParameterValue(n) return self[n] end
C.receive({"coat","Color1=1,0,0"})
C.tick(13,pawn,proxy)
assert(remote.mesh==asset("DefaultOutfitBody"))
assert(remote.mat.CustomColor1.R==1 and not localBody.mat.CustomColor1)
assert(entry[keys[1]].R==1 and selection.Color1_7_2CA0666F490B1E8092E29194D9C91D4C==0)
C.receive({"coat","Color1=0,0,1"})
C.tick(14,pawn,proxy)
assert(remote.mat.CustomColor1.B==1 and not localBody.mat.CustomColor1)
print("palette changes and manager-only proxy passed")

local before=swaps
C.receive({"coat","Color1=0,0,1"})
C.tick(15,pawn,proxy)
assert(swaps==before,"repeat colour packet rebuilt the lights")
C.receive({"sweater","Color1=1,0,0"})
C.tick(16,pawn,proxy)
assert(swaps==before+1,"coat swap did not refresh the held item")
C.tick(17,pawn,proxy)
assert(swaps==before+1 and closes==1,"unexpected repeated wardrobe refresh")
print("wardrobe hand events passed")

-- Exercise the real delayed rebuild logic with a simulated game clock.
local main=assert(io.open("MultiplayerMod/scripts/main.lua"))
local src=main:read("*a")
main:close()
local function extract(name)
    return assert(src:match("local function "..name.."%b()[^\n]*\n.-\nend"))
end
assert(load([[
local now,builds=0,0
local os={clock=function() return now end}
local CFG={sync_held_item=true,held_show=true}
local puppet,puppetBornAt={},-2
local lastIdent,lastHeldKey,lastDetectAt="lights","lights",0
local heldWanted,heldRetryAt,heldDirty={},0,false
local heldBadMesh,heldVisual,throws={},{},{tool=function() return false end}
local function isvalid(a) return a~=nil end
local function build_held_visual() builds=builds+1 end
]]..extract("refreshWardrobeHands").."\n"..extract("update_held_visual")..[[
 
refreshWardrobeHands(false)
update_held_visual()
assert(builds==0 and lastIdent=="lights")
now=0.3
update_held_visual()
update_held_visual()
assert(builds==1)
refreshWardrobeHands(true)
assert(not lastIdent and lastHeldKey=="")
now=0.6
update_held_visual()
assert(builds==2)
heldWanted=nil
refreshWardrobeHands(false)
assert(not heldDirty)
print("delayed held light recovery passed")
]]))()
