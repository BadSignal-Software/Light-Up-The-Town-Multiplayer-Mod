-- Native UMG children. Store paths, not references to disposable pause widgets.
return function(R,log)
    local N=require("native_rooms")()
    local menu,button,panel,toast,toastHost,toastMsg,screen
    local source,removing
    local clicks,labels={},{}
    local revision,scanAt,clicked=-1,0,0
    local ink="302642"
    local cream="FFF8E7"
    local mint="A6DBBC"
    local honey="FFD481"
    local lilac="E5D5FB"
    local coral="FFB4AA"
    local function valid(w)
        return w and w:IsValid()
    end
    local function path(w)
        return (w:GetFullName():gsub("^%S+%s+",""))
    end
    local function resolve(p)
        if p then
            local ok,w=pcall(StaticFindObject,p)
            if ok and valid(w) then return w end
        end
    end
    local function remove(p)
        local w=resolve(p)
        if w then w:RemoveFromParent() end
    end
    local function visible(w)
        if not valid(w) then return false end
        local v=w:GetVisibility()
        return v==0 or v==3 or v==4
    end
    local function context(w)
        if not visible(w) then return end
        local tree=w.WidgetTree
        if not valid(tree) then return end
        local root=tree.RootWidget
        if not valid(root) then return end
        local canvas=root:IsA(StaticFindObject("/Script/UMG.CanvasPanel"))
        if canvas or root:IsA(StaticFindObject("/Script/UMG.Overlay")) then
            return {host=w,tree=tree,root=root,canvas=canvas,id=path(w)}
        end
    end
    local function find(class)
        local list=FindAllOf(class) or {}
        for i=#list,1,-1 do
            local ok,ctx=pcall(function()
                local w=list[i]
                if not valid(w) or w:GetFName():ToString():match("^Default__") then return end
                if class=="Widget_Pause_C" then
                    local active,value=pcall(function() return w:IsActivated() end)
                    if active and value==false then return end
                end
                return context(w)
            end)
            if ok and ctx then ctx.pause=class=="Widget_Pause_C";return ctx end
            -- A closed pause widget can linger until the next collection.
            if class=="Widget_Pause_C" then break end
        end
    end
    local function color(hex,a)
        local function channel(i) return (tonumber(hex:sub(i,i+1),16)/255)^2.2 end
        return {R=channel(1),G=channel(3),B=channel(5),A=a or 1}
    end
    local function pad(x,y)
        return {Left=x,Right=x,Top=y,Bottom=y}
    end
    local function new(c,k)
        return StaticConstructObject(StaticFindObject("/Script/UMG."..k),c.tree)
    end
    local function add(parent,w,x,y,h)
        local slot=parent:AddChild(w)
        slot:SetPadding(pad(x or 0,y or 0))
        if h then slot:SetHorizontalAlignment(h) end
    end
    local function attach(c,w,pos)
        local slot=c.root:AddChild(w)
        local full=pos=="panel"
        local corner=pos=="button"
        if c.canvas then
            local a={X=full and 0 or (corner and 1 or 0.5),Y=corner and 1 or 0}
            slot:SetAnchors({Minimum=a,Maximum=full and {X=1,Y=1} or a})
            if full then slot:SetOffsets(pad(0,0))
            else
                slot:SetAutoSize(true)
                slot:SetAlignment(a)
                slot:SetPosition({X=corner and -44 or 0,Y=corner and -36 or 34})
            end
            slot:SetZOrder(full and 6100 or (corner and 6000 or 6200))
        else
            slot:SetHorizontalAlignment(full and 0 or (corner and 3 or 2))
            slot:SetVerticalAlignment(full and 0 or (corner and 3 or 1))
            if not full then slot:SetPadding(pad(44,34)) end
        end
    end
    local function text(c,s,size,hex)
        local w=new(c,"TextBlock")
        local font=w.Font
        pcall(N.style,w)
        font.Size=size
        w:SetText(FText(s))
        w:SetJustification(1)
        w:SetColorAndOpacity({SpecifiedColor=color(hex or ink),ColorUseRule=0})
        w:SetVisibility(3)
        return w
    end
    local function box(c,hex,x,y,radius,alpha)
        local w=new(c,"Border")
        if radius then
            pcall(function()
                local brush=w.Background
                brush.DrawAs=4
                brush.OutlineSettings.RoundingType=0
                brush.OutlineSettings.CornerRadii={X=radius,Y=radius,Z=radius,W=radius}
            end)
        end
        w:SetBrushColor(color(hex,alpha))
        w:SetPadding(pad(x,y))
        return w
    end
    local function size(c,w,width,height)
        local s=new(c,"SizeBox")
        s:SetWidthOverride(width)
        if height then s:SetHeightOverride(height) end
        s:SetContent(w)
        return s
    end
    local function clear()
        remove(panel)
        panel,screen=nil,nil
        clicks,labels={},{}
    end
    local function change(page)
        screen,revision=page,-1
    end
    local function action(c,title,hex,fn,width)
        local frame=box(c,"FFFFFF",4,4,25)
        local bg=box(c,hex,7,3,20)
        frame:SetContent(bg)
        bg:SetVerticalAlignment(2)
        if title=="@bin" then
            local icon=new(c,"VerticalBox")
            add(icon,size(c,box(c,ink,0,0,2),9,3),0,0,2)
            add(icon,size(c,box(c,ink,0,0,2),23,3),0,0,2)
            local body=box(c,ink,3,2,4)
            local bars=new(c,"HorizontalBox")
            for i=1,3 do add(bars,size(c,box(c,cream,0,0,1),2,11),1,0) end
            body:SetContent(bars)
            add(icon,body,0,2,2)
            icon:SetVisibility(3)
            bg:SetContent(icon)
        else bg:SetContent(text(c,title,20,ink)) end
        bg:SetVisibility(0)
        clicks[#clicks+1]={id=path(bg),run=fn,base=hex}
        return size(c,frame,width,52)
    end
    local function label(k,value)
        local w=resolve(labels[k])
        if w then w:SetText(FText(value)) end
    end
    local function input(k)
        local w=resolve(labels[k])
        if not w then return "" end
        local value=w:GetText()
        return type(value)=="string" and value or value:ToString()
    end
    local function draw(c)
        local page=screen
        clear()
        screen=page
        revision=R.revision
        local shade=box(c,"160F29",0,0,nil,0.74)
        local center=new(c,"Overlay")
        shade:SetContent(center)
        local card=box(c,"DDEEF2",30,24,44)
        local border=box(c,cream,8,8,50)
        border:SetContent(card)
        local col=new(c,"VerticalBox")
        card:SetContent(col)
        local fit=new(c,"ScaleBox")
        fit:SetStretch(2)
        fit:SetStretchDirection(1)
        fit:SetContent(size(c,border,580))
        local slot=center:AddChild(fit)
        slot:SetHorizontalAlignment(2)
        slot:SetVerticalAlignment(2)
        local function line(s,n,k,hex)
            local w=text(c,s,n,hex)
            add(col,w,0,5,2)
            if k then labels[k]=path(w) end
        end
        local function big(s,fill,fn)
            add(col,action(c,s,fill,fn,474),0,5,2)
        end
        local function pair(a,b,fa,fb,x,y)
            local row=new(c,"HorizontalBox")
            add(row,action(c,a,x or lilac,fa,230),6,0)
            add(row,action(c,b,y or mint,fb,230),6,0)
            add(col,row,0,5,2)
        end
        local function field(k,value,hint)
            local edit=new(c,"EditableTextBox")
            edit:SetText(FText(value))
            edit:SetHintText(FText(hint))
            labels[k]=path(edit)
            add(col,size(c,edit,470,48),0,8,2)
        end
        local function back() change("home") end
        local function cmd(s) return function() R.command(s) end end
        line("LIGHT UP THE TOWN",14,nil,"775D88")
        local function tags()
            big("Show nametags   "..(R.tags and "on" or "off"),mint,R.toggle)
        end
        local function visibility()
            local target=R.visibility=="public" and "private" or "public"
            big("Room   "..R.visibility.."   /   make "..target,lilac,function()
                if R.phase=="idle" then R.visibility=target;change("host") else R.command(target) end
            end)
        end
        if R.phase=="idle" and c.pause then
            line("Multiplayer",32)
            tags()
            line("Start or join a room from the main menu.",17)
        elseif R.phase=="idle" and screen=="public" then
            line("Open rooms",32)
            line("Join a trusted host. They choose when to start.",15)
            local first=R.first or 1
            if first>#R.list then first=1 end
            if #R.list==0 then line("No open rooms yet",18) end
            for i=first,math.min(first+3,#R.list) do
                local row=R.list[i]
                big(row.name.."   1 / 2",mint,function()
                    if R.command("join",row.code) then back() end
                end)
            end
            if #R.list>4 then
                pair("Previous","Next",function() R.first=math.max(1,first-4);change("public") end,
                    function() R.first=first+4;change("public") end)
            end
            pair("Back","Refresh",back,cmd("list"))
        elseif R.phase=="idle" and screen=="saves" then
            line("Multiplayer saves",31)
            line("Separate from your solo games",17)
            local slots=R.catalog()
            if not slots then line("Waiting for Save Manager. Try again.",16) end
            for _,slot in ipairs(slots or {}) do
                local title=slot.key=="-" and "Start fresh" or
                    (os.date("%d %b  %H:%M",slot.used).."   "..slot.minutes.." min")
                local function selectSave()
                    R.slot=slot.index;R.choice=slot.key;change("start")
                end
                local label="Slot "..slot.index.."     "..title
                if slot.key=="-" then big(label,mint,selectSave)
                else
                    local row=new(c,"HorizontalBox")
                    add(row,action(c,label,mint,selectSave,407),3,0)
                    add(row,action(c,"@bin",coral,function()
                        removing=slot;change("remove")
                    end,55),3,0)
                    add(col,row,0,5,2)
                end
            end
            big("Back",lilac,function() change("host") end)
        elseif R.phase=="idle" and screen=="remove" and removing then
            line("Delete multiplayer slot "..removing.index.."?",26)
            line("This removes your local copy only.",17)
            line("Your solo saves stay untouched.",17)
            pair("Cancel","Delete",function() change("saves") end,function()
                R.deleteSlot(removing)
                removing=nil
                change("saves")
            end,mint,coral)
        elseif R.phase=="idle" and screen=="start" then
            line("Create room",32)
            line("Slot "..R.slot.."     "..R.visibility,20)
            pair("Back","Create room",function() change("saves") end,function()
                if R.command("host",R.choice) then back() end
            end)
        elseif R.phase=="idle" and screen=="join" then
            line("Join a room",32)
            field("code","","Six-digit room code")
            line("Only join people you trust.",17)
            line("Your matching multiplayer save opens automatically.",15)
            pair("Back","Join game",back,function()
                if R.command("join",input("code"):gsub("%s","")) then back() end
            end)
        elseif R.phase=="idle" then
            if screen=="host" then
                line("Lobby settings",32)
                visibility()
                tags()
                line("Public rooms allow anyone in. Private rooms need approval.",14)
                pair("Back","Choose save",back,function() change("saves") end)
            else
                line("Multiplayer",34)
                line(R.name=="-" and "Sign in to Steam" or "Playing as "..R.name,18)
                big("Host game",mint,function() change("host") end)
                big("Join game",honey,function() change("join") end)
                big("Browse public rooms",lilac,function() change("public");R.command("list") end)
                tags()
            end
        else
            local host=R.role=="host"
            local titles={connecting="Connecting...",retry="Reconnecting...",room="Lobby   1 / 2",solo="Playing solo   1 / 2",
                lobby=host and "Lobby   2 / 2" or "Waiting for host to start",
                wait="Waiting for approval",ask="Join request",loading="Opening save...",
                ready="Waiting for your friend",playing="Playing together"}
            line(titles[R.phase] or "Multiplayer",28)
            if R.code~="-" then
                big("Copy code     "..R.code:sub(1,3).."  "..R.code:sub(4),honey,cmd("COPY"))
            end
            line("",16,"self")
            line("",16,"peer")
            if R.phase=="ask" then
                line("Names are unverified. Only accept trusted players.",15)
                pair("Decline","Accept",cmd("DENY"),cmd("ACCEPT"),coral,mint)
            end
            if screen=="manual" then
                line("Use Save Game in pause to save recent edits.",16)
                pair("Back","Leave as is",back,function() R.leave(R.exitAction);back() end,lilac,coral)
            elseif screen=="kick" or screen=="ban" then
                local ban=screen=="ban"
                line(ban and "Block this network for this room?" or "Remove this player?",17)
                pair("Back","Confirm",back,function() R.command(ban and "BAN" or "KICK");back() end,lilac,coral)
            elseif screen=="leave" or screen=="end" then
                local close=screen=="end"
                line(close and "End the room for everyone?" or
                    (host and R.phase=="playing" and "Your friend will become host." or "Leave this room?"),18)
                pair("Back","Save and leave",back,function()
                    if c.pause then
                        local ok,saved=pcall(N.save,c)
                        if not ok or not saved then
                            R.exitAction=close and "DISBAND" or "EXIT"
                            change("manual")
                            return
                        end
                    end
                    R.leave(close and "DISBAND" or "EXIT");back()
                end,lilac,coral)
            else
                tags()
                if host and (R.phase=="room" or R.phase=="lobby") then
                    big(R.phase=="room" and "Start solo" or "Start game",mint,cmd("GO"))
                end
                if host and R.phase~="connecting" and R.phase~="retry" then
                    visibility()
                    if R.peer~="-" and R.phase~="ask" then
                        pair("Kick","Ban",function() change("kick") end,function() change("ban") end,honey,coral)
                    end
                    pair("Leave room","Disband",function() change("leave") end,function() change("end") end,lilac,coral)
                else big("Leave room",coral,function() change("leave") end) end
            end
        end
        big("Close", "E8DFD3",clear)
        attach(c,shade,"panel")
        panel=path(shade)
    end
    local function refresh(c)
        if not screen then return end
        if revision~=R.revision or not resolve(panel) then draw(c) end
        local function player(who,host,ping)
            return (host and "Host   " or "Guest   ")..who..(ping~="-" and ("     "..ping.." ms") or "")
        end
        label("self",player(R.name.." (you)",R.role=="host",R.ping))
        label("peer",R.peer=="-" and "Waiting for a friend" or player(R.peer,R.role~="host",R.remotePing))
    end
    local tag,tagHost,tagName
    local function nametag()
        local p=R.phase=="playing" and R.tags and not menu and R.position and R.position()
        if not p then
            if tag then remove(tag);tag=nil end
            return
        end
        local w=resolve(tag)
        if not w or tagName~=R.peer or not resolve(tagHost) then
            if w then remove(tag) end
            tag=nil
            local hud=find("UI_PlayerHUD_C")
            if not hud then return end
            local root=new(hud,"CanvasPanel")
            root:SetVisibility(4)
            attach(hud,root,"panel")
            local badge=box(hud,ink,12,4,16,0.78)
            badge:SetContent(text(hud,R.peer,15,"FFFFFF"))
            badge:SetVisibility(3)
            local slot=root:AddChild(badge)
            slot:SetAutoSize(true)
            slot:SetAlignment({X=0.5,Y=1})
            tag,tagHost,tagName=path(root),path(badge),R.peer
        end
        local badge=resolve(tagHost)
        if badge then badge.Slot:SetPosition(p) end
    end
    local loading=false
    local function render()
        R.poll()
        if R.phase=="loading" then
            if not loading then
                loading=true
                R.onTitle=false
                clear()
                source=nil
            end
            return
        end
        loading=false
        local c=find("Widget_Pause_C") or find("W_MainMenu_C")
        R.onTitle=c and not c.pause
        source=nil
        if R.onTitle and valid(c.host.button_new) then source=path(c.host.button_new) end
        if (c and c.id or nil)~=menu then
            clear()
            remove(button)
            menu,button=c and c.id or nil,nil
        end
        if c then
            if not resolve(button) then
                local ok,w=pcall(N.mount,c)
                if not ok or not w then
                    local frame=box(c,"FFFFFF",5,5,32)
                    frame:SetContent(box(c,"9BCAC1",25,12,28))
                    frame:GetContent():SetContent(text(c,"multiplayer",23))
                    frame:SetVisibility(0)
                    attach(c,frame,"button")
                    w=frame
                end
                button=path(w)
            end
            if screen and not c.pause then R.start() end
            refresh(c)
        end
        local msg=os.time()<R.untilTime and R.notice or nil
        local dest=msg and (c or find("UI_PlayerHUD_C"))
        if msg~=toastMsg or (dest and dest.id or nil)~=toastHost then
            remove(toast)
            toast,toastHost,toastMsg=nil,nil,nil
            if dest then
                local bg=box(dest,cream,5,5,28)
                local inner=box(dest,"B5DDD7",22,10,23)
                inner:SetContent(text(dest,msg,18,ink))
                bg:SetContent(inner)
                bg:SetVisibility(3)
                attach(dest,bg,"toast")
                toast,toastHost,toastMsg=path(bg),dest.id,msg
            end
        end
    end
    local function focus(click)
        if not menu then return end
        if not screen then
            if not click then return end
            local w=resolve(button)
            if w and (not source or visible(w)) and w:IsHovered() then change("home") end
            return
        end
        for _,e in ipairs(clicks) do
            local w=resolve(e.id)
            if w then
                local over=w:IsHovered()
                if over and click then e.run();return end
                if over~=e.over then
                    w:SetBrushColor(color(over and "FFF7CF" or e.base))
                    pcall(function() w:SetRenderScale({X=over and 1.035 or 1,Y=over and 1.035 or 1}) end)
                    e.over=over
                end
            end
        end
    end
    local pending,lastError=false,nil
    local function safe(fn)
        local ok,err=pcall(fn)
        if not ok and err~=lastError then log("rooms: %s",tostring(err));lastError=err end
    end
    -- Serialize key handling with widget polling. Never queue a second
    -- game-thread callback while the previous render is still running.
    local queuedKey
    local nextLoadPoll,lastLoadTick,lastFallback=0,-10,-10
    local function menuTick()
        if not loading or os.clock()-lastLoadTick>1 then
            safe(function()
                local fn=queuedKey
                queuedKey=nil
                if fn and not loading then safe(fn) end
                if os.clock()>=scanAt or revision<0 and screen then
                    scanAt=os.clock()+0.4
                    render()
                end
                if loading then return end
                if source then pcall(function() N.mirror(resolve(source),resolve(button)) end) end
                focus(false)
                safe(nametag)
            end)
        end
        pending=false
    end
    LoopAsync(100,function()
        if pending then return false end
        if loading then
            local now=os.clock()
            if now-lastLoadTick<=1 or now-lastFallback<1 then return false end
            lastFallback=now
        end
        pending=true
        if not pcall(ExecuteInGameThread,menuTick) then pending=false end
        return false
    end)
    local function key(k,fn)
        RegisterKeyBind(k,function() if not loading then queuedKey=fn end end)
    end
    key(Key.LEFT_MOUSE_BUTTON or 1,function()
        if os.clock()-clicked<0.16 then return end
        clicked=os.clock()
        focus(true)
    end)
    key(Key.ESCAPE or 27,function() if screen then clear() end end)
    key(Key.F5 or 0x74,function()
        if menu then
            if screen then clear() else change("home") end
        end
    end)
    -- Once the decoration manager is ticking, service the loading handshake
    -- there. Never build widgets from a ReceiveTick hook.
    return function(now)
        if not loading or pending then return end
        lastLoadTick=now
        if now<nextLoadPoll then return end
        nextLoadPoll=now+0.4
        safe(R.poll)
        if R.phase~="loading" then
            loading=false
            scanAt=0
        end
    end
end
