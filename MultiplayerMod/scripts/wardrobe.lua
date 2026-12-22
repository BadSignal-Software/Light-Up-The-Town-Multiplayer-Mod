-- Render equipment from the sending character's clothing components.
-- The receiver's inventory, save and locally controlled Bean stay untouched.
return function(api,entries,readPalette,keys,choices)
    local W,look={},api.look
    local wanted,applied,extra,owner,last,resend,hand
    local function section(k)
        if type(k)=="number" and k>=0 and k<64 and k%1==0 then return tostring(k) end
        if type(k)~="string" then k=k:ToString() end
        if #k<=48 then return k:match("([%w_]+)$") end
    end
    local function componentMap(a)
        local mgr=a.CustomClothingManager
        if not api.valid(mgr) then
            local cls=StaticFindObject("/Game/Blueprints/Clothing/CustomClothingManager.CustomClothingManager_C")
            if api.valid(cls) then mgr=a:GetComponentByClass(cls) end
        end
        if not api.valid(mgr) then return end
        local components={}
        entries(mgr.SectionToMeshMap,function(k,c)
            local id=section(k)
            if id and api.valid(c) and c:GetOwner():GetAddress()==a:GetAddress()
                and (not api.valid(a.Mesh) or c:GetAddress()~=a.Mesh:GetAddress()) then
                components[id]=c
            end
        end)
        return components
    end
    local function meshPath(c)
        local ok,obj=pcall(function() return c:GetSkeletalMeshAsset() end)
        if not ok or not api.valid(obj) then obj=c.SkeletalMeshAsset end
        return api.path(obj)
    end
    local function selected()
        local save=FindFirstOf("GameInstance_LUTT_C").CurrentUserSave
        local lookup,byItem,out=readPalette(save),{},{}
        entries(save.ClothingCustomizations,function(asset,v)
            local cols={}
            for i,k in ipairs(choices) do cols[i]=lookup and lookup[tonumber(v[k])] end
            byItem[api.path(asset)]=cols
        end)
        entries(save.ClothingSectionToSlotMap,function(k,entry)
            local id=section(k)
            if not id then return end
            local selected=byItem[api.path(entry.ClothingAsset_12_322E862E44D4F70FA0C86F916DA83B76)]
            local fields,valid={},false
            for i,key in ipairs(keys) do
                local col=selected and selected[i]
                if col then valid=true
                else
                    local c=entry[key]
                    col=string.format("%.5f,%.5f,%.5f",c.R,c.G,c.B)
                    if c.R~=0 or c.G~=0 or c.B~=0 then valid=true end
                end
                fields[i]=col
            end
            if valid then out[id]=table.concat(fields,",") end
        end)
        return out
    end
    function W.capture(pawn,now)
        local parts=componentMap(pawn)
        if not parts then return end
        local ok,palette=pcall(selected)
        local rows={}
        for id,c in pairs(parts) do
            local path=meshPath(c)
            if c.bVisible~=false and c.bHiddenInGame~=true then
                if not look.pathOK(path) then return end
                local encoded=look.capture(c,path)
                if not encoded then return end
                rows[#rows+1]=id.."~"..(ok and palette[id] or "-").."~"..encoded
            end
        end
        if #rows==0 or #rows>12 then return end
        table.sort(rows)
        local msg="COAT\tslots\t"..table.concat(rows,"\t")
        if #msg>24000 then return end
        if msg~=last or now>=resend then
            api.send(msg)
            last,resend=msg,now+5
        end
        return true
    end
    function W.receive(f)
        if #f<2 or #f>13 then return end
        local slots={}
        for i=2,#f do
            local id,colors,values=f[i]:match("^([%w_]+)~([%d%.,%-]+)~(.+)$")
            if not id or #id>48 or slots[id] then return end
            local d=look.decode(values)
            if not d or d.mesh=="-" then return end
            if colors~="-" then
                local rgb={}
                for field in colors:gmatch("[^,]+") do
                    local n=tonumber(field)
                    if not n or not (n>=0 and n<=16) then return end
                    rgb[#rgb+1]=n
                end
                if #rgb~=9 then return end
                d.colors={}
                for j=1,3 do
                    d.colors[j]={R=rgb[j*3-2],G=rgb[j*3-1],B=rgb[j*3],A=1}
                end
            end
            d.key=f[i]
            slots[id]=d
        end
        wanted={slots=slots,key=table.concat(f,"\t")}
    end
    function W.reset()
        wanted,applied,extra,owner,last,resend,hand=nil,{},{},nil,nil,0,nil
    end
    W.reset()
    function W.active() return wanted~=nil end
    local function add(proxy,id)
        -- A hat slot need not exist on a Bean created without a hat.
        -- Only create a visual component, never equip the local wardrobe.
        local cls=StaticFindObject("/Script/Engine.SkeletalMeshComponent")
        if not api.valid(cls) or not api.valid(proxy.Mesh) then return end
        local t={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
        local c=proxy:AddComponentByClass(cls,true,t,false)
        if not api.valid(c) or c:GetOwner():GetAddress()~=owner then return end
        extra[id]=c
        c:SetCollisionEnabled(0)
        c:K2_AttachToComponent(proxy.Mesh,FName("None"),2,2,2,false)
        c:SetLeaderPoseComponent(proxy.Mesh,true,false)
        return c
    end
    local function dress(proxy,id,c,d)
        local record=applied[id]
        if not c or meshPath(c)~=d.mesh then
            local asset=look.asset(d.mesh,"SkeletalMesh")
            if not asset then return end
            if not c then c=add(proxy,id) end
            if not c then return end
            if not pcall(function() c:SetSkeletalMesh(asset,false) end) then c:SetSkeletalMeshAsset(asset) end
            if meshPath(c)~=d.mesh then return end
            record=nil
        end
        if c.bHiddenInGame then c:SetHiddenInGame(false,false) end
        if c.bVisible==false or not record then c:SetVisibility(true,false) end
        local address=c:GetAddress()
        if record and record.id==address and record.key==d.key and look.matches(c,record.materials) then return end
        local mats=look.materials(c,d,d.colors)
        if mats then applied[id]={id=address,key=d.key,materials=mats} end
    end
    function W.apply(proxy,pawn)
        if not wanted or not api.valid(proxy) or not api.safe(proxy) or proxy:GetAddress()==pawn:GetAddress() then return end
        if owner~=proxy:GetAddress() then owner,applied,extra=proxy:GetAddress(),{},{} end
        local parts=componentMap(proxy)
        if not parts then return end
        for id,c in pairs(extra) do
            if not api.valid(c) then extra[id]=nil
            elseif parts[id] then c:SetVisibility(false,false)
            else parts[id]=c end
        end
        -- A partial load must not leave Bean without the existing outfit.
        local ready=true
        for id,d in pairs(wanted.slots) do
            local ok,err=pcall(dress,proxy,id,parts[id],d)
            if not ok or not applied[id] or applied[id].key~=d.key then ready=false end
            if not ok and W.warned~=err then W.warned=err;api.log("outfit slot %s: %s",id,tostring(err)) end
        end
        if not ready then return end
        for id,c in pairs(parts) do
            if not wanted.slots[id] and c.bVisible~=false then
                c:SetVisibility(false,false)
                applied[id]=nil
            end
        end
        if hand~=wanted.key then
            hand=wanted.key
            if api.refreshHands then api.refreshHands(false) end
        end
    end
    return W
end
