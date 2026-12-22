-- Use Unreal's own distance culling. Never hide actors, change physics or edit the save.
return function(report,log)
    local D={}
    local ref="ActorRef_30_1628099C45F5C07BEFA560915FF694C4"
    local on,queue,index,nextScan=false,{},1,0
    local original,seen={},{}
    local count,warned=0,false
    local function valid(o) return o and o:IsValid() end
    local function path(o) return (o:GetFullName():gsub("^%S+%s+","")) end
    local function warn(msg)
        if not warned then log("Detail: "..tostring(msg));warned=true end
    end
    local function scan()
        local manager=FindFirstOf("BP_DecorationManager_C")
        if not valid(manager) or manager.DecorationsFullyLoaded==false then return end
        local pending,live={},{}
        manager.MasterDecorationList:ForEach(function(_,entry)
            local a=entry:get()[ref]
            if valid(a) and a.AttachmentFinalized~=false then
                local id=a:GetAddress()
                live[id]=true
                if not seen[id] then pending[#pending+1]={path(a),id} end
            end
        end)
        for id in pairs(seen) do if not live[id] then seen[id]=nil end end
        queue,index=pending,1
    end
    local function apply(a)
        local cls=StaticFindObject("/Script/Engine.MeshComponent")
        if not valid(cls) then return end
        local ok,list=pcall(function() return a:K2_GetComponentsByClass(cls) end)
        if not ok or not list then list=a:GetComponentsByClass(cls) end
        local found=false
        local function mesh(c)
            if not valid(c) or c:GetOwner():GetAddress()~=a:GetAddress() then return end
            found=true
            local distance=tonumber(c.LDMaxDrawDistance)
            local shadow=c.CastShadow==true
            local limit=4500
            if not shadow and (not distance or (distance>0 and distance<=limit)) then return end
            local key=path(c)
            local prev=original[key]
            if prev and prev.id==c:GetAddress() then return end
            local rec={id=c:GetAddress()}
            if shadow then
                local success,err=pcall(function() c:SetCastShadow(false) end)
                if success then rec.shadow=true else warn(err) end
            end
            if distance and (distance==0 or distance>limit) then
                local success,err=pcall(function() c:SetCullDistance(limit) end)
                if success then rec.distance=distance else warn(err) end
            end
            if rec.shadow or rec.distance then original[key]=rec;count=count+1 end
        end
        if type(list.ForEach)=="function" then
            list:ForEach(function(_,v) mesh(v:get()) end)
        else for i=1,#list do mesh(list[i]) end end
        if found then seen[a:GetAddress()]=true end
    end
    local function undo(key)
        local rec=original[key]
        local c=StaticFindObject(key)
        if rec and valid(c) and c:GetAddress()==rec.id then
            if rec.shadow then c:SetCastShadow(true) end
            if rec.distance then c:SetCullDistance(rec.distance) end
        end
        original[key]=nil
    end
    function D.active() return on or index<=#queue end
    function D.due() return index<=#queue or (on and os.clock()>=nextScan) end
    function D.label() return on and ("ON  "..count.." meshes") or (index<=#queue and "Restoring" or "OFF") end
    function D.toggle()
        if not on and index<=#queue then return report("Finishing restore") end
        on=not on
        queue,index,nextScan,seen,warned={},1,0,{},false
        if on then count=0;report("Local decoration detail reduced")
        else
            for k in pairs(original) do queue[#queue+1]=k end
            report("Restoring decoration detail")
        end
    end
    function D.step()
        if on and index>#queue and os.clock()>=nextScan then
            nextScan=os.clock()+12
            scan()
        end
        for i=1,(on and 6 or 32) do
            if index>#queue then break end
            local item=queue[index]
            index=index+1
            local ok,err=pcall(function()
                if not on then return undo(item) end
                local a=StaticFindObject(item[1])
                if valid(a) and a:GetAddress()==item[2] then apply(a) end
            end)
            if not ok then warn(err) end
            if index>#queue then
                log(on and ("Reduced detail: "..count.." meshes") or "Decoration settings restored")
                queue,index={},1
                if not on then original={} end
            end
        end
    end
    return D
end
