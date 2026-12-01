local ADDON = ...

local DELETE_POPUPS = {
    DELETE_ITEM = true,
    DELETE_GOOD_ITEM = true,
    DELETE_QUEST_ITEM = true,
    DELETE_GOOD_QUEST_ITEM = true,
}

local db

-- Manual locks are one item instance (db.guids). db.items is the older
-- lock-every-copy list. db.free exempts one instance from that list.
-- autoGuid / autoID are rebuilt from equipment sets and are not saved.
local guidIDs = {}
local autoGuid = {}
local autoID = {}
local autoKnown = {}
local gearCheck
local gearQuiet

local function Secret(value)
    return issecretvalue and issecretvalue(value)
end

local function Knows(event)
    if not (C_EventUtils and C_EventUtils.IsEventValid) then
        return true
    end
    local ok, valid = pcall(C_EventUtils.IsEventValid, event)
    return ok and valid == true
end

local function FlagIDs(source)
    local out = {}
    if type(source) ~= "table" then
        return out
    end
    for key, value in pairs(source) do
        local id = tonumber(key)
        if id and id > 0 and value and not Secret(id) then
            out[id] = true
        end
    end
    return out
end

local function FlagGuids(source, keepID)
    local out = {}
    if type(source) ~= "table" then
        return out
    end
    for key, value in pairs(source) do
        if type(key) == "string" and key ~= "" and not Secret(key) and value and not Secret(value) then
            if keepID then
                local id = tonumber(value)
                out[key] = (id and id > 0) and id or true
            else
                out[key] = true
            end
        end
    end
    return out
end

local function CleanPieces(source)
    local out = {}
    if type(source) ~= "table" then
        return out
    end
    for setKey, slots in pairs(source) do
        if type(slots) == "table" and not Secret(setKey) then
            local clean = {}
            local any = false
            for slotKey, guid in pairs(slots) do
                if type(guid) == "string" and guid ~= "" and not Secret(guid) then
                    clean[tostring(slotKey)] = guid
                    any = true
                end
            end
            if any then
                out[tostring(setKey)] = clean
            end
        end
    end
    return out
end

local function RebuildGuidIDs()
    guidIDs = {}
    if not db then
        return
    end
    for _, value in pairs(db.guids) do
        if type(value) == "number" and value > 0 then
            guidIDs[value] = true
        end
    end
end

local function InitDB()
    if type(BagLockDB) ~= "table" then
        BagLockDB = {}
    end
    BagLockDB.items = FlagIDs(BagLockDB.items)
    BagLockDB.guids = FlagGuids(BagLockDB.guids, true)
    BagLockDB.free = FlagGuids(BagLockDB.free, false)
    BagLockDB.gearFree = FlagGuids(BagLockDB.gearFree, false)
    BagLockDB.setPieces = CleanPieces(BagLockDB.setPieces)
    if type(BagLockDB.gearSets) ~= "boolean" then
        BagLockDB.gearSets = true
    end
    db = BagLockDB
    RebuildGuidIDs()
end

-- A gear-set hit ignores an alt-click exemption. GearHit applies it.
local function GearOwns(guid, itemID)
    if not db or db.gearSets == false then
        return false
    end
    if type(guid) == "string" and autoGuid[guid] then
        return true
    end
    return type(itemID) == "number" and autoID[itemID] == true
end

local function GearHit(guid, itemID)
    if type(guid) == "string" and db and db.gearFree[guid] then
        return false
    end
    return GearOwns(guid, itemID)
end

local function ManuallyLocked(guid, itemID)
    if not db then
        return false
    end
    if type(guid) == "string" and db.guids[guid] then
        return true
    end
    if type(itemID) ~= "number" or not db.items[itemID] then
        return false
    end
    return not (type(guid) == "string" and db.free[guid])
end

local function Locked(guid, itemID)
    return ManuallyLocked(guid, itemID) or GearHit(guid, itemID)
end

-- A set item uses the blue lock even when you also locked it yourself.
local function GearMarked(guid, itemID)
    if GearHit(guid, itemID) then
        return true
    end
    return not guid and type(itemID) == "number" and autoKnown[itemID] == true
end

local function ItemID(bag, slot)
    local fn = C_Container and C_Container.GetContainerItemID
    if type(fn) ~= "function" or type(bag) ~= "number" or type(slot) ~= "number" then
        return nil
    end
    local ok, id = pcall(fn, bag, slot)
    if ok and type(id) == "number" and not Secret(id) and id > 0 then
        return id
    end
end

local function ItemLink(bag, slot)
    local fn = C_Container and C_Container.GetContainerItemLink
    if type(fn) ~= "function" then
        return nil
    end
    local ok, link = pcall(fn, bag, slot)
    if ok and type(link) == "string" and not Secret(link) and link ~= "" then
        return link
    end
end

local function LocationGUID(bag, slot)
    if not ItemLocation or type(ItemLocation.CreateFromBagAndSlot) ~= "function" or not C_Item or type(C_Item.GetItemGUID) ~= "function" then
        return nil
    end
    local created, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
    if not created or type(loc) ~= "table" or type(loc.IsValid) ~= "function" then
        return nil
    end
    local checked, valid = pcall(loc.IsValid, loc)
    if not checked or Secret(valid) or not valid then
        return nil
    end
    local got, guid = pcall(C_Item.GetItemGUID, loc)
    if got and type(guid) == "string" and not Secret(guid) and guid ~= "" then
        return guid
    end
end

