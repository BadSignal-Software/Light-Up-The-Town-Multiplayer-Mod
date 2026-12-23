-- Native UMG children. Store paths, not references to disposable pause widgets.
return function(R,log)
    local N=require("native_rooms")()
    local cheats=R.controls and require("cheat_ui")
    local menu,button,panel,toast,toastHost,toastMsg,screen
    local source,removing
    local clicks,labels={},{}
    local revision,scanAt,clicked=-1,0,0
    local ink="233449"
    local cream="FFF8E7"
    local primary="275A91"
    local honey="FFCB66"
    local secondary="CAB6FA"
    local ice="9DE4EC"
    local enabled="147348"
    local disabled="AE3748"
    local coral="FFD1C5"
    local neutral="F7F4EB"
    local function captionColor(fill)
        if fill==primary or fill==enabled or fill==disabled then return "FFFFFF" end
        return fill==coral and "832C26" or ink
    end
    local hoverFill={[primary]="346AAB",[honey]="FFE096",[secondary]="DECEFF",
        [ice]="C2F6FA",[coral]="FFB4A4"}
    local function valid(w)
        return w and w:IsValid()
    end
    -- A cached pause path can outlive the whole widget tree. Keep a
    -- frame-local index of live children, never a wrapper between polls.
    local pauseIndex
    local function path(w)
        local id=(w:GetFullName():gsub("^%S+%s+",""))
        if pauseIndex then pauseIndex[id]=w end
        return id
    end
    local function indexPause()
        pauseIndex={}
        local all=FindAllOf("Widget_Pause_C") or {}
        local w=all[#all]
        if not valid(w) then return end
        local ok,active=pcall(function() return w:IsActivated() end)
        if ok and active==false then return end
        local v=w:GetVisibility()
        if v~=0 and v~=3 and v~=4 then return end
        path(w)
        -- On UE4SS a missing member can be a truthy TrivialObject. Only
        -- call UPanelWidget functions on instances of that engine class.
        local panelClass=StaticFindObject("/Script/UMG.PanelWidget")
        local userClass=StaticFindObject("/Script/UMG.UserWidget")
        if not valid(panelClass) or not valid(userClass) then return end
        local function visit(node,depth)
            if depth>24 or not valid(node) then return end
            path(node)
            if node:IsA(panelClass) then
                for i=0,node:GetChildrenCount()-1 do visit(node:GetChildAt(i),depth+1) end
            elseif node:IsA(userClass) and valid(node.WidgetTree) then
                visit(node.WidgetTree.RootWidget,depth+1)
            end
        end
        visit(w.WidgetTree.RootWidget,0)
    end
    local function resolve(p)
        if p then
            if p:find("Widget_Pause_C",1,true) or
                (menu and menu:find("Widget_Pause_C",1,true) and p==button) then
                if not pauseIndex then indexPause() end
                return pauseIndex[p]
            end
            local ok,w=pcall(StaticFindObject,p)
            if ok and valid(w) then return w end
        end
    end
    N.resolve=resolve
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
        local topLeft=corner and c.pause
        if c.canvas then
            local a={X=(full or topLeft) and 0 or (corner and 1 or 0.5),Y=corner and not topLeft and 1 or 0}
            slot:SetAnchors({Minimum=a,Maximum=full and {X=1,Y=1} or a})
            if full then slot:SetOffsets(pad(0,0))
            else
                slot:SetAutoSize(true)
                slot:SetAlignment(a)
                slot:SetPosition(topLeft and {X=32,Y=28} or {X=corner and -44 or 0,Y=corner and -36 or 34})
            end
            slot:SetZOrder(full and 6100 or (corner and 6000 or 6200))
        else
            slot:SetHorizontalAlignment(topLeft and 1 or full and 0 or (corner and 3 or 2))
            slot:SetVerticalAlignment(full and 0 or (corner and not topLeft and 3 or 1))
            if not full then slot:SetPadding(topLeft and pad(32,28) or pad(44,34)) end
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
    -- Retain the panel under its owning menu. Only paths and strings
    -- survive a redraw, never Lua wrappers for Unreal objects.
    local rows,column,values={},nil,{}
    local lastPage,waiting,confirmTicket,confirmCode
    -- Keep the title's own opacity animation running. Hidden preserves
    -- layout while removing these controls from hit testing.
    local hidden={}
    local function remember(w)
        if not valid(w) then return end
        local id=path(w)
        local vis=w:GetVisibility()
        if vis~=2 then
            if vis==1 then hidden[id]=nil;return end
            hidden[id]=vis
            w:SetVisibility(2)
        end
    end
    local function hideTitle(c)
        remember(resolve(button))
        for i=0,c.root:GetChildrenCount()-1 do
            local w=c.root:GetChildAt(i)
            if valid(w) and w:GetClass():GetFName():ToString()=="UI_LUTT_Button_Generic_C" then
                remember(w)
            end
        end
    end
    local function restoreTitle()
        for id,vis in pairs(hidden) do
            local w=resolve(id)
            if w and w:GetVisibility()==2 then w:SetVisibility(vis) end
        end
        hidden={}
    end
    local function clear(loading)
        if R.controls then R.controls.keys.cancel() end
        if not loading then restoreTitle() end
        local shade=resolve(panel)
        if shade then shade:SetVisibility(1) end
        screen,removing,lastPage,waiting=nil,nil,nil,nil
        clicks,labels={},{}
    end
    local function change(page)
        screen,revision=page,-1
        confirmTicket,confirmCode=R.ticket,R.code
    end
    local function action(c,title,hex,width)
        local frame=box(c,"FFFFFF",3,3,22)
        local bg=box(c,hex,10,4,19)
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
        else bg:SetContent(text(c,title,23,captionColor(hex))) end
        bg:SetVisibility(0)
        return size(c,frame,width,64),{id=path(bg),caption=title~="@bin" and path(bg:GetContent()) or nil,title=title,base=hex}
    end
    local function label(k,value)
        if not labels[k] or values[k]==value then return end
        local w=resolve(labels[k])
        if w then w:SetText(FText(value));values[k]=value end
    end
    local function input(k)
        local w=resolve(labels[k])
        if not w then return "" end
        local value=w:GetText()
        return type(value)=="string" and value or value:ToString()
    end
    local function build(c)
        local shade=box(c,"102139",0,0,nil,0.70)
        local center=new(c,"Overlay")
        shade:SetContent(center)
        local card=box(c,"E8F3F4",32,24,44)
        local border=box(c,cream,8,8,50)
        border:SetContent(card)
        local col=new(c,"VerticalBox")
        card:SetContent(col)
        local fit=new(c,"ScaleBox")
        fit:SetStretch(2)
        fit:SetStretchDirection(1)
        fit:SetContent(size(c,border,696))
        local slot=center:AddChild(fit)
        slot:SetHorizontalAlignment(2)
        slot:SetVerticalAlignment(2)
        attach(c,shade,"panel")
        panel,column,rows=path(shade),path(col),{}
        return shade,col
    end
    local function draw(c)
        if (screen=="kick" or screen=="ban" or screen=="end" or screen=="manual" or screen=="leave")
            and (confirmTicket~=R.ticket or confirmCode~=R.code) then change("home") end
        local shade,col=resolve(panel),resolve(column)
        if not shade or not col then shade,col=build(c);lastPage=nil end
        waiting=false
        clicks,labels,values={},{},{}
        local pauseMenu=c.pause
        local index=0
        -- A row can switch between text, a pair and a single button.
        -- Reuse its existing children instead of rebuilding the widget tree.
        local function row(kind,make)
            index=index+1
            local r=rows[index]
            if not r then
                local parent=new(c,"VerticalBox")
                add(col,parent,0,8,2)
                r={parent=path(parent)}
                rows[index]=r
            end
            local parent=resolve(r.parent)
            if r.active and r.active~=kind then resolve(r[r.active].root):SetVisibility(1) end
            if not r[kind] then
                local root,entry=make()
                add(parent,root,0,0,2)
                entry.root=path(root)
                r[kind]=entry
            end
            if r.active~=kind then
                resolve(r[kind].root):SetVisibility(kind:sub(1,4)=="text" and 3 or 0)
                r.active=kind
            end
            parent:SetVisibility(4)
            return r[kind]
        end
        local function line(s,n,k,hex)
            local e=row("text"..n..(hex or ink),function() return text(c,s,n,hex),{title=s} end)
            if e.title~=s then resolve(e.root):SetText(FText(s));e.title=s end
            if k then labels[k]=e.root end
        end
        -- Cache each style separately. Never rewrite a reused caption's
        -- FSlateColor or swap its brush as part of a settings change.
        local function bind(e,title,fill,fn)
            if e.caption and title~=e.title then
                resolve(e.caption):SetText(FText(title))
                e.title=title
            end
            clicks[#clicks+1]={id=e.id,run=fn,base=fill,entry=e,over=e.over or false}
        end
        local function big(s,fill,fn)
            local e=row("big"..fill,function() return action(c,s,fill,584) end)
            bind(e,s,fill,fn)
        end
        local function pair(a,b,fa,fb,x,y,bin)
            x,y=x or neutral,y or primary
            local e=row((bin and "slot" or "pair")..x..y,function()
                local h=new(c,"HorizontalBox")
                local left,l=action(c,a,x,bin and 496 or 282)
                local right,r=action(c,b,y,bin and 68 or 282)
                add(h,left,10,0)
                add(h,right,10,0)
                return h,{left=l,right=r}
            end)
            bind(e.left,a,x,fa)
            bind(e.right,b,y,fb)
        end
        local function field(k,value,hint)
            local e=row("field",function()
                local edit=new(c,"EditableTextBox")
                edit:SetHintText(FText(hint))
                return size(c,edit,584,60),{edit=path(edit)}
            end)
            if lastPage~=screen then resolve(e.edit):SetText(FText(value)) end
            labels[k]=e.edit
        end
        local function back() change("home") end
        local function cmd(s) return function() R.command(s) end end
        line("LIGHT UP THE TOWN",16,nil,"346458")
        local function toggle(kind,on,yes,no,width,fn)
            -- Build both states together. A click only changes visibility.
            local pair=row(kind,function()
                local stack=new(c,"VerticalBox")
                local a,positive=action(c,yes,enabled,width)
                local b,negative=action(c,no,disabled,width)
                add(stack,a,0,0,2)
                add(stack,b,0,0,2)
                positive.root,negative.root=path(a),path(b)
                return stack,{positive=positive,negative=negative}
            end)
            local active=on and pair.positive or pair.negative
            if pair.current~=active then
                local inactive=on and pair.negative or pair.positive
                resolve(inactive.root):SetVisibility(1)
                resolve(active.root):SetVisibility(0)
                pair.current=active
            end
            bind(active,active.title,active.base,fn)
        end
        local function tags()
            toggle("tags",R.tags,"Nametags     ON","Nametags     OFF",416,R.toggle)
        end
        local function visibility()
            local target=R.visibility=="public" and "private" or "public"
            local public=R.visibility=="public"
            toggle("access",public,"Public room     Make private","Private room     Make public",584,function()
                if R.phase=="idle" then R.visibility=target;change("host") else R.command(target) end
            end)
        end
        if cheats and cheats(R,{screen=screen,pause=c.pause,change=change,line=line,big=big,pair=pair,
            green=enabled,red=disabled,neutral=neutral,blue=primary,honey=honey,ice=ice}) then
            -- The controls page has supplied all rows except Close.
        elseif R.phase=="idle" and c.pause then
            line("Multiplayer",32)
            tags()
            line("Start or join a room from the main menu.",17)
        elseif R.phase=="idle" and screen=="public" then
            line("Open rooms",32)
            line("Join a trusted host. They choose when to start.",17)
            local first=R.first or 1
            if first>#R.list then first=1 end
            if #R.list==0 then line("No open rooms yet",18) end
            for i=first,math.min(first+3,#R.list) do
                local row=R.list[i]
                big(row.name.."   1 / 2",primary,function()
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
            local slots
            if R.deleting then
                line("Removing save...",16)
            else
                slots=R.catalog()
                if not slots then waiting=true;line("Waiting for Save Manager...",16) end
            end
            for _,slot in ipairs(slots or {}) do
                local title=slot.key=="-" and "Start fresh" or
                    (os.date("%d %b  %H:%M",slot.used).."   "..slot.minutes.." min")
                local function selectSave()
                    R.slot=slot.index;R.choice=slot.key;change("start")
                end
                local label="Slot "..slot.index.."     "..title
                if slot.key=="-" then big(label,primary,selectSave)
                else
                    pair(label,"@bin",selectSave,function()
                        removing=slot;change("remove")
                    end,primary,coral,true)
                end
            end
            big("Back",neutral,function() change("host") end)
        elseif R.phase=="idle" and screen=="remove" and removing then
            line("Delete multiplayer slot "..removing.index.."?",26)
            line("This removes your local copy only.",17)
            line("Your solo saves stay untouched.",17)
            pair("Cancel","Delete",function() change("saves") end,function()
                R.deleteSlot(removing)
                removing=nil
                change("saves")
            end,neutral,coral)
        elseif R.phase=="idle" and screen=="start" then
            line("Create room",32)
            line("Slot "..R.slot.."     "..R.visibility,20,nil,R.visibility=="public" and enabled or disabled)
            pair("Back","Create room",function() change("saves") end,function()
                if R.command("host",R.choice) then back() end
            end)
        elseif R.phase=="idle" and screen=="join" then
            line("Join a room",32)
            field("code","","Six-digit room code")
            line("Only join people you trust.",17)
            line("Your matching multiplayer save opens automatically.",17)
            pair("Back","Join game",back,function()
                if R.command("join",input("code"):gsub("%s","")) then back() end
            end)
        elseif R.phase=="idle" then
            if screen=="host" then
                line("Lobby settings",32)
                visibility()
                tags()
                line("Public rooms allow anyone in. Private rooms need approval.",17)
                pair("Back","Choose save",back,function() change("saves") end)
            else
                line("Multiplayer",40)
                line(R.name=="-" and "Sign in to Steam" or "Playing as "..R.name,18)
                big("Host game",primary,function() change("host") end)
                big("Join game",honey,function() change("join") end)
                big("Browse public rooms",secondary,function() change("public");R.command("list") end)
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
                big("Copy code     "..R.code:sub(1,3).."  "..R.code:sub(4),ice,cmd("COPY"))
            end
            line("",16,"self")
            line("",16,"peer")
            if R.phase=="ask" then
                line("Names are unverified. Only accept trusted players.",17)
                pair("Decline","Accept",cmd("DENY"),cmd("ACCEPT"),coral,primary)
            end
            if screen=="manual" then
                line("Use Save Game in pause to save recent edits.",16)
                pair("Back","Leave as is",back,function() R.leave(R.exitAction);back() end,neutral,coral)
            elseif screen=="kick" or screen=="ban" then
                local ban=screen=="ban"
                line(ban and "Block this network for this room?" or "Remove this player?",17)
                pair("Cancel",ban and "Ban player" or "Remove player",back,function() R.command(ban and "BAN" or "KICK");back() end,neutral,coral)
            elseif screen=="leave" or screen=="end" then
                local close=screen=="end"
                line(close and "End the room for everyone?" or
                    (host and R.phase=="playing" and "Your friend will become host." or "Leave this room?"),18)
                local confirm=close and "End room" or "Leave room"
                if pauseMenu then confirm=close and "Save and end" or "Save and leave" end
                pair("Cancel",confirm,back,function()
                    if pauseMenu then
                        local live=find("Widget_Pause_C")
                        if not live or live.id~=menu then return end
                        local ok,saved=pcall(N.save,live)
                        if not ok or not saved then
                            R.exitAction=close and "DISBAND" or "EXIT"
                            change("manual")
                            return
                        end
                    end
                    R.leave(close and "DISBAND" or "EXIT");back()
                end,neutral,coral)
            else
                tags()
                if host and (R.phase=="room" or R.phase=="lobby") then
                    big(R.phase=="room" and "Start without guest" or "Start game",primary,cmd("GO"))
                end
                if host and R.phase~="connecting" and R.phase~="retry" then
                    if pauseMenu and (R.phase=="playing" or R.phase=="solo") then
                        local title=R.slot and R.slot>0 and ("Save to multiplayer slot "..R.slot) or "Save multiplayer game"
                        big(title,primary,function()
                            R.save(function()
                                local live=find("Widget_Pause_C")
                                return live and live.id==menu and N.save(live)
                            end)
                        end)
                    end
                    visibility()
                    if R.peer~="-" and R.phase~="ask" then
                        pair("Remove player","Ban player",function() change("kick") end,function() change("ban") end,honey,coral)
                    end
                    pair("Leave room","End room",function() change("leave") end,function() change("end") end,neutral,coral)
                else big("Leave room",coral,function() change("leave") end) end
            end
        end
        local close=row("close",function() return action(c,"Close",neutral,230) end)
        bind(close,"Close",neutral,clear)
        for i=index+1,#rows do resolve(rows[i].parent):SetVisibility(1) end
        shade:SetVisibility(0)
        revision=R.revision
        lastPage=screen
    end
    local function refresh(c)
        if not screen then return end
        if revision~=R.revision or not resolve(panel) or (waiting and R.catalog()) then draw(c) end
        local function player(who,host,ping)
            return (host and "Host   " or "Guest   ")..who..(ping~="-" and ("     "..ping.." ms") or "")
        end
        label("self",player(R.name.." (you)",R.role=="host",R.ping))
        label("peer",R.peer=="-" and "Waiting for a friend" or player(R.peer,R.role~="host",R.remotePing))
    end
    local tag,tagHost,tagName,tagVisible
    local function nametag()
        local active=R.phase=="playing" and R.tags and not menu and R.peer~="-"
        if not active then
            if tag then remove(tag) end
            tag,tagHost,tagName,tagVisible=nil,nil,nil,nil
            return
        end
        local p
        if R.position then
            local ok,pos=pcall(R.position)
            if ok then p=pos end
        end
        local w=resolve(tag)
        -- Projection can fail for a single frame or while the peer is
        -- outside the camera. Hide the existing widget instead of rebuilding it.
        if not p then
            if w and tagVisible~=false then w:SetVisibility(1);tagVisible=false end
            return
        end
        if not w or tagName~=R.peer or not resolve(tagHost) then
            if w then remove(tag) end
            tag,tagHost,tagName,tagVisible=nil,nil,nil,nil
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
            tag,tagHost,tagName,tagVisible=path(root),path(badge),R.peer,true
            w=root
        end
        local badge=resolve(tagHost)
        if badge then
            badge.Slot:SetPosition(p)
            if not tagVisible and w then w:SetVisibility(4);tagVisible=true end
        end
    end
    local overlays={}
    local function dismiss(id)
        local old=overlays[id]
        if old then remove(old.path);overlays[id]=nil end
    end
    local function overlay(id,msg,pos,fill)
        local item=overlays[id]
        if not msg or menu then return dismiss(id) end
        if not item or item.msg~=msg or not resolve(item.path) or not resolve(item.box) then
            dismiss(id)
            local hud=find("UI_PlayerHUD_C")
            if not hud then return end
            local root=new(hud,"CanvasPanel")
            root:SetVisibility(3)
            attach(hud,root,"panel")
            local badge=box(hud,fill,15,8,16,.93)
            badge:SetContent(text(hud,msg,17,id=="quick" and cream or ink))
            badge:SetVisibility(3)
            local slot=root:AddChild(badge)
            slot:SetAutoSize(true)
            slot:SetAlignment(id=="quick" and {X=0,Y=0} or {X=.5,Y=1})
            item={path=path(root),box=path(badge),msg=msg}
            overlays[id]=item
        end
        local badge=resolve(item.box)
        if badge and pos then badge.Slot:SetPosition(pos) end
    end
    local function indicators()
        local S=R.controls
        local now=os.clock()
        if S and not menu and R.inSession() then
            if S.quick then
                local rows={"LUTTNet    |    "..S.keys.label(1).." to close",S.keys.label(2).."    Ping"}
                if S.owner() and S.enabled then
                    local fly,ghost,turbo=S.labels()
                    local state={[4]=S.rules.auto and "ON" or "OFF",[7]=S.rules.follow and "ON" or "OFF",
                        [8]=fly,[9]=ghost,[10]=turbo,[11]=S.detail()}
                    for i=3,14 do
                        rows[#rows+1]=S.keys.label(i).."    "..S.keys.rows[i][1].."    "..(state[i] or "")
                    end
                else rows[#rows+1]=S.enabled and "Host controls the rules" or "Room cheats off" end
                overlay("quick",table.concat(rows,"\n"),{X=28,Y=85},ink)
            else dismiss("quick") end
            for _,id in ipairs({"self","peer"}) do
                if S.marks.marks[id] then
                    local p,label=S.marks.project(id,R.location(),now)
                    overlay(id,label and ("+   "..label),p,id=="self" and honey or ice)
                else dismiss(id) end
            end
        else
            for id in pairs(overlays) do dismiss(id) end
        end
        if R.cheerAt and not menu and now-R.cheerAt<1.15 then
            local flash=overlays.cheer
            if not flash then
                local hud=find("UI_PlayerHUD_C")
                if hud then
                    local glow=box(hud,"FFE08C",0,0,nil,.18)
                    glow:SetVisibility(3)
                    attach(hud,glow,"panel")
                    flash={path=path(glow)}
                    overlays.cheer=flash
                end
            end
            local w=flash and resolve(flash.path)
            if w then w:SetRenderOpacity(math.max(0,1-(now-R.cheerAt)/1.15)) end
        else dismiss("cheer") end
        if R.cheerAt and toast and toastMsg=="100% CHEER!" then
            local w=resolve(toast)
            local age=now-R.cheerAt
            local scale=1+.22*math.sin(math.min(1,age/1.6)*math.pi*3)^2
            if age>=1.6 then R.cheerAt=nil;scale=1 end
            if w then w:SetRenderScale({X=scale,Y=scale}) end
        end
    end
    local loading=false
    local function render(polled)
        if not polled then R.poll() end
        if R.loadingSave() then
            if not loading then
                if R.captureDisplay then R.captureDisplay() end
                loading=true
                R.onTitle=false
                clear(true)
                remove(panel)
                remove(button)
                remove(toast)
                remove(tag)
                for id in pairs(overlays) do dismiss(id) end
                panel,column,rows,menu,button=nil,nil,{},nil,nil
                toast,toastHost,toastMsg,tag,tagHost=nil,nil,nil,nil,nil
                source=nil
            end
            return
        end
        loading=false
        local c=find("Widget_Pause_C") or find("W_MainMenu_C")
        if not screen and next(hidden) then restoreTitle() end
        R.onTitle=c and not c.pause
        source=nil
        if R.onTitle and valid(c.host.button_new) then source=path(c.host.button_new) end
        if (c and c.id or nil)~=menu then
            clear()
            remove(panel)
            panel,column,rows=nil,nil,{}
            remove(button)
            menu,button=c and c.id or nil,nil
        end
        if c then
            if not resolve(button) then
                local ok,w=pcall(N.mount,c)
                if not ok or not w then
                    local frame=box(c,"FFFFFF",5,5,32)
                    frame:SetContent(box(c,c.pause and "A6E3D5" or "9BCAC1",25,12,28))
                    frame:GetContent():SetContent(text(c,c.pause and "Multiplayer" or "multiplayer",c.pause and 26 or 23))
                    frame:SetVisibility(0)
                    attach(c,frame,"button")
                    w=frame
                end
                button=path(w)
            end
            if screen and not c.pause then R.start() end
            refresh(c)
            if screen and not c.pause then hideTitle(c) end
        end
        local msg=os.time()<R.untilTime and R.notice or nil
        local dest=msg and (c or find("UI_PlayerHUD_C"))
        if msg~=toastMsg or (dest and dest.id or nil)~=toastHost then
            remove(toast)
            toast,toastHost,toastMsg=nil,nil,nil
            if dest then
                local bg=box(dest,cream,5,5,28)
                local cheer=msg=="100% CHEER!"
                local inner=box(dest,cheer and "FFD579" or "B5DDD7",22,10,23)
                inner:SetContent(text(dest,msg,cheer and 25 or 18,ink))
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
        if not resolve(panel) or revision~=R.revision or R.deleting then return end
        for _,e in ipairs(clicks) do
            local w=resolve(e.id)
            if w then
                local over=w:IsHovered()
                if over and click then
                    e.run()
                    scanAt=0
                    return
                end
                if over~=e.over then
                    if e.base==enabled or e.base==disabled then
                        w:SetRenderOpacity(over and 0.88 or 1)
                    else
                        w:SetBrushColor(color(over and (hoverFill[e.base] or "FFFFFF") or e.base))
                    end
                    e.over,e.entry.over=over,over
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
    local queuedKey,handlers=nil,{}
    local nextLoadPoll,lastLoadTick,lastFallback=0,-10,-10
    local function menuTick()
        if not loading or os.clock()-lastLoadTick>1 then
            safe(function()
                local fn=handlers[queuedKey]
                queuedKey=nil
                -- A join, disconnect or load can invalidate a displayed
                -- action between the mouse event and the next menu tick.
                local polled=fn and screen and not loading and R.phase~="idle"
                if polled then R.poll() end
                if fn and not loading and not R.loadingSave() and menu and resolve(menu) then safe(fn) end
                if polled or os.clock()>=scanAt or revision<0 and screen then
                    scanAt=os.clock()+0.4
                    render(polled)
                end
                if R.controls then
                    local ok,err=pcall(R.controls.tick,os.clock(),menu~=nil,screen=="keys")
                    if not ok then R.controls.fail(err) end
                end
                if loading then return end
                if screen and R.onTitle then
                    for id in pairs(hidden) do remember(resolve(id)) end
                elseif source then pcall(function() N.mirror(resolve(source),resolve(button)) end) end
                focus(false)
                safe(nametag)
                safe(indicators)
            end)
        end
        pauseIndex=nil
        pending=false
    end
    -- UE4SS 4 can keep one timer on the game thread for its lifetime.
    -- Older builds need the bounded worker-to-game-thread handoff.
    local function tick(direct)
        if pending then return false end
        if loading then
            local now=os.clock()
            if now-lastLoadTick<=1 or now-lastFallback<1 then return false end
            lastFallback=now
        end
        pending=true
        if direct then menuTick()
        elseif not pcall(ExecuteInGameThread,menuTick) then pending=false end
        return false
    end
    local native=type(LoopInGameThreadWithDelay)=="function" and
        pcall(LoopInGameThreadWithDelay,100,function() return tick(true) end)
    if not native then LoopAsync(100,function() return tick(false) end) end
    local function key(k,fn)
        handlers[k]=fn
        RegisterKeyBind(k,function() if not loading then queuedKey=k end end)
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
        if not R.loadingSave() then
            loading=false
            scanAt=0
        end
    end
end
