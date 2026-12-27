-- MishiMinimapButtonBag: gathers the buttons that addons attach to the minimap into one
-- popup bag, opened from a single minimap button. Plain Lua 5.0 / stock 1.12 API.

local VERSION = "1.1.2"

local defaults = {
    angle = 215,      -- bag button position around the minimap, in degrees
    columns = 5,
    scale = 1,        -- size of the bag button and the open bag
    buttonStrata = "MEDIUM",
    bagStrata = "HIGH",
    -- free = { x, y }: set by /mbb center; the button sits on the screen, this far from its
    -- center, instead of on the minimap
    locked = false,   -- true: the bag button can't be dragged
    enabled = true,   -- false: leave every button on the minimap
    keep = {},        -- [frameName] = true: never collect this one
    added = {},       -- [frameName] = true: added by hand with /mbb add, collected wherever it lives
}

BINDING_HEADER_MISHIMINIMAPBUTTONBAG = "MishiMinimapButtonBag"
BINDING_NAME_MISHIMINIMAPBUTTONBAG_TOGGLE = "Open / close the bag"
BINDING_NAME_MISHIMINIMAPBUTTONBAG_ADD = "Add the hovered button to the bag"

-- Frames that are part of the minimap itself, or status indicators that should stay
-- visible where they are (mail, queue state, tracking).
local builtin = {
    MinimapBackdrop = true, MinimapCluster = true, Minimap = true,
    MinimapZoomIn = true, MinimapZoomOut = true, MinimapToggleButton = true,
    MinimapZoneTextButton = true, MinimapBorder = true, MinimapBorderTop = true,
    MiniMapPing = true, MiniMapTrackingFrame = true, MiniMapMailFrame = true,
    MiniMapBattlefieldFrame = true, TWMiniMapBattlefieldFrame = true,
    MiniMapMeetingStoneFrame = true, MiniMapWorldMapButton = true,
    GameTimeFrame = true, TimeManagerClockButton = true,
    MinimapButtonBagButton = true, MinimapButtonBagFrame = true,
}

-- Name fragments of things drawn on the map (quest pins, gather nodes, waypoints),
-- not buttons. Kept specific: a broad fragment like "ping" would also catch PingoMatic.
local skipPatterns = {
    "pfminimappin", "minimappin", "gathernote", "gatherermini", "cartographernotes",
    "questieframe", "tomtomwaypoint", "tomtomminimap", "minimappoi", "minimapnode",
    "minimaparrow", "minimapblip", "pfquestnode",
}

local MIN_SIZE, MAX_SIZE = 16, 48
local CELL, PAD = 34, 8
-- /mbb add refuses frames bigger than the average collected button by more than this factor
-- (a little slack, so a 33 px button still fits when the average is 31).
local ADD_SLACK = 1.2
local MIN_SCALE, MAX_SCALE = 0.5, 2
local DEFAULT_BUTTON_SIZE = 32   -- average used while the bag is empty

local db
local collected = {}   -- [frame] = saved original state
local order = {}       -- collected frames, in collection order
local skipped = {}     -- [name] = reason, for /mbb list

-- Unmodified widget methods. Collected frames get no-op SetPoint/ClearAllPoints/SetParent
-- so their own addon can't drag them back onto the minimap; we call these instead.
local proto = CreateFrame("Frame")
local origSetPoint = proto.SetPoint
local origClearAllPoints = proto.ClearAllPoints
local origSetParent = proto.SetParent
local function noop() end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffMishiMinimapButtonBag|r: " .. msg)
end

-- The frames keep the names they had before the addon was renamed, so positions saved for
-- them in MoveAnything still apply.
local bagButton, bagFrame

-- pfUI's addon button panel keeps a list of button names and re-anchors them every few seconds,
-- along with the frame they sit in, which would drag the whole bag with them.
local function PfuiForget(name)
    local list = pfUI and pfUI.addonbuttons and pfUI.addonbuttons.buttons
    if not list then return end
    for i = table.getn(list), 1, -1 do
        if list[i] == name then table.remove(list, i) end
    end
end

---------------------------------------------------------------------------------------
-- Detection

