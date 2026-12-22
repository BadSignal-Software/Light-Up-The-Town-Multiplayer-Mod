-- Starter coat fallback plus a per-section wardrobe snapshot. No writes to the wardrobe, game instance or local pawn.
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
    -- UE4SS map callbacks wrap both the key and the value. Plain tables
    -- (including byte keys starting at zero) already contain the objects.
    local function unpackParam(v)
        local ok,result=pcall(function() return v:get() end)
        if ok then return result end
        return v
    end
    local function entries(map,visit)
        if not map then return end
        if type(map.ForEach)=="function" then
            map:ForEach(function(k,v) return visit(unpackParam(k),unpackParam(v)) end)
        elseif type(map)=="table" then
            for k,v in pairs(map) do if visit(k,v) then break end end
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
        -- The actor's Mesh is Bean's fur/body, not the clothing. The
        -- per-character manager holds the component spawned for each slot.
        local manager
        pcall(function() manager=actor.CustomClothingManager end)
        if not api.valid(manager) then
            pcall(function()
                local klass=StaticFindObject("/Game/Blueprints/Clothing/CustomClothingManager.CustomClothingManager_C")
                if api.valid(klass) then manager=actor:GetComponentByClass(klass) end
            end)
        end
        if api.valid(manager) then
            pcall(function()
                entries(manager.SectionToMeshMap,function(_,mesh) return inspect(mesh) end)
            end)
            if not component then pcall(function() inspect(manager.Mesh_Body) end) end
            if not component then pcall(function() inspect(manager.ClothingMesh_Body) end) end
        end
        if not component then
            pcall(function() each(actor:GetComponentsByTag(cls,FName("ClothingMesh_Body")),inspect) end)
        end
        if component then return component,form end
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
        -- A material created by the wardrobe may not expose its parent.
        local ok,i=pcall(function() return c:GetMaterialIndex(FName("Coat")) end)
        if ok and type(i)=="number" and i>=0 and i<c:GetNumMaterials() then return i,c:GetMaterial(i) end
    end
    local function rgb(c)
        return string.format("%.5f,%.5f,%.5f",c.R,c.G,c.B)
    end
    local colors={"CustomColor1_5_87122BFA4224797534E40DAD772824E5",
        "CustomColor2_7_3AC69886451E7083673AC499A1522894","CustomColor3_9_8E64F3EE4947C5324EEFFA873C424850"}
    local choiceKeys={"Color1_7_2CA0666F490B1E8092E29194D9C91D4C",
        "Color2_8_F88F4BC7459DD31F68F9D7A6346474DB","Color3_9_D5BC757044E0DDA65F5748BFEFB88955"}
    local palette
    local function readPalette(save)
        if palette then return palette end
        local asset=save.ColorPalette
        if not api.valid(asset) then
            asset=api.asset("/Game/Blueprints/Clothing/ColorPalette_Default.ColorPalette_Default")
        end
        if not api.valid(asset) then return end
        -- The game stores zero-based indices. Copy plain RGB strings, never
        -- keep references into a reflected array across frames or travel.
        local array=asset.Colors
        local result={}
        if type(array)=="table" and type(array.ForEach)~="function" then
            local first=array[0] and 0 or 1
            for i=first,#array do result[i-first]=rgb(array[i]) end
        else
            local i=0
            each(array,function(value)
                result[i]=rgb(value)
                i=i+1
            end)
        end
        if result[0] then palette=result end
        return palette
    end
    local outfit=api.look and require("wardrobe")(api,entries,readPalette,colors,choiceKeys)
    local zero="0.00000,0.00000,0.00000"
    local function savedCoat()
        local gi=FindFirstOf("GameInstance_LUTT_C")
        if not api.valid(gi) or not api.valid(gi.CurrentUserSave) then return end
        local save=gi.CurrentUserSave
        local selected,defaults
        entries(save.ClothingSectionToSlotMap,function(_,entry)
            local id=api.path(entry.ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76)
            for form in pairs(forms) do
                if id==path(form,4) then
                    selected,defaults=form,{}
                    for i,key in ipairs(colors) do defaults[i]=rgb(entry[key]) end
                    return true
                end
            end
        end)
        if not selected then return end
        -- Customisations are keyed by the equipped clothing asset, not
        -- by the body-section enum. The slot RGBs may still be defaults.
        local indices
        entries(save.ClothingCustomizations,function(item,choice)
            if api.path(item)~=path(selected,4) then return end
            indices={}
            for i,key in ipairs(choiceKeys) do indices[i]=tonumber(choice[key]) end
            return true
        end)
        local lookup=indices and readPalette(save)
        local parts={}
        for i=1,3 do
            local color=lookup and lookup[indices[i]] or defaults[i]
            parts[i]="Color"..i.."="..color
        end
        -- An uninitialised slot has three zero vectors and no palette choice.
        -- Keep legitimate black choices when backed by the player's palette.
        if not (lookup and lookup[indices[1]]) and defaults[1]==zero and
            defaults[2]==zero and defaults[3]==zero then return nil,selected end
        return "COAT\t"..selected.."\t"..table.concat(parts,"\t")
    end
    local function capture(pawn)
        local ok,saved,empty=pcall(savedCoat)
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
        local hasColor=false
        for _,part in ipairs(parts) do if part:sub(-#zero)~=zero then hasColor=true end end
        if not hasColor then
            if empty then return "COAT\t"..empty.."\tdefault" end
            return
        end
        table.sort(parts)
        return "COAT\t"..form.."\t"..table.concat(parts,"\t")
    end
    local wanted,last,deadline,nextPoll,material,component,applied,warnings
    local aliases={}
    local hidden,menuPoll=nil,0
    local handOutfit
    function C.travel()
        if outfit then outfit.reset() end
        -- Preserve only plain colour data across travel, never a material or pawn.
        palette,material,component,applied,hidden,handOutfit=nil,nil,nil,nil,nil,nil
        nextPoll,menuPoll,deadline=0,0,0
    end
    function C.reset()
        if outfit then outfit.reset() end
        palette=nil
        hidden,menuPoll=nil,0
        handOutfit=nil
        wanted,last,deadline,nextPoll,material,component,applied,warnings=nil,nil,0,0,nil,nil,nil,{}
    end
    C.reset()
    function C.receive(f)
        if outfit and f[1]=="slots" then return outfit.receive(f) end
        if not forms[f[1]] or #f<2 or #f>9 then return end
        local params={}
        local default=#f==2 and f[2]=="default"
        for i=2,default and 1 or #f do
            local name,r,g,b=f[i]:match("^([%w _%-]+)=([%d.]+),([%d.]+),([%d.]+)$")
            if not name or #name>48 or not name:lower():find("colou?r") then return end
            r,g,b=tonumber(r),tonumber(g),tonumber(b)
            if not r or not g or not b or math.max(r,g,b)>16 then return end
            params[name]={R=r,G=g,B=b,A=1}
        end
        if default and wanted and wanted.form==f[1] then return end
        wanted={form=f[1],params=params,key=table.concat(f,"\t")}
    end
    local function apply(proxy,pawn)
        if not wanted or not api.valid(proxy) or not api.safe(proxy) or
            proxy:GetAddress()==pawn:GetAddress() then return end
        local c,form,seen=body(proxy)
        if not c then return "remote starter body not found: "..seen end
        if c:GetOwner():GetAddress()~=proxy:GetAddress() then return "body belongs to another actor" end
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
        -- A repeat COAT packet must not keep respawning the held mesh.
        if handOutfit~=wanted.key then
            handOutfit=wanted.key
            if api.refreshHands then api.refreshHands(false) end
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
        if applied~=wanted.key then
            local expected=wanted.params.Color1
            if expected then
                local ok,actual=pcall(function() return rgb(material:K2_GetVectorParameterValue(FName("CustomColor1"))) end)
                if ok and actual~=rgb(expected) then return "colour readback mismatch: "..actual end
            end
            api.log("coat applied %s %s",wanted.form,expected and rgb(expected) or "named colours")
            applied=wanted.key
        end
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
            if not open and api.refreshHands then api.refreshHands(true) end
            if api.valid(held) then held:SetActorHiddenInGame(open) end
        end
    end
    function C.tick(now,pawn,proxy,held)
        local good,err=pcall(preview,now,pawn,proxy,held)
        if not good then warn(err) end
        if hidden then return end
        if now<nextPoll or not api.valid(pawn) then return end
        nextPoll=now+0.5
        local complete=false
        if outfit then
            local success,value=pcall(outfit.capture,pawn,now)
            complete=success and value
            if outfit.active() then
                local applied,err=pcall(outfit.apply,proxy,pawn)
                if not applied then warn(err) end
            end
        end
        if complete then
            if not outfit.active() then local _,err=pcall(apply,proxy,pawn); warn(err) end
            return
        end
        local ok,line,why=pcall(capture,pawn)
        if ok and line and line:match("\tdefault$") and last and
            line:match("^COAT\t(%w+)")==last:match("^COAT\t(%w+)") then line=last end
        if not ok then warn(line)
        elseif not line then warn(why or "no local starter coat colours")
        elseif line~=last or now>=deadline then
            if line~=last then api.log("coat sent %s",line) end
            api.send(line)
            last,deadline=line,now+5
        end
        if outfit and outfit.active() then return end
        local _,reason=pcall(apply,proxy,pawn)
        warn(reason)
    end
    return C
end
