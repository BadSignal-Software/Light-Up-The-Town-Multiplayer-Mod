-- Progress is a union of persistent IDs, never a stream of balance increments.
-- Only accept GUIDs and game data assets for explicitly supported save arrays.
return function(api)
    local P = {}
    local fields = { Coins="guid", SpentCoins="guid", OwnedDecorations="asset",
        OwnedClothing="asset", OwnedClothingItems="asset", UnlockedClothing="asset",
        UnlockedClothingItems="asset", OwnedItems="asset" }
    local received, sent, nextPoll, nextHide, warned
    function P.reset()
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
        if field:find("Clothing") then return path:match("^Clothing/ClothingItems/") and name:match("^CL_") end
        return (path:match("^DecorationData/") or path:match("^Decorations/") or path:match("^Items/")) and name:match("^DS_")
    end
    function P.receive(field, id)
        if not validKey(field, id) then return end
        received[field] = received[field] or {}
        received[field][id] = true
    end
    local function inspect(save, field)
        local arr = save[field]
        if not arr then return end
        local values, keys = {}, {}
        arr:ForEach(function(_, el)
            local value = el:get()
            if fields[field] == "guid" then
                local k = api.guid(value)
                values[#values+1], keys[k] = api.parse(k), true
            else
                assert(api.valid(value), "unresolved asset")
                values[#values+1], keys[api.path(value)] = value, true
            end
        end)
        assert(#values == #arr, "incomplete read")
        return { values=values, keys=keys }
    end
    local function merge(save, field, data, spent)
        local values, keys = data.values, data.keys
        sent[field] = sent[field] or {}
        for id in pairs(keys) do
            if not sent[field][id] and validKey(field,id) then
                api.send("OWN\t"..field.."\t"..id)
                sent[field][id] = true
            end
        end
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
        data.keys = result.keys
        api.log("progress %s count %d -> %d", field, count, #values)
    end
    local function hide(coins)
        for _, a in ipairs(FindAllOf("BP_Coin_C") or {}) do
            if api.valid(a) then
                local matched = false
                a:GetClass():ForEachProperty(function(pr)
                    local name = pr:GetFName():ToString()
                    if pr:GetClass():GetFName():ToString()=="StructProperty" then
                        local ok, id = pcall(function() return api.guid(a[name]) end)
                        if ok and coins[id] then matched = true end
                    end
                end)
                if matched then
                    a:SetActorEnableCollision(false)
                    a:SetActorHiddenInGame(true)
                end
            end
        end
    end
    local function describe(obj, label)
        if warned[label] then return end
        warned[label] = true
        obj:GetClass():ForEachProperty(function(pr)
            local n = pr:GetFName():ToString()
            local k = n:lower()
            if k:find("cloth") or k:find("owned") or k:find("unlock") or k:find("coin") or k:find("guid") then
                api.log("progress schema %s.%s %s",label,n,pr:GetClass():GetFName():ToString())
            end
        end)
    end
    local function poll(now)
        if now < nextPoll then return end
        nextPoll = now + 0.5
        local gi = FindFirstOf("GameInstance_LUTT_C")
        if not api.valid(gi) then return end
        local save = gi.CurrentUserSave
        if not api.valid(save) then return end
        pcall(describe, save, "Save_User")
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
                if kind == "guid" then
                    for id in pairs(data.keys) do if validKey(field,id) then coins[id]=true end end
                end
            end)
            if not ok then warn(field,err) end
        end
        if now >= nextHide and next(coins) then
            nextHide = now + 1
            local ok, err = pcall(hide,coins)
            if not ok then warn("pickup",err) end
        end
    end
    function P.tick(now)
        local ok, err = pcall(poll,now)
        if not ok then warn("poll",err) end
    end
    return P
end
