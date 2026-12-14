-- Two starter bodies only. No writes to the wardrobe, game instance or local pawn.
return function(api)
    local C = {}
    local root = "/Game/Blueprints/Clothing/ClothingItems/Body/"
    local forms = {
        coat={"0Default/","DefaultOutfitBody","MI_CL_BodyDefault","CI_Body_DEFAULT"},
        sweater={"Default_SweaterVersion/","DefaultCoat_SweaterVersion","MI_CL_DefaultCoatSweaterVersion","CL_DefaultCoatSweaterVersion"}
    }
    local function path(form,i)
        local f=forms[form]
        return root..f[1]..f[i].."."..f[i]
    end
    -- Engine return values may be plain Lua arrays or reflected TArrays.
    local function each(list,visit)
        if type(list.ForEach)=="function" then
            return list:ForEach(function(_,v) return visit(v:get()) end)
        end
        if type(list)=="table" then
            for _,v in pairs(list) do if visit(v) then break end end
        else
            for i=1,#list do if visit(list[i]) then break end end
        end
    end
    local function body(actor)
        local cls=StaticFindObject("/Script/Engine.SkeletalMeshComponent")
        local component,form
        local seen={}
        local function inspect(c)
            if not api.valid(c) then return end
            local mesh
            pcall(function() mesh=c:GetSkeletalMeshAsset() end)
            if not api.valid(mesh) then pcall(function() mesh=c.SkeletalMeshAsset end) end
            if not api.valid(mesh) then pcall(function() mesh=c.SkeletalMesh end) end
            if not api.valid(mesh) then return end
            local id=api.path(mesh)
            seen[#seen+1]=id
            for k in pairs(forms) do
                if id==path(k,2) then component,form=c,k; return true end
            end
        end
        -- An unavailable method can return an empty placeholder without raising.
        pcall(function() each(actor:K2_GetComponentsByClass(cls),inspect) end)
        if not component then pcall(function() each(actor:GetComponentsByClass(cls),inspect) end) end
        if not component then pcall(function() inspect(actor.Mesh) end) end
        return component,form,table.concat(seen,", ",1,math.min(#seen,6))
    end
    local function slot(c)
        for i=0,c:GetNumMaterials()-1 do
            local m=c:GetMaterial(i)
            if api.valid(m) then
                local id=api.path(m)
                local parent
                pcall(function() parent=api.path(m.Parent) end)
                for k in pairs(forms) do
                    if id==path(k,3) or parent==path(k,3) then return i,m end
                end
            end
        end
    end
    local function rgb(c)
        return string.format("%.5f,%.5f,%.5f",c.R,c.G,c.B)
    end
    local colors={"CustomColor1_5_87122BFA4224797534E40DAD772824E5",
        "CustomColor2_7_3AC69886451E7083673AC499A1522894","CustomColor3_9_8E64F3EE4947C5324EEFFA873C424850"}
    -- The wardrobe selection exists even if the pawn's mesh isn't exposed.
    local function savedCoat()
        local gi=FindFirstOf("GameInstance_LUTT_C")
        if not api.valid(gi) or not api.valid(gi.CurrentUserSave) then return end
        local map=gi.CurrentUserSave.ClothingSectionToSlotMap
        local line
        local function visit(entry)
            local id=api.path(entry.ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76)
            for form in pairs(forms) do
                if id==path(form,4) then
                    local parts={}
                    for i,key in ipairs(colors) do parts[i]="Color"..i.."="..rgb(entry[key]) end
                    line="COAT\t"..form.."\t"..table.concat(parts,"\t")
                    return true
                end
            end
        end
        if type(map.ForEach)=="function" then
            map:ForEach(function(_,v)
                local ok,entry=pcall(function() return v:get() end)
                return visit(ok and entry or v)
            end)
        else
            for _,entry in pairs(map) do if visit(entry) then break end end
        end
        return line
    end
    local function capture(pawn)
        local ok,saved=pcall(savedCoat)
        if ok and saved then return saved end
        local c,form,seen=body(pawn)
        if not c then return nil,"no starter slot or mesh: "..seen..(ok and "" or tostring(saved)) end
        local _,mat=slot(c)
        local parts={}
        -- Mirror the actual named colour overrides when available.
        pcall(function()
            each(mat.VectorParameterValues,function(item)
                local name=item.ParameterInfo.Name:ToString()
                if name:lower():find("colou?r") and name:match("^[%w _%-]+$") and #name<=48 and #parts<8 then
                    parts[#parts+1]=name.."="..rgb(item.ParameterValue)
                end
            end)
        end)
        if #parts==0 then return end
        table.sort(parts)
        return "COAT\t"..form.."\t"..table.concat(parts,"\t")
    end
    local wanted,last,deadline,nextPoll,material,component,applied,warnings
    local aliases={}
    local hidden,menuPoll=nil,0
    function C.reset()
        hidden,menuPoll=nil,0
        wanted,last,deadline,nextPoll,material,component,applied,warnings=nil,nil,0,0,nil,nil,nil,{}
    end
    C.reset()
    function C.receive(f)
        if not forms[f[1]] or #f<2 or #f>9 then return end
        local params={}
        for i=2,#f do
            local name,r,g,b=f[i]:match("^([%w _%-]+)=([%d.]+),([%d.]+),([%d.]+)$")
            if not name or #name>48 or not name:lower():find("colou?r") then return end
            r,g,b=tonumber(r),tonumber(g),tonumber(b)
            if not r or not g or not b or math.max(r,g,b)>16 then return end
            params[name]={R=r,G=g,B=b,A=1}
        end
        wanted={form=f[1],params=params,key=table.concat(f,"\t")}
    end
    local function apply(proxy,pawn)
        if not wanted or not api.valid(proxy) or not api.safe(proxy) or
            proxy:GetAddress()==pawn:GetAddress() then return end
        local c,form,seen=body(proxy)
        if not c then return "remote starter body not found: "..seen end
        if c:GetOwner():GetAddress()~=proxy:GetAddress() then return end
        local index,current=slot(c)
        if not index and c:GetNumMaterials()==1 then index,current=0,c:GetMaterial(0) end
        if not index or not api.valid(current) then return "coat material not found" end
        local changed=form~=wanted.form
        if changed then
            local mesh=api.asset(path(wanted.form,2))
            if not api.valid(mesh) then return "mesh unavailable" end
            if not pcall(function() c:SetSkeletalMesh(mesh,false) end) then c:SetSkeletalMeshAsset(mesh) end
        end
        -- Rebind if the game's local wardrobe refresh replaced our instance.
        if changed or component~=c:GetAddress() or not api.valid(material)
            or current:GetAddress()~=material:GetAddress() then
            local base=api.asset(path(wanted.form,3))
            if not api.valid(base) then return "material unavailable" end
            aliases={}
            pcall(function()
                each(current.VectorParameterValues,function(item)
                    local n=item.ParameterInfo.Name:ToString()
                    local lower=n:lower()
                    local i=lower:match("([123])%D*$")
                    if i and lower:find("colou?r") then aliases[i]=n end
                end)
            end)
            material=c:CreateDynamicMaterialInstance(index,base,FName("None"))
            if not api.valid(material) then return "material creation failed" end
            component=c:GetAddress()
            applied=nil
        end
        for name,value in pairs(wanted.params) do
            material:SetVectorParameterValue(FName(name),value)
            local i=name:match("^Color([123])$")
            if i then
                if aliases[i] then material:SetVectorParameterValue(FName(aliases[i]),value) end
                material:SetVectorParameterValue(FName("Color0"..i),value)
                material:SetVectorParameterValue(FName("CustomColor"..i),value)
            end
        end
        if applied~=wanted.key then api.log("coat applied %s",wanted.form); applied=wanted.key end
    end
    local function warn(message)
        if message and not warnings[message] then warnings[message]=true; api.log("coat: %s",message) end
    end
    local function wardrobe()
        for _,w in ipairs(FindAllOf("UI_ClothingSelect_C") or {}) do
            if api.valid(w) and w:IsVisible() and (w:IsInViewport() or api.valid(w:GetParent())) then
                return true
            end
        end
        return false
    end
    local function preview(now,pawn,proxy,held)
        if now<menuPoll or not api.valid(proxy) or not api.safe(proxy) then return end
        menuPoll=now+0.15
        local id=proxy:GetAddress()
        if hidden~=id then hidden=nil end
        if api.valid(pawn) and id==pawn:GetAddress() then return end
        local open=wardrobe()
        if open or hidden==id then
            proxy:SetActorHiddenInGame(open)
            hidden=open and id or nil
            if api.valid(held) then held:SetActorHiddenInGame(open) end
        end
    end
    function C.tick(now,pawn,proxy,held)
        local good,err=pcall(preview,now,pawn,proxy,held)
        if not good then warn(err) end
        if hidden then return end
        if now<nextPoll or not api.valid(pawn) then return end
        nextPoll=now+0.5
        local ok,line,why=pcall(capture,pawn)
        if not ok then warn(line)
        elseif not line then warn(why or "no local starter coat colours")
        elseif line~=last or now>=deadline then
            if line~=last then api.log("coat sent %s",line) end
            api.send(line)
            last,deadline=line,now+5
        end
        local _,reason=pcall(apply,proxy,pawn)
        warn(reason)
    end
    return C
end
