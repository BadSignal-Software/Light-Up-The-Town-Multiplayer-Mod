-- Simulate two machines whose proxies initially mirror their own wardrobe.
package.path="MultiplayerMod/scripts/?.lua;"..package.path
local uid=0
local function object(class,path)
    uid=uid+1
    return {class=class,path=path,address=uid,GetAddress=function(self) return self.address end}
end
function StaticFindObject(id) return object("Class",id) end
function FName(name) return name end
function FindAllOf() return {} end
function FindFirstOf() return {CurrentUserSave={}} end
local assets={}
local function asset(name,kind)
    local path="/Game/Blueprints/Clothing/ClothingItems/Body/"..name.."."..name
    assets[path]=assets[path] or object(kind,path)
    return assets[path]
end
local function material(name,col)
    local m=object("MaterialInstanceDynamic","/Engine/Transient."..name)
    m.Parent=asset(name,"MaterialInstanceConstant")
    m.VectorParameterValues={ForEach=function(_,cb)
        local item={ParameterInfo={Name={ToString=function() return "CustomColor1" end}},
            ParameterValue={R=col,G=.2,B=.5,A=1}}
        cb(1,{get=function() return item end})
    end}
    function m:SetVectorParameterValue(n,v) self[n]=v end
    return m
end
local function component(a,name,col)
    local c=object("SkeletalMeshComponent")
    c.skel=asset(name,"SkeletalMesh")
    c.mat=material("MI_"..name,col)
    c.bVisible=true
    function c:GetOwner() return a end
    function c:GetSkeletalMeshAsset() return self.skel end
    function c:SetSkeletalMesh(m) self.skel=m end
    function c:GetNumMaterials() return 1 end
    function c:GetMaterial() return self.mat end
    function c:CreateDynamicMaterialInstance(_,base)
        self.mat=material("Local",0)
        self.mat.Parent=base
        return self.mat
    end
    function c:SetVisibility(v) self.bVisible=v end
    function c:SetCollisionEnabled(n) assert(n==0) end
    function c:K2_AttachToComponent(mesh) assert(mesh==a.Mesh) end
    function c:SetLeaderPoseComponent(mesh) assert(mesh==a.Mesh) end
    return c
end
local function bean(name,hat)
    local a=object("Bean")
    a.Mesh=component(a,"Fur",0)
    local parts={[0]=component(a,name,name=="Santa" and 1 or .1)}
    if hat then parts[1]=component(a,hat,.65) end
    a.CustomClothingManager={class="ClothingManager",SectionToMeshMap=parts}
    function a:AddComponentByClass()
        self.extra=component(self,"Extra",0)
        return self.extra
    end
    return a,parts
end
local function setup()
    local wire={}
    local api={valid=function(v) return v and v.class~=nil end,class=function(x) return x.class end,
        path=function(v) return v and v.path or "-" end,asset=function(p) return assets[p] end,
        send=function(s) wire[#wire+1]=s end,safe=function(v) return v and v.class=="Bean" end,
        log=function(...) error(string.format(...)) end}
    api.look=require("appearance")(api)
    return require("coats")(api),wire
end
local function pass(wire,client)
    local row=assert(table.remove(wire,1))
    assert(row:match("^COAT\tslots\t"))
    local values={}
    for field in row:sub(6):gmatch("[^\t]+") do values[#values+1]=field end
    client.receive(values)
end
local h,hw=setup()
local j,jw=setup()
local host,original=bean("Tree")
local guest,gOriginal=bean("Santa","Hat")
local hp,hParts=bean("Tree")
local jp,jParts=bean("Santa","Hat")
h.tick(1,host,hp)
j.tick(1,guest,jp)
pass(hw,j);pass(jw,h)
h.tick(2,host,hp);j.tick(2,guest,jp)
assert(hParts[0].skel==gOriginal[0].skel and hParts[0].mat.CustomColor1.R==1)
assert(hp.extra.skel==gOriginal[1].skel and hp.extra.mat.CustomColor1.R==.65)
assert(jParts[0].skel==original[0].skel and not jParts[1].bVisible)
assert(jParts[0].mat.CustomColor1.R==.1 and not original[0].mat.CustomColor1)
assert(gOriginal[1].bVisible and host.Mesh.skel==asset("Fur","SkeletalMesh"))
local before=hParts[0].mat
h.tick(3,host,hp)
assert(hParts[0].mat==before and #hw==0)
h.tick(4,host,host)
assert(original[0].skel==asset("Tree","SkeletalMesh"))
gOriginal[1]=nil
j.tick(4,guest,jp)
pass(jw,h)
h.tick(5,host,hp)
assert(not hp.extra.bVisible)
local armor=hParts[0].skel
h.receive({"slots","0~-~/Engine/Unsafe.Unsafe"})
h.tick(6,host,hp)
assert(hParts[0].skel==armor)
print("Tree/Santa independent outfits, hat add/remove, RGB, duplicate packets, local pawn and path guards passed")

-- A complete costume can be a manager body plus another skinned layer
-- rather than one populated mesh per slot. Reproduce an empty visible
-- slot, an unrelated actor, and a pooled proxy wearing the local outfit.
local localTree,treeSlots=bean("Unused")
treeSlots[0].skel=nil
local suit=component(localTree,"TreeFull",.33)
local stars=component(localTree,"TreeStars",.87)
localTree.CustomClothingManager.Mesh_Body=suit
local function layers(self)
    return {self.Mesh,treeSlots[0],suit,stars,guest.Mesh}
end
localTree.K2_GetComponentsByClass=layers
local remote,remoteSlots=bean("SantaDefault","Collar")
local remoteSuit=component(remote,"SantaFull",.9)
remote.CustomClothingManager.ClothingMesh_Outfit=remoteSuit
local made={}
function remote:AddComponentByClass()
    local c=component(self,"NewLayer",.1)
    made[#made+1]=c
    return c
end
function remote:K2_GetComponentsByClass()
    return {ForEach=function(_,visit)
        for i,c in ipairs(made) do visit(i,{get=function() return c end}) end
    end}
end
local sender,lines=setup()
local receiver=setup()
sender.tick(10,localTree,nil)
assert(#lines==1 and lines[1]:find("TreeFull") and lines[1]:find("TreeStars"))
assert(not lines[1]:find("Fur") and not lines[1]:find("Unused"))
pass(lines,receiver)
receiver.tick(10,guest,remote)
assert(#made==2 and not remoteSuit.bVisible and not remoteSlots[0].bVisible and not remoteSlots[1].bVisible)
local byModel={}
for _,c in ipairs(made) do byModel[c.skel]=c end
assert(byModel[suit.skel].mat.CustomColor1.R==.33 and byModel[stars.skel].mat.CustomColor1.R==.87)
receiver.tick(11,guest,remote)
assert(#made==2 and made[1].bVisible and made[2].bVisible)
sender.tick(12,guest,nil)
pass(lines,receiver)
receiver.tick(12,guest,remote)
assert(remoteSlots[0].bVisible and remoteSlots[0].skel==gOriginal[0].skel)
assert(not made[1].bVisible and not made[2].bVisible and remote.Mesh.bVisible and suit.bVisible)
print("Full costume layers, empty slots, proxy re-use, removal and owner isolation passed")
