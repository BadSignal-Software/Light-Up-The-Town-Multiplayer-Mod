-- In-game lobby and transport state. Only the installed helper name and mod
-- directory enter the launch command. All input travels through data files.
return function(base, log, gameplayReady, direct)
    local R={phase="idle",role="-",peer="-",code="-",ping="-",remotePing="-",ticket="-",
        name="Player",notice="",untilTime=0, revision=0}
    local messages={
        checkpoint="Checkpoint unavailable. Update both mods and retry.", steam="Open Steam and sign in to play", listed="Room list updated",
        promoted="You are now the host", visibility="Room visibility updated",
        banned="Room ban applied", idle="Ready to play", connecting="Connecting to the relay...", created="Room created",
        requested="Waiting for host approval", request="Someone wants to join",
        joined="In the lobby. Waiting for the host.", paired="Opening multiplayer save...", ready="Waiting for the other player to load",
        playing="Both players are ready", left="Your friend left the room",
        kicked="Guest removed", declined="Join request declined", ended="The host ended the session",
        expired="Room expired after 10 minutes", timeout="Join request timed out",
        full="Room is full", invalid="Room not found. Check the six digits.",
        capacity="The relay is full", busy="Relay busy. Try again in a minute.",
        backup="Backup failed. Wait for autosave, then retry.", config="Check room_url.txt",
        offline="Relay unavailable. Please try again.", retry="Connection lost. Reconnecting...",
        interrupted="Room connection lost. Check who is hosting before rejoining.",
        syncfile="Can't access local sync files. Check room_error.txt.",
        closed="Disconnected", copied="Room code copied", clipboard="Copy failed. Use the code shown.",
        version="Version mismatch. Check the relay and both mods."
    }
    local function read(file)
        local f=io.open(base..file,"rb")
        if not f then return "" end
        local line=f:read("*l") or ""
        f:close()
        return (line:gsub("\r$",""))
    end
    local function write(file,value)
        local f=io.open(base..file,"wb")
        if not f then return false end
        local ok=f:write(value,"\n")
        f:close()
        return ok~=nil
    end
    function R.notify(msg)
        if msg=="100% CHEER!" then R.cheerAt=os.clock() end
        R.notice=msg
        R.untilTime=os.time()+5
    end
    local root=(os.getenv("LOCALAPPDATA") or "").."/LightUpTheTown/Saved/SaveGames/LUTTSlots/"
    R.visibility="private"
    R.tags=read("room.tags")~="off"
    R.list={}
    function R.toggle()
        R.tags=not R.tags
        write("room.tags",R.tags and "on" or "off")
        R.revision=R.revision+1
    end
    function R.catalog()
        local file=io.open(root.."room.catalog","rb")
        if not file then return end
        local time=tonumber(file:read("*l"))
        local entries={}
        for i=1,3 do
            local world,used,min=(file:read("*l") or ""):match("^([a-f0-9%-]+)\t(%d+)\t(%d+)")
            if world and (world=="-" or (#world==32 and world:match("^[a-f0-9]+$"))) and tonumber(used)<=253402300799 then
                entries[i]={key=world,used=tonumber(used),minutes=min,index=i}
            end
        end
        file:close()
        if not time or math.abs(os.time()-time)>5 or not entries[1] or not entries[2] or not entries[3] then return end
        table.sort(entries,function(a,b)
            if a.used==b.used then return a.index<b.index end
            return a.used>b.used
        end)
        return entries
    end
    local pending,active,joined,sequence,titleSince,leaving
    local lastCheer
    -- Save Manager replaces CompletedFlags from the host checkpoint. Preserve
    -- just Nora's local tutorial choice for a return to the same street.
    local function cheerFile(world)
        if world and #world==32 and world:match("^[a-f0-9]+$") then return "room.cheer-"..world end
    end
    function R.rememberCheer(done)
        local file=cheerFile(active)
        if not file or active~=R.world then return end
        local value=done and "yes" or "no"
        if lastCheer~=file..value and write(file,value) then lastCheer=file..value end
    end
    local function localCheckpoint(world)
        local wire=R.checkpoint
        local file=cheerFile(world)
        local prefix,flags,maps=wire:match("^(Suburb01|%x+|)([^|]+)(|[^|]+)$")
        if not file or not prefix then return wire end
        local done=read(file)
        if done~="yes" and done~="no" then return wire end
        local keep={}
        for flag in flags:gmatch("[^,]+") do
            if flag~="-" and flag~="Has_CheerMeter" then keep[#keep+1]=flag end
        end
        if done=="yes" then keep[#keep+1]="Has_CheerMeter" end
        local result=prefix..(#keep>0 and table.concat(keep,",") or "-")..maps
        if #result<=16000 and #keep<=512 then return result end
        return wire
    end
    function R.inSession()
        return active and active==R.world and joined and not leaving and not R.onTitle
            and (R.phase=="playing" or (R.phase=="solo" and R.role=="host"))
    end
    function R.loadingSave()
        return R.phase=="loading" or (R.phase=="solo" and not joined and (pending~=nil or active~=nil))
    end
    local function request(action,world,exit,index)
        sequence=(sequence or 0)+1
        local nonce=os.time()..tostring(math.floor(os.clock()*1000))..sequence
        local f=io.open(root.."room.pending","wb")
        if not f then return false end
        local written=f:write(os.time()," ",nonce," ",action," ",world," ",index or R.role=="host" and R.slot or 0,action=="restore" and ("\t"..localCheckpoint(world)) or "")
        local closed=f:close()
        if not written or not closed then return false end
        os.remove(root.."room.request")
        if not os.rename(root.."room.pending",root.."room.request") then return false end
        pending={nonce=nonce,world=world,action=action,exit=exit,time=os.time()}
        return true
    end
    local function currentSlot(index,key)
        for _,s in ipairs(R.catalog() or {}) do
            if s.index==index and s.key==key then return true end
        end
        R.notify("Save list changed. Choose again.")
        R.revision=R.revision+1
        return false
    end
    function R.deleteSlot(slot)
        if pending or active or R.phase~="idle" or slot.key=="-" then return end
        if not currentSlot(slot.index,slot.key) then return false end
        if not request("delete",slot.key,nil,slot.index) then R.notify("Cannot contact Save Manager");return false end
        R.deleting=true
        return true
    end
    function R.leave(cmd)
        if pending then R.notify("Waiting for Save Manager");return end
        if active then
            if not request("flush",active,cmd) then R.notify("Save unavailable. Use Save Game.") end
        else R.command(cmd) end
    end
    function R.save(native)
        if R.role~="host" or (R.phase~="playing" and R.phase~="solo") or
            not active or active~=R.world or leaving or pending then
            R.notify("Wait for the multiplayer save to be ready")
            return false
        end
        local ok,saved=pcall(native)
        if not ok or not saved then R.notify("Use Save Game in the pause menu");return false end
        -- Allow the native pause handler to finish writing before asking the
        -- manager to copy the active multiplayer world. Never switch slots.
        pending={action="manual",world=active,time=os.time(),start=os.clock()}
        R.notify("Saving multiplayer game...")
        return true
    end
    local function expired(p,now)
        if now-p.time<=10 then return false end
        if p.exit or p.action=="delete" or p.action=="flush" or now-p.time>180 then return true end
        -- Save Manager consumes the request before loading the level. Allow
        -- an in-progress load to finish, but fail a request nobody picked up.
        local file=io.open(root.."room.request","rb")
        if file then file:close();return true end
        return false
    end
    local function saves(now,world)
        if pending and pending.action=="manual" then
            if now-pending.time<2 and os.clock()-pending.start<1 then return end
            local w=pending.world
            pending=nil
            if w~=active or not request("flush",w) then
                R.notify("Could not confirm the multiplayer save")
            end
        end
        if pending then
            local f=io.open(root.."room.reply","rb")
            local line=f and f:read("*l") or ""
            if f then f:close() end
            local p=pending
            if line==p.nonce.." ok" then
                pending=nil
                if p.action=="delete" then
                    R.deleting=nil
                    R.slot,R.choice=nil,nil
                    R.revision=R.revision+1
                    R.notify("Multiplayer save removed")
                elseif p.exit then
                    if R.phase~="idle" and R.command(p.exit) then leaving=true end
                elseif p.action=="flush" then
                    R.notify("Multiplayer game saved")
                    if R.phase=="idle" then active=nil end
                elseif world==p.world then active=world
                elseif R.phase=="idle" then request("flush",p.world,"EXIT") end
            elseif line==p.nonce.." failed" or expired(p,now) then
                pending=nil
                if p.action=="delete" then
                    R.deleting=nil
                    R.revision=R.revision+1
                elseif p.action~="flush" and not p.exit and R.phase~="idle" then R.command("EXIT") end
                R.notify("Save unavailable. Check Save Manager.")
                return
            end
        end
        if R.phase=="idle" then
            if active and not leaving and not pending and not request("flush",active,"EXIT") then
                R.notify("Save unavailable. Use Save Game.")
            end
            active,joined,titleSince,leaving=nil,nil,nil,nil
        elseif world~="-" and not active and not pending and R.phase~="retry" and R.phase~="connecting" then
            if R.role=="join" and (not R.checkpoint or R.checkpoint=="-") then R.command("EXIT");R.notify(messages.checkpoint);return end
            if not request(R.role=="join" and "restore" or "open",world) then R.command("EXIT");R.notify("Update Save Manager") end
        end
    end
    local id,liveAt,seenAt,lastSerial,lastStatus,startedAt
    local function heartbeat(now)
        if now==liveAt then return end
        local ok,loaded=true,false
        if active then ok,loaded=pcall(gameplayReady) end
        if ok and loaded and active then joined=true end
        if ok and joined and R.onTitle and not loaded and not pending and not leaving and R.phase~="loading" then
            titleSince=titleSince or now
            if now-titleSince>=2 then R.leave("EXIT") end
        else titleSince=nil end
        if write("room.live",id.."\t"..(active and ((ok and loaded and "play" or "opened").."\t"..active) or "menu")) then liveAt=now end
    end
    local function launch()
        local dir=base:gsub("/","\\"):gsub("\\$","")
        if dir=="" or dir:find('["%%!\r\n]') then
            R.notify("Use Rooms.cmd in the mod folder")
            return
        end
        -- START returns immediately. The helper has no console input.
        local ok,result=pcall(os.execute,'start "" /b /d "'..dir..'" cmd.exe /d /c Rooms.cmd')
        if not ok or not result then R.notify("Start Rooms.cmd in the mod folder") end
    end
    function R.start()
        if id then return end
        startedAt=os.time()
        id=tostring(startedAt).."-"..tostring(math.floor(os.clock()*1000))
        lastSerial,lastStatus,seenAt,liveAt=nil,nil,nil,nil
        os.remove(base.."room.command")
        heartbeat(startedAt)
        R.notify("Starting multiplayer...")
        launch()
    end
    function R.command(cmd,code)
        if (cmd=="host" or cmd=="join") and direct() then R.notify("Close the direct bridge before using rooms"); return false end
        if cmd=="join" and not (code or ""):match("^%d%d%d%d%d%d$") then
            R.notify("Enter all six digits");return false
        end
        if cmd=="host" or cmd=="join" then
            if pending or not R.catalog() then R.notify("Update Save Manager or wait a moment");return false end
            if cmd=="host" and R.slot and R.slot~=0 and not currentSlot(R.slot,code) then return false end
            R.slot=cmd=="host" and R.slot or 0
        end
        R.start()
        local line=id.."\t"..cmd
        if cmd=="host" or cmd=="join" then
            if R.phase~="idle" then return false end
            line=line.."\t"..R.visibility.."\t"..(code or "-")
        else
            line=line.."\t"..R.ticket
        end
        if read("room.command")~="" then R.notify("Please wait a moment");return false end
        if not write("room.pending",line) or not os.rename(base.."room.pending",base.."room.command") then
            R.notify("Cannot write to the mod folder");return false
        end
        if cmd=="list" then R.list={};R.first=1;R.revision=R.revision+1 end
        if cmd=="host" or cmd=="join" then
            R.role=cmd
            R.phase="connecting";R.revision=R.revision+1
        end
        return true
    end
    function R.poll()
        local now=os.time()
        if not id then
            if pending then saves(now,"-") end
            return
        end
        heartbeat(now)
        local status=read("room.status")
        if status~="" and status~=lastStatus then
            local f={}
            for part in (status.."\t"):gmatch("(.-)\t") do f[#f+1]=part end
            if (#f==13 or #f==14) and f[1]==id then
                R.checkpoint=f[14]
                lastStatus=status
                if R.name~=f[5] or R.role~=f[3] or (f[3]=="host" and f[4]~="-" and R.visibility~=f[12]) then R.revision=R.revision+1 end
                -- Idle/list responses describe the helper, not the pending host form.
                R.name,R.world=f[5],f[13]
                if f[3]=="host" and f[4]~="-" then R.visibility=f[12] end
                if R.phase~=f[2] or R.peer~=f[6] or R.code~=f[4] or R.ticket~=f[11] then
                    R.revision=R.revision+1
                end
                R.phase,R.role,R.code,R.peer,R.ping,R.remotePing,R.ticket=f[2],f[3],f[4],f[6],f[7],f[8],f[11]
                if f[9]~=lastSerial then
                    lastSerial=f[9]
                    local event=f[10]
                    if event=="listed" then
                        R.list={}
                        local file=io.open(base.."room.list","rb")
                        if file and file:read("*l")==id then
                            for row in file:lines() do
                                local code,name=row:match("^(%d%d%d%d%d%d)\t(.+)$")
                                if code then table.insert(R.list,{code=code,name=name}) end
                            end
                        end
                        if file then file:close() end
                        R.revision=R.revision+1
                    end
                    local msg=messages[event]
                    if event=="banned" and R.role~="host" then msg="Banned from this room" end
                    if event=="kicked" and R.role~="host" then msg="Removed by the host" end
                    if event=="request" then msg=R.peer.." wants to join. Open Multiplayer." end
                    if event=="joined" and R.role=="host" then msg=R.peer.." joined the lobby" end
                    if event=="playing" then msg=R.peer.." joined the game" end
                    if event~="idle" then R.notify(msg or "Room updated") end
                end
            end
        end
        -- The helper refreshes its status even when contents are unchanged.
        local beat=read("room.beat")
        if beat:sub(1,#id+1)==id.."\t" and beat~=R.beat then R.beat=beat;seenAt=now end
        if now-(seenAt or startedAt)>25 then
            R.notify("Helper stopped. Check room_start_error.txt.")
            if R.phase=="playing" then
                local f=io.open(base.."luttnet_in.txt","wb")
                if f then f:write("BYE\n");f:close() end
            end
            R.phase,R.role,R.code,R.peer,R.ticket="idle","-","-","-","-"
            R.revision=R.revision+1
            R.world,R.list,R.checkpoint="-",{},nil
            id=nil
        end
        saves(now,R.world or "-")
    end
    return R
end