-- One physical item. itemID is the name; the guid is that copy.
local function SlotIdentity(bag, slot)
    local itemID, guid, link
    local fn = C_Container and C_Container.GetContainerItemInfo
    if type(fn) == "function" then
        local ok, info = pcall(fn, bag, slot)
        if ok and type(info) == "table" then
            if type(info.itemID) == "number" and not Secret(info.itemID) and info.itemID > 0 then
                itemID = info.itemID
            end
            if type(info.itemGUID) == "string" and not Secret(info.itemGUID) and info.itemGUID ~= "" then
                guid = info.itemGUID
            end
            if type(info.hyperlink) == "string" and not Secret(info.hyperlink) and info.hyperlink ~= "" then
                link = info.hyperlink
            end
        end
    end
    if not itemID then
        itemID = ItemID(bag, slot)
    end
    if not link then
        link = ItemLink(bag, slot)
    end
    if itemID and not guid then
        guid = LocationGUID(bag, slot)
    end
    return itemID, guid, link
end

-- Widget reads throw when a pooled button has been unparented. ContainerFrameItemButtonMixin:GetBagID
-- is `return self.bagID or self:GetParent():GetID()`, so a nil parent is "attempt to index a nil value"
-- inside Blizzard's function, attributed to us. Bank panel buttons have no GetBagID; they use
-- GetBankTabID and GetContainerSlotID. Never write a field on the button either way.
local function Call(widget, method)
    if type(widget) ~= "table" then
        return nil
    end
    local fn = widget[method]
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, widget)
    if ok and value ~= nil and not Secret(value) then
        return value
    end
end

local function Field(widget, key)
    if type(widget) ~= "table" then
        return nil
    end
    local ok, value = pcall(function()
        return widget[key]
    end)
    if ok and not Secret(value) then
        return value
    end
end

local function ButtonBagSlot(button)
    if type(button) ~= "table" then
        return nil
    end
    -- Bank slots identify themselves with the tab id. Their frame id is not the slot.
    local bag = Call(button, "GetBankTabID")
    local slot
    if type(bag) == "number" then
        slot = Call(button, "GetContainerSlotID")
    else
        bag = Call(button, "GetBagID")
        if type(bag) ~= "number" then
            local stored = Field(button, "bag")
            if type(stored) == "number" then
                bag = stored
            end
        end
        slot = Call(button, "GetID")
        if type(bag) ~= "number" then
            bag = Call(Call(button, "GetParent"), "GetID")
        end
    end
    if type(bag) == "number" and not Secret(bag) and type(slot) == "number" and not Secret(slot) and slot > 0 then
        return bag, slot
    end
end

local function CursorIdentity()
    local guid, itemID
    if C_Cursor and C_Cursor.GetCursorItem then
        local ok, loc = pcall(C_Cursor.GetCursorItem)
        if ok and loc then
            if C_Item and C_Item.GetItemGUID then
                local got, value = pcall(C_Item.GetItemGUID, loc)
                if got and type(value) == "string" and not Secret(value) and value ~= "" then
                    guid = value
                end
            end
            if C_Item and C_Item.GetItemID then
                local idOk, id = pcall(C_Item.GetItemID, loc)
                if idOk and type(id) == "number" and not Secret(id) and id > 0 then
                    itemID = id
                end
            end
        end
    end
    if not itemID and GetCursorInfo then
        local ok, kind, id = pcall(GetCursorInfo)
        if ok and kind == "item" and type(id) == "number" and not Secret(id) and id > 0 then
            itemID = id
        end
    end
    return guid, itemID
end

local function Note(text)
    if UIErrorsFrame then
        UIErrorsFrame:AddMessage(text, 0.83, 0.69, 0.35, 1)
    end
end

local function Shown(frame)
    local shown = Call(frame, "IsShown")
    -- IsShown returns 1, not true.
    return shown and true or false
end

local function MerchantSelling()
    if not Shown(MerchantFrame) then
        return false
    end
    -- Buyback is tab 2. A missing tab is the sell tab.
    return MerchantFrame.selectedTab ~= 2
end

-- Right-click on a bag item deposits or attaches while one of these is open.
-- The click has to reach Blizzard. A shield over the slot swallows it.
local function HandoffOpen()
    return Shown(BankFrame) or Shown(GuildBankFrame) or Shown(MailFrame) or Shown(TradeFrame)
end

-- Alt alone, so shift-link and ctrl-dress still belong to the bag button.
local function AltLocking()
    return IsAltKeyDown() and not IsShiftKeyDown() and not IsControlKeyDown()
end

local function ApplyLockTexture(tex)
    tex:SetTexCoord(0, 1, 0, 1)
    if tex.SetDesaturated then
        pcall(tex.SetDesaturated, tex, false)
    end
    local ok = tex:SetTexture("Interface\\AddOns\\BagLock\\Media\\Lock")
    if tex.SetVertexColor then
        tex:SetVertexColor(1, 1, 1)
    end
    if ok == false then
        tex:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
        if tex.SetDesaturated then
            pcall(tex.SetDesaturated, tex, true)
        end
        tex:SetVertexColor(1, 0.82, 0.28)
    end
end

-- Same badge as the padlock. The lock itself is blue.
local function ApplyGearTexture(tex)
    tex:SetTexCoord(0, 1, 0, 1)
    if tex.SetDesaturated then
        pcall(tex.SetDesaturated, tex, false)
    end
    local ok = tex:SetTexture("Interface\\AddOns\\BagLock\\Media\\Set")
    if tex.SetVertexColor then
        tex:SetVertexColor(1, 1, 1)
    end
    if ok == false then
        tex:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
        if tex.SetDesaturated then
            pcall(tex.SetDesaturated, tex, true)
        end
        tex:SetVertexColor(0.45, 0.75, 1)
    end
end

local function SetLockIcon(host, gear)
    gear = gear and true or false
    if host.gear == gear then
        return
    end
    host.gear = gear
    if gear then
        ApplyGearTexture(host.icon)
    else
        ApplyLockTexture(host.icon)
    end
end

