-- Native UMG children. Store paths, not references to disposable pause widgets.
return function(R,log)
    local menu,button,panel,toast,toastHost,toastMsg,screen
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
            return {tree=tree,root=root,canvas=canvas,id=path(w)}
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
            if ok and ctx then return ctx end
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
        local bg=box(c,hex,12,9,21)
        bg:SetContent(text(c,title,20,ink))
        bg:SetVisibility(0)
        clicks[#clicks+1]={id=path(bg),run=fn,base=hex}
        return size(c,bg,width,52)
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
        local card=box(c,cream,30,24,32)
        local col=new(c,"VerticalBox")
        card:SetContent(col)
        local fit=new(c,"ScaleBox")
        fit:SetStretch(2)
        fit:SetStretchDirection(1)
        fit:SetContent(size(c,card,560))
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
        if R.phase=="idle" and screen=="settings" then
            line("Multiplayer settings",30)
            line("Your display name",19)
            field("name",R.name,"Enter your name")
            line("1-18 letters, numbers, spaces, - or _",16)
            pair("Back","Save",back,function()
                if R.setName(input("name")) then R.notify("Name saved");back() end
            end)
        elseif R.phase=="idle" and screen=="join" then
            line("Join a room",32)
            line("Enter the six digits from your host",18)
            field("code","","Room code")
            line("Only join a host you trust.",18,nil,"975045")
            line("Their decorations will replace yours on shared maps.",15)
            line("A backup is made before syncing.",15)
            pair("Back","Join game",back,function()
                if R.command("join",input("code"):gsub("%s","")) then back() end
            end)
        elseif R.phase=="idle" then
            line("Multiplayer",35)
            line("Playing as "..R.name,18)
            if screen=="host" then
                line("Create a private room?",23)
                line("Invite only people you trust. Both saves can change.",15,nil,"975045")
                pair("Back","Create room",back,function() R.command("host");back() end,lilac,honey)
            else
                big("Host game",mint,function() change("host") end)
                big("Join game",honey,function() change("join") end)
                big("Multiplayer settings",lilac,function() change("settings") end)
            end
        else
            local host=R.role=="host"
            local title={connecting="Connecting...",retry="Reconnecting...",room="Invite a friend",
                wait="Waiting for approval",ask="Join request",loading="Load your save",
                ready="Waiting for your friend",playing="Playing together"}
            line(title[R.phase] or "Multiplayer",29)
            if R.code~="-" then
                line("Room code",16)
                line(R.code:sub(1,3).."  "..R.code:sub(4),36)
                big("Copy code",lilac,cmd("COPY"))
            end
            line("",18,"self")
            line("",18,"peer")
            line("Times show each player's ping to the relay",14,nil,"775D88")
            if R.phase=="ask" then
                line("Only accept a friend you recognise.",16)
                pair("Decline","Accept",cmd("DENY"),cmd("ACCEPT"),coral,mint)
            elseif R.phase=="loading" or R.phase=="room" then
                line("Close this panel and load or resume your save.",16)
            elseif R.phase=="ready" then
                line("Sync starts when both saves are ready.",16)
            end
            if host and R.peer~="-" and R.phase~="ask" then
                if screen=="kick" then
                    pair("Back","Confirm kick",back,function() R.command("KICK");back() end,lilac,coral)
                else big("Kick player",honey,function() change("kick") end) end
            end
            if screen=="leave" then
                pair("Back","Disconnect",back,function() R.command("EXIT");back() end,lilac,coral)
            else
                big(host and "End session" or "Leave room",coral,function() change("leave") end)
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
    local function render()
        R.poll()
        local c=find("Widget_Pause_C") or find("W_MainMenu_C")
        if (c and c.id or nil)~=menu then
            clear()
            remove(button)
            menu,button=c and c.id or nil,nil
        end
        if c then
            if not resolve(button) then
                local w=box(c,"FFD481",27,13,28)
                w:SetContent(text(c,"Multiplayer",23))
                w:SetVisibility(0)
                attach(c,w,"button")
                button=path(w)
            end
            refresh(c)
        end
        local msg=os.time()<R.untilTime and R.notice or nil
        local dest=msg and (c or find("UI_PlayerHUD_C"))
        if msg~=toastMsg or (dest and dest.id or nil)~=toastHost then
            remove(toast)
            toast,toastHost,toastMsg=nil,nil,nil
            if dest then
                local bg=box(dest,ink,22,10,22,0.96)
                bg:SetContent(text(dest,msg,18,cream))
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
            if w and w:IsHovered() then change("home") end
            return
        end
        for _,e in ipairs(clicks) do
            local w=resolve(e.id)
            if w then
                local over=w:IsHovered()
                if over and click then e.run();return end
                if over~=e.over then
                    w:SetBrushColor(color(over and "FFFFFF" or e.base))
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
    LoopAsync(100,function()
        if pending then return false end
        pending=true
        local ok=pcall(ExecuteInGameThread,function()
            pending=false
            safe(function()
                if os.clock()>=scanAt or revision<0 and screen then
                    scanAt=os.clock()+0.4
                    render()
                end
                focus(false)
            end)
        end)
        if not ok then pending=false end
        return false
    end)
    local function key(k,fn)
        RegisterKeyBind(k,function() ExecuteInGameThread(function() safe(fn) end) end)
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
end