local function Classify(frame)
    local name = frame:GetName()
    if not name then return nil end
    if builtin[name] then return nil end
    local t = frame:GetObjectType()
    if t ~= "Button" and t ~= "Frame" and t ~= "CheckButton" then return nil end
    local lname = string.lower(name)
    for i = 1, table.getn(skipPatterns) do
        if string.find(lname, skipPatterns[i], 1, true) then return nil end
    end
    local w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
    if w < MIN_SIZE or h < MIN_SIZE or w > MAX_SIZE or h > MAX_SIZE then return nil end
    if db.keep[name] then
        skipped[name] = "kept on minimap"
        return nil
    end
    return true
end

local function SavePoints(frame)
    local pts = {}
    local n = frame:GetNumPoints() or 0
    for i = 1, n do
        local p, rel, rp, x, y = frame:GetPoint(i)
        pts[i] = { p, rel, rp, x, y }
    end
    return pts
end

local Layout

local function Collect(frame)
    if collected[frame] then return end
    collected[frame] = {
        parent = frame:GetParent(),
        points = SavePoints(frame),
        strata = frame:GetFrameStrata(),
        level = frame:GetFrameLevel(),
    }
    table.insert(order, frame)
    PfuiForget(frame:GetName())
    origSetParent(frame, bagFrame)
    frame.SetPoint = noop
    frame.ClearAllPoints = noop
    frame.SetParent = noop
end

local function Release(frame)
    local s = collected[frame]
    if not s then return end
    frame.SetPoint = nil
    frame.ClearAllPoints = nil
    frame.SetParent = nil
    origSetParent(frame, s.parent)
    frame:SetFrameStrata(s.strata)
    frame:SetFrameLevel(s.level)
    frame:ClearAllPoints()
    for i = 1, table.getn(s.points) do
        local p = s.points[i]
        frame:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end
    collected[frame] = nil
    for i = table.getn(order), 1, -1 do
        if order[i] == frame then table.remove(order, i) end
    end
end

local function ScanParent(parent)
    if not parent then return end
    local kids = { parent:GetChildren() }
    for i = 1, table.getn(kids) do
        local f = kids[i]
        if not collected[f] and Classify(f) then Collect(f) end
    end
end

local function ScanAdded()
    for name in pairs(db.added) do
        local f = getglobal(name)
        if type(f) == "table" and f.GetObjectType and not collected[f] and not db.keep[name] then
            Collect(f)
        end
    end
end

local function Scan()
    if not db.enabled then return end
    ScanParent(Minimap)
    ScanParent(MinimapBackdrop)
    ScanParent(MinimapCluster)
    ScanAdded()
    Layout()
end

---------------------------------------------------------------------------------------
-- Bag frame

local lastShownCount = -1

Layout = function()
    local cols = db.columns
    local n = 0
    for i = 1, table.getn(order) do
        local f = order[i]
        if f:IsShown() then
            local col = math.mod(n, cols)
            local row = math.floor(n / cols)
            origClearAllPoints(f)
            origSetPoint(f, "CENTER", bagFrame, "TOPLEFT",
                PAD + CELL * col + CELL / 2, -(PAD + CELL * row + CELL / 2))
            f:SetFrameStrata(bagFrame:GetFrameStrata())
            f:SetFrameLevel(bagFrame:GetFrameLevel() + 2)
            n = n + 1
        end
    end
    lastShownCount = n
    local usedCols = n < cols and n or cols
    if usedCols < 1 then usedCols = 1 end
    local rows = math.ceil(n / cols)
    if rows < 1 then rows = 1 end
    bagFrame:SetWidth(PAD * 2 + CELL * usedCols)
    bagFrame:SetHeight(PAD * 2 + CELL * rows)
    bagFrame.empty:SetText(n == 0 and "No buttons" or "")
    bagButton.count:SetText(table.getn(order) > 0 and table.getn(order) or "")
end

-- Center of a frame in UIParent units, whatever its own scale is
local function ScreenPos(f)
    local x, y = f:GetCenter()
    if not x then return nil end
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return x * s, y * s
end

-- Screen size in UIParent units. UIParent's own size can be stale, but its shape is right.
local function ScreenBounds()
    local h = 768 / UIParent:GetEffectiveScale()
    return h * UIParent:GetWidth() / UIParent:GetHeight(), h
end

local function AnchorBag()
    local x, y = ScreenPos(bagButton)
    if not x then return end
    local w, h = ScreenBounds()
    local v = (y > h / 2) and "TOP" or "BOTTOM"
    local s = (x > w / 2) and "RIGHT" or "LEFT"
    local rv = (v == "TOP") and "BOTTOM" or "TOP"
    local rs = (s == "RIGHT") and "LEFT" or "RIGHT"
    bagFrame:ClearAllPoints()
    bagFrame:SetPoint(v .. s, bagButton, rv .. rs, 0, 0)