-- A child of the bag button that has a mouse script joins that click's path,
-- even while it is hidden. UseContainerItem then counts as BagLock and the
-- client blocks it. Writing a field on the button does the same. The padlock
-- and the shield are parented to UIParent, and nothing is stored on the button.
local function PassMouse(frame)
    frame:EnableMouse(false)
    if frame.SetMouseClickEnabled then
        frame:SetMouseClickEnabled(false)
    end
    if frame.SetMouseMotionEnabled then
        frame:SetMouseMotionEnabled(false)
    end
    if frame.SetPropagateMouseClicks then
        frame:SetPropagateMouseClicks(false)
    end
    if frame.SetPropagateMouseMotion then
        frame:SetPropagateMouseMotion(false)
    end
end

local function GrabMouse(frame)
    frame:EnableMouse(true)
    if frame.SetMouseClickEnabled then
        frame:SetMouseClickEnabled(true)
    end
    if frame.SetMouseMotionEnabled then
        frame:SetMouseMotionEnabled(true)
    end
    -- EnableMouse turns propagation back on. Force it off last so the click
    -- stops here and never reaches the bag button.
    if frame.SetPropagateMouseClicks then
        frame:SetPropagateMouseClicks(false)
    end
    if frame.SetPropagateMouseMotion then
        frame:SetPropagateMouseMotion(false)
    end
end

local function Raise(host, button, extra)
    local strata = "HIGH"
    if button.GetFrameStrata then
        local ok, buttonStrata = pcall(button.GetFrameStrata, button)
        if ok and (buttonStrata == "DIALOG" or buttonStrata == "FULLSCREEN" or buttonStrata == "FULLSCREEN_DIALOG" or buttonStrata == "TOOLTIP") then
            strata = buttonStrata
        end
    end
    if host.SetFrameStrata then
        pcall(host.SetFrameStrata, host, strata)
    end
    if host.SetFrameLevel and button.GetFrameLevel then
        local ok, level = pcall(button.GetFrameLevel, button)
        if ok and type(level) == "number" then
            pcall(host.SetFrameLevel, host, level + (extra or 50))
        end
    end
end

local function ButtonVisible(button)
    local shown = Call(button, "IsVisible")
    if not shown then
        return false
    end
    -- A button the pool has released has no parent. Anchoring to it errors.
    return Call(button, "GetParent") ~= nil
end

-- HasItem stays true while a just-moved item is still drawing and its id is not ready.
local function SlotOccupied(button)
    if not button.HasItem then
        return false
    end
    local ok, has = pcall(button.HasItem, button)
    return ok and has and not Secret(has) and true or false
end

local overlayParent
local function OverlayParent()
    if overlayParent then
        return overlayParent
    end
    overlayParent = CreateFrame("Frame", nil, UIParent)
    overlayParent:SetSize(1, 1)
    overlayParent:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    overlayParent:SetFrameStrata("HIGH")
    PassMouse(overlayParent)
    return overlayParent
end

local hosts = {}
local shields = {}
local unresolvedSince = {}
local guidSince = {}
local openShields = 0
local openHosts = 0

local Paint, Refresh, Toggle
-- Set once HandleModifiedItemClick is hooked. Until then, Alt still uses the shield.
local usesModifiedHook = false

local function ShieldClick(button, mouseButton)
    local bag, slot = ButtonBagSlot(button)
    if mouseButton == "LeftButton" and AltLocking() and bag and Toggle(bag, slot) then
        return
    end
    if not (bag and MerchantSelling()) then
        return
    end
    local itemID, guid, link = SlotIdentity(bag, slot)
    if not Locked(guid, itemID) then
        return
    end
    if link then
        Note(link .. " is locked.")
    else
        Note("That item is locked.")
    end
end

local function ShowShieldTip(button)
    local bag, slot = ButtonBagSlot(button)
    if not bag or not GameTooltip or not GameTooltip.SetOwner or not GameTooltip.SetBagItem then
        return
    end
    pcall(function()
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(bag, slot)
        GameTooltip:Show()
    end)
end

local function TrackShown(frame, wasShown, count)
    local shown = frame:IsShown()
    if shown and not wasShown then
        return count + 1
    end
    if wasShown and not shown then
        return count - 1
    end
    return count
end

local function LockHost(button)
    local host = hosts[button]
    if host then
        return host
    end
    -- Icon only. No mouse scripts. Parent is UIParent, not the bag button.
    host = CreateFrame("Frame", nil, OverlayParent())
    host:SetSize(15, 15)
    PassMouse(host)
    local icon = host:CreateTexture(nil, "OVERLAY", nil, 7)
    icon:SetAllPoints(host)
    ApplyLockTexture(icon)
    host.icon = icon
    host:Hide()
    hosts[button] = host
    return host
end

local function PlaceHost(host, button)
    if not ButtonVisible(button) then
        return false
    end
    host:ClearAllPoints()
    local ok = pcall(host.SetPoint, host, "TOPRIGHT", button, "TOPRIGHT", -2, -2)
    if not ok then
        pcall(host.Hide, host)
        return false
    end
    Raise(host, button, 40)
    PassMouse(host)
    return true
end

local function SetHostShown(host, on)
    local was = host:IsShown()
    host:SetShown(on)
    openHosts = TrackShown(host, was, openHosts)
end

-- The shield is not a child of the bag button. It is shown only at a vendor,
-- over a locked item, and only while Alt is up. Alt-click is handled by a
-- post-hook on HandleModifiedItemClick, which bags and the bank already call,
-- so the shield never sits on a bank, mail, or trade click.
-- Ordinary use never hits it, so the bag button's OnClick stays Blizzard's.
local function EnsureShield(button)
    local shield = shields[button]
    if shield then
        return shield
    end
    shield = CreateFrame("Frame", nil, OverlayParent())
    shield.owner = button
    shield:SetScript("OnHide", function(self)
        PassMouse(self)
    end)
    shield:SetScript("OnMouseUp", function(self, mouseButton)
        if self.owner then
            pcall(ShieldClick, self.owner, mouseButton)
        end
    end)
    shield:SetScript("OnEnter", function(self)
        if self.owner then
            pcall(ShowShieldTip, self.owner)
        end
    end)
    shield:SetScript("OnLeave", function()
        if GameTooltip_Hide then
            pcall(GameTooltip_Hide)
        end
    end)
    PassMouse(shield)
    shield:Hide()
    shields[button] = shield
    return shield
