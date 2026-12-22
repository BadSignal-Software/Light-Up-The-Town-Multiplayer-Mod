-- Session-only changes. Never retain a component or TArray wrapper between ticks.
return function(api,catalog,report)
    local M={}
    local valid=api.valid
    local saved,targets,checked={}, {}, {}
    local function put(group,obj,key,value)
        if not valid(obj) then return end
        local old=obj[key]
        if type(old)~=type(value) then return end
        local path=obj:GetFullName():gsub("^%S+%s+","")
        if path:find("Default__",1,true) then return end
        local k=path.."|"..key
        local row=saved[k]
        if not row or row.id~=obj:GetAddress() then
            row={group=group,path=path,id=obj:GetAddress(),key=key,old=old}
            saved[k]=row
        end
        local desired=group=='lights' and math.min(100000,row.old*4) or value
        if old~=desired then obj[key]=desired end
        row.value=desired
        return obj[key]==desired
    end
    local function restore(group)
        for k,t in pairs(saved) do
            if not group or group==t.group then
                pcall(function()
                    local obj=StaticFindObject(t.path)
                    if valid(obj) and obj:GetAddress()==t.id and obj[t.key]==t.value then obj[t.key]=t.old end
                end)
                saved[k]=nil
            end
        end
        checked[group or "all"]=nil
    end
    -- Only existing numeric properties on the actual shop data/manager.
    -- No guessed function signatures and no writes to class defaults.
    local function properties(o,names,fn)
        if not valid(o) then return end
        o:GetClass():ForEachProperty(function(prop)
            local key=prop:GetFName():ToString()
            local id=key:lower():gsub("[ _]","")
            if names[id] then fn(key) end
        end)
    end
    local prices={price=true,cost=true,coinprice=true,coincost=true,purchaseprice=true,shopprice=true}
    local unlimited={unlimitedlights=true,unlimitedstringlights=true,infinitecable=true,disablelightlimit=true}
    local limits={maxlights=true,maxlightcount=true,maxstringlength=true,maxcablelength=true,
        maxlightlength=true,lightlimit=true,maxnumberoflights=true,maxstringlights=true}
    local function shop()
        local count=0
        for _,path in ipairs(catalog) do
            local obj=StaticFindObject(path)
            if valid(obj) and obj:GetFullName():gsub("^%S+%s+","")==path then
                pcall(properties,obj,prices,function(k)
                    if type(obj[k])=="number" and obj[k]>=0 and put("shop",obj,k,0) then count=count+1 end
                end)
            end
        end
        return count
    end
    local function lights(p)
        local count=0
        local function inspect(obj)
            pcall(properties,obj,unlimited,function(k)
                if type(obj[k])=="boolean" and put("unlimited",obj,k,true) then count=count+1;M.unlimited=true end
            end)
            pcall(properties,obj,limits,function(k)
                if type(obj[k])=="number" and obj[k]>0 and obj[k]<100000 then
                    if put("lights",obj,k,obj[k]) then count=count+1 end
                end
            end)
        end
        inspect(p)
        inspect(FindFirstOf("BP_DecorationManager_C"))
        return count
    end
    -- Some maps expose no time controller. Adjust existing movable world
    -- lights only, keeping the original settings for Auto and disconnect.
    local sky,lighting=nil,{}
    local looks={
        day={1.25,1,.94,.82},evening={.65,1,.52,.26},
        night={.16,.34,.46,1},snowy={1.05,.78,.90,1}
    }
    local function remember(o)
        local name=o:GetFullName()
        if name:find("Default__",1,true) or not name:find(":PersistentLevel.",1,true) then return end
        local rec={id=o:GetAddress(),path=name:gsub("^%S+%s+","")}
        return rec
    end
    local function lightingPreset(mode)
        local v=looks[mode]
        if not v then return false end
        local count=0
        local function apply(o,isSky)
            if not valid(o) or o.Mobility==0 or o.bVisible==false or o.bHiddenInGame then return end
            local rec=remember(o)
            if not rec then return end
            local intensity=o.Intensity
            if type(intensity)~="number" or intensity<=0 or intensity>200000 then return end
            local color=o:GetLightColor()
            rec.color={R=color.R,G=color.G,B=color.B,A=color.A or 1}
            rec.intensity=intensity
            rec.isSky=isSky
            if not isSky and o.Mobility==2 and o.K2_GetComponentRotation and o.K2_SetWorldRotation then
                local rot=o:K2_GetComponentRotation()
                rec.rotation={Pitch=rot.Pitch,Yaw=rot.Yaw,Roll=rot.Roll}
            end
            lighting[#lighting+1]=rec
            o:SetIntensity(intensity*v[1])
            if rec.rotation then
                local elevation={day=-52,evening=-11,night=-24,snowy=-34}
                o:K2_SetWorldRotation({Pitch=elevation[mode],Yaw=rec.rotation.Yaw,Roll=rec.rotation.Roll},false,{},true)
            end
            local tint={R=v[2],G=v[3],B=v[4],A=1}
            if isSky then o:SetLightColor(tint) else o:SetLightColor(tint,true) end
            count=count+1
        end
        for _,cls in ipairs({"DirectionalLightComponent","SkyLightComponent"}) do
            for _,c in ipairs(FindAllOf(cls) or {}) do
                if #lighting<8 then pcall(apply,c,cls=="SkyLightComponent") end
            end
        end
        if mode=="snowy" then
            local function snow(o)
                if not valid(o) then return end
                local rec=remember(o)
                if not rec then return end
                local name=rec.path:lower()
                if not (name:find("snowfall") or name:find("snowflake") or name:find("snowweather")) then return end
                if o:IsActive() then return end
                rec.snow=true
                lighting[#lighting+1]=rec
                o:Activate(false)
                count=count+1
            end
            for _,o in ipairs(FindAllOf("NiagaraComponent") or {}) do
                if #lighting<12 then pcall(snow,o) end
            end
        end
        return count>0
    end
    local function undoLighting()
        for _,rec in ipairs(lighting) do
            pcall(function()
                local o=StaticFindObject(rec.path)
                if not valid(o) or o:GetAddress()~=rec.id then return end
                if rec.snow then o:Deactivate()
                else
                    o:SetIntensity(rec.intensity)
                    if rec.rotation then o:K2_SetWorldRotation(rec.rotation,false,{},true) end
                    if rec.isSky then o:SetLightColor(rec.color) else o:SetLightColor(rec.color,true) end
                end
            end)
        end
        lighting={}
    end
    local function skies(mode)
        -- Require a matching native reset before changing a sky controller.
        for _,class in ipairs({"BP_TimeOfDay_C","BP_Sky_C","BP_Sky_Sphere_C","BP_WeatherManager_C","BP_LightingManager_C"}) do
            local o=FindFirstOf(class)
            if valid(o) then
                local methods={}
                o:GetClass():ForEachFunction(function(f)
                    local key=f:GetFName():ToString()
                    local n=key:lower():gsub("[ _]","")
                    if n=="resettimeofday" or n=="setauto" or n=="set"..mode or n=="settimeofday"..mode then
                        local empty=true
                        f:ForEachProperty(function() empty=false end)
                        if empty then methods[n]=key end
                    end
                end)
                local reset=methods.resettimeofday or methods.setauto
                local action=methods["settimeofday"..mode] or methods["set"..mode]
                if reset and action then
                    local path,id=o:GetFullName():gsub("^%S+%s+",""),o:GetAddress()
                    sky={path=path,id=id,reset=reset}
                    o[action](o)
                    return true
                end
            end
        end
    end
    local function resetSky()
        undoLighting()
        local rec=sky
        sky=nil
        if rec then
            local o=StaticFindObject(rec.path)
            if valid(o) and rec.id==o:GetAddress() then o[rec.reset](o) end
        end
    end
    function M.reset()
        restore()
        pcall(resetSky)
        targets,checked={},{}
        M.shop,M.lights,M.sky,M.preset,M.unlimited=nil,nil,nil,nil,nil
    end
    function M.update(r,p,now,map)
        local id=tostring(p:GetAddress()).."|"..tostring(map)
        if targets.pawn~=id then M.reset();targets.pawn=id end
        if targets.speed~=r.speed then
            restore("speed")
            local movement=p.CharacterMovement
            if r.speed==1 or (valid(movement) and type(movement.MaxWalkSpeed)=="number" and
                movement.MaxWalkSpeed>0 and put("speed",movement,"MaxWalkSpeed",movement.MaxWalkSpeed*r.speed)) then
                targets.speed=r.speed
            end
        end
        for _,group in ipairs({"shop","lights"}) do
            if not r[group] then
                if targets[group] then
                    restore(group);targets[group]=nil
                    if group=="lights" then restore("unlimited");M.unlimited=nil end
                end
            elseif not targets[group] or now>=targets[group] then
                targets[group]=now+5
                local n=group=="shop" and shop() or lights(p)
                if not checked[group] and n==0 then report(group=="shop" and "Shop prices unavailable" or "Light limit unavailable") end
                checked[group]=true
                M[group]=n>0
            end
        end
        if targets.sky~=r.sky then
            pcall(resetSky)
            targets.sky=r.sky
            M.preset=false
            M.sky=r.sky=="auto" or skies(r.sky) or false
            if not M.sky then
                M.preset=lightingPreset(r.sky)
                M.sky=M.preset
                if not M.sky then undoLighting();report("Sky control unavailable on this map")
                else report("Using map lighting preset") end
            end
        end
    end
    -- Only allow map rows from the possessed player's own map widget.
    local function mapRows(p)
        local rows={}
        local ref=p.MapRef
        local ui=valid(ref) and ref.MapWidget
        if not valid(ui) or ui.BypassButtonFunctionality then return rows end
        for _,w in ipairs(FindAllOf("UI_MapLocation_C") or {}) do
            if valid(w) then
                local tree=w:GetOuter()
                local o=valid(tree) and tree:GetOuter()
                if valid(o) and o:GetAddress()==ui:GetAddress() then
                    local name=w.MapLocationRow.RowName:ToString()
                    if name~="None" and #name<=80 and name:match("^[%w_ %-]+$") then rows[name]=w end
                end
            end
        end
        return rows,ui
    end
    function M.towns(save,p)
        local rows=mapRows(p)
        if not next(rows) then return false end
        local out={}
        save.UnlockedLocations:ForEach(function(_,v)
            local name=v:get()
            if type(name)~="string" then name=name:ToString() end
            out[#out+1]=name
            rows[name]=nil
        end)
        assert(#out==#save.UnlockedLocations)
        for k in pairs(rows) do out[#out+1]=k end
        save.UnlockedLocations=out
        report("Map locations available    "..#out)
        return true
    end
    function M.summon(job,p,map)
        if p["Cinematic Mode"] or p.CanMove==false and not job.requested then return end
        if map==job.map then
            if p.CanMove==false then return end
            local a=job.point
            local ok=p:K2_SetActorLocation({X=a.X+100,Y=a.Y,Z=a.Z+8},false,{},true)
            if ok~=false then report("Joined host");return true end
        elseif not job.selected and map~="TutHome" and job.map~="TutHome" then
            if not job.requested and p.CanOpenMap then
                job.requested=true
                p:SwitchPlayerMode(2,false)
                return
            end
            local rows,ui=mapRows(p)
            local button=rows[job.map]
            if valid(button) and button:GetIsEnabled() and ui:IsVisible() then
                job.selected=true
                ui:LocationButtonPressed(button)
            end
        end
    end
    return M
end
