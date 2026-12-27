-- The /mbb options window: how high the bag button and the open bag sit above other
-- windows (frame strata), how many buttons go in a row, their scale, the lock for the bag
-- button, and a button for /mbb add.

local MBB = MishiMinimapButtonBag

local STRATA = {
    "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG",
    "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}
local LABELS = {
    "Background", "Low", "Medium", "High", "Dialog",
    "Fullscreen", "Fullscreen dialog", "Tooltip",
}
local MAX_COLUMNS = 20

local window
local rows = {}
local lockCheck, scaleSlider, scaleLabel, refreshing

local function StrataIndex(value)
    for i = 1, table.getn(STRATA) do
        if STRATA[i] == value then return i end
    end
    return 3
end

local function StrataRow(key)
    return {
        get = function() return StrataIndex(MBB.GetDB()[key]) end,
        set = function(i)
            MBB.GetDB()[key] = STRATA[i]
            MBB.ApplyStrata()
        end,
        max = table.getn(STRATA),
        text = function(i) return LABELS[i] end,
    }
end

local settings = {
    { label = "Bag button strata", row = StrataRow("buttonStrata") },
    { label = "Open bag strata", row = StrataRow("bagStrata") },
    { label = "Buttons per row", row = {
        get = function() return MBB.GetDB().columns end,
        set = function(i)
            MBB.GetDB().columns = i
            MBB.Layout()
        end,
        max = MAX_COLUMNS,
        text = function(i) return i end,
    } },
}

local function ShowScale()
    scaleLabel:SetText(string.format("Scale: %d%%", math.floor(MBB.GetDB().scale * 100 + 0.5)))
end

local function Refresh()
    if not window then return end
    refreshing = true   -- the slider snaps to its steps; don't write that back
    scaleSlider:SetValue(MBB.GetDB().scale)
    refreshing = nil
    ShowScale()
    lockCheck:SetChecked(MBB.GetDB().locked)
    for i = 1, table.getn(rows) do
        local r = rows[i]
        local v = r.data.get()
        r.value:SetText(r.data.text(v))
        if v <= 1 then r.down:Disable() else r.down:Enable() end
        if v >= r.data.max then r.up:Disable() else r.up:Enable() end
    end
end

local function Step(data, delta)
    local v = data.get() + delta
    if v < 1 or v > data.max then return end
    data.set(v)
    Refresh()
end

local function ArrowButton(parent, direction, data, delta)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(26)
    b:SetHeight(26)
    local art = "Interface\\Buttons\\UI-SpellbookIcon-" .. direction .. "Page-"
    b:SetNormalTexture(art .. "Up")
    b:SetPushedTexture(art .. "Down")
    b:SetDisabledTexture(art .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", function() Step(data, delta) end)
    return b
end

local function PanelButton(name, text, x, y, width, onClick)
    local b = CreateFrame("Button", "MishiMinimapButtonBagOptions" .. name, window, "UIPanelButtonTemplate")
    b:SetWidth(width)
    b:SetHeight(22)
    b:SetPoint("BOTTOM", window, "BOTTOM", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Create()
    window = CreateFrame("Frame", "MishiMinimapButtonBagOptions", UIParent)
    window:Hide()
    window:SetWidth(360)
    window:SetHeight(330)
    window:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
    window:SetFrameStrata("FULLSCREEN_DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    window:EnableMouse(true)
    window:SetMovable(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", function() this:StartMoving() end)
    window:SetScript("OnDragStop", function() this:StopMovingOrSizing() end)
    window:SetScript("OnHide", function() this:StopMovingOrSizing() end)
    table.insert(UISpecialFrames, "MishiMinimapButtonBagOptions")

    local title = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", window, "TOP", 0, -20)
    title:SetText("Mishi Minimap Button Bag")

    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -6)
    close:SetScript("OnClick", function() window:Hide() end)

    for i = 1, table.getn(settings) do
        local y = -58 - (i - 1) * 30
        local data = settings[i].row
        local label = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("LEFT", window, "TOPLEFT", 26, y)
        label:SetText(settings[i].label)

        local up = ArrowButton(window, "Next", data, 1)
        up:SetPoint("CENTER", window, "TOPRIGHT", -36, y)
        local down = ArrowButton(window, "Prev", data, -1)
        down:SetPoint("CENTER", window, "TOPRIGHT", -188, y)
        local value = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        value:SetPoint("CENTER", window, "TOPRIGHT", -112, y)

        rows[i] = { data = data, up = up, down = down, value = value }
    end

    local y = -58 - table.getn(settings) * 30
    scaleLabel = window:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    scaleLabel:SetPoint("LEFT", window, "TOPLEFT", 26, y)

    local name = "MishiMinimapButtonBagOptionsScale"
    scaleSlider = CreateFrame("Slider", name, window, "OptionsSliderTemplate")
    scaleSlider:SetWidth(170)
    scaleSlider:SetPoint("CENTER", window, "TOPRIGHT", -112, y)
    scaleSlider:SetMinMaxValues(MBB.MIN_SCALE, MBB.MAX_SCALE)
    scaleSlider:SetValueStep(0.05)
    getglobal(name .. "Text"):SetText("")
    getglobal(name .. "Low"):SetText(MBB.MIN_SCALE * 100 .. "%")
    getglobal(name .. "High"):SetText(MBB.MAX_SCALE * 100 .. "%")
    scaleSlider:SetScript("OnValueChanged", function()
        if refreshing then return end
        MBB.SetScale(math.floor(this:GetValue() * 20 + 0.5) / 20)
        ShowScale()
    end)

    lockCheck = CreateFrame("CheckButton", "MishiMinimapButtonBagOptionsLock", window, "UICheckButtonTemplate")
    lockCheck:SetWidth(26)
    lockCheck:SetHeight(26)
    lockCheck:SetPoint("LEFT", window, "TOPLEFT", 22, y - 38)
    local lockText = getglobal("MishiMinimapButtonBagOptionsLockText")
    lockText:SetFontObject(GameFontHighlight)
    lockText:SetText("Lock the bag button in place")
    lockCheck:SetScript("OnClick", function()
        MBB.GetDB().locked = this:GetChecked() and true or false
    end)

    local hint = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("TOP", window, "TOP", 0, -218)
    hint:SetWidth(310)
    hint:SetText("Strata: raise it if other windows cover the button or bag.")

    local add
    add = PanelButton("Add", "Add a button to the bag", 0, 50, 270, function()
        MBB.AddFromMenu(function(left)
            add:SetText(left and ("Point at the button to add: " .. left) or "Add a button to the bag")
        end)
    end)
    PanelButton("Find", "Find button", -70, 22, 130, MBB.Lost)
    PanelButton("Center", "Center button", 70, 22, 130, MBB.Center)
end

MBB.RefreshOptions = Refresh

MBB.ToggleOptions = function()
    if not window then Create() end
    if window:IsShown() then
        window:Hide()
    else
        Refresh()
        window:Show()
    end
end
