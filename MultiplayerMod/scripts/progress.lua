-- Progress is a union of persistent IDs, never a stream of balance increments.
-- Only accept GUIDs and game data assets for explicitly supported save arrays.
return function(api)
    local P = {}
    local fields = { Coins="guid", SpentCoins="guid", OwnedDecorations="asset",
        OwnedClothing="asset" }
    local received, sent, nextPoll, nextHide, warned
    local refresh, resendAt, seenCoins, retryHide
    local clothingCount,checkAt
    local serial=0
    function P.testCoin()
        serial=serial+1
        -- Separate synthetic pickup per press. Use the normal shared spent ledger.
        local id=string.format("%d:%d:%d:%d",1280660564,os.time()%2147483647,
            math.random(1,2147483646),serial)
        P.receive("Coins",id)
        nextPoll=0
    end
    function P.reset()
        clothingCount,checkAt=nil,0
        refresh,resendAt,seenCoins,retryHide = {},0,{},false
        received, sent, nextPoll, nextHide, warned = {}, {}, 0, 0, {}
    end
    P.reset()
    local function warn(k, why)
        if not warned[k] then api.log("progress %s: %s", k, tostring(why)); warned[k] = true end
    end
    local function validKey(field, id)
        if not fields[field] or not id or #id > 300 then return false end
        if fields[field] == "guid" then
            if #id > 47 or id == "0:0:0:0" then return false end
            if not id:match("^%-?%d+:%-?%d+:%-?%d+:%-?%d+$") then return false end
            for n in id:gmatch("%-?%d+") do
                if tonumber(n) < -2147483648 or tonumber(n) > 4294967295 then return false end
            end
            return api.guid(api.parse(id)) == id
        end
        local path, name = id:match("^/Game/Blueprints/([%w_/]+)%.([%w_]+)$")
        if not path or path:match("([^/]+)$") ~= name then return false end
        if field=="OwnedClothing" then return path:match("^Clothing/ClothingItems/") and (name:match("^C[LI]_") or name:match("^PDA_CL_")) end
        return (path:match("^DecorationData/") or path:match("^Decorations/") or path:match("^Items/")) and name:match("^DS_")
    end
    function P.receive(field, id)
        if not validKey(field, id) then return end
        received[field] = received[field] or {}
        if not received[field][id] then nextPoll=0 end
        received[field][id] = true
    end
    local function advertise(field,id)
        sent[field] = sent[field] or {}
        if not sent[field][id] and validKey(field,id) then
            api.send("OWN\t"..field.."\t"..id)
            sent[field][id] = true
        end
    end
    local function inspect(save, field)
        local arr = save[field]
        if not arr or type(arr.ForEach) ~= "function" then return end
        local values, keys = {}, {}
        arr:ForEach(function(_, el)
            local value = el:get()
            if fields[field] == "guid" then
                local k = api.guid(value)
                values[#values+1], keys[k] = api.parse(k), true
            else
                if not api.valid(value) then return end
                values[#values+1], keys[api.path(value)] = value, true
            end
        end)
        if #values~=#arr then
            -- Streaming can leave an older slot unresolved during a
            -- purchase. Advertise known assets, never rewrite a partial list.
            if fields[field]=="asset" then for id in pairs(keys) do advertise(field,id) end end
            return
        end
        return { values=values, keys=keys }
    end
    local function merge(save, field, data, spent)
        local values, keys = data.values, data.keys
        for id in pairs(keys) do advertise(field,id) end
        local count = #values
        local changed = false
        if spent then
            local kept = {}
            for _, v in ipairs(values) do
                local id = api.guid(v)
                if spent[id] then keys[id], changed = nil, true
                else kept[#kept+1] = v end
            end
            values = kept
        end
        for id in pairs(received[field] or {}) do
            if not keys[id] and not (spent and spent[id]) then
                local value
                if fields[field] == "guid" then value = api.parse(id)
                else
                    value = api.asset(id)
                    if not api.valid(value) or api.path(value) ~= id then
                        warn(id,"asset unavailable")
                        value = nil
                    end
                end
                if value then values[#values+1] = value end
            end
        end
        if not changed and #values == count then return end
        save[field] = values
        local result = inspect(save,field)
        assert(result and #result.values == #values,"write not confirmed")
        for id in pairs(keys) do assert(result.keys[id],"lost existing entry") end
        if fields[field] == "asset" then
            for i=count+1,#values do
                local id = api.path(values[i])
                assert(result.keys[id],"purchase missing after write")
                api.log("purchase confirmed %s %s",field,id)
            end
            refresh[field] = { tries=0, done={} }
        end
        data.keys = result.keys
        api.log("progress %s count %d -> %d", field, count, #values)
    end
    -- BP_Coin declares CoinGUID. Avoid enumerating unrelated structs or
    -- keeping references to actors that can disappear during travel.
    local function hide(coins)
        for _,a in ipairs(FindAllOf("BP_Coin_C") or {}) do
            if api.valid(a) then
                local guid=a.CoinGUID or a.CoinID
                local id=guid and api.guid(guid)
                if id and coins[id] and not a.bHidden then
                    a:SetActorEnableCollision(false)
                    a:SetActorHiddenInGame(true)
                end
            end
        end
    end
    -- A save write does not run the local shop's UI update. Resolve only
    -- named, parameterless refresh methods, never purchase/equip handlers.
    local panels = {
        OwnedDecorations={"UI_PlayerHUD_C","UI_DecorationEditor_V3_C","UI_ShopBASE_C"},
        OwnedClothing={"UI_PlayerHUD_C","UI_ClothingSelect_C","UI_ShopBASE_C"}
    }
    local function updatePanel(widget, class, field, job)
        if not api.valid(widget) or not widget:IsVisible() then return end
        local key = api.path(widget)
        if job.done[key] then return end
        local methods = {}
        widget:GetClass():ForEachFunction(function(fn)
            local name = fn:GetFName():ToString()
            local normalized = name:lower():gsub("[ _]","")
            if normalized:find("refresh") or normalized:find("inventory") or
               normalized:find("owned") or normalized:find("populate") then
                local empty = true
                fn:ForEachProperty(function() empty=false; return true end)
                if empty then methods[normalized]=name end
            end
        end)
        job.done[key] = true
        local specific = field=="OwnedClothing" and "refreshclothing" or "refreshdecorations"
        local choices = {specific, "refresh"..field:lower(), "refreshinventory", "refreshitemlist", "refreshitems"}
        if class ~= "UI_PlayerHUD_C" then choices[#choices+1]="refresh" end
        for _,choice in ipairs(choices) do
            local name = methods[choice]
            if name then
                widget[name](widget)
                api.log("purchase refreshed %s.%s",class,name)
                return
            end
        end
    end

    local function refreshPurchases()
        for field,job in pairs(refresh) do
            job.tries=job.tries+1
            if job.tries==1 or job.tries==4 or job.tries==12 then
                for _,class in ipairs(panels[field]) do
                    for _,widget in ipairs(FindAllOf(class) or {}) do
                        local ok,err=pcall(updatePanel,widget,class,field,job)
                        if not ok then warn(class,err) end
                    end
                end
            end
            if job.tries>=12 then refresh[field]=nil end
        end
    end

    local function poll(now)
        if now<nextPoll and now<checkAt then return end
        checkAt=now+.09
        local gi = FindFirstOf("GameInstance_LUTT_C")
        if not api.valid(gi) then return end
        local save = gi.CurrentUserSave
        if not api.valid(save) then return end
        -- Only read the clothing count between normal ledger polls.
        -- Do not repeatedly enumerate all coins while shopping.
        if now<nextPoll then
            if not save.OwnedClothing or #save.OwnedClothing==clothingCount then return end
            local clothes=inspect(save,"OwnedClothing")
            if clothes then
                merge(save,"OwnedClothing",clothes)
                clothingCount=#save.OwnedClothing
                if refresh.OwnedClothing then refreshPurchases() end
            end
            return
        end
        nextPoll = now + 0.25
        -- Re-advertise ownership after staggered joins or a delayed save load.
        if now>=resendAt then
            sent.OwnedDecorations,sent.OwnedClothing=nil,nil
            resendAt=now+10
        end
        local coins = {}
        local spent = inspect(save, "SpentCoins")
        if not spent then return warn("SpentCoins","save field missing") end
        merge(save,"SpentCoins",spent)
        for id in pairs(spent.keys) do coins[id] = true end
        for field, kind in pairs(fields) do
            local ok, err = pcall(function()
                if field == "SpentCoins" then return end
                local data = inspect(save,field)
                if not data then return end
                merge(save, field, data, field == 'Coins' and spent.keys or nil)
                if field=="OwnedClothing" then clothingCount=#save[field] end
                if kind == "guid" then
                    for id in pairs(data.keys) do if validKey(field,id) then coins[id]=true end end
                end
            end)
            if not ok then warn(field,err) end
        end
        if next(refresh) then refreshPurchases() end
        -- Changes trigger a scan now and one more after streaming settles.
        -- Spending a previously collected coin does not create another pickup.
        for id in pairs(coins) do
            if not seenCoins[id] then
                nextHide,retryHide=now,true
                break
            end
        end
        seenCoins=coins
        if now >= nextHide and next(coins) then
            nextHide=now+(retryHide and 2 or 15)
            retryHide=false
            local ok, err = pcall(hide,coins)
            if not ok then warn("pickup",err) end
        end
    end
    function P.collected(id)
        return seenCoins[id] or (received.Coins and received.Coins[id])
            or (received.SpentCoins and received.SpentCoins[id])
    end
    function P.tick(now)
        local ok, err = pcall(poll,now)
        if not ok then warn("poll",err) end
    end
    return P
end
