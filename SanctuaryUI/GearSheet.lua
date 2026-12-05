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
local HEADER, PAD = 30, 10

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
		local src = o and (o.line or (o.source and Plan.SourceLine(o.source))) or "Where it comes from isn't known yet."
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
		Opt().enabled, Opt().open = true, true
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
-- Header: spec and weights, what's showing (level window). Then a search box and the sort, chips
-- for where things come from and how they bind, two tabs (Upgrades, Shopping list) and a list
-- that scrolls with the mouse wheel.

local panel
local rows = {}
local ROW_H = 34

local KINDS = {
	{ key = "quest", label = "Quests" }, { key = "dungeon", label = "Dungeons" }, { key = "raid", label = "Raids" },
	{ key = "vendor", label = "Vendors" }, { key = "craft", label = "Crafts" }, { key = "world", label = "World" }, { key = "ah", label = "AH" },
}
local BINDS = { { key = "boe", label = "BoE" }, { key = "bop", label = "BoP" } }
local SORTS = { value = "Best value", biggest = "Biggest", easiest = "Easiest" }
local NEXT_SORT = { value = "biggest", biggest = "easiest", easiest = "value" }

local function Filters()
	local o = Opt()
	o.filters = o.filters or {}
	local f = o.filters
	for _, k in ipairs(KINDS) do if f[k.key] == nil then f[k.key] = true end end
	for _, k in ipairs(BINDS) do if f[k.key] == nil then f[k.key] = true end end
	if f.onePerSlot == nil then f.onePerSlot = true end
	f.sort = f.sort or "value"
	return f
end

