SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearSheet = ns.GearSheet or {}
local Sheet = ns.GearSheet

-- Gear Upgrades on the character sheet: a green badge on each equipment slot that has an
-- upgrade (hover: the best few and where they come from), and a slim panel docked to the
-- sheet's right edge: your weights, "Get these first", tonight's dungeon, the shopping list.
--
-- Nothing of Blizzard's is touched: on Forever, addon code that shows, hooks or changes the
-- character sheet leaves it tainted (secret health text errors; see Menu.lua). So a watcher
-- reads CharacterFrame:IsShown() a few times a second, and the badges and panel are our own
-- frames on UIParent, anchored to the sheet and its slot buttons.

local G, Score, Plan = ns.GearStats, ns.GearScore, ns.GearPlan

local GOLD = { 0.85, 0.72, 0.42 }
local CREAM = { 0.91, 0.86, 0.75 }
local TAN = { 0.70, 0.65, 0.56 }
local UP = { 0.56, 0.72, 0.47 }
local AMBER = { 0.85, 0.56, 0.29 }
local WIDTH, HEADER, PAD, ROWS = 300, 30, 10, 5

-- Blizzard's slot buttons, by our slot keys.
local SLOT_BUTTON = {
	HEAD = "CharacterHeadSlot", NECK = "CharacterNeckSlot", SHOULDER = "CharacterShoulderSlot", BACK = "CharacterBackSlot",
	CHEST = "CharacterChestSlot", WRIST = "CharacterWristSlot", HANDS = "CharacterHandsSlot", WAIST = "CharacterWaistSlot",
	LEGS = "CharacterLegsSlot", FEET = "CharacterFeetSlot", FINGER1 = "CharacterFinger0Slot", FINGER2 = "CharacterFinger1Slot",
	TRINKET1 = "CharacterTrinket0Slot", TRINKET2 = "CharacterTrinket1Slot", MAINHAND = "CharacterMainHandSlot",
	OFFHAND = "CharacterSecondaryHandSlot", RANGED = "CharacterRangedSlot",
}
Sheet.SLOT_BUTTON = SLOT_BUTTON

local function Opt()
	return ns.DB().gear.sheet
end

local function Gear() return ns.Gear end

local function TitleFont() return ns.Fonts and ns.Fonts.Path("title") or STANDARD_TEXT_FONT end
local function BodyFont() return ns.Fonts and ns.Fonts.Path("body") or STANDARD_TEXT_FONT end

