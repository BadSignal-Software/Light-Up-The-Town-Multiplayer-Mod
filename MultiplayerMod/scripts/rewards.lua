-- BP_CoinExplosion creates physics pickups on the host. Stream the mesh
-- transforms, not a spawn command. Only the normal pickup ledger awards coins.
return function(api)
    local R,visuals={},{}
    local nextScan,refresh,last,frame,expires,burstUntil
    local function destroy(v)
        if api.valid(v.actor) then pcall(function() v.actor:K2_DestroyActor() end) end
    end
    function R.reset()
        for _,v in pairs(visuals) do destroy(v) end
        R.full=false
        visuals,nextScan,refresh,last,frame,expires,burstUntil={},0,0,"",nil,0,0
    end
    R.reset()
    -- The HUD can reach the threshold independently on both PCs. Suppress
    -- only the guest's new explosion instance, before its BeginPlay spawn loop.
    -- Never touch the class defaults, ordinary map pickups or a solo game.
    function R.explosion(actor)
        if not api.valid(actor) then return end
        if not actor:GetFullName():match(":PersistentLevel%.BP_CoinExplosion_C_%d+$") then return end
        if not api.guest() then
            nextScan,burstUntil=0,os.clock()+5
            return
        end
        local count=actor["Number Of Coins"]
        if type(count)=="number" and count>0 then actor["Number Of Coins"]=0 end
    end
    if NotifyOnNewObject then
        local ok,err=pcall(NotifyOnNewObject,"/Game/Blueprints/Items/BP_CoinExplosion.BP_CoinExplosion_C",function(actor)
            pcall(R.explosion,actor)
        end)
        if not ok then api.log("coin reward hook unavailable: %s",tostring(err)) end
    end
    local function capture(now,key)
        local rows={}
        for _,coin in ipairs(FindAllOf("BP_Coin_C") or {}) do
            if api.valid(coin) and coin.UsePhysics==true and not coin.bHidden and coin.CoinCollected~=true then
                local part=coin.StaticMesh
                local id=api.guid(coin.CoinGUID)
                if api.valid(part) and id~="0:0:0:0" and not api.collected(id) then
                    -- Physics can move the mesh independently of its actor root.
                    local p,r=part:K2_GetComponentLocation(),part:K2_GetComponentRotation()
                    local scale=part.RelativeScale3D
                    rows[#rows+1]=string.format("%s,%.1f,%.1f,%.1f,%.1f,%.1f,%.1f,%.3f",
                        id,p.X,p.Y,p.Z,r.Pitch,r.Yaw,r.Roll,scale.X)
                    if #rows>=64 then break end
                end
            end
        end
        table.sort(rows)
        local data=table.concat(rows,";")
        if data~=last or (data~="" and now>=refresh) then
            api.send("CAMP2\tburst\t"..key.."\t"..(data~="" and data or "-"))
            last,refresh=data,now+0.75
        end
        nextScan=now+(now<burstUntil and 0.08 or data~="" and 0.25 or 1)
    end
    function R.receive(f,host,key,peer,now)
        if host or key=="-" or key~=peer or key~=f[2] or #f~=3 or #f[3]>8192 then return end
        local incoming,count={},0
        if f[3]~="-" then
            for row in f[3]:gmatch("[^;]+") do
                local id,data=row:match("^(%-?%d+:%-?%d+:%-?%d+:%-?%d+),(.+)$")
                if not id or #id>47 or id=="0:0:0:0" or incoming[id] or count>=64 then return end
                local v={}
                for raw in (data..","):gmatch("(.-),") do
                    local n=tonumber(raw)
                    local bound=#v<3 and 1e7 or #v<6 and 360 or 10
                    if not n or not (math.abs(n)<=bound) then return end
                    v[#v+1]=n
                end
                if #v~=7 or v[7]<=0 then return end
                incoming[id],count=v,count+1
            end
            if count==0 then return end
        end
        frame,expires=incoming,now+2.5
    end
    local function spawn(v,p,r,scale)
        local mesh=api.asset("/Game/Blueprints/Props/Coins/Coins1.Coins1")
        local cls=StaticFindObject("/Script/Engine.StaticMeshActor")
        local world=api.world()
        if not api.valid(mesh) or not api.valid(cls) or not api.valid(world) then return end
        local actor=world:SpawnActor(cls,p,r)
        if not api.valid(actor) then return end
        v.actor=actor
        actor:SetActorEnableCollision(false)
        local comp=actor.StaticMeshComponent
        comp:SetMobility(2)
        comp:SetCollisionEnabled(0)
        comp:SetStaticMesh(mesh)
        actor:SetActorScale3D({X=scale,Y=scale,Z=scale})
    end
    local function display(now)
        if now>=expires then frame=nil end
        for id,v in pairs(visuals) do
            if not frame or not frame[id] or api.collected(id) then
                destroy(v)
                visuals[id]=nil
            end
        end
        if not frame then return end
        local budget=6
        for id,n in pairs(frame) do
            if not api.collected(id) then
                local v=visuals[id] or {}
                visuals[id]=v
                local p={X=n[1],Y=n[2],Z=n[3]}
                local r={Pitch=n[4],Yaw=n[5],Roll=n[6]}
                if not api.valid(v.actor) then
                    if budget>0 and now>=(v.retry or 0) then
                        budget,v.retry=budget-1,now+0.5
                        local ok=pcall(spawn,v,p,r,n[7])
                        if not ok then destroy(v);v.actor=nil end
                    end
                elseif v.last~=n then
                    v.actor:K2_SetActorLocationAndRotation(p,r,false,{},true)
                end
                v.last=n
            end
        end
    end
    function R.tick(now,key,host,full)
        if host then
            if full and not R.full then nextScan,burstUntil=0,now+5 end
            R.full=full
            if now>=nextScan then
                nextScan=now+1
                capture(now,key)
            end
        else display(now) end
    end
    return R
end
