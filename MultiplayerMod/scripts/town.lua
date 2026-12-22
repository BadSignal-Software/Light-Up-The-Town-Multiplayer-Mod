-- Per-connection plans. Only the host seeds a location. Edits survive travel
-- in either direction, including a peer arriving before the host.
return function(api)
    local T={}
    local clearing={}
    local maps,role,localMap,view,work,active,seq,staging
    local function valid(name)
        return type(name)=="string" and #name<=80 and name:match("^[%w_ %-]+$") and name~="-"
    end
    local function guid(g)
        return g and #g<=47 and g~="0:0:0:0" and g:match("^%-?%d+:%-?%d+:%-?%d+:%-?%d+$")
    end
    local function decode(payload)
        if not payload or payload:find("[\r\n]") then return end
        local f=api.split(payload)
        if #f<19 or not guid(f[1]) or not f[2]:match("^/Game/Blueprints/") then return end
        for i=3,16 do if not tonumber(f[i]) then return end end
        return f
    end
    local function zone(key)
        if not maps[key] then maps[key]={rows={},edits={},throws={},removing={},ack={}} end
        return maps[key]
    end
    function T.start(mode)
        clearing={}
        maps,role,localMap,view,work,active,seq,staging={},mode,nil,{},{},false,0,nil
        if mode=="host" or mode=="join" then api.send("TOWN2\t"..mode) end
    end
    T.start(nil)
    function T.ready() return active end
    function T.host() return role=="host" end
    function T.leave()
        localMap,view,work,clearing=nil,{},{},{}
    end
    local function put(key,g,value)
        local z=zone(key)
        if role=="join" or not z.seeded then z.edits[g]=value end
        z.rows[g]=value or nil
        if localMap==key then work[g]=true end
    end
    local function publish(key,z)
        seq=seq+1
        local lines={}
        for _,row in pairs(z.rows) do lines[#lines+1]=row end
        local tag=key.."\t"..seq
        api.send("BEGIN2\t"..tag.."\t"..#lines)
        for _,row in ipairs(lines) do api.send("ROW2\t"..tag.."\t"..row) end
        api.send("END2\t"..tag)
    end

    local function reconcile(z)
        work,clearing={},{}
        for g,row in pairs(view) do
            if not z.rows[g] or not api.same(row,z.rows[g]) or (z.stale and z.stale[g]) then clearing[g]=true end
        end
        z.stale=nil
        -- Detach the entire affected subtree before replacing a parent.
        local changed=true
        while changed do
            changed=false
            for g,row in pairs(view) do
                if not clearing[g] and clearing[api.split(row)[17]] then
                    clearing[g],changed=true,true
                end
            end
        end
        for g in pairs(z.rows) do work[g]=true end
    end
    function T.enter(key,entries)
        if not active or not valid(key) then return false end
        local z=zone(key)
        local rows={}
        for _,e in ipairs(entries) do
            local row=table.concat(e.fields,"\t")
            if not decode(row) or rows[e.g] then api.log("invalid or duplicate decoration %s",e.g); return false end
            rows[e.g]=row
            if role=="join" and e.stale then
                z.stale=z.stale or {}
                z.stale[e.g]=true
            end
        end
        localMap,view,work,clearing=key,rows,{},{}
        if role=="host" then
            if not z.seeded then
                for g,row in pairs(rows) do z.rows[g]=row end
                for g,row in pairs(z.edits) do z.rows[g]=row or nil end
                z.seeded=true
            end
            publish(key,z)
        end
        if z.seeded then reconcile(z)
        else z.requestAt=os.clock()+2 end
        return true
    end
    function T.resend()
        if not localMap then return end
        if role=="host" then publish(localMap,zone(localMap))
        else api.send("REQUEST2\t"..localMap) end
    end
    -- Ordered acknowledgements fence off guest physics updates which
    -- were already on their way when the host removed the decoration.
    local function removed(z,key,g)
        z.ack[g]=nil
        api.send("ACK\t"..g.."\tremoved\t"..key)
    end
    function T.edit(g,row)
        if not active or not localMap or not guid(g) then return end
        local z=zone(localMap)
        -- Before the host first visits, an existing guest decoration must
        -- never become a placement merely because its physics changed.
        if role=="join" and not z.rows[g] and (view[g] or not row or
            (api.saved and api.saved(g))) then return end
        if row and not decode(row) then return end
        -- A confirmed local removal wins over a queued echo of the placement.
        -- Snapshot clearing is performed under the manager's replay guard.
        if clearing[g] or (work[g] and row) then return end
        local saved=row and row:gsub("\tthrow$","")
        if role=="host" then
            if row then z.removing[g]=nil
            else z.removing[g]={due=os.clock()+.4,tries=0} end
        end
        put(localMap,g,saved or false)
        view[g],work[g]=saved or nil,nil
        api.send("EDIT2\t"..localMap.."\t"..(row or ("-\t"..g)))
    end
    function T.receive(line)
        local kind,key,body=line:match("^(%w+)\t([^\t]+)\t?(.*)$")
        if kind=="TOWN2" then
            if (role=="host" and key=="join") or (role=="join" and key=="host") then
                active=true
                api.log("town sync ready (%s)",role)
            end
            return true
        end
        if kind=="ACK" and active and role=="host" and guid(key) then
            local map=body:match("^removed\t(.+)$")
            if map and maps[map] then maps[map].removing[key]=nil;return true end
            return false
        end
        if not active or not valid(key) then return false end
        if kind=="EDIT2" then
            local g=body:match("^%-\t(.+)$")
            local f=not g and decode(body)
            if not guid(g) and not f then return true end
            g=g or f[1]
            local z=zone(key)
            if role=="host" and f and z.removing[g] then return true end
            if role=="join" and f and z.edits[g]==false then return true end
            if role=="join" then
                if f or z.edits[g]==false then z.ack[g]=nil
                elseif localMap==key then z.ack[g]=true
                else removed(z,key,g) end
            end
            if role=="host" and not f and not z.rows[g] then
                -- A duplicate delete still acknowledges the guest's tombstone.
                api.send(line)
                return true
            end
            local saved=f and body:gsub("\tthrow$","")
            put(key,g,saved or false)
            if role=="host" then
                api.send(line) -- acknowledge and order simultaneous edits
            else
                z.edits[g]=nil
            end
            if localMap==key then work[g]="live" end
            z.throws[g]=localMap==key and f and f[21]=="throw" or nil
            return true
        end
        if kind=="REQUEST2" and role=="host" then
            if maps[key] and maps[key].seeded then publish(key,maps[key]) end
            return true
        end
        if role~="join" then return false end
        local id,data=body:match("^(%d+)\t?(.*)$")
        if kind=="BEGIN2" then
            staging=nil
            local n=tonumber(data)
            if id and n and n>=0 and n<=50000 and n%1==0 then
                staging={key=key,id=id,n=n,rows={},count=0}
            end
            return true
        end
        if kind~="ROW2" and kind~="END2" then return false end
        local b=staging
        if not b or b.key~=key or id~=b.id then staging=nil; return true end
        if kind=="ROW2" then
            local f=decode(data)
            if not f or b.rows[f[1]] or b.count>=b.n then staging=nil; return true end
            b.rows[f[1]],b.count=data,b.count+1
            return true
        end
        staging=nil
        if b.n~=b.count then return true end
        local z=zone(key)
        z.rows,z.seeded=b.rows,true
        for g,row in pairs(z.edits) do z.rows[g]=row or nil end
        if key==localMap then reconcile(z) end
        api.log("host map %s received (%d decorations)",key,b.count)
        return true
    end
    function T.busy() return next(clearing)~=nil or next(work)~=nil end
    function T.step(held)
        if not localMap then return end
        local z=zone(localMap)
        if role=="join" and not z.seeded and z.requestAt and os.clock()>=z.requestAt then
            z.requestAt=os.clock()+5
            T.resend()
        end
        if role=="host" and next(z.removing) then
            local now=os.clock()
            for g,request in pairs(z.removing) do
                if now>=request.due then
                    if request.tries>=4 then
                        api.log("unconfirmed removal %s on %s",g,localMap)
                        z.removing[g]=nil
                    else
                        api.send("EDIT2\t"..localMap.."\t-\t"..g)
                        request.tries=request.tries+1
                        request.due=now+request.tries*.65
                    end
                    break
                end
            end
        end
        -- Remove obsolete children first and place missing parents first.
        if next(clearing) then
            local parent={}
            for g in pairs(clearing) do parent[api.split(view[g])[17]]=true end
            for g in pairs(clearing) do
                if not parent[g] and g~=held then
                    if api.remove(g) then
                        view[g],clearing[g]=nil,nil
                        if z.ack[g] then removed(z,localMap,g) end
                    end
                    return
                end
            end
            return
        end
        local fallback
        local triedRemove=false
        for g in pairs(work) do
            local row=z.rows[g]
            if g~=held then
                local before=view[g]
                if row==before or (row and before and api.same(before,row)) then
                    if not row and z.ack[g] then
                        if api.cancel and not api.cancel(g) then return end
                        removed(z,localMap,g)
                    end
                    if row~=before and api.refine then api.refine(row) end
                    view[g]=row
                    work[g],z.throws[g]=nil,nil
                elseif not row then
                    local child=false
                    for h,old in pairs(view) do
                        if h~=g and work[h] and api.split(old)[17]==g then child=true; break end
                    end
                    if child then fallback=g
                    elseif not triedRemove then
                        triedRemove=true
                        if api.remove(g) then
                            work[g],view[g]=nil,nil
                            if z.ack[g] then removed(z,localMap,g) end
                            return
                        end
                        -- A deferred destroy should not stop unrelated placements.
                    end
                else
                    local f=decode(row)
                    if f and not work[f[17]] then
                        if z.throws[g] then f[21]="throw"; z.throws[g]=nil end
                        -- Only an unknown parent on a live edit gets the
                        -- short grace period. A snapshot may still be building.
                        api.place(f,work[g]=="live",z.rows[f[17]]~=nil)
                        view[g],work[g]=row,nil
                        return
                    end
                    fallback=g
                end
            end
        end
        if fallback and not triedRemove and not work[held] then
            -- Break cyclic parent links through the ordinary placement queue.
            local row=z.rows[fallback]
            if row then api.place(decode(row))
            elseif not api.remove(fallback) then return end
            if not row and z.ack[fallback] then removed(z,localMap,fallback) end
            work[fallback],view[fallback]=nil,row
        end
    end
    return T
end