end

local function ToggleBag()
    if bagFrame:IsShown() then
        bagFrame:Hide()
    else
        Scan()
        AnchorBag()
        bagFrame:Show()
    end
end

local function CreateBag()
    bagFrame = CreateFrame("Frame", "MinimapButtonBagFrame", UIParent)
    bagFrame:SetFrameStrata(db.bagStrata)
    bagFrame:SetClampedToScreen(true)
    bagFrame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    bagFrame:SetBackdropColor(0, 0, 0, 0.85)
    bagFrame:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    bagFrame:EnableMouse(true)
    bagFrame:SetWidth(100)
    bagFrame:SetHeight(50)
    bagFrame:Hide()
    bagFrame.empty = bagFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    bagFrame.empty:SetPoint("CENTER", bagFrame, "CENTER", 0, 0)
    table.insert(UISpecialFrames, "MinimapButtonBagFrame")

    -- Buttons can show or hide themselves (a queue icon, an addon toggled off);
    -- re-pack the grid when the number shown changes.
    local t = 0
    bagFrame:SetScript("OnUpdate", function()
        t = t + arg1
        if t < 0.5 then return end
        t = 0
        local n = 0
        for i = 1, table.getn(order) do
            if order[i]:IsShown() then n = n + 1 end
        end
        if n ~= lastShownCount then Layout() end
    end)
end

---------------------------------------------------------------------------------------
-- Minimap bag button

local function RingRadius()
    return (Minimap:GetWidth() / 2) + 10
end

local function PlaceBagButton()
    local s = db.scale   -- offsets count in the button's own scale
    bagButton:ClearAllPoints()
    if db.free then
        bagButton:SetPoint("CENTER", UIParent, "CENTER", db.free.x / s, db.free.y / s)
    else
        local a, r = math.rad(db.angle), RingRadius()
        bagButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r / s, math.sin(a) * r / s)
    end
end

local function ButtonParent()
    return db.free and UIParent or Minimap
end

local function ApplyStrata()
    bagButton:SetFrameStrata(db.buttonStrata)
    bagButton:SetFrameLevel(8)
    bagFrame:SetFrameStrata(db.bagStrata)
    Layout()
end

local function SetScale(scale)
    db.scale = math.max(MIN_SCALE, math.min(MAX_SCALE, scale))
    bagButton:SetScale(db.scale)
    bagFrame:SetScale(db.scale)
    PlaceBagButton()
    if bagFrame:IsShown() then AnchorBag() end
end

local function DragOnMinimap()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    db.angle = math.deg(math.atan2(cy / s - my, cx / s - mx))
end

-- Moves by how far the cursor went, so the button doesn't jump when the drag starts
local dragX, dragY, startX, startY
local function DragFree()
    local cx, cy = GetCursorPosition()
    local s = UIParent:GetEffectiveScale()
    db.free.x = startX + (cx - dragX) / s
    db.free.y = startY + (cy - dragY) / s
end

local function CursorOnMinimap()
    local mx, my = Minimap:GetCenter()
    if not mx or not Minimap:IsVisible() then return false end
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    local dx, dy = cx / s - mx, cy / s - my
    return math.sqrt(dx * dx + dy * dy) <= RingRadius() + 15
end

local function StopDrag()
    bagButton:SetScript("OnUpdate", nil)
end

local ResetButton

-- Another addon that places the button itself sets bagButton.fittedBy to its own name
-- (WIIIUI does), and overrides the button's SetPoint and SetScale.
local function SetDragScripts()
    local dragging
    bagButton:SetScript("OnDragStart", function()
        if db.locked or bagButton.fittedBy then return end
        dragging = true
        if db.free then
            dragX, dragY = GetCursorPosition()
            startX, startY = db.free.x, db.free.y
        end
        bagButton:SetScript("OnUpdate", function()
            if db.free then DragFree() else DragOnMinimap() end
            PlaceBagButton()
            if bagFrame:IsShown() then AnchorBag() end
        end)
    end)
    bagButton:SetScript("OnDragStop", function()
        if not dragging then return end
        dragging = nil
        StopDrag()
        if db.free and CursorOnMinimap() then
            DragOnMinimap()
            ResetButton(nil)
        end
        if bagFrame:IsShown() then AnchorBag() end
    end)
