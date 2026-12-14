-- In-game lobby and transport state. Only the installed helper name and mod
-- directory enter the launch command. All input travels through data files.
return function(base, log, gameplayReady, direct)
    local R={phase="idle",role="-",peer="-",code="-",ping="-",remotePing="-",ticket="-",
        name="Player",notice="",untilTime=0, revision=0}
    local messages={
        idle="Ready to play", connecting="Connecting to the relay...", created="Room created",
        requested="Waiting for host approval", request="Someone wants to join",
        paired="Room joined. Load your save to play.", ready="Waiting for the other player to load",
        playing="Both players are ready", left="Your friend left the room",
        kicked="Guest removed", declined="Join request declined", ended="The host ended the session",
        expired="Room expired after 10 minutes", timeout="Join request timed out",
        full="Room is full", invalid="Room not found. Check the six digits.",
        capacity="The relay is full", busy="Relay busy. Try again in a minute.",
        backup="Backup failed. Wait for autosave, then retry.", config="Check room_url.txt",
        offline="Relay unavailable. Please try again.", retry="Connection lost. Reconnecting...",
        closed="Disconnected", copied="Room code copied", clipboard="Copy failed. Use the code shown.",
        version="Both players need the current mod."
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
        R.notice=msg
        R.untilTime=os.time()+5
    end
    function R.setName(value)
        value=(value or ""):match("^%s*(.-)%s*$")
        if #value<1 or #value>18 or value:find("[^a-zA-Z0-9 _%-]") then
            R.notify("Use 1-18 letters, digits, spaces, - or _")
            return false
        end
        if not write("room.name",value) then R.notify("Cannot save your name");return false end
        R.name=value
        return true
    end
    local saved=read("room.name")
    if #saved>0 and #saved<=18 and not saved:find("[^a-zA-Z0-9 _%-]") then R.name=saved end
    local id,liveAt,seenAt,lastSerial,lastStatus,startedAt
    local function heartbeat(now)
        if now==liveAt then return end
        local ok,loaded=pcall(gameplayReady)
        if write("room.live",id.."\t"..(ok and loaded and "play" or "menu")) then liveAt=now end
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
        R.start()
        local line=id.."\t"..cmd
        if cmd=="host" or cmd=="join" then
            if R.phase~="idle" then return false end
            line=line.."\t"..R.name.."\t"..(code or "-")
        else
            line=line.."\t"..R.ticket
        end
        if read("room.command")~="" then R.notify("Please wait a moment");return false end
        if not write("room.pending",line) or not os.rename(base.."room.pending",base.."room.command") then
            R.notify("Cannot write to the mod folder");return false
        end
        if cmd=="host" or cmd=="join" then
            R.role=cmd
            R.phase="connecting";R.revision=R.revision+1
        end
        return true
    end
    function R.poll()
        if not id then return end
        local now=os.time()
        heartbeat(now)
        local status=read("room.status")
        if status~="" and status~=lastStatus then
            local f={}
            for part in (status.."\t"):gmatch("(.-)\t") do f[#f+1]=part end
            if #f==11 and f[1]==id then
                lastStatus=status
                if R.phase~=f[2] or R.peer~=f[6] or R.code~=f[4] or R.ticket~=f[11] then
                    R.revision=R.revision+1
                end
                R.phase,R.role,R.code,R.peer,R.ping,R.remotePing,R.ticket=f[2],f[3],f[4],f[6],f[7],f[8],f[11]
                if f[9]~=lastSerial then
                    lastSerial=f[9]
                    local event=f[10]
                    local msg=messages[event]
                    if event=="kicked" and R.role~="host" then msg="Removed by the host" end
                    if event=="request" then msg=R.peer.." wants to join. Open Multiplayer." end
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
                local f=io.open(base.."luttnet_in.txt","ab")
                if f then f:write("BYE\n");f:close() end
            end
            R.phase,R.role,R.code,R.peer,R.ticket="idle","-","-","-","-"
            R.revision=R.revision+1
            id=nil
        end
    end
    return R
end