end

local function SetShield(button, on)
    if not on then
        local shield = shields[button]
        if not shield then
            return
        end
        local was = shield:IsShown()
        PassMouse(shield)
        shield:Hide()
        openShields = TrackShown(shield, was, openShields)
        return
    end
    if not ButtonVisible(button) then
        return
    end
    local shield = EnsureShield(button)
    local was = shield:IsShown()
    shield:ClearAllPoints()
    local top = pcall(shield.SetPoint, shield, "TOPLEFT", button, "TOPLEFT", 0, 0)
    local bottom = top and pcall(shield.SetPoint, shield, "BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
    if not bottom then
        PassMouse(shield)
        shield:Hide()
        openShields = TrackShown(shield, was, openShields)
        return
    end
    shield:Show()
    Raise(shield, button, 100)
    GrabMouse(shield)
    openShields = TrackShown(shield, was, openShields)
end

local function HideOverlay(button)
    local host = hosts[button]
    if host then
        SetHostShown(host, false)
    end
    SetShield(button, false)
end

local retryQueued = false
local function RetryLater()
    if retryQueued or not (C_Timer and C_Timer.After) then
        return
    end
    retryQueued = true
    C_Timer.After(0.1, function()
        retryQueued = false
        Refresh()
    end)
end

-- A slot can draw an item before GetContainerItemID will answer, which is
-- common the moment an equipped piece lands back in the bag. Cover that slot
-- at a vendor until the id arrives so the click cannot sell it.
local function Unresolved(button, occupied, itemID)
    if itemID or not occupied then
        unresolvedSince[button] = nil
        return false
    end
    local now = GetTime and GetTime() or 0
    local since = unresolvedSince[button]
    if not since then
        unresolvedSince[button] = now
        since = now
    end
    if now - since >= 1 then
        return false
    end
    RetryLater()
    return true
end

-- The id can arrive a moment before the guid. Cover copies of an item we
-- have locked individually until the guid shows which copy this is.
local function GuidPending(button, itemID, guid)
    if guid or not itemID or autoID[itemID] or (db and db.items[itemID]) then
        guidSince[button] = nil
        return false
    end
    if not guidIDs[itemID] and not autoKnown[itemID] then
        guidSince[button] = nil
        return false
    end
    local now = GetTime and GetTime() or 0
    local since = guidSince[button]
    if not since then
        guidSince[button] = now
        since = now
    end
    if now - since >= 1 then
        return false
    end
    RetryLater()
    return true
end

Paint = function(button)
    if type(button) ~= "table" or type(Field(button, "CreateTexture")) ~= "function" then
        return
    end
    if not ButtonVisible(button) then
        unresolvedSince[button] = nil
        guidSince[button] = nil
        HideOverlay(button)
        return
    end
    local bag, slot = ButtonBagSlot(button)
    if not bag then
        HideOverlay(button)
        return
    end
    local itemID, guid = SlotIdentity(bag, slot)
    local occupied = SlotOccupied(button)
    local pending = Unresolved(button, occupied, itemID)
    local waiting = GuidPending(button, itemID, guid)
    local locked = Locked(guid, itemID) or waiting
    -- Alt alone unlocks through HandleModifiedItemClick, so the shield stays off
    -- and the click still reaches the bag button. While the bank, guild bank,
    -- mailbox, or trade window is open the click has to stay Blizzard's too.
    local shield = MerchantSelling() and not AltLocking() and not HandoffOpen() and (locked or pending)
    if not shield and not usesModifiedHook and AltLocking() and not HandoffOpen() and (itemID or occupied) then
        shield = true
    end
    local host = hosts[button]
    local keepIcon = host and host:IsShown() and pending
    if not locked and not keepIcon and not shield then
        HideOverlay(button)
        return
    end
    if locked or keepIcon then
        host = LockHost(button)
        if locked then
            SetLockIcon(host, GearMarked(guid, itemID))
        end
        if PlaceHost(host, button) then
            SetHostShown(host, true)
        else
            SetHostShown(host, false)
        end
    elseif host then
        SetHostShown(host, false)
    end
    SetShield(button, shield and true or false)
end

Toggle = function(bag, slot)
    local itemID, guid, link = SlotIdentity(bag, slot)
    if not itemID or not db then
        return false
    end
    local name = link or "Item"
    if not guid then
        Note(name .. " is not ready.")
        return true
    end
    if Locked(guid, itemID) then
        db.guids[guid] = nil
        if db.items[itemID] then
            db.free[guid] = true
        end
        if GearOwns(guid, itemID) then
            db.gearFree[guid] = true
        end
        Note(name .. " unlocked.")
    else
        db.guids[guid] = itemID
        db.free[guid] = nil
        db.gearFree[guid] = nil
        guidIDs[itemID] = true
        Note(name .. " locked.")
    end
    RebuildGuidIDs()
    if db.guids[guid] then
        guidIDs[itemID] = true
    end
    Refresh()
    return true
end

local hookedUpdate = {}
local Arm
local function HookUpdate(frame)
    if not frame or hookedUpdate[frame] or type(hooksecurefunc) ~= "function" then
        return
    end
    if type(frame.UpdateItems) ~= "function" then
        return
    end
    -- Bag contents are applied here, after BAG_UPDATE. Painting from the event
    -- alone runs before the slot has its new item, so an unequipped piece can
    -- be sold before the lock is drawn.
    hookedUpdate[frame] = true
    hooksecurefunc(frame, "UpdateItems", function(self)
        pcall(Arm, self)
    end)
end

-- EnumerateValidItems walks to GetBagSize and yields a nil button for a slot that
-- has not been laid out yet. ipairs stops at the first hole, so those slots never
-- painted, and calling a method on the nil used to error. Skip anything that is
-- not a button, and let Paint swallow a button the pool is releasing.
local function EachButton(frame, visit)
    if type(frame) ~= "table" then
        return
    end
    if type(frame.EnumerateValidItems) == "function" then
        local ok, iter, state, start = pcall(frame.EnumerateValidItems, frame)
        if ok and type(iter) == "function" then
            for _, button in iter, state, start do
                if type(button) == "table" then
                    visit(button)
                end
            end
            return
        end
    end
    local items = frame.Items
    if type(items) ~= "table" then
        return
    end
    for i = 1, #items do
        local button = items[i]
        if type(button) == "table" then
            visit(button)
        end
    end
end

local function PaintSafe(button)
    if type(button) ~= "table" then
        return
    end
    local ok = pcall(Paint, button)
    if not ok then
        pcall(HideOverlay, button)
    end
end

Arm = function(frame)
    if type(frame) ~= "table" then
        return
    end
    HookUpdate(frame)
    EachButton(frame, PaintSafe)
end

local function ArmBank(panel)
    panel = panel or (BankFrame and BankFrame.BankPanel)
    if type(panel) ~= "table" or not Shown(panel) then
        return
    end
    EachButton(panel, PaintSafe)
end

local function HideStaleOverlays()
    if openHosts > 0 then
        for button, host in pairs(hosts) do
            if host:IsShown() and not ButtonVisible(button) then
                SetHostShown(host, false)
            end
        end
    end
    if openShields > 0 then
        for button, shield in pairs(shields) do
            if shield:IsShown() and not ButtonVisible(button) then
                SetShield(button, false)
            end
        end
    end
end

local SLOT_COUNT = 19

local function EquipCall(method, ...)
    local api = C_EquipmentSet
    if type(api) ~= "table" or type(api[method]) ~= "function" then
        return nil
    end
    local ok, a, b, c, d = pcall(api[method], ...)
    if not ok then
        return nil
    end
    return a, b, c, d
end

local function SetList()
    local raw = EquipCall("GetEquipmentSetIDs")
    if type(raw) ~= "table" then
        return nil
    end
    local list = {}
    local seen = {}
    local function add(id)
        if type(id) == "number" and not Secret(id) and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    for _, id in ipairs(raw) do
        add(id)
    end
    if #list == 0 then
        for _, id in pairs(raw) do
            add(id)
        end
    end
    return list
end

local function BagCount()
    local n = NUM_BAG_SLOTS
    if type(n) == "number" and not Secret(n) and n >= 0 then
        return n
    end
    return 4
end

local function BagSize(bag)
    local fn = C_Container and C_Container.GetContainerNumSlots
    if type(fn) ~= "function" then
        return 0
    end
    local ok, n = pcall(fn, bag)
    if ok and type(n) == "number" and not Secret(n) and n > 0 then
        return n
    end
    return 0
end

local function EquippedID(slot)
    if type(GetInventoryItemID) ~= "function" then
        return nil
    end
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    if ok and type(id) == "number" and not Secret(id) and id > 0 then
        return id
    end
end

local function EquippedGUID(slot)
    if not ItemLocation or type(ItemLocation.CreateFromEquipmentSlot) ~= "function" or not C_Item or type(C_Item.GetItemGUID) ~= "function" then
        return nil
    end
    local created, loc = pcall(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
    if not created or type(loc) ~= "table" or type(loc.IsValid) ~= "function" then
        return nil
    end
    local checked, valid = pcall(loc.IsValid, loc)
    if not checked or Secret(valid) or not valid then
        return nil
    end
    local got, guid = pcall(C_Item.GetItemGUID, loc)
    if got and type(guid) == "string" and not Secret(guid) and guid ~= "" then
        return guid
    end
end

local function SlotNumber(map, slot)
    if type(map) ~= "table" then
        return nil
    end
    local value = map[slot]
    if value == nil then
        value = map[tostring(slot)]
    end
    if type(value) ~= "number" then
        value = tonumber(value)
    end
    if type(value) == "number" and not Secret(value) then
        return value
    end
end

local function SlotFlag(map, slot)
    if type(map) ~= "table" then
        return false
    end
    local value = map[slot]
    if value == nil then
        value = map[tostring(slot)]
    end
    return value and true or false
end

-- Saved as guid + item id so a replaced set piece does not keep the old copy.
local function PackPiece(guid, itemID)
    return guid .. "\31" .. tostring(itemID)
end

local function UnpackPiece(value)
    if type(value) ~= "string" or value == "" then
        return nil
    end
    local guid, idText = value:match("^(.*)\31(%d+)$")
    local id = tonumber(idText)
    if guid and guid ~= "" and id and id > 0 then
        return guid, id
    end
    return value
end

local function RememberedOK(saved, itemID, guidAt)
    local guid, savedID = UnpackPiece(saved)
    if type(guid) ~= "string" or guid == "" then
        return nil
    end
    if savedID and savedID ~= itemID then
        return nil
    end
    local seen = guidAt[guid]
    if seen ~= nil and seen ~= itemID then
        return nil
    end
    -- A bare guid from an older save cannot be checked once it leaves the bags.
    if not savedID and seen == nil then
        return nil
    end
    return guid
end

-- GetItemLocations can close this client, so a set is read by item id and
-- matched to the piece you are wearing or to the only copy in your bags.
local function SyncGear()
    autoGuid = {}
    autoID = {}
    autoKnown = {}
    if not db or db.gearSets == false then
        return
    end
    local list = SetList()
    if not list then
        return
    end

    local owned = {}
    local guidAt = {}
    local function addOwned(itemID, guid)
        if type(itemID) ~= "number" then
            return
        end
        local bucket = owned[itemID]
        if not bucket then
            bucket = {}
            owned[itemID] = bucket
        end
        if type(guid) == "string" then
            if guidAt[guid] then
                return
            end
            guidAt[guid] = itemID
        end
        bucket[#bucket + 1] = guid or false
    end
    for slot = 0, SLOT_COUNT do
        addOwned(EquippedID(slot), EquippedGUID(slot))
    end
    for bag = 0, BagCount() do
        local n = BagSize(bag)
        for slot = 1, n do
            local itemID, guid = SlotIdentity(bag, slot)
            addOwned(itemID, guid)
        end
    end
    if Shown(BankFrame) then
        local bags = { BANK_CONTAINER or -1 }
        local extra = NUM_BANKBAGSLOTS
        if type(extra) ~= "number" or Secret(extra) or extra < 0 then
            extra = 0
        end
        for i = 1, extra do
            bags[#bags + 1] = i + 4
        end
        for i = 1, #bags do
            local bag = bags[i]
            local n = BagSize(bag)
            for slot = 1, n do
                local itemID, guid = SlotIdentity(bag, slot)
                addOwned(itemID, guid)
            end
        end
    end

    local keep = {}
    local pending = {}
    for i = 1, #list do
        local setID = list[i]
        local key = tostring(setID)
        keep[key] = true
        local ids = EquipCall("GetItemIDs", setID)
        if type(ids) == "table" then
            local ignored = EquipCall("GetIgnoredSlots", setID)
            local _, _, _, isEquipped = EquipCall("GetEquipmentSetInfo", setID)
            if Secret(isEquipped) then
                isEquipped = false
            end
            local remembered = db.setPieces[key]
            if type(remembered) ~= "table" then
                remembered = {}
                db.setPieces[key] = remembered
            end
            local used = {}
            for slot = 0, SLOT_COUNT do
                local slotKey = tostring(slot)
                if SlotFlag(ignored, slot) then
                    remembered[slotKey] = nil
                else
                    local itemID = SlotNumber(ids, slot)
                    if not itemID or itemID <= 0 then
                        remembered[slotKey] = nil
                    else
                        local guid = nil
                        if isEquipped then
                            local wornID = EquippedID(slot)
                            local wornGuid = EquippedGUID(slot)
                            if wornID == itemID and type(wornGuid) == "string" then
                                guid = wornGuid
                            end
                        end
                        if not guid then
                            local savedGuid = RememberedOK(remembered[slotKey], itemID, guidAt)
                            if savedGuid then
                                guid = savedGuid
                            elseif type(remembered[slotKey]) == "string" then
                                remembered[slotKey] = nil
                            end
                        end
                        if guid and used[guid] then
                            guid = nil
                            remembered[slotKey] = nil
                        end
                        if guid then
                            used[guid] = true
                            autoGuid[guid] = true
                            autoKnown[itemID] = true
                            remembered[slotKey] = PackPiece(guid, itemID)
                        else
                            pending[#pending + 1] = { key = key, slot = slotKey, itemID = itemID }
                        end
                    end
                end
            end
        end
    end
    for key in pairs(db.setPieces) do
        if not keep[key] then
            db.setPieces[key] = nil
        end
    end

    local perSet = {}
    for i = 1, #pending do
        local row = pending[i]
        local counts = perSet[row.key]
        if not counts then
            counts = {}
            perSet[row.key] = counts
        end
        counts[row.itemID] = (counts[row.itemID] or 0) + 1
    end
    local needed = {}
    for _, counts in pairs(perSet) do
        for itemID, count in pairs(counts) do
            if not needed[itemID] or count > needed[itemID] then
                needed[itemID] = count
            end
        end
    end
    for itemID, count in pairs(needed) do
        local bucket = owned[itemID]
        local found = {}
        local seenGuid = {}
        local ready = true
        if bucket then
            for n = 1, #bucket do
                local guid = bucket[n]
                if not guid then
                    ready = false
                elseif not seenGuid[guid] and not autoGuid[guid] then
                    seenGuid[guid] = true
                    found[#found + 1] = guid
                end
            end
        end
        -- Remember a guid only while that set is worn. A single bag copy can
        -- be the spare, with the saved piece sitting in the bank.
        if ready and #found == count then
            for n = 1, #found do
                autoGuid[found[n]] = true
            end
            autoKnown[itemID] = true
        else
            autoID[itemID] = true
        end
    end
end

-- Dropping a locked item on the merchant sells it without a bag click. That
-- is how an equipped piece gets sold: pick it up, then drop it on the vendor.
local guarding = false
local function GuardCursor()
    if guarding or not MerchantSelling() or not Locked(CursorIdentity()) then
        return
    end
    guarding = true
    if ClearCursor then
        pcall(ClearCursor)
    end
    Note("That item is locked.")
    guarding = false
end

local refreshQueued = false
local function RequestRefresh()
    Refresh()
    GuardCursor()
    if refreshQueued or not (C_Timer and C_Timer.After) then
        return
    end
    refreshQueued = true
    C_Timer.After(0, function()
        refreshQueued = false
        Refresh()
        GuardCursor()
    end)
end

Refresh = function()
    if db then
        pcall(SyncGear)
    end
    local seen = {}
    local function arm(frame)
        if frame and not seen[frame] then
            seen[frame] = true
            pcall(Arm, frame)
        end
    end
    if type(ContainerFrameUtil_EnumerateContainerFrames) == "function" then
        for _, frame in ContainerFrameUtil_EnumerateContainerFrames() do
            arm(frame)
        end
    end
    local count = NUM_CONTAINER_FRAMES or 0
    for i = 1, count do
        arm(_G["ContainerFrame" .. i])
    end
    arm(ContainerFrameCombinedBags)
    if type(ContainerFrameContainer) == "table" and type(ContainerFrameContainer.ContainerFrames) == "table" then
        for _, frame in ipairs(ContainerFrameContainer.ContainerFrames) do
            arm(frame)
        end
    end
    pcall(ArmBank)
    HideStaleOverlays()
end

local function TipHasLock(tooltip)
    local name = tooltip.GetName and tooltip:GetName()
    local count = tooltip.NumLines and tooltip:NumLines()
    if type(name) ~= "string" or type(count) ~= "number" then
        return false
    end
    for i = 1, count do
        local line = _G[name .. "TextLeft" .. i]
        if line and line.GetText then
            local ok, text = pcall(line.GetText, line)
            if ok and type(text) == "string" and not Secret(text) and text == "Locked" then
                return true
            end
        end
    end
    return false
end

local function AddLockLine(tooltip, guid, itemID)
    if not tooltip or type(tooltip.AddLine) ~= "function" or not Locked(guid, itemID) or TipHasLock(tooltip) then
        return
    end
    tooltip:AddLine("Locked", 0.83, 0.69, 0.35)
    if GearHit(guid, itemID) then
        tooltip:AddLine("In a gear set.", 0.75, 0.75, 0.75)
    end
    tooltip:AddLine("Alt-click to unlock.", 0.75, 0.75, 0.75)
end

local function OnModifiedItemClick(link, itemLocation)
    if not AltLocking() or not db or type(itemLocation) ~= "table" then
        return
    end
    if type(itemLocation.IsBagAndSlot) == "function" then
        local okBag, isBag = pcall(itemLocation.IsBagAndSlot, itemLocation)
        if not okBag or not isBag or Secret(isBag) then
            return
        end
    end
    if type(itemLocation.GetBagAndSlot) ~= "function" then
        return
    end
    local ok, bag, slot = pcall(itemLocation.GetBagAndSlot, itemLocation)
    if not ok or type(bag) ~= "number" or type(slot) ~= "number" or Secret(bag) or Secret(slot) then
        return
    end
    Toggle(bag, slot)
end

local function RegisterOptions()
    if gearCheck or not db then
        return
    end
    if not Settings or type(Settings.RegisterCanvasLayoutCategory) ~= "function" or type(Settings.RegisterAddOnCategory) ~= "function" then
        return
    end
    local ok = pcall(function()
        local panel = CreateFrame("Frame")
        local check = CreateFrame("CheckButton", "BagLockGearCheck", panel, "UICheckButtonTemplate")
        check:SetPoint("TOPLEFT", 16, -16)
        local text = _G.BagLockGearCheckText or check.Text
        if text and text.SetText then
            text:SetText("Lock items saved in a gear set")
        end
        check:SetChecked(db.gearSets)
        check:SetScript("OnClick", function(self)
            if gearQuiet or not db then
                return
            end
            db.gearSets = self:GetChecked() and true or false
            Refresh()
        end)
        local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        note:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 0, -8)
        note:SetWidth(380)
        note:SetJustifyH("LEFT")
        note:SetText("Alt-click locks or unlocks that one item. Another copy with the same name stays as it is. With this on, pieces saved in an equipment set stay locked. If two copies match and that set is not equipped, both stay locked until you equip it.")
        panel:SetScript("OnShow", function()
            if db then
                check:SetChecked(db.gearSets)
            end
        end)
        local category = Settings.RegisterCanvasLayoutCategory(panel, "Bag Lock")
        Settings.RegisterAddOnCategory(category)
        gearCheck = check
    end)
    if not ok then
        gearCheck = nil
    end
end

local aborting = false
local function AbortDelete()
    if aborting or not Locked(CursorIdentity()) then
        return
    end
    aborting = true
    if ClearCursor then
        ClearCursor()
    end
    Note("That item is locked.")
    if StaticPopup_Hide then
        for which in pairs(DELETE_POPUPS) do
            pcall(StaticPopup_Hide, which)
        end
    end
    aborting = false
end

local function Install()
    local altDown = false
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function()
        if not db then
            return
        end
        if openHosts > 0 or openShields > 0 then
            HideStaleOverlays()
        end
        local down = AltLocking()
        if down == altDown then
            return
        end
        altDown = down
        Refresh()
    end)
    if type(ContainerFrame_GenerateFrame) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc("ContainerFrame_GenerateFrame", function(frame)
            pcall(Arm, frame)
        end)
    end
    if type(ContainerFrame_UpdateLockedItem) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc("ContainerFrame_UpdateLockedItem", function()
            RequestRefresh()
        end)
    end
    -- Alt-click. Bags and bank item buttons already call this for a modified click,
    -- and Alt matches none of Blizzard's cases, so the click does not use, deposit,
    -- or sell. A post-hook never replaces UseContainerItem. The body is pcalled so
    -- a bad item location cannot escape into the rest of OnModifiedClick.
    if type(HandleModifiedItemClick) == "function" and type(hooksecurefunc) == "function" then
        local ok = pcall(hooksecurefunc, "HandleModifiedItemClick", function(link, itemLocation)
            pcall(OnModifiedItemClick, link, itemLocation)
        end)
        if ok then
            usesModifiedHook = true
        end
    end
    if type(BankPanelMixin) == "table" and type(hooksecurefunc) == "function" then
        local function afterBank(self)
            pcall(ArmBank, self)
            pcall(HideStaleOverlays)
        end
        if type(BankPanelMixin.RefreshAllItemsForSelectedTab) == "function" then
            pcall(hooksecurefunc, BankPanelMixin, "RefreshAllItemsForSelectedTab", afterBank)
        end
        if type(BankPanelMixin.GenerateItemSlotsForSelectedTab) == "function" then
            pcall(hooksecurefunc, BankPanelMixin, "GenerateItemSlotsForSelectedTab", afterBank)
        end
    end
    if type(StaticPopup_Show) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc("StaticPopup_Show", function(which)
            if DELETE_POPUPS[which] then
                AbortDelete()
            end
        end)
    end
    -- SetBagItem is called from the bag button's OnEnter and the bank button's OnEnter,
    -- and the rest of that function (sell cursor, the bank button's OnUpdate script)
    -- runs after it. A hook there taints that tail. TooltipDataProcessor is the
    -- extension point, and a failure in it must not escape into the tooltip.
    if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
            pcall(function()
                local itemID = data and data.id
                local guid = data and (data.guid or data.itemGUID)
                if type(itemID) ~= "number" or Secret(itemID) then
                    itemID = nil
                end
                if type(guid) ~= "string" or Secret(guid) or guid == "" then
                    guid = nil
                end
                if itemID or guid then
                    AddLockLine(tooltip, guid, itemID)
                end
            end)
        end)
    end
    RegisterOptions()
end

local function Slash(msg)
    msg = type(msg) == "string" and msg:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if msg == "clear" then
        if db then
            db.items = {}
            db.guids = {}
            db.free = {}
            db.gearFree = {}
            RebuildGuidIDs()
        end
        Refresh()
        if db and db.gearSets then
            Note("Locks you set are cleared. Gear set items stay locked.")
        else
            Note("Bag locks cleared.")
        end
        return
    end
    if msg == "gear" or msg == "gears" or msg == "gearset" or msg == "gearsets" then
        if not db then
            return
        end
        db.gearSets = not db.gearSets
        if gearCheck and gearCheck.SetChecked then
            gearQuiet = true
            gearCheck:SetChecked(db.gearSets)
            gearQuiet = false
        end
        Refresh()
        if db.gearSets then
            Note("Gear set items will stay locked.")
        else
            Note("Gear set items are not locked automatically.")
        end
        return
    end
    print("|cffd4b46aBag Lock|r  Alt-click locks or unlocks that one item. Another copy with the same name stays as it is.")
    if db and db.gearSets then
        print("Gear set items lock on their own. /baglock gear turns that off. /baglock clear removes locks you set.")
    else
        print("Gear set items are not locked automatically. /baglock gear turns that on. /baglock clear removes locks you set.")
    end
end

SLASH_BAGLOCK1 = "/baglock"
SLASH_BAGLOCK2 = "/lock"
SlashCmdList.BAGLOCK = Slash

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
if Knows("BAG_UPDATE") then
    events:RegisterEvent("BAG_UPDATE")
end
if Knows("MERCHANT_SHOW") then
    events:RegisterEvent("MERCHANT_SHOW")
end
if Knows("MERCHANT_CLOSED") then
    events:RegisterEvent("MERCHANT_CLOSED")
end
if Knows("BAG_UPDATE_DELAYED") then
    events:RegisterEvent("BAG_UPDATE_DELAYED")
end
if Knows("ITEM_LOCK_CHANGED") then
    events:RegisterEvent("ITEM_LOCK_CHANGED")
end
if Knows("PLAYER_EQUIPMENT_CHANGED") then
    events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
end
if Knows("EQUIPMENT_SETS_CHANGED") then
    events:RegisterEvent("EQUIPMENT_SETS_CHANGED")
end
if Knows("EQUIPMENT_SWAP_FINISHED") then
    events:RegisterEvent("EQUIPMENT_SWAP_FINISHED")
end
if Knows("UNIT_INVENTORY_CHANGED") then
    events:RegisterEvent("UNIT_INVENTORY_CHANGED")
end
if Knows("CURSOR_CHANGED") then
    events:RegisterEvent("CURSOR_CHANGED")
end
if Knows("DELETE_ITEM_CONFIRM") then
    events:RegisterEvent("DELETE_ITEM_CONFIRM")
end
if Knows("BANKFRAME_OPENED") then
    events:RegisterEvent("BANKFRAME_OPENED")
end
if Knows("BANKFRAME_CLOSED") then
    events:RegisterEvent("BANKFRAME_CLOSED")
end
if Knows("PLAYERBANKSLOTS_CHANGED") then
    events:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
end
if Knows("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED") then
    events:RegisterEvent("PLAYER_ACCOUNT_BANK_TAB_SLOTS_CHANGED")
end
if Knows("GUILDBANKFRAME_OPENED") then
    events:RegisterEvent("GUILDBANKFRAME_OPENED")
end
if Knows("GUILDBANKFRAME_CLOSED") then
    events:RegisterEvent("GUILDBANKFRAME_CLOSED")
end
if Knows("MAIL_SHOW") then
    events:RegisterEvent("MAIL_SHOW")
end
if Knows("MAIL_CLOSED") then
    events:RegisterEvent("MAIL_CLOSED")
end
if Knows("TRADE_SHOW") then
    events:RegisterEvent("TRADE_SHOW")
end
if Knows("TRADE_CLOSED") then
    events:RegisterEvent("TRADE_CLOSED")
end
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then
            return
        end
        InitDB()
        Install()
        return
    end
    if event == "DELETE_ITEM_CONFIRM" then
        AbortDelete()
        return
    end
    if event == "CURSOR_CHANGED" then
        GuardCursor()
        return
    end
    if event == "UNIT_INVENTORY_CHANGED" and arg1 ~= "player" then
        return
    end
    if not db then
        return
    end
    if event == "PLAYER_LOGIN" then
        RegisterOptions()
    end
    if event == "MERCHANT_SHOW" then
        GuardCursor()
    end
    RequestRefresh()
end)
