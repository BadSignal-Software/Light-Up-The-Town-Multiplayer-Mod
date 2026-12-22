-- Create a new instance of the game's button class, without copying its delegates.
return function()
    local N={}
    local function isa(w,k)
        return w and w:IsValid() and w:IsA(StaticFindObject("/Script/UMG."..k))
    end
    local function walk(w,visit,owner,d)
        if not w or not w:IsValid() or d>16 then return end
        if isa(w,"TextBlock") then return visit(w,owner) end
        if isa(w,"UserWidget") then
            return walk(w.WidgetTree.RootWidget,visit,w,d+1)
        elseif isa(w,"PanelWidget") then
            for i=0,w:GetChildrenCount()-1 do
                local result=walk(w:GetChildAt(i),visit,owner,d+1)
                if result then return result end
            end
        end
    end
    local function props(w)
        local sl=w.Slot
        local p=sl.Padding
        return {pad={Left=p.Left,Right=p.Right,Top=p.Top,Bottom=p.Bottom},
            h=sl.HorizontalAlignment,v=sl.VerticalAlignment,
            size={Value=sl.Size.Value,SizeRule=sl.Size.SizeRule}}
    end
    local function restore(sl,p)
        pcall(function() sl:SetPadding(p.pad) end)
        pcall(function() sl:SetHorizontalAlignment(p.h) end)
        pcall(function() sl:SetVerticalAlignment(p.v) end)
        pcall(function() sl:SetSize(p.size) end)
    end
    local function find(c)
        if not c.pause then return c.host.button_new end
        return walk(c.root,function(t,b)
            local s=t:GetText():ToString():lower():gsub("%s","")
            if s=="savegame" or s=="save" then return b end
        end,nil,0)
    end
    -- Cache numeric positions only. A menu may reappear after going idle.
    local originals={}
    local function original(w)
        local id=w:GetFullName()
        if not originals[id] then
            local p=w.Slot:GetPosition()
            originals[id]={X=p.X,Y=p.Y}
        end
        return originals[id]
    end
    local function liftTitle(parent,h)
        local candidate,score=nil,0
        for i=0,parent:GetChildrenCount()-1 do
            local w=parent:GetChildAt(i)
            local ok,rank=pcall(function()
                local name=w:GetFName():ToString():lower()
                if name:find("button") then return 0 end
                if name:find("logo") or name:find("title") then return 3 end
                if not isa(w,"Image") then return 0 end
                local asset=w.Brush.ResourceObject
                if asset and asset:IsValid() then
                    local n=asset:GetFName():ToString():lower()
                    if n:find("logo") or n:find("title") then return 2 end
                end
                local size=w.Slot:GetSize()
                if size.X>2.8*h and size.X<5.5*h and size.Y>2.4*h and size.Y<4.8*h then return 1 end
                return 0
            end)
            if ok and rank>score then candidate,score=w,rank
            elseif ok and rank==score then candidate=nil end
        end
        if candidate then
            local p=original(candidate)
            candidate.Slot:SetPosition({X=p.X,Y=p.Y-h*0.35})
        end
    end
    function N.mirror(ref,btn)
        if not ref or not btn then return end
        local alpha=ref:GetRenderOpacity()
        local vis=ref:GetVisibility()
        if alpha<=0.01 and vis~=1 then vis=2 end
        if btn:GetVisibility()~=vis then btn:SetVisibility(vis) end
        if btn:GetRenderOpacity()~=alpha then btn:SetRenderOpacity(alpha) end
    end
    function N.mount(c)
        local ref=find(c)
        if not ref or not ref:IsValid() then return end
        local source=walk(ref,function(t) return t end,nil,0)
        if source then N.font=source:GetFullName():gsub("^%S+%s+","") end
        -- The pause stack scales all of its children to fit. Borrow the
        -- font, but let room_ui mount a separate control on the root.
        if c.pause then return end
        local lib=StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        local btn=lib:Create(c.host,ref:GetClass(),FindFirstOf("PlayerController"))
        if not btn or not btn:IsValid() then return end
        local labelled=false
        walk(btn,function(t)
            t:SetText(FText("multiplayer"))
            labelled=true
        end,nil,0)
        if not labelled then return end
        local parent=ref:GetParent()
        -- A size box may sit between the button and the stack.
        local anchor=ref
        for _=1,3 do
            if not parent or not parent:IsValid() or isa(parent,"VerticalBox") or isa(parent,"CanvasPanel") then break end
            if not isa(parent,"ContentWidget") then break end
            anchor,parent=parent,parent:GetParent()
        end
        if isa(parent,"VerticalBox") then
            local idx=parent:GetChildIndex(anchor)
            if idx<0 then return end
            local tail={}
            for j=idx+1,parent:GetChildrenCount()-1 do
                local w=parent:GetChildAt(j)
                tail[#tail+1]={w=w,p=props(w)}
            end
            local p=props(anchor)
            restore(parent:AddChild(btn),p)
            for _,row in ipairs(tail) do
                if parent:RemoveChild(row.w) then restore(parent:AddChild(row.w),row.p) end
            end
            return btn
        end
        -- Title buttons can be individually anchored in a canvas.
        if not c.pause and anchor==ref and isa(parent,"CanvasPanel") then
            local sl=ref.Slot
            local pos=original(ref)
            local dim=sl:GetSize()
            local h=dim.Y>10 and dim.Y or ref:GetDesiredSize().Y
            if h<=0 then return end
            local nextSlot=parent:AddChild(btn)
            local ok=pcall(function()
                nextSlot:SetAnchors(sl:GetAnchors())
                nextSlot:SetAlignment(sl:GetAlignment())
                nextSlot:SetSize(dim)
                nextSlot:SetAutoSize(dim.X<=0 or dim.Y<=0 or sl.bAutoSize==true)
                nextSlot:SetPosition({X=pos.X,Y=pos.Y-h*0.04})
                for _,w in ipairs({ref,c.host.button_continue}) do
                    if w and w:IsValid() and w:GetParent():GetFullName()==parent:GetFullName() then
                        local xy=original(w)
                        w.Slot:SetPosition({X=xy.X,Y=xy.Y-h*1.16})
                    end
                end
            end)
            if ok then pcall(liftTitle,parent,h);return btn end
            btn:RemoveFromParent()
        end
    end
    function N.style(t)
        if not N.font then return end
        local src=N.resolve(N.font)
        if src and src:IsValid() then
            local f=t.Font
            f.FontObject=src.Font.FontObject
            f.TypefaceFontName=src.Font.TypefaceFontName
        end
    end
    -- The cooked Widget_Pause in 1.1.1 binds button_save.OnButtonBaseClicked
    -- to this legacy name. button_continue has a separate event (11).
    local saveEvent="BndEvt__Widget_Pause_button_continue_1_K2Node_ComponentBoundEvent_1_CommonButtonBaseClicked__DelegateSignature"
    function N.save(c)
        if not c.pause then return end
        local btn=c.host.button_save
        if not btn or not btn:IsValid() then return end
        local name,legacy
        c.host:GetClass():ForEachFunction(function(fn)
            local key=fn:GetFName():ToString()
            if key:lower():match("^bndevt__.-save.-_k2node_componentboundevent_%d+_commonbuttonbaseclicked__delegatesignature$") then
                name=key
            elseif key==saveEvent then
                legacy=key
            end
        end)
        name=name or legacy
        if name then c.host[name](c.host,btn);return true end
    end
    return N
end