end

-- Take the button back from whatever moved, scaled or hid it (MoveAnything, pfUI's button
-- panel) and put it on the minimap, or on the screen when free = { x, y } is given.
ResetButton = function(free)
    local name = bagButton:GetName()
    if MoveAnything_IsModified and MoveAnything_ResetFrameOptions and MoveAnything_IsModified(name) then
        MoveAnything_ResetFrameOptions(name)
    end
    PfuiForget(name)
    db.free = free
    StopDrag()
    bagButton:SetParent(ButtonParent())
    bagButton:SetScale(db.scale)
    bagButton:SetAlpha(1)
    bagButton:Show()
    SetDragScripts()
    PlaceBagButton()
    ApplyStrata()
    if bagFrame:IsShown() then AnchorBag() end
end

local function OnScreen(x, y)
    if not x then return false end
    local w, h = ScreenBounds()
    return x >= 8 and y >= 8 and x <= w - 8 and y <= h - 8
end

-- Where the button would be on the minimap, worked out rather than read back, because the
-- client only updates a moved frame's position on the next frame.
local function MinimapSpot(angle)
    if not Minimap:IsVisible() then return nil end
    local x, y = ScreenPos(Minimap)
    if not x then return nil end
    local a = math.rad(angle)
    local r = RingRadius() * Minimap:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return x + math.cos(a) * r, y + math.sin(a) * r
end

local flash
local function FlashButton()
    if not flash then
        flash = CreateFrame("Frame", nil, UIParent)
        flash:SetFrameStrata("TOOLTIP")
        flash:SetWidth(80)
        flash:SetHeight(80)
        local t = flash:CreateTexture(nil, "OVERLAY")
        t:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        t:SetBlendMode("ADD")
        t:SetVertexColor(1, 0.82, 0)
        t:SetAllPoints(flash)
        flash:SetScript("OnUpdate", function()
            this.left = this.left - arg1
            if this.left <= 0 then this:Hide() return end
            this:SetAlpha(0.6 + 0.4 * math.sin(this.left * 8))
        end)
    end
    flash:SetScale(db.scale)
    flash:ClearAllPoints()
    flash:SetPoint("CENTER", bagButton, "CENTER", 0, 0)
    flash.left = 5
    flash:Show()
end

-- True, with a message, when another addon holds the button, so it can't be moved from here
local function HeldElsewhere()
    local holder = bagButton.fittedBy
    if not holder then return false end
    ResetButton(db.free)   -- still undoes hiding and fading
    FlashButton()
    Print(holder .. " holds the bag button in place, where it's flashing."
        .. (holder == "WIIIUI" and " To move it, turn off \"Fit the button bag next to the minimap\" in WIIIUI's options, under Layout." or ""))
    return true
end

local function CenterButton()
    if HeldElsewhere() then return end
    ResetButton({ x = 0, y = 0 })
    FlashButton()
    Print("the bag button is in the middle of the screen. "
        .. (db.locked and "It's locked; /mbb lock unlocks it, so you can drag it."
            or "Drag it anywhere; drop it on the minimap to attach it again."))
end

local function FindLostButton()
    local x, y = ScreenPos(bagButton)
    if bagButton:IsVisible() and bagButton:GetAlpha() > 0.1 and OnScreen(x, y) then
        FlashButton()
        Print("the bag button is on screen, where it's flashing. If something covers it, raise it in /mbb options, or use /mbb center.")
        return
    end
    if HeldElsewhere() then return end
    -- pfUI's panel would take it off the minimap again
    local taken = bagButton:GetParent() ~= ButtonParent()
    if not taken and OnScreen(MinimapSpot(db.angle)) then
        ResetButton(nil)
    elseif not taken and OnScreen(MinimapSpot(defaults.angle)) then
        db.angle = defaults.angle
        ResetButton(nil)
    else
        CenterButton()
        return
    end
    FlashButton()
    Print("the bag button was lost; it's back on the minimap, where it's flashing.")
end

