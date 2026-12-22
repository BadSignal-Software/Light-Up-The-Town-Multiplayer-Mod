-- Only serialise plain values. Asset names and material instances on one PC
-- aren't necessarily the ones picked by a Blueprint on the other PC.
return function(api)
    local A={}
    local function pathOK(p)
        if type(p)~="string" or #p>220 or p:find("//",1,true) then return false end
        local dir,package,object=p:match("^/Game/([%w_ /%-]+)/([%w_ %-]+)%.([%w_ %-]+)$")
        return package and package==object and
            (dir:match("^Meshes/") or dir:match("^ChristmasTown/") or dir:match("^Materials/")
            or dir:match("^Clothing/") or dir:match("^Decorations/") or dir:match("^Textures/")
            or dir:match("^Blueprints/Clothing/") or dir:match("^Blueprints/Decorations/")
            or dir:match("^Blueprints/DecorationData/") or dir:match("^Blueprints/Items/"))
    end
    A.pathOK=pathOK
    -- UE4SS can return either a Lua array or a reflected TArray. Only
    -- inspect the owner's components, never items attached by other actors.
    function A.components(actor,kind,visit)
        local cls=StaticFindObject("/Script/Engine."..kind.."MeshComponent")
        if not api.valid(cls) then return end
        local count=0
        local function inspect(c)
            if count>=32 then return true end
            count=count+1
            pcall(function()
                if api.valid(c) and c:GetOwner():GetAddress()==actor:GetAddress() then visit(c) end
            end)
        end
        local function scan(list)
            if type(list.ForEach)=="function" then
                list:ForEach(function(_,v) return inspect(v:get()) end)
            else
                for i=1,math.min(#list,32) do inspect(list[i]) end
            end
        end
        pcall(function() scan(actor:K2_GetComponentsByClass(cls)) end)
        if count==0 then pcall(function() scan(actor:GetComponentsByClass(cls)) end) end
    end
    function A.gift(name)
        local n=(name or ""):lower()
        return n:find("present",1,true) or n:find("gift",1,true) or n:find("parcel",1,true)
    end
    -- A present can expose a hidden default cube as DecStaticMesh while
    -- a different box is actually rendered. Choose the visible variant
    -- on each PC, ignoring decoration helpers and separate bows.
    function A.box(actor,default)
        local best,score=default,0
        local function inspect(c)
            if not api.valid(c) or c.bVisible==false or c.bHiddenInGame==true then return end
            local path=api.path(c.StaticMesh)
            if not pathOK(path) then return end
            local name=path:match("%.([^%.]+)$"):lower()
            if name:find("_bow") or name:find("ribbon") or name:find("collision") then return end
            local rank=(A.gift(name) and 8 or A.gift(path) and 5 or 1)
                +(name:find("box") and 2 or 0)+(c==default and 1 or 0)
            if rank>score then best,score=c,rank end
        end
        pcall(inspect,default)
        A.components(actor,"Static",inspect)
        return best
    end
    function A.asset(p,kind)
        if not pathOK(p) then return end
        local obj=api.asset(p)
        if not api.valid(obj) then return end
        local class=api.class(obj)
        if class==kind or (kind=="Material" and class=="MaterialInstanceConstant") then return obj end
    end
    local function parameter(name)
        if type(name)~="string" or #name>48 or not name:match("^[%w_ %-]+$") then return end
        local n=name:lower()
        return n:find("colou?r") or n:find("tint") or n:find("ribbon") or n:find("wrap")
            or n:find("pattern") or n:find("variant") or n:find("palette")
            or n:find("shape") or n:find("style") or n:find("gift") or n:find("present")
            or n:find("paper") or n:find("bow") or n:find("primary") or n:find("secondary")
    end
    local function overrides(mat,out,kind)
        local rows=mat[kind=="v" and "VectorParameterValues" or kind=="t" and "TextureParameterValues" or "ScalarParameterValues"]
        if not rows or type(rows.ForEach)~="function" then return end
        rows:ForEach(function(_,ref)
            if #out>=9 then return true end
            local item=ref:get()
            local name=item.ParameterInfo.Name:ToString()
            if not parameter(name) then return end
            local v=item.ParameterValue
            if kind=="v" then
                out[#out+1]=string.format("v%s=%.5f,%.5f,%.5f,%.5f",name,v.R,v.G,v.B,v.A or 1)
            elseif kind=="t" then
                local p=api.path(v)
                if pathOK(p) and api.class(v)=="Texture2D" then out[#out+1]="t"..name.."="..p end
            else out[#out+1]=string.format("s%s=%.5f",name,v) end
        end)
    end
    function A.capture(comp,mesh)
        local chunks={pathOK(mesh) and mesh or "-"}
        local ok,n=pcall(function() return comp:GetNumMaterials() end)
        if not ok or type(n)~="number" then n=0 end
        for i=0,math.min(n,8)-1 do
            local mat=comp:GetMaterial(i)
            if api.valid(mat) then
                local base=api.path(mat)
                if not pathOK(base) then
                    pcall(function()
                        local parent=mat.Parent
                        base=api.path(parent)
                        if not pathOK(base) and api.valid(parent) then base=api.path(parent.Parent) end
                    end)
                end
                local values={}
                pcall(overrides,mat,values,"v")
                pcall(overrides,mat,values,"s")
                pcall(overrides,mat,values,"t")
                table.sort(values)
                if pathOK(base) or #values>0 then
                    table.insert(values,1,i..":"..(pathOK(base) and base or "-"))
                    chunks[#chunks+1]=table.concat(values,";")
                end
            end
        end
        local line=table.concat(chunks,"|")
        -- An unsupported parameter on a single layer must never make
        -- the receiving machine reject the entire outfit.
        if line~="-" and #line<=4096 and A.decode(line) then return line end
        if pathOK(mesh) then return mesh end
    end
    function A.decode(line)
        if type(line)~="string" or #line>4096 then return end
        local mesh=line:match("^([^|]+)")
        if mesh~="-" and not pathOK(mesh) then return end
        local d={mesh=mesh,slots={},key=line}
        for chunk in line:gmatch("|([^|]+)") do
            local i,base=chunk:match("^([0-7]):([^;]+)")
            if not i or (base~="-" and not pathOK(base)) then return end
            i=tonumber(i)
            if d.slots[i] then return end
            local m={base=base,params={}}
            for part in chunk:gmatch(";([^;]+)") do
                local kind,name,data=part:match("^([vst])([^=]+)=(.+)$")
                if not parameter(name) or #m.params>=9 then return end
                if kind=="t" then
                    if not pathOK(data) then return end
                    m.params[#m.params+1]={name=name,texture=data}
                else
                    local a={}
                    for s in data:gmatch("[^,]+") do
                        local x=tonumber(s)
                        if not x or not (math.abs(x)<=256) then return end
                        a[#a+1]=x
                    end
                    if #a~=(kind=="v" and 4 or 1) then return end
                    m.params[#m.params+1]={name=name,value=kind=="v" and {R=a[1],G=a[2],B=a[3],A=a[4]} or a[1]}
                end
            end
            d.slots[i]=m
        end
        return d
    end
    -- Apply to the visible copy only. Do not modify a shared material or
    -- retain a UObject reference in a queued appearance.
    function A.materials(comp,d,colors)
        if not next(d.slots) and not colors then return {} end
        local count=math.min(8,comp:GetNumMaterials())
        if count==0 then return end
        local addresses={}
        for i=0,count-1 do
            local slot=d.slots[i]
            local current=comp:GetMaterial(i)
            local base=current
            if slot and slot.base~="-" then
                base=A.asset(slot.base,"Material")
                if not base then return end
            end
            if api.valid(base) and (colors or (slot and #slot.params>0)) then
                local mid=comp:CreateDynamicMaterialInstance(i,base,FName("None"))
                if not api.valid(mid) then return end
                if colors then
                    for k,value in pairs(colors) do
                        for _,prefix in ipairs({"Color","Color0","CustomColor"}) do
                            mid:SetVectorParameterValue(FName(prefix..k),value)
                        end
                    end
                end
                for _,par in ipairs(slot and slot.params or {}) do
                    if par.texture then
                        local texture=A.asset(par.texture,"Texture2D")
                        if texture then mid:SetTextureParameterValue(FName(par.name),texture) end
                    elseif type(par.value)=="number" then
                        mid:SetScalarParameterValue(FName(par.name),par.value)
                    else
                        local channel=par.name:lower():match("colou?r[ _]*0?([123])$")
                        local choice=channel and colors and colors[tonumber(channel)]
                        mid:SetVectorParameterValue(FName(par.name),choice or par.value)
                    end
                end
            elseif base and base~=current then comp:SetMaterial(i,base) end
            local m=comp:GetMaterial(i)
            if api.valid(m) then addresses[i]=m:GetAddress() end
        end
        return addresses
    end
    function A.matches(comp,addresses)
        if not addresses then return false end
        for i,address in pairs(addresses) do
            local m=comp:GetMaterial(i)
            if not api.valid(m) or m:GetAddress()~=address then return false end
        end
        return true
    end
    return A
end
