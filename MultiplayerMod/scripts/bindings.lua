-- Local only. Register each chord once. A UE4SS callback may only queue an ID.
return function(base,changed,notice)
    local B={page=1,rows={
        {"Quick panel",0x2d},{"Ping",4},{"+999 coins",49},{"Auto cheer",50},
        {"Decorations",51},{"Outfits",52},{"Sync inventory",53},{"Flight",54},
        {"Noclip",55},{"Turbo",56},{"Performance",57},{"Return",48},
        {"Rise",33},{"Descend",34},{"100 coins",0},{"1000 coins",0},
        {"Fill cheer",0},{"Summon",0},{"All towns",0},{"Free shopping",0},
        {"Unlimited lights",0},{"Walk speed",0},{"Time of day",0}
    }}
    local choices={[0]="Unbound",[4]="Middle mouse",[5]="Mouse 4",[6]="Mouse 5",[45]="Insert",
        [33]="Page Up",[34]="Page Down",[36]="Home",[35]="End",[46]="Delete"}
    for i=48,57 do choices[i]=string.char(i) end
    for i=65,90 do choices[i]=string.char(i) end
    for i=96,105 do choices[i]="Num "..(i-96) end
    for i=1,12 do if i~=5 and i~=6 then choices[111+i]="F"..i end end
    local pads={}
    for _,name in ipairs({"FACE_BUTTON_TOP","FACE_BUTTON_RIGHT","FACE_BUTTON_BOTTOM","FACE_BUTTON_LEFT",
        "LEFT_SHOULDER","RIGHT_SHOULDER","LEFT_THUMBSTICK","RIGHT_THUMBSTICK","DPAD_UP","DPAD_DOWN","DPAD_LEFT","DPAD_RIGHT"}) do
        local key=Key and Key["GAMEPAD_"..name]
        if type(key)=="number" and not choices[key] then
            pads[key]=true
            choices[key]="Pad "..name:gsub("FACE_BUTTON_",""):gsub("_"," ")
        end
    end
    local function ctrl(i) return i>=3 and i<=12 end
    local path=base.."luttnet.keys"
    local keys,registered={},{}
    local function valid(i,k)
        return B.rows[i] and choices[k]
    end
    local function conflict(i,k,t)
        if k==0 then return end
        for j,v in pairs(t) do
            if j~=i and v==k and (pads[k] or ctrl(j)==ctrl(i)) then return j end
        end
    end
    local function defaults()
        for i,r in ipairs(B.rows) do keys[i]=r[2] end
    end
    defaults()
    local f=io.open(path,"r")
    if f then
        local temp,ok={},true
        for i=1,#B.rows do
            local k=tonumber(f:read("*l"))
            if not valid(i,k) or conflict(i,k,temp) then ok=false;break end
            temp[i]=k
        end
        f:close()
        if ok then keys=temp end
    end
    local function write()
        local file=io.open(path,"w")
        if not file then notice("Unable to save controls");return end
        for _,v in ipairs(keys) do file:write(v,"\n") end
        file:close()
    end
    function B.label(i)
        local k=keys[i]
        return (ctrl(i) and k~=0 and not pads[k] and "Ctrl + " or "")..choices[k]
    end
    function B.choose(i,k)
        if not valid(i,k) then return false end
        if k~=0 and registered[k]==false then notice("Key unavailable");return false end
        local other=conflict(i,k,keys)
        if other then notice("Already used by "..B.rows[other][1]);return false end
        keys[i]=k
        B.capture,B.pressed,B.pending=nil,nil,nil
        write()
        changed()
        return true
    end
    function B.reset()
        defaults()
        B.capture,B.pressed,B.pending=nil,nil,nil
        write()
        changed()
    end
    function B.cancel()
        B.capture,B.pressed,B.pending=nil,nil,nil
    end
    function B.take()
        if B.capture then
            if B.pressed then
                local k=B.pressed
                B.pressed=nil
                B.choose(B.capture,k)
            end
            return
        end
        local v=B.pending
        B.pending=nil
        return v
    end
    local function hook(k,mode)
        local function down()
            if B.capture then B.pressed=k;return end
            for i,v in ipairs(keys) do
                if k==v and (pads[k] or (ctrl(i) and (mode==2 or mode==1 and B.open))
                    or (not ctrl(i) and mode==0)) then
                    if not B.pending then B.pending=i end
                    return
                end
            end
        end
        if mode==0 then return pcall(RegisterKeyBind,k,down) end
        local mods={ModifierKey.CONTROL}
        if mode==2 then mods[2]=ModifierKey.SHIFT end
        return pcall(RegisterKeyBind,k,mods,down)
    end
    -- Install unused key listeners only when rebinding. No re-registration
    -- on travel, reconnect, closing the panel or resetting defaults.
    local function ensure(k)
        if k==0 or registered[k] then return end
        registered[k]=hook(k,0)
        if not pads[k] and ModifierKey then hook(k,1);hook(k,2) end
    end
    for _,k in ipairs(keys) do ensure(k) end
    function B.listen(i)
        if not B.rows[i] then return end
        for k in pairs(choices) do ensure(k) end
        B.capture,B.pressed,B.pending=i,nil,nil
        changed()
    end
    return B
end