local function Row(parent, i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, parent)
	r:SetHeight(ROW_H - 2)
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
	r.name:SetPoint("RIGHT", r, "RIGHT", -70, 0)
	r.gain = Text(r, BodyFont(), 12, UP, "RIGHT")
	r.gain:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
	r.line = Text(r, BodyFont(), 10, TAN)
	r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, -1)
	r.line:SetPoint("RIGHT", r, "RIGHT", -128, 0)
	r.chip = Text(r, BodyFont(), 10, AMBER, "RIGHT")
	r.chip:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 1)
	r.chip:SetWidth(120)
	r:SetScript("OnEnter", function(self)
		local e = self.entry
		if not e then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetItemByID then GameTooltip:SetItemByID(e.id) end
		if e.why then GameTooltip:AddLine(e.why, AMBER[1], AMBER[2], AMBER[3], true) end
		-- every way to get it
		local opts = e.model and e.model.options or {}
		if #opts > 1 then
			GameTooltip:AddLine("Where to get it:", GOLD[1], GOLD[2], GOLD[3])
			for i, o in ipairs(opts) do
				if i > 5 then break end
				GameTooltip:AddDoubleLine("  " .. o.label, o.effort, TAN[1], TAN[2], TAN[3], AMBER[1], AMBER[2], AMBER[3])
			end
		end
		GameTooltip:AddLine(self.shop and "Click: tick it off. Shift-click: take it off the list." or "Click: put it on your shopping list. Shift-click: link it.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", GameTooltip_Hide)
	rows[i] = r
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

-- A clickable word: chips, tabs, links.
local function Word(parent, text, size, onClick, tip)
	local b = CreateFrame("Button", nil, parent)
	b.t = Text(b, BodyFont(), size or 11, AMBER)
	b.t:SetPoint("LEFT")
	b:SetHeight((size or 11) + 4)
	b.SetLabel = function(self, label, color)
		self.t:SetText(label)
		if color then self.t:SetTextColor(color[1], color[2], color[3]) end
		self:SetWidth(math.max(8, (self.t:GetStringWidth() or 30) + 2))
	end
	b:SetLabel(text)
	b:SetScript("OnClick", onClick)
	if tip then
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:AddLine(tip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
	end
	return b
end

local OFF = { 0.40, 0.37, 0.32 }

local function Build()
	panel = CreateFrame("Frame", "SanctuaryUIGearPanel", UIParent)
	panel:SetSize(Sheet.Width(), 420)
	panel:SetClampedToScreen(true)
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:EnableMouseWheel(true)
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
	head:SetScript("OnDragStart", function() if Opt().docked == false then panel:StartMoving() end end)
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
	panel.title = Text(head, TitleFont(), 15, GOLD)
	panel.title:SetPoint("LEFT", 10, -1)
	panel.title:SetText("Upgrades")
	local close = Word(head, "x", 14, function()
		Opt().open = false
		Sheet.Refresh()
	end)
	close:SetPoint("RIGHT", -8, 0)

	-- who you are, what's showing
	panel.spec = Text(panel, BodyFont(), 11, TAN)
	panel.spec:SetPoint("TOPLEFT", PAD, -HEADER - 8)
	panel.spec:SetPoint("RIGHT", panel, "RIGHT", -PAD - 50, 0)
	local change = Word(panel, "weights", 11, function() if ns.Options and ns.Options.Open then ns.Options.Open("gear") end end, "Pick other weights, or edit them.")
	change:SetPoint("TOPRIGHT", -PAD, -HEADER - 6)
	panel.window = Word(panel, "", 11, function()
		local o = Gear().Opt()
		local nextMode = { now = "ahead", ahead = (o.levelMin ~= 1 or o.levelMax ~= 60) and "range" or "now", range = "now" }
		o.levelWindow = nextMode[o.levelWindow or "now"] or "now"
		Sheet.offset = 0
		Sheet.Refresh()
	end, "Which upgrades count: usable now, the next few levels, or your own range (set them in Options > Gear upgrades > How you play).")
	panel.window:SetPoint("TOPLEFT", PAD, -HEADER - 24)

	-- search and sort
	local search = CreateFrame("EditBox", nil, panel)
	search:SetPoint("TOPLEFT", PAD, -HEADER - 44)
	search:SetHeight(18)
	search:SetFont(BodyFont(), 12, "")
	search:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	search:SetAutoFocus(false)
	search:SetTextInsets(6, 6, 0, 0)
	local sbg = search:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints()
	sbg:SetColorTexture(0, 0, 0, 0.45)
	local sline = search:CreateTexture(nil, "BORDER")
	sline:SetPoint("BOTTOMLEFT")
	sline:SetPoint("BOTTOMRIGHT")
	sline:SetHeight(1)
	sline:SetColorTexture(0.42, 0.33, 0.18, 1)
	search.hint = Text(search, BodyFont(), 11, OFF)
	search.hint:SetPoint("LEFT", 6, 0)
	search.hint:SetText("Search items and places")
	search:SetScript("OnTextChanged", function(self)
		local t = self:GetText() or ""
		self.hint:SetShown(t == "")
		Sheet.query = t:lower()
		Sheet.offset = 0
		Sheet.Refresh()
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	panel.search = search
	panel.sort = Word(panel, "", 11, function()
		local f = Filters()
		f.sort = NEXT_SORT[f.sort] or "value"
		Sheet.offset = 0
		Sheet.Refresh()
	end, "Sort: best value (gain for the time it takes), biggest upgrade, or easiest first.")
	panel.sort:SetPoint("TOPRIGHT", -PAD, -HEADER - 45)

	-- chips: where it comes from, how it binds, one per slot
	panel.chips = {}
	for _, k in ipairs(KINDS) do
		local c = Word(panel, k.label, 11, function()
			local f = Filters()
			f[k.key] = not f[k.key]
			Sheet.offset = 0
			Sheet.Refresh()
		end, "Show upgrades you get this way (click to turn off or on). Shift-click: only this.")
		c.key = k.key
		c:SetScript("OnClick", function()
			local f = Filters()
			if IsShiftKeyDown() then
				for _, o in ipairs(KINDS) do f[o.key] = o.key == k.key end
			else
				f[k.key] = not f[k.key]
			end
			Sheet.offset = 0
			Sheet.Refresh()
		end)
		panel.chips[#panel.chips + 1] = c
	end
	for _, k in ipairs(BINDS) do
		local c = Word(panel, k.label, 11, function()
			local f = Filters()
			f[k.key] = not f[k.key]
			Sheet.offset = 0
			Sheet.Refresh()
		end, k.key == "boe" and "Bind on equip: you can also buy these from other players or the auction house, or send them to an alt." or "Bind on pickup (and quest items): you have to get these yourself.")
		c.key, c.bind = k.key, true
		panel.chips[#panel.chips + 1] = c
	end
	panel.onePer = Word(panel, "One per slot", 11, function()
		local f = Filters()
		f.onePerSlot = not f.onePerSlot
		Sheet.offset = 0
		Sheet.Refresh()
	end, "The best upgrade for each slot only (each item once). Off: every upgrade, ranked.")

	-- tabs
	panel.tabUp = Word(panel, "UPGRADES", 12, function() Sheet.tab = "up" Sheet.offset = 0 Sheet.Refresh() end)
	panel.tabUp.t:SetFont(TitleFont(), 12, "")
	panel.tabShop = Word(panel, "SHOPPING LIST", 12, function() Sheet.tab = "shop" Sheet.offset = 0 Sheet.Refresh() end)
	panel.tabShop.t:SetFont(TitleFont(), 12, "")
	panel.tabShop:SetPoint("LEFT", panel.tabUp, "RIGHT", 14, 0)
	panel.back = Word(panel, "back to all", 11, function() Sheet.view = nil Sheet.offset = 0 Sheet.Refresh() end)
	local rule = panel:CreateTexture(nil, "ARTWORK")
	panel.rule = rule
	rule:SetHeight(1)
	rule:SetColorTexture(0.42, 0.33, 0.18, 0.7)

	panel.status = Text(panel, BodyFont(), 11, TAN)
	panel.status:SetWordWrap(true)
	panel.foot = Text(panel, BodyFont(), 10, TAN)
	panel.foot:SetWordWrap(true)
	panel.foot:SetPoint("BOTTOMLEFT", PAD, 8)
	panel.foot:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	panel:SetScript("OnMouseWheel", function(_, delta)
		Sheet.offset = math.max(0, (Sheet.offset or 0) - delta * 3)
		Sheet.Refresh()
	end)
end

function Sheet.Width()
	return math.max(360, math.min(700, Opt().width or 460))
end

-- Lay the panel out for its width: the glass, the search box, the chips (wrapping), the tabs
-- and where the list starts (panel.listTop).
local function Layout()
	local W = Sheet.Width()
	panel:SetWidth(W)
	local L = ns.Meter and ns.Meter.Lib
	if L and L.LayGlass then L.LayGlass(panel.head, panel.glass, W - 14, HEADER - 4) end
	panel.search:SetWidth(W - 2 * PAD - 120)
	local x, y = PAD, -HEADER - 70
	local function Put(c, gap)
		local w = c:GetWidth() or 40
		if x > PAD and x + w > W - PAD then x, y = PAD, y - 17 end
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", x, y)
		x = x + w + (gap or 10)
	end
	local lastKind = true
	for _, c in ipairs(panel.chips) do
		if c.bind and lastKind then x, lastKind = x + 10, false end
		Put(c)
	end
	x = x + 10
	Put(panel.onePer)
	y = y - 26
	panel.tabUp:ClearAllPoints()
	panel.tabUp:SetPoint("TOPLEFT", PAD, y)
	panel.back:ClearAllPoints()
	panel.back:SetPoint("TOPRIGHT", -PAD, y - 1)
	panel.rule:ClearAllPoints()
	panel.rule:SetPoint("TOPLEFT", PAD, y - 17)
	panel.rule:SetPoint("TOPRIGHT", -PAD, y - 17)
	panel.listTop = -(y - 24)
end

local function Place()
	local opt = Opt()
	panel:SetScale(opt.scale or 1)
	Layout()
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
		panel:SetHeight(math.max(440, (CharacterFrame:GetHeight() or 440)) / (opt.scale or 1))
	else
		panel:SetFrameStrata("MEDIUM")
		panel:SetPoint("CENTER", UIParent, "CENTER", opt.x or 0, opt.y or 0)
		panel:SetHeight(480)
	end
end

local function BindKey(e)
	local bind = e.item and e.item.bind
	if bind == nil then
		local info = ns.GearSources.Info(e.id)
		bind = info and info.bind
	end
	return (bind == 2 or bind == 3) and "boe" or "bop"
end

-- The option to show for an entry under the filters: the best plannable one whose kind is on.
local function ShownOption(e, f)
	for _, o in ipairs(e.model and e.model.options or {}) do
		if o.plannable and not o.gate and f[o.filter] then return o end
	end
end

-- The upgrades to list, filtered, searched and sorted.
local function Visible(r)
	local f = Filters()
	local q = Sheet.query or ""
	local source = Sheet.view and (r.slots[Sheet.view] or {}) or r.top
	local out = {}
	for _, e in ipairs(source) do
		if not e.future and f[BindKey(e)] then
			local o = ShownOption(e, f)
			if o and (q == "" or (e.item.name or ""):lower():find(q, 1, true) or o.label:lower():find(q, 1, true)) then
				out[#out + 1] = { e = e, o = o }
			end
		end
	end
	local mode = f.sort
	table.sort(out, function(a, b)
		local ea, eb = a.e, b.e
		local ga, gb = ea.overallGain or 0, eb.overallGain or 0
		if mode == "biggest" then
			if ga ~= gb then return ga > gb end
		elseif mode == "easiest" then
			if a.o.hours ~= b.o.hours then return a.o.hours < b.o.hours end
			if ga ~= gb then return ga > gb end
		else
			local va = ns.GearPlanModel.optionValue(ga, a.o)
			local vb = ns.GearPlanModel.optionValue(gb, b.o)
			if va ~= vb then return va > vb end
			if ga ~= gb then return ga > gb end
		end
		return ea.id < eb.id
	end)
	if f.onePerSlot and not Sheet.view then
		local slots, names, kept = {}, {}, {}
		for _, x in ipairs(out) do
			local slot, name = x.e.result.replaced[1], x.e.item.name or x.e.id
			if not slots[slot] and not names[name] then
				slots[slot], names[name] = true, true
				kept[#kept + 1] = x
			end
		end
		out = kept
	end
	return out
end

-- "Now · 5 min", "Soon · ~2 h", "Later · ~3 weeks": when it's worth doing and how long it takes.
local TIER = { now = "Now", soon = "Soon", later = "Later" }
function Sheet.When(o)
	local M, m = ns.GearPlanModel, Plan.model
	local tier = (M and m) and M.tierOf(o, m.char, m.style) or "later"
	local time
	if o.weeks and o.weeks > 1 then
		time = ("~%d weeks"):format(o.weeks)
	elseif o.kind == "vendor" or o.kind == "ah" then
		time = M.fmtGold(o.gold)
	elseif o.hoursLo and o.hoursHi then
		time = "~" .. M.hoursRangeText(o.hoursLo, o.hoursHi)
	else
		time = (o.kind == "dungeon" or o.kind == "raid" or o.kind == "mob" or o.kind == "world") and ("~" .. M.hoursText(o.timeHours or o.hours)) or M.hoursText(o.timeHours or o.hours)
	end
	return TIER[tier] .. "  \194\183  " .. time
end

local function ShowUpgrades(r, top)
	local list = Visible(r)
	local room = math.max(1, math.floor((panel:GetHeight() - top - 34) / ROW_H))
	Sheet.offset = math.max(0, math.min(Sheet.offset or 0, math.max(0, #list - room)))
	local y = -top
	for i = 1, room do
		local x = list[i + Sheet.offset]
		if not x then break end
		local e, o = x.e, x.o
		local row = Row(panel, i)
		row.entry, row.shop = e, false
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", PAD, y)
		row:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
		row.icon:SetTexture(Icon(e.id))
		row.icon:SetDesaturated(false)
		row.name:SetText(e.item.name or ("item " .. e.id))
		row.name:SetTextColor(QualityColor(e.item.quality))
		local gain = Sheet.view and e.slotGain or e.overallGain
		row.gain:SetText((e.atLevel and ("|cffb3a78f" .. e.atLevel .. "|r  ") or "") .. (e.result.newSlot and "new slot" or (Score.FormatGain(gain) or "")))
		row.line:SetText(o.label)
		row.chip:SetText(Sheet.When(o))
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
		y = y - ROW_H
	end
	if #list == 0 then
		panel.status:ClearAllPoints()
		panel.status:SetPoint("TOPLEFT", PAD, -top)
		panel.status:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
		panel.status:SetText((Sheet.query or "") ~= "" and "Nothing matches the search." or "Nothing under these filters. Turn a chip back on, or widen the level window.")
		panel.status:Show()
	end
	local shownTo = math.min(#list, Sheet.offset + room)
	return #list, (#list > room) and ("%d-%d of %d  (scroll for more)"):format(Sheet.offset + 1, shownTo, #list) or nil
end

local function ShowShopping(top)
	Plan.AutoTick()
	local groups = Plan.Shopping()
	local flat = {}
	for _, g in ipairs(groups) do
		for _, it in ipairs(g.entries) do flat[#flat + 1] = { g = g, it = it } end
	end
	local room = math.max(1, math.floor((panel:GetHeight() - top - 34) / ROW_H))
	Sheet.offset = math.max(0, math.min(Sheet.offset or 0, math.max(0, #flat - room)))
	local y = -top
	for i = 1, room do
		local x = flat[i + Sheet.offset]
		if not x then break end
		local v, g, it = x.it.value, x.g, x.it
		local got = v.state == "got"
		local row = Row(panel, i)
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
		row.chip:SetText("")
		row:SetScript("OnClick", function()
			if IsShiftKeyDown() then Plan.SetState(it.entryId, "skipped") else Plan.SetState(it.entryId, got and "want" or "got") end
			Sheet.Refresh()
		end)
		row:Show()
		y = y - ROW_H
	end
	if #flat == 0 then
		panel.status:ClearAllPoints()
		panel.status:SetPoint("TOPLEFT", PAD, -top)
		panel.status:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
		panel.status:SetText("Nothing on your list yet. Click an upgrade to add it.")
		panel.status:Show()
	end
	return #flat
end

local function Fill()
	local G2 = Gear()
	local f = Filters()
	panel.spec:SetText(SpecLine())
	panel.window:SetLabel("Showing: " .. Plan.WindowLabel(ns.GearChar.Level(), G2.Opt()))
	panel.sort:SetLabel("Sort: " .. SORTS[f.sort])
	for _, c in ipairs(panel.chips) do c.t:SetTextColor(unpack(f[c.key] and AMBER or OFF)) end
	panel.onePer.t:SetTextColor(unpack(f.onePerSlot and AMBER or OFF))
	panel.onePer:SetShown(Sheet.tab ~= "shop" and not Sheet.view)
	for _, row in ipairs(rows) do row:Hide() end
	panel.status:Hide()
	local data, why = ns.GearSources.Load()
	local r = data and Results()
	local shopCount = 0
	for _, g in ipairs(Plan.Shopping()) do shopCount = shopCount + #g.entries end
	local shop = Sheet.tab == "shop"
	panel.tabUp:SetLabel(Sheet.view and (G.SLOT[Sheet.view].label:upper()) or "UPGRADES", shop and OFF or GOLD)
	panel.tabShop:SetLabel(("SHOPPING LIST (%d)"):format(shopCount), shop and GOLD or OFF)
	panel.back:SetShown(Sheet.view ~= nil and not shop)
	local note
	if shop then
		ShowShopping(panel.listTop)
	elseif not data then
		panel.status:ClearAllPoints()
		panel.status:SetPoint("TOPLEFT", PAD, -panel.listTop)
		panel.status:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
		panel.status:SetText("Where upgrades come from needs the SanctuaryUI Gear Data addon (WowUp: github.com/frznfngrs/SanctuaryUI-GearData). Tooltips work without it.")
		panel.status:Show()
	elseif not (r and r.done) then
		panel.status:ClearAllPoints()
		panel.status:SetPoint("TOPLEFT", PAD, -panel.listTop)
		panel.status:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
		panel.status:SetText(InCombatLockdown() and "Waits for the end of combat." or ("Working it out... %d%%"):format(math.floor((((Plan.building and Plan.building.progress) or 0)) * 100)))
		panel.status:Show()
		C_Timer.After(0.5, function() if panel:IsShown() then Sheet.Refresh() end end)
	else
		local _, more = ShowUpgrades(r, panel.listTop)
		note = more
		local t = r.tonight and r.tonight[1]
		if t and t.covers > 1 and not Sheet.view then note = (note and (note .. "\n") or "") .. t.sentence .. "." end
	end
	local alts = Sheet.AltNote()
	local meta = ns.GearSources.Meta()
	local lines = {}
	if Plan.building then lines[#lines + 1] = "Updating for your new gear..." end
	if note then lines[#lines + 1] = note end
	if alts then lines[#lines + 1] = alts end
	if meta then lines[#lines + 1] = "Data: build " .. tostring(meta.build) .. ", " .. tostring(meta.generatedAt) end
	panel.foot:SetText(table.concat(lines, "\n"))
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
	-- the badges need the ranking whether the pane is open or not
	if shown and not InCombatLockdown() and ns.GearSources.Load() then Results() end
	UpdateBadges(shown)
	Sheet.UpdateButton(shown)
	if shown and opt.enabled and opt.open then
		if not panel then Build() end
		Place()
		panel:Show()
		local ok, err = pcall(Fill)
		if not ok then ns.Log("gear panel: %s", tostring(err)) end
	elseif panel then
		panel:Hide()
	end
end

-- The button on the sheet that opens and closes the pane: our own, below Blizzard's side tabs
-- (Character, Reputation, ...), dressed like them.
local button
function Sheet.UpdateButton(shown)
	if not (shown and Gear().Enabled() and Opt().enabled) then
		if button then button:Hide() end
		return
	end
	if not button then
		button = CreateFrame("Button", "SanctuaryUIGearSheetButton", UIParent)
		button:SetSize(40, 40)
		local bg = button:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0.05, 0.045, 0.04, 0.95)
		local border = button:CreateTexture(nil, "BORDER")
		border:SetPoint("TOPLEFT", -2, 2)
		border:SetPoint("BOTTOMRIGHT", 2, -2)
		border:SetColorTexture(0.55, 0.42, 0.2, 1)
		bg:SetDrawLayer("BACKGROUND", 1)
		local icon = button:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", 6, -6)
		icon:SetPoint("BOTTOMRIGHT", -6, 6)
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-greenarrow") then
			icon:SetAtlas("bags-greenarrow")
		else
			icon:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
			icon:SetTexCoord(0, 1, 1, 0)
		end
		button.icon = icon
		local hl = button:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(0.85, 0.56, 0.29, 0.25)
		button.glow = button:CreateTexture(nil, "OVERLAY")
		button.glow:SetPoint("TOPLEFT", -3, 3)
		button.glow:SetPoint("BOTTOMRIGHT", 3, -3)
		button.glow:SetColorTexture(0.85, 0.56, 0.29, 0.35)
		button:SetScript("OnClick", function() Sheet.Toggle() end)
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine("Upgrades", GOLD[1], GOLD[2], GOLD[3])
			GameTooltip:AddLine("What to get next for this character, where it comes from, and your shopping list.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", GameTooltip_Hide)
	end
	button:SetFrameStrata(ABOVE[CharacterFrame:GetFrameStrata()] or "HIGH")
	button:ClearAllPoints()
	local last
	for i = 8, 1, -1 do
		local tab = _G["CharacterFrameModeTab" .. i]
		if tab and tab:IsShown() then last = tab break end
	end
	if last then
		button:SetPoint("TOP", last, "BOTTOM", 0, -8)
	else
		button:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 4, -60)
	end
	button.glow:SetShown(Opt().open and true or false)
	button:Show()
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
	opt.open = not opt.open
	if opt.open then opt.enabled = true end
	if not SheetShown() then
		Gear().Say("the Upgrades pane will %s with your character sheet (C).", opt.open and "open" or "stay closed")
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