local function Text(parent, font, size, color, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont(font, size, "")
	fs:SetShadowColor(0, 0, 0, 0.8)
	fs:SetShadowOffset(1, -1)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function SheetShown()
	local f = CharacterFrame
	return f and f:IsShown() and (not PaperDollFrame or PaperDollFrame:IsVisible()) or false
end

-- The ranking: (re)start it when stale, out of combat. Returns results or nil.
local function Results()
	if not InCombatLockdown() and (Plan.Stale() or not Plan.results) and ns.GearSources.Load() then
		Plan.Start(function() Sheet.Refresh() end)
	end
	return Plan.results
end

-- Badges -------------------------------------------------------------------------------------

local badges = {}
local ABOVE = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN" }

local function BadgeTooltip(self)
	local list = self.entries or {}
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(("Upgrades for %s"):format(G.SLOT[self.slot].label), GOLD[1], GOLD[2], GOLD[3])
	for i, e in ipairs(list) do
		if i > 3 then break end
		local gain = e.result.newSlot and "new slot" or (Score.FormatGain(e.slotGain) or "")
		GameTooltip:AddDoubleLine(e.item.name or ("item " .. e.id), gain, CREAM[1], CREAM[2], CREAM[3], UP[1], UP[2], UP[3])
		local o = e.option
		local src = o and o.source and Plan.SourceLine(o.source) or "Where it comes from isn't known yet."
		GameTooltip:AddLine("   " .. src .. (o and o.label and ("  ·  " .. o.label) or ""), TAN[1], TAN[2], TAN[3], true)
	end
	GameTooltip:AddLine(#list > 3 and ("Click: all %d in the Upgrades panel."):format(#list) or "Click: list them in the Upgrades panel.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function Badge(slot)
	local b = badges[slot]
	if b then return b end
	b = CreateFrame("Button", nil, UIParent)
	b:SetSize(18, 18)
	b.slot = slot
	local arrow = b:CreateTexture(nil, "OVERLAY")
	arrow:SetAllPoints()
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-greenarrow") then
		arrow:SetAtlas("bags-greenarrow")
	else
		arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
		arrow:SetTexCoord(0, 1, 1, 0)
	end
	b.gain = Text(b, BodyFont(), 10, UP, "RIGHT")
	b.gain:SetFont(BodyFont(), 10, "OUTLINE")
	b:SetScript("OnEnter", BadgeTooltip)
	b:SetScript("OnLeave", GameTooltip_Hide)
	b:SetScript("OnClick", function(self)
		-- the panel lists every upgrade for this slot (click again: back to all)
		Sheet.view = Sheet.view ~= self.slot and self.slot or nil
		Opt().enabled = true
		Sheet.Refresh()
	end)
	b:Hide()
	badges[slot] = b
	return b
end

local function UpdateBadges(shown)
	local opt = Opt()
	local r = Plan.results
	local min = (Gear().Opt().arrowMin or 3) / 100
	for slot, name in pairs(SLOT_BUTTON) do
		local button = _G[name]
		local list = shown and opt.badges and r and r.done and r.slots[slot] or nil
		local entries = {}
		for _, e in ipairs(list or {}) do
			if not e.future and (e.result.newSlot or (e.slotGain or 0) >= min) then entries[#entries + 1] = e end
		end
		if button and #entries > 0 then
			local b = Badge(slot)
			b.entries = entries
			-- one layer above the sheet: it raises itself over anything at its own layer
			b:SetFrameStrata(ABOVE[CharacterFrame:GetFrameStrata()] or "DIALOG")
			b:ClearAllPoints()
			b:SetPoint("TOPRIGHT", button, "TOPRIGHT", 3, 3)
			local best = entries[1]
			b.gain:ClearAllPoints()
			b.gain:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 2)
			b.gain:SetText(best.result.newSlot and "new" or (("+%d%%"):format(math.floor((best.slotGain or 0) * 100 + 0.5))))
			b:Show()
		elseif badges[slot] then
			badges[slot]:Hide()
		end
	end
end

-- The panel ----------------------------------------------------------------------------------

local panel
local rows, shopRows = {}, {}
local rowsUsed = 0

local function Row(parent, i, list)
	local r = list[i]
	if r then return r end
	r = CreateFrame("Button", nil, parent)
	r:SetHeight(34)
	r:RegisterForClicks("LeftButtonUp")
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(0.85, 0.56, 0.29, 0.10)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(26, 26)
	r.icon:SetPoint("LEFT", 0, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = Text(r, BodyFont(), 12, CREAM)
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 1)
	r.name:SetPoint("RIGHT", r, "RIGHT", -52, 0)
	r.gain = Text(r, BodyFont(), 12, UP, "RIGHT")
	r.gain:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
	r.line = Text(r, BodyFont(), 10, TAN)
	r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
	r.line:SetPoint("RIGHT", r, "RIGHT", 0, 0)
	r:SetScript("OnEnter", function(self)
		if not self.entry then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.entry.id) end
		GameTooltip:AddLine(self.entry.why or "", AMBER[1], AMBER[2], AMBER[3], true)
		GameTooltip:AddLine(self.shop and "Click: tick it off. Shift-click: take it off the list." or "Click: put it on your shopping list.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", GameTooltip_Hide)
	list[i] = r
	return r
end

local function QualityColor(q)
	if C_Item and C_Item.GetItemQualityColor then
		local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q or 1)
		if ok and r then return r, g, b end
	end
	return CREAM[1], CREAM[2], CREAM[3]
end

local function Icon(id)
	local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
	return icon or 134400
end

local function SpecLine()
	local st = Gear().State()
	local key = ns.GearChar.SpecKey()
	local class = ns.GearChar.Class() or ""
	local tree = key and key:match(":(.+)$")
	local cls = class:sub(1, 1) .. class:sub(2):lower()
	local who = (tree and tree ~= class) and (tree:sub(1, 1) .. tree:sub(2):lower() .. " " .. cls) or cls
	return ("%s, level %d  ·  %s"):format(who, ns.GearChar.Level(), st and st.name or "?")
end

local function Build()
	panel = CreateFrame("Frame", "SanctuaryUIGearPanel", UIParent)
	panel:SetSize(WIDTH, 420)
	panel:SetClampedToScreen(true)
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:Hide()
	local edge = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
	edge:SetAllPoints()
	edge:SetColorTexture(0.03, 0.027, 0.023, 0.97)
	local line = panel:CreateTexture(nil, "BACKGROUND", nil, -7)
	line:SetPoint("TOPLEFT", 2, -2)
	line:SetPoint("BOTTOMRIGHT", -2, 2)
	line:SetColorTexture(0.42, 0.33, 0.18, 1)
	local body = panel:CreateTexture(nil, "BACKGROUND", nil, -6)
	body:SetPoint("TOPLEFT", 3, -3)
	body:SetPoint("BOTTOMRIGHT", -3, 3)
	local bag = ns.Art.Path and ns.Art.Path("bagFrame")
	if bag then
		body:SetTexture(bag)
		body:SetTexCoord(14 / 1024, 574 / 1024, 170 / 1024, 440 / 1024)
	else
		body:SetColorTexture(0.06, 0.055, 0.05, 1)
	end
	local head = CreateFrame("Frame", nil, panel)
	head:SetPoint("TOPLEFT", 3, -3)
	head:SetPoint("TOPRIGHT", -3, -3)
	head:SetHeight(HEADER)
	head:EnableMouse(true)
	head:RegisterForDrag("LeftButton")
	head:SetScript("OnDragStart", function() if not Opt().docked then panel:StartMoving() end end)
	head:SetScript("OnDragStop", function()
		panel:StopMovingOrSizing()
		panel:SetUserPlaced(false)
		local x, y = panel:GetCenter()
		local px, py = UIParent:GetCenter()
		if x and px then Opt().x, Opt().y, Opt().moved = x - px, y - py, true end
	end)
	local glassEdge = head:CreateTexture(nil, "BACKGROUND")
	glassEdge:SetAllPoints()
	glassEdge:SetColorTexture(0.04, 0.03, 0.024, 1)
	panel.glass = {}
	panel.head = head
	local L = ns.Meter and ns.Meter.Lib
	if L and L.LayGlass then L.LayGlass(head, panel.glass, WIDTH - 14, HEADER - 4) end
	panel.title = Text(head, TitleFont(), 15, GOLD)
	panel.title:SetPoint("LEFT", 10, -1)
	panel.title:SetText("Upgrades")
	local close = CreateFrame("Button", nil, head)
	close:SetSize(18, 18)
	close:SetPoint("RIGHT", -6, 0)
	close.x = Text(close, TitleFont(), 14, TAN, "CENTER")
	close.x:SetPoint("CENTER")
	close.x:SetText("x")
	close:SetScript("OnClick", function() Opt().enabled = false Sheet.Refresh() Gear().Say("the Upgrades panel is off; Options > Gear upgrades turns it back on.") end)

	panel.spec = Text(panel, BodyFont(), 11, TAN)
	panel.spec:SetPoint("TOPLEFT", PAD, -HEADER - 8)
	panel.spec:SetPoint("RIGHT", panel, "RIGHT", -PAD - 50, 0)
	local change = CreateFrame("Button", nil, panel)
	change:SetSize(50, 14)
	change:SetPoint("TOPRIGHT", -PAD, -HEADER - 7)
	change.t = Text(change, BodyFont(), 11, AMBER, "RIGHT")
	change.t:SetAllPoints()
	change.t:SetText("change")
	change:SetScript("OnClick", function() if ns.Options and ns.Options.Open then ns.Options.Open("gear") end end)

	-- What counts: usable now, the next few levels, or a range. Click to switch.
	local win = CreateFrame("Button", nil, panel)
	win:SetHeight(14)
	win:SetPoint("TOPLEFT", PAD, -HEADER - 24)
	win:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	win.t = Text(win, BodyFont(), 11, AMBER)
	win.t:SetAllPoints()
	win:SetScript("OnClick", function()
		local o = Gear().Opt()
		local nextMode = { now = "ahead", ahead = (o.levelMin ~= 1 or o.levelMax ~= 60) and "range" or "now", range = "now" }
		o.levelWindow = nextMode[o.levelWindow or "now"] or "now"
		Sheet.Refresh()
	end)
	win:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Which upgrades to show", GOLD[1], GOLD[2], GOLD[3])
		GameTooltip:AddLine("Click: usable now, the next few levels, or your own range (set the range and how far ahead in Options > Gear upgrades > How you play).", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	win:SetScript("OnLeave", GameTooltip_Hide)
	panel.window = win

	panel.first = Text(panel, TitleFont(), 12, GOLD)
	panel.first:SetPoint("TOPLEFT", PAD, -HEADER - 44)
	panel.first:SetText("GET THESE FIRST")
	local back = CreateFrame("Button", nil, panel)
	back:SetSize(90, 14)
	back:SetPoint("TOPRIGHT", -PAD, -HEADER - 43)
	back.t = Text(back, BodyFont(), 11, AMBER, "RIGHT")
	back.t:SetAllPoints()
	back.t:SetText("back to all")
	back:SetScript("OnClick", function() Sheet.view = nil Sheet.Refresh() end)
	back:Hide()
	panel.back = back
	panel.status = Text(panel, BodyFont(), 11, TAN)
	panel.status:SetWordWrap(true)
	panel.tonight = Text(panel, BodyFont(), 11, GOLD)
	panel.tonight:SetWordWrap(true)
	panel.shopTitle = Text(panel, TitleFont(), 12, GOLD)
	panel.shopTitle:SetText("SHOPPING LIST")
	panel.foot = Text(panel, BodyFont(), 10, TAN)
	panel.foot:SetWordWrap(true)
end

local function Place()
	local opt = Opt()
	panel:SetScale(opt.scale or 1)
	panel:ClearAllPoints()
	if opt.docked ~= false and CharacterFrame then
		panel:SetFrameStrata(CharacterFrame:GetFrameStrata())
		-- past the sheet's side tabs (Character, Reputation, Skills, ...), which hang off its right edge
		local gap = 4
		local tab = _G.CharacterFrameModeTab1
		local right, tabRight = CharacterFrame:GetRight(), tab and tab:IsShown() and tab:GetRight()
		if right and tabRight and tabRight > right then
			gap = (tabRight - right) * (tab:GetEffectiveScale() / CharacterFrame:GetEffectiveScale()) + 4
		end
		panel:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", gap, 0)
		panel:SetHeight(math.max(360, (CharacterFrame:GetHeight() or 420)) / (opt.scale or 1))
	else
		panel:SetFrameStrata("MEDIUM")
		panel:SetPoint("CENTER", UIParent, "CENTER", opt.x or 0, opt.y or 0)
	end
end

local function Fill()
	local G2 = Gear()
	panel.spec:SetText(SpecLine())
	panel.window.t:SetText("Showing: " .. Plan.WindowLabel(ns.GearChar.Level(), G2.Opt()) .. "  (change)")
	local y = -HEADER - 64
	local data, why = ns.GearSources.Load()
	local r = data and Results()
	for _, row in ipairs(rows) do row:Hide() end
	for _, row in ipairs(shopRows) do row:Hide() end
	panel.status:ClearAllPoints()
	panel.status:SetPoint("TOPLEFT", PAD, y)
	panel.status:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	if not data then
		panel.status:SetText("Where upgrades come from needs the SanctuaryUI Gear Data addon (WowUp: github.com/frznfngrs/SanctuaryUI-GearData). Tooltips work without it.")
		panel.status:Show()
		y = y - 44
	elseif not (r and r.done) then
		panel.status:SetText(InCombatLockdown() and "Waits for the end of combat." or ("Working it out... %d%%"):format(math.floor(((r and r.progress) or 0) * 100)))
		panel.status:Show()
		y = y - 20
		C_Timer.After(0.5, function() if panel:IsShown() then Sheet.Refresh() end end)
	else
		panel.status:Hide()
		local function Put(e)
			local row = Row(panel, rowsUsed + 1, rows)
			rowsUsed = rowsUsed + 1
			row.entry, row.shop = e, false
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", PAD, y)
			row:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
			row.icon:SetTexture(Icon(e.id))
			row.icon:SetDesaturated(false)
			row.name:SetText(e.item.name or ("item " .. e.id))
			row.name:SetTextColor(QualityColor(e.item.quality))
			local gain = Sheet.view and e.slotGain or (e.overallGain or e.slotGain)
			row.gain:SetText((e.atLevel and ("|cffb3a78f" .. e.atLevel .. "|r  ") or "") .. (e.result.newSlot and "new slot" or (Score.FormatGain(gain) or "")))
			local o = e.option
			row.line:SetText((o and o.source and Plan.SourceLine(o.source) or "Source unknown") .. (o and o.label and ("  ·  " .. o.label) or ""))
			row:SetScript("OnClick", function()
				if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
					local _, link = C_Item.GetItemInfo(e.id)
					if link then ChatEdit_InsertLink(link) end
					return
				end
				Plan.Add(e)
				Gear().Say("%s is on your shopping list.", e.item.name or "it")
				Sheet.Refresh()
			end)
			row:Show()
			y = y - 38
		end
		rowsUsed = 0
		local shown = 0
		if Sheet.view then
			-- one slot's upgrades, all of them that fit, by how much better they are
			local list = {}
			for _, e in ipairs(r.slots[Sheet.view] or {}) do
				if not e.future then list[#list + 1] = e end
			end
			panel.first:SetText(("%s: %d UPGRADE%s"):format(G.SLOT[Sheet.view].label:upper(), #list, #list == 1 and "" or "S"))
			panel.back:Show()
			local room = math.floor((panel:GetHeight() + y - 30) / 38)
			for _, e in ipairs(list) do
				if shown >= room then break end
				shown = shown + 1
				Put(e)
			end
			if shown == 0 then
				panel.status:SetText("No upgrade for this slot in the levels shown.")
				panel.status:Show()
			end
			panel.tonight:Hide()
			panel.shopTitle:Hide()
			panel.foot:SetText(#list > shown and ("%d more: hover the slot's badge, or widen the level window."):format(#list - shown) or "")
			return
		end
		panel.first:SetText("GET THESE FIRST")
		panel.back:Hide()
		panel.shopTitle:Show()
		-- one per slot (the badges hold the rest), and an item name only once
		local slots, names = {}, {}
		for _, e in ipairs(r.top) do
			if shown >= ROWS then break end
			local slot = e.result.replaced[1]
			if not slots[slot] and not names[e.item.name or e.id] then
				slots[slot], names[e.item.name or e.id] = true, true
				shown = shown + 1
				Put(e)
			end
		end
		if shown == 0 then
			panel.status:SetText("No upgrades found at your level with these weights.")
			panel.status:Show()
			y = y - 20
		end
		local tonight = Plan.Tonight(r.top, 10)
		if tonight[1] and tonight[1].covers > 1 then
			panel.tonight:ClearAllPoints()
			panel.tonight:SetPoint("TOPLEFT", PAD, y - 2)
			panel.tonight:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
			panel.tonight:SetText(("Tonight: run %s. It covers %d of your top 10."):format(tonight[1].title, tonight[1].covers))
			panel.tonight:Show()
			y = y - 32
		else
			panel.tonight:Hide()
		end
	end
	-- the shopping list
	Plan.AutoTick()
	local groups = Plan.Shopping()
	local count = 0
	for _, g in ipairs(groups) do count = count + #g.entries end
	panel.shopTitle:ClearAllPoints()
	panel.shopTitle:SetPoint("TOPLEFT", PAD, y - 6)
	panel.shopTitle:SetText(("SHOPPING LIST (%d)"):format(count))
	y = y - 26
	local n = 0
	local room = math.floor((panel:GetHeight() + y - 40) / 38)
	for _, g in ipairs(groups) do
		for _, it in ipairs(g.entries) do
			if n >= room then break end
			n = n + 1
			local v = it.value
			local row = Row(panel, n, shopRows)
			local got = v.state == "got"
			row.entry, row.shop = { id = v.itemId, why = g.title }, true
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", PAD, y)
			row:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
			row.icon:SetTexture(Icon(v.itemId))
			row.icon:SetDesaturated(got)
			row.name:SetText((got and "|cff8fb878[got]|r " or "") .. (v.name or ("item " .. v.itemId)))
			row.name:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
			row.gain:SetText(v.gain and Score.FormatGain(v.gain) or "")
			row.line:SetText(g.title)
			row:SetScript("OnClick", function()
				if IsShiftKeyDown() then Plan.SetState(it.entryId, "skipped") else Plan.SetState(it.entryId, got and "want" or "got") end
				Sheet.Refresh()
			end)
			row:Show()
			y = y - 38
		end
	end
	if count == 0 then
		y = y - 2
	end
	-- the foot: alts and the data's age
	local alts = Sheet.AltNote()
	panel.foot:ClearAllPoints()
	panel.foot:SetPoint("BOTTOMLEFT", PAD, 8)
	panel.foot:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	local meta = ns.GearSources.Meta()
	panel.foot:SetText((Plan.building and "Updating for your new gear...\n" or "") .. (alts and (alts .. "\n") or "") .. (meta and ("Data: build " .. tostring(meta.build) .. ", " .. tostring(meta.generatedAt)) or ""))
	if Plan.building then C_Timer.After(0.5, function() if panel:IsShown() then Sheet.Refresh() end end) end
end

-- "2 items in your bags would suit Spellsy." (from this character's bags and bank)
function Sheet.AltNote()
	local sv = Gear().SV()
	if not sv then return end
	local me = ns.GearChar.Id(sv)
	local mine = sv.chars[me]
	local count, names = 0, {}
	for _, list in ipairs({ mine and mine.bags or {}, mine and mine.bank or {} }) do
		for _, stack in ipairs(list) do
			local rec = stack.link and ns.GearItems.Get(stack.link)
			if rec then
				local alts = Gear().AltUpgrades(stack.link, rec)
				if #alts > 0 then
					count = count + 1
					names[alts[1].name] = true
				end
			end
		end
	end
	if count == 0 then return end
	local list = {}
	for name in pairs(names) do list[#list + 1] = name:match("^[^-]+") or name end
	table.sort(list)
	return ("%d item%s you own would suit %s."):format(count, count == 1 and "" or "s", table.concat(list, ", "))
end

function Sheet.Refresh()
	local opt = Opt()
	local shown = SheetShown() and Gear().Enabled() and true or false
	UpdateBadges(shown)
	if shown and opt.enabled then
		if not panel then Build() end
		Place()
		panel:Show()
		local ok, err = pcall(Fill)
		if not ok then ns.Log("gear panel: %s", tostring(err)) end
	elseif panel then
		panel:Hide()
	end
end

-- The watcher: the sheet opening or closing, without touching it.
local watcher = CreateFrame("Frame")
local wasShown, t = false, 0
watcher:SetScript("OnUpdate", function(_, dt)
	t = t + dt
	if t < 0.2 then return end
	t = 0
	local now = SheetShown()
	if now ~= wasShown then
		wasShown = now
		Sheet.Refresh()
	end
end)

function Sheet.Toggle()
	local opt = Opt()
	opt.enabled = not opt.enabled
	if not SheetShown() then
		Gear().Say("the Upgrades panel is %s; it opens beside your character sheet (C).", opt.enabled and "on" or "off")
	end
	Sheet.Refresh()
end

function Sheet.ApplySettings()
	if panel or SheetShown() then Sheet.Refresh() end
end

-- A string to copy (exports), in a small window of its own.
function Sheet.ShowText(title, text)
	if not Sheet.textFrame then
		local f = CreateFrame("Frame", "SanctuaryUIGearText", UIParent)
		f:SetSize(460, 150)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:EnableMouse(true)
		local bg = f:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.06, 0.05, 0.045, 0.96)
		f.title = Text(f, TitleFont(), 13, GOLD)
		f.title:SetPoint("TOPLEFT", 12, -10)
		local box = CreateFrame("EditBox", nil, f)
		box:SetPoint("TOPLEFT", 12, -32)
		box:SetPoint("BOTTOMRIGHT", -12, 34)
		box:SetMultiLine(true)
		box:SetFont(BodyFont(), 11, "")
		box:SetAutoFocus(false)
		box:SetScript("OnEscapePressed", function() f:Hide() end)
		f.box = box
		local close = CreateFrame("Button", nil, f)
		close:SetSize(60, 18)
		close:SetPoint("BOTTOMRIGHT", -10, 8)
		close.t = Text(close, TitleFont(), 12, AMBER, "RIGHT")
		close.t:SetAllPoints()
		close.t:SetText("Close")
		close:SetScript("OnClick", function() f:Hide() end)
		tinsert(UISpecialFrames, "SanctuaryUIGearText")
		Sheet.textFrame = f
	end
	local f = Sheet.textFrame
	f.title:SetText(title)
	f.box:SetText(text or "")
	f:Show()
	f.box:SetFocus()
	f.box:HighlightText()
end

function Sheet.Start()
	ns.Gear.onChange = function()
		if SheetShown() then C_Timer.After(0.6, Sheet.Refresh) end
	end
end