local function CreateBagButton()
    local b = CreateFrame("Button", "MinimapButtonBagButton", ButtonParent())
    bagButton = b
    b:SetWidth(31)
    b:SetHeight(31)
    b:SetFrameStrata(db.buttonStrata)
    b:SetClampedToScreen(true)
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local icon = b:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    icon:SetWidth(20)
    icon:SetHeight(20)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -5)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetWidth(53)
    border:SetHeight(53)
    border:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)

    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 4)

    b:SetScript("OnClick", function()
        if arg1 == "RightButton" then
            Scan()
            Print("rescanned; " .. table.getn(order) .. " buttons in the bag. /mbb help lists the commands.")
        else
            ToggleBag()
        end
    end)
    SetDragScripts()
    b:SetScale(db.scale)
    bagFrame:SetScale(db.scale)
    b:SetScript("OnEnter", function()
        GameTooltip:SetOwner(this, "ANCHOR_LEFT")
        GameTooltip:AddLine("Mishi Minimap Button Bag")
        GameTooltip:AddLine(table.getn(order) .. " buttons collected", 1, 1, 1)
        GameTooltip:AddLine("Left-click: open / close", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: rescan the minimap", 0.8, 0.8, 0.8)
        if b.fittedBy then
            GameTooltip:AddLine("Held in place by " .. b.fittedBy, 1, 0.82, 0)
            if b.fittedBy == "WIIIUI" then
                GameTooltip:AddLine("To move it: WIIIUI's options, Layout, turn off", 0.8, 0.8, 0.8)
                GameTooltip:AddLine("\"Fit the button bag next to the minimap\"", 0.8, 0.8, 0.8)
            end
        elseif db.locked then
            GameTooltip:AddLine("Locked in place. /mbb lock: unlock", 1, 0.82, 0)
        else
            GameTooltip:AddLine(db.free and "Drag: move (drop on the minimap to attach)" or "Drag: move around the minimap", 0.8, 0.8, 0.8)
            GameTooltip:AddLine("/mbb lock: lock in place", 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    PlaceBagButton()
end

---------------------------------------------------------------------------------------
-- Adding a frame by hand

-- Size on screen, so a button inside the (scaled) minimap compares fairly with one in the bag.
local function ScreenSize(f)
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return (f:GetWidth() or 0) * s, (f:GetHeight() or 0) * s
end

local function AverageButtonSize()
    local sum, n = 0, 0
    for i = 1, table.getn(order) do
        local w, h = ScreenSize(order[i])
        if w > 0 and h > 0 then
            sum = sum + math.max(w, h)
            n = n + 1
        end
    end
    if n == 0 then return DEFAULT_BUTTON_SIZE end
    return sum / n / db.scale   -- the bag's own scale says nothing about button size
end

local function IsInside(f, ancestor)
    local guard = 0
    while f and guard < 30 do
        if f == ancestor then return true end
        f = f:GetParent()
        guard = guard + 1
    end
    return false
end

local refuse = {
    UIParent = true, WorldFrame = true, Minimap = true, MinimapCluster = true,
    MinimapBackdrop = true, MinimapButtonBagButton = true, MinimapButtonBagFrame = true,
}

local function AddFrame(frame)
    -- buttons often have unnamed textures or sub-frames under the cursor; use the named owner
    local guard = 0
    while frame and not frame:GetName() and guard < 30 do
        frame = frame:GetParent()
        guard = guard + 1
    end
    if not frame then Print("nothing with a name under the cursor.") return end
    local name = frame:GetName()
    if collected[frame] then Print(name .. " is already in the bag.") return end
    if refuse[name] or IsInside(frame, bagFrame)
        or IsInside(frame, MishiMinimapButtonBagOptions) then Print(name .. " can't go in the bag.") return end
    local w, h = ScreenSize(frame)
    local avg = AverageButtonSize()
    if w <= 0 or h <= 0 or math.max(w, h) > avg * ADD_SLACK then
        Print(string.format("skipped %s: %dx%d is bigger than a minimap button (average %d).",
            name, w, h, avg))
        return
    end
    db.added[name] = true
    db.keep[name] = nil
    skipped[name] = nil
    if not db.enabled then
        Print(name .. " will go in the bag once collecting is on (/mbb on).")
        return
    end
    Collect(frame)
    Layout()
    Print("added " .. name .. " to the bag.")
end

-- Bound to a key and to /mbb add. With MoveAnythingPlus loaded, its frame finder picks the
-- frame (mouse wheel walks the stack under the cursor, click picks); otherwise the frame
-- under the mouse is taken at once.
local function AddHovered()
    if type(MoveAnything_StartPicker) == "function" then
        MoveAnything_StartPicker(function(name, f) AddFrame(f or getglobal(name)) end,
            "MishiMinimapButtonBag: click the button to add")
        return
    end
    local f = GetMouseFocus()
    if not f or f == WorldFrame then
        Print("point at a button first. /mbb add is best used from its key binding.")
        return
    end
    AddFrame(f)
end

-- The same from the options window. Without MoveAnythingPlus the mouse is on the clicked
-- button, so give time to point at the one to add. onTick gets the seconds left, then nil.
local ADD_DELAY = 4
local addTimer = CreateFrame("Frame")
addTimer:Hide()
addTimer:SetScript("OnUpdate", function()
    this.left = this.left - arg1
    if this.left > 0 then
        this.onTick(math.ceil(this.left))
    else
        this:Hide()
        this.onTick(nil)
        AddHovered()
    end
end)

local function AddFromMenu(onTick)
    if type(MoveAnything_StartPicker) == "function" then
        AddHovered()
        return
    end
    addTimer.left = ADD_DELAY
    addTimer.onTick = onTick
    addTimer:Show()
end

---------------------------------------------------------------------------------------
-- Slash commands

local function FindByName(query)
    query = string.lower(query)
    local hits = {}
    local function check(name)
        if name and string.find(string.lower(name), query, 1, true) then hits[name] = true end
    end
    for i = 1, table.getn(order) do check(order[i]:GetName()) end
    for name in pairs(skipped) do check(name) end
    for name in pairs(db.keep) do check(name) end
    for name in pairs(db.added) do check(name) end
    local list = {}
    for name in pairs(hits) do table.insert(list, name) end
    table.sort(list)
    return list
end

local function Usage()
    Print("v" .. VERSION .. " commands (/mmbb works too):")
    Print("/mbb - open or close the bag")
    Print("/mbb list - show collected and kept buttons")
    Print("/mbb add - add the button under the cursor (bind a key for it in Key Bindings;"
        .. " uses MoveAnything+'s frame finder when that is loaded)")
    Print("/mbb keep <name> - leave a button on the minimap (part of the name is enough)")
    Print("/mbb take <name> - put a kept button back in the bag")
    Print("/mbb cols <n> - buttons per row (now " .. db.columns .. ")")
    Print("/mbb scan - look for new buttons now")
    Print("/mbb on, /mbb off - collect buttons, or put them all back on the minimap")
    Print("/mbb options - window for strata, scale, buttons per row and adding buttons")
    Print("/mbb scale <n> - size of the button and the bag, " .. MIN_SCALE .. " to " .. MAX_SCALE .. " (now " .. db.scale .. ")")
    Print("/mbb lock - lock the bag button so it can't be dragged, or unlock it (now " .. (db.locked and "locked" or "unlocked") .. ")")
    Print("/mbb lost - find the bag button, and bring it back if it's off screen or hidden")
    Print("/mbb center - put the bag button in the middle of the screen")
    Print("/mbb reset - move the bag button back to its default spot on the minimap")
end

local function Slash(msg)
    local _, _, cmd, rest = string.find(msg or "", "^%s*(%S*)%s*(.-)%s*$")
    cmd = string.lower(cmd or "")
    if cmd == "" then
        ToggleBag()
    elseif cmd == "help" or cmd == "?" then
        Usage()
    elseif cmd == "scan" then
        Scan()
        Print(table.getn(order) .. " buttons in the bag.")
    elseif cmd == "list" then
        local names = {}
        for i = 1, table.getn(order) do table.insert(names, order[i]:GetName()) end
        Print("In the bag (" .. table.getn(names) .. "): " .. (table.getn(names) > 0 and table.concat(names, ", ") or "none"))
        local kept = {}
        for name in pairs(db.keep) do table.insert(kept, name) end
        table.sort(kept)
        Print("Kept on minimap: " .. (table.getn(kept) > 0 and table.concat(kept, ", ") or "none"))
        local added = {}
        for name in pairs(db.added) do table.insert(added, name) end
        table.sort(added)
        Print("Added by hand: " .. (table.getn(added) > 0 and table.concat(added, ", ") or "none"))
    elseif cmd == "add" then
        AddHovered()
    elseif cmd == "keep" or cmd == "take" then
        if rest == "" then Print("give part of a button name; /mbb list shows them") return end
        local hits = FindByName(rest)
        if table.getn(hits) == 0 then Print("no button matches '" .. rest .. "'") return end
        if table.getn(hits) > 1 then Print("several match: " .. table.concat(hits, ", ")) return end
        local name = hits[1]
        if cmd == "keep" then
            db.keep[name] = true
            db.added[name] = nil
            local f = getglobal(name)
            if f then Release(f) end
            Print(name .. " stays on the minimap.")
        else
            db.keep[name] = nil
            skipped[name] = nil
            Print(name .. " goes back in the bag.")
        end
        Scan()
    elseif cmd == "cols" then
        local n = tonumber(rest)
        if not n or n < 1 or n > 20 then Print("cols takes a number from 1 to 20") return end
        db.columns = math.floor(n)
        Layout()
        MishiMinimapButtonBag.RefreshOptions()
        Print("now " .. db.columns .. " buttons per row.")
    elseif cmd == "scale" then
        local n = tonumber(rest)
        if not n or n < MIN_SCALE or n > MAX_SCALE then
            Print("scale is " .. db.scale .. "; give a number from " .. MIN_SCALE .. " to " .. MAX_SCALE .. " (1 is normal).")
            return
        end
        SetScale(n)
        MishiMinimapButtonBag.RefreshOptions()
        Print("scale is now " .. db.scale .. ".")
    elseif cmd == "lock" or cmd == "unlock" then
        db.locked = cmd == "lock" and not db.locked
        MishiMinimapButtonBag.RefreshOptions()
        Print(db.locked and "the bag button is locked in place. /mbb lock again to unlock it."
            or "the bag button is unlocked; drag it to move it.")
    elseif cmd == "on" then
        db.enabled = true
        Scan()
        Print("collecting minimap buttons (" .. table.getn(order) .. ").")
    elseif cmd == "off" then
        db.enabled = false
        while table.getn(order) > 0 do Release(order[1]) end
        bagFrame:Hide()
        Layout()
        Print("all buttons put back on the minimap. /mbb on to collect again.")
    elseif cmd == "reset" then
        if HeldElsewhere() then return end
        db.angle = defaults.angle
        ResetButton(nil)
        Print("bag button moved back to the minimap.")
    elseif cmd == "lost" then
        FindLostButton()
    elseif cmd == "center" or cmd == "centre" then
        CenterButton()
    elseif cmd == "options" or cmd == "option" or cmd == "config" then
        MishiMinimapButtonBag.ToggleOptions()
    else
        Usage()
    end
end

---------------------------------------------------------------------------------------
-- Startup. Addons create their buttons at different times (load, PLAYER_LOGIN, later
-- timers), so scan a few times after entering the world.

local rescanAt = { 1, 3, 8, 20 }

local events = CreateFrame("Frame")
events:RegisterEvent("VARIABLES_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", function()
    if event == "VARIABLES_LOADED" then
        MishiMinimapButtonBagDB = MishiMinimapButtonBagDB or {}
        db = MishiMinimapButtonBagDB
        for k, v in pairs(defaults) do
            if db[k] == nil then
                if type(v) == "table" then db[k] = {} else db[k] = v end
            end
        end
        CreateBag()
        CreateBagButton()
        Layout()
        SLASH_MISHIMINIMAPBUTTONBAG1 = "/mmbb"
        SLASH_MISHIMINIMAPBUTTONBAG2 = "/mbb"
        SLASH_MISHIMINIMAPBUTTONBAG3 = "/mishiminimapbuttonbag"
        SlashCmdList["MISHIMINIMAPBUTTONBAG"] = Slash
    elseif event == "PLAYER_ENTERING_WORLD" and db then
        Scan()
        local elapsed, step = 0, 1
        events:SetScript("OnUpdate", function()
            elapsed = elapsed + arg1
            if elapsed >= rescanAt[step] then
                Scan()
                step = step + 1
                if step > table.getn(rescanAt) then events:SetScript("OnUpdate", nil) end
            end
        end)
    end
end)

-- For tests and other addons.
MishiMinimapButtonBag = {
    Scan = Scan, Layout = Layout, Toggle = ToggleBag,
    Collected = function() return order end,
    Release = Release,
    Add = AddFrame, AddHovered = AddHovered, AddFromMenu = AddFromMenu,
    SetScale = SetScale, MIN_SCALE = MIN_SCALE, MAX_SCALE = MAX_SCALE,
    Lost = FindLostButton, Center = CenterButton,
    ApplyStrata = ApplyStrata,
    GetDB = function() return db end,
}
