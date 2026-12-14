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
local C=build({log=function() end,valid=function(x) return x~=nil end,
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
