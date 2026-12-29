SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearSheet = ns.GearSheet or {}
local Sheet = ns.GearSheet

-- Gear Upgrades on the character sheet: a green badge on each equipment slot that has an
-- upgrade (hover: the best few and where they come from), and the Ledger pane docked to the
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
		if Opt().filters then Opt().filters.tab = "all" end
		Sheet.offset = 0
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
	-- how many slots have an upgrade, and which (the button's count, and its "something new" glow)
	local count, best = 0, {}
	for slot in pairs(SLOT_BUTTON) do
		for _, e in ipairs(shown and r and r.done and r.slots[slot] or {}) do
			if not e.future and (e.result.newSlot or (e.slotGain or 0) >= min) then
				count = count + 1
				best[#best + 1] = slot .. "=" .. e.id
				break
			end
		end
	end
	table.sort(best)
	Sheet.upgradeSlots, Sheet.upgradeKey = count, table.concat(best, ",")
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

-- The panel: the Ledger ----------------------------------------------------------------------
-- D3's character Details window (gear-ledger.png, tools/build_gear_art.py): the stained-glass
-- header, the angel behind the list, the stone foot. Each upgrade is one of D3's stat rows: the
-- item in the round socket, a glow in the groove as long as the gain (against your biggest),
-- the gain over it, and the name, where it comes from and when in the box on the right. Red
-- side tabs on the outer edge choose what kind of upgrade to list, or the shopping list.

local panel
local rows = {}
local ATLAS = 2048
local ANGEL = { x0 = 30, y0 = 150, x1 = 413, y1 = 990 } -- the Details window's angel, inside its frame
local HEAD_H, FOOT_H = 34, 50 -- the title bar; the foot (notes, your spec)
local MAX_ROWS = 7
-- A row is cut in three: the socket and groove, the box (stretched to fill the width), its end.
local ROWART = { x = 512, y = 0, w = 484, h = 116, cut1 = 272, cut2 = 452 }
local ROW_H = 70
local GLOW = { x = 512, y = 130, w = 160, h = 30 }
local GROOVE = { x = 92, y = 47, w = 158, h = 32 } -- in the row art's pixels
local SOCKET = { x = 58, y = 61, r = 23 }
local FILTERS = {
	{ key = "all", short = "All", label = "Every way to get an upgrade", kinds = { quest = true, dungeon = true, raid = true, vendor = true, craft = true, world = true, ah = true } },
	{ key = "quest", short = "Quests", label = "Quest rewards", kinds = { quest = true } },
	{ key = "dungeon", short = "Dungeons", label = "Dungeon and raid drops", kinds = { dungeon = true, raid = true } },
	{ key = "vendor", short = "Vendors", label = "Vendors and the auction house", kinds = { vendor = true, ah = true } },
	{ key = "craft", short = "Crafted", label = "Things you or a crafter can make", kinds = { craft = true } },
}
local SORTS = { { key = "value", label = "Best value", tip = "Gain for the time it takes" }, { key = "biggest", label = "Biggest", tip = "The biggest upgrades first" }, { key = "easiest", label = "Easiest", tip = "The quickest to get first" } }
local SORT_LABEL = { value = "Best value", biggest = "Biggest", easiest = "Easiest" }
local WINDOWS = { { key = "now", label = "Usable now" }, { key = "ahead", label = "Next few levels" }, { key = "range", label = "My level range" } }
local EMBER = { 0.85, 0.56, 0.29 }
local OFF = { 0.42, 0.38, 0.32 }
local BRIGHT = { 0.92, 1, 0.84 }

local function Art() return ns.Art.Require and ns.Art.Require("gearLedger") end

local function Coords(t, x0, y0, x1, y1)
	t:SetTexCoord(x0 / ATLAS, x1 / ATLAS, y0 / ATLAS, y1 / ATLAS)
end

local function Filters()
	local o = Opt()
	o.filters = o.filters or {}
	local f = o.filters
	if f.boe == nil then f.boe = true end
	if f.bop == nil then f.bop = true end
	if f.onePerSlot == nil then f.onePerSlot = true end
	f.sort = f.sort or "value"
	f.tab = f.tab or "all"
	f.kind = f.kind or (f.tab ~= "shop" and f.tab) or "all"
	return f
end

function Sheet.Width()
	return math.max(420, math.min(700, Opt().width or 500))
end

-- Pixels per atlas pixel of a row; the content's side margin.
local function RowK() return ROW_H / ROWART.h end
local function RowH() return ROW_H end
local function Margin() return 12 end

-- "~25 min", "~3 h", "~40 h", "100+ h"; luck: a drop's typical time, said as luck ("~40 h, with luck").
function Sheet.Hours(h, luck)
	local t
	if h < 1 then
		t = ("~%d min"):format(math.max(5, math.floor(h * 60 / 5 + 0.5) * 5))
	elseif h < 100 then
		t = ("~%d h"):format(math.floor(h + 0.5))
	else
		t = "100+ h"
	end
	return luck and (t .. ", luck varies") or t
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
		time = Sheet.Hours(math.sqrt(math.max(o.hoursLo, 0.01) * o.hoursHi), o.hoursHi > 3 * o.hoursLo)
	elseif o.kind == "quest" then
		time = (o.steps or 1) == 1 and "one quest" or (o.steps .. " quests")
	elseif o.kind == "craft" then
		time = (o.skill and o.skill.self) and "craft it" or "ask a crafter"
	else
		time = Sheet.Hours(o.timeHours or o.hours or 0)
	end
	return TIER[tier] .. "  \194\183  " .. time
end

local function Row(i)
	local r = rows[i]
	if r then return r end
	local k = RowK()
	r = CreateFrame("Button", nil, panel)
	r:SetSize(Sheet.Width() - 2 * Margin() - 6, RowH())
	r:RegisterForClicks("LeftButtonUp")
	local art = Art()
	local function Slice(x0, x1)
		local t = r:CreateTexture(nil, "BACKGROUND", nil, 1)
		if art then
			t:SetTexture(art)
			Coords(t, ROWART.x + x0, ROWART.y, ROWART.x + x1, ROWART.y + ROWART.h)
		else
			t:SetColorTexture(0.08, 0.06, 0.05, 0.9)
		end
		return t
	end
	local left = Slice(0, ROWART.cut1)
	left:SetPoint("TOPLEFT")
	left:SetSize(ROWART.cut1 * k, RowH())
	local right = Slice(ROWART.cut2, ROWART.w)
	right:SetPoint("TOPRIGHT")
	right:SetSize((ROWART.w - ROWART.cut2) * k, RowH())
	local mid = Slice(ROWART.cut1, ROWART.cut2)
	mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
	mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(0.85, 0.56, 0.29, 0.08)
	-- the item in the socket, cut round
	local sx, sy = SOCKET.x * k, SOCKET.y * k
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(SOCKET.r * 2 * k, SOCKET.r * 2 * k)
	r.icon:SetPoint("CENTER", r, "TOPLEFT", sx, -sy)
	local mask = r:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(r.icon)
	r.icon:AddMaskTexture(mask)
	-- the glow in the groove, and the gain over it
	local gx, gy, gw, gh = GROOVE.x * k, GROOVE.y * k, GROOVE.w * k, GROOVE.h * k
	r.groove = { x = gx, w = gw }
	r.glow = r:CreateTexture(nil, "ARTWORK", nil, 1)
	r.glow:SetBlendMode("ADD")
	if art then
		r.glow:SetTexture(art)
		Coords(r.glow, GLOW.x, GLOW.y, GLOW.x + GLOW.w, GLOW.y + GLOW.h)
	else
		r.glow:SetColorTexture(1, 1, 1, 0.6)
	end
	r.glow:SetPoint("TOPLEFT", r, "TOPLEFT", gx, -gy)
	r.glow:SetHeight(gh)
	r.gain = Text(r, TitleFont(), 15, BRIGHT, "CENTER")
	r.gain:SetFont(TitleFont(), 15, "OUTLINE")
	r.gain:SetPoint("CENTER", r, "TOPLEFT", gx + gw / 2, -(gy + gh / 2))
	-- the box: name, where, when
	local bx = (ROWART.cut1 - 2) * k + 6
	local bw = r:GetWidth() - bx - (ROWART.w - ROWART.cut2) * k - 4
	r.name = Text(r, BodyFont(), 13, CREAM)
	r.name:SetPoint("TOPLEFT", r, "TOPLEFT", bx, -7)
	r.name:SetWidth(bw - 54)
	r.name:SetWordWrap(false)
	-- on your list or not, in the box's corner
	r.mark = Text(r, BodyFont(), 10, OFF, "RIGHT")
	r.mark:SetPoint("TOPRIGHT", r, "TOPRIGHT", -((ROWART.w - ROWART.cut2) * k + 4), -8)
	r.line = Text(r, BodyFont(), 10, TAN)
	r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
	r.line:SetWidth(bw)
	r.line:SetWordWrap(true)
	if r.line.SetMaxLines then r.line:SetMaxLines(2) end
	r.when = Text(r, BodyFont(), 11, AMBER)
	r.when:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", bx, 7)
	r.when:SetWidth(bw)
	r.when:SetWordWrap(false)
	r:SetScript("OnEnter", function(self)
		local e = self.entry
		if not e then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetItemByID then GameTooltip:SetItemByID(e.id) end
		if e.why then GameTooltip:AddLine(e.why, AMBER[1], AMBER[2], AMBER[3], true) end
		local opts = e.model and e.model.options or {}
		if #opts > 0 then
			GameTooltip:AddLine("Where to get it", GOLD[1], GOLD[2], GOLD[3])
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
	return ("%s %d  \194\183  %s"):format(who, ns.GearChar.Level(), st and st.name or "?")
end

-- A clickable word.
local function Word(parent, text, size, onClick, tip, font)
	local b = CreateFrame("Button", nil, parent)
	b.t = Text(b, font or BodyFont(), size or 11, AMBER)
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

local function Piece(slot, box, layer)
	local t = panel:CreateTexture(nil, layer or "BACKGROUND")
	local art = Art()
	if art then
		t:SetTexture(art)
		Coords(t, box[1], box[2], box[3], box[4])
	else
		t:SetColorTexture(0.06, 0.05, 0.045, 0.97)
	end
	return t
end

-- A thin outline on a frame (four 1-px textures).
local function Outline(f, r, g, b, a)
	f.outline = {}
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
		local t = f:CreateTexture(nil, "BORDER")
		t:SetColorTexture(r, g, b, a)
		if side == "TOP" or side == "BOTTOM" then
			t:SetPoint(side .. "LEFT")
			t:SetPoint(side .. "RIGHT")
			t:SetHeight(1)
		else
			t:SetPoint("TOP" .. side)
			t:SetPoint("BOTTOM" .. side)
			t:SetWidth(1)
		end
		f.outline[#f.outline + 1] = t
	end
end

local function Tip(b, title, text)
	b:SetScript("OnEnter", function(self)
		if self.Paint then self.over = true self:Paint() end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(title, GOLD[1], GOLD[2], GOLD[3])
		if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function(self)
		if self.Paint then self.over = nil self:Paint() end
		GameTooltip_Hide()
	end)
end

-- A button that looks like one: a dark plate, a bronze outline, lit when on.
local function Pill(parent, w, h, size)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	Outline(b, 0.55, 0.42, 0.2, 0.6)
	b.t = Text(b, BodyFont(), size or 11, TAN, "CENTER")
	b.t:SetPoint("CENTER")
	function b:Paint()
		if self.on then
			self.bg:SetColorTexture(0.42, 0.22, 0.09, 0.95)
			self.t:SetTextColor(1, 0.93, 0.8)
		elseif self.over then
			self.bg:SetColorTexture(0.2, 0.13, 0.08, 0.95)
			self.t:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
		else
			self.bg:SetColorTexture(0.07, 0.055, 0.045, 0.9)
			self.t:SetTextColor(TAN[1], TAN[2], TAN[3])
		end
		for _, t in ipairs(self.outline) do t:SetColorTexture(0.55, 0.42, 0.2, (self.on or self.over) and 0.95 or 0.5) end
	end
	b:Paint()
	return b
end

-- A tick box and its words.
local function Check(parent, label, get, set, tipTitle, tipText)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(16)
	b.box = CreateFrame("Frame", nil, b)
	b.box:SetSize(12, 12)
	b.box:SetPoint("LEFT")
	local bbg = b.box:CreateTexture(nil, "BACKGROUND")
	bbg:SetAllPoints()
	bbg:SetColorTexture(0, 0, 0, 0.6)
	Outline(b.box, 0.55, 0.42, 0.2, 0.9)
	b.tick = b.box:CreateTexture(nil, "ARTWORK")
	b.tick:SetPoint("TOPLEFT", 3, -3)
	b.tick:SetPoint("BOTTOMRIGHT", -3, 3)
	b.tick:SetColorTexture(EMBER[1], EMBER[2], EMBER[3], 1)
	b.t = Text(b, BodyFont(), 11, TAN)
	b.t:SetPoint("LEFT", b.box, "RIGHT", 5, 0)
	b.t:SetText(label)
	b:SetWidth(17 + (b.t:GetStringWidth() or 60))
	function b:Paint()
		local on = get()
		self.tick:SetShown(on and true or false)
		local c = self.over and CREAM or (on and TAN or OFF)
		self.t:SetTextColor(c[1], c[2], c[3])
	end
	b:SetScript("OnClick", function(self) set(not get()) Sheet.offset = 0 Sheet.Refresh() end)
	Tip(b, tipTitle or label, tipText)
	return b
end

-- A choice from a short list: the game's menu where there is one, else the next choice.
local function Choose(owner, list, get, set)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root)
			for _, c in ipairs(list) do
				local radio = root:CreateRadio(c.label, function() return get() == c.key end, function() set(c.key) Sheet.offset = 0 Sheet.Refresh() end)
				if c.tip and radio and radio.SetTooltip then
					radio:SetTooltip(function(tip) GameTooltip_SetTitle(tip, c.label) GameTooltip_AddNormalLine(tip, c.tip) end)
				end
			end
		end)
		return
	end
	local at = 1
	for i, c in ipairs(list) do if c.key == get() then at = i end end
	set(list[at % #list + 1].key)
	Sheet.offset = 0
	Sheet.Refresh()
end

local function Build()
	local W = Sheet.Width()
	panel = CreateFrame("Frame", "SanctuaryUIGearPanel", UIParent)
	panel:SetSize(W, 600)
	panel.builtWidth = W
	panel:SetClampedToScreen(true)
	panel:SetMovable(true)
	panel:EnableMouse(true)
	panel:EnableMouseWheel(true)
	panel:Hide()
	-- A light frame: dark glass, a thin bronze line, D3's angel faint behind the list.
	local bg = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(0.035, 0.03, 0.027, 0.95)
	local angel = Piece("angel", { ANGEL.x0, ANGEL.y0, ANGEL.x1, ANGEL.y1 })
	angel:SetDrawLayer("BACKGROUND", -6)
	angel:SetPoint("TOPLEFT", 1, -HEAD_H)
	angel:SetPoint("BOTTOMRIGHT", -1, 1)
	angel:SetAlpha(Art() and 0.4 or 0)
	panel.angel = angel
	local function Line(r, g, b, a, inset)
		for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
			local t = panel:CreateTexture(nil, "BORDER")
			t:SetColorTexture(r, g, b, a)
			if side == "TOP" or side == "BOTTOM" then
				t:SetPoint(side .. "LEFT", inset, side == "TOP" and -inset or inset)
				t:SetPoint(side .. "RIGHT", -inset, side == "TOP" and -inset or inset)
				t:SetHeight(1)
			else
				t:SetPoint("TOP" .. side, side == "LEFT" and inset or -inset, -inset)
				t:SetPoint("BOTTOM" .. side, side == "LEFT" and inset or -inset, inset)
				t:SetWidth(1)
			end
		end
	end
	Line(0, 0, 0, 0.9, 0)
	Line(0.55, 0.42, 0.2, 0.85, 1)
	-- the title bar and a fading rule under it
	local bar = panel:CreateTexture(nil, "BACKGROUND", nil, -4)
	bar:SetPoint("TOPLEFT", 2, -2)
	bar:SetPoint("TOPRIGHT", -2, -2)
	bar:SetHeight(HEAD_H - 2)
	bar:SetColorTexture(0.11, 0.07, 0.05, 0.9)
	local rule = panel:CreateTexture(nil, "BORDER")
	rule:SetPoint("TOPLEFT", 2, -HEAD_H)
	rule:SetPoint("TOPRIGHT", -2, -HEAD_H)
	rule:SetHeight(1)
	rule:SetColorTexture(0.55, 0.42, 0.2, 0.7)
	panel.footRule = panel:CreateTexture(nil, "BORDER")
	panel.footRule:SetPoint("BOTTOMLEFT", 2, FOOT_H)
	panel.footRule:SetPoint("BOTTOMRIGHT", -2, FOOT_H)
	panel.footRule:SetHeight(1)
	panel.footRule:SetColorTexture(0.55, 0.42, 0.2, 0.45)

	-- drag by the title bar when not docked
	local grip = CreateFrame("Frame", nil, panel)
	grip:SetPoint("TOPLEFT")
	grip:SetPoint("TOPRIGHT", -36, 0)
	grip:SetHeight(HEAD_H)
	grip:EnableMouse(true)
	grip:RegisterForDrag("LeftButton")
	grip:SetScript("OnDragStart", function() if Opt().docked == false then panel:StartMoving() end end)
	grip:SetScript("OnDragStop", function()
		panel:StopMovingOrSizing()
		panel:SetUserPlaced(false)
		local x, y = panel:GetCenter()
		local px, py = UIParent:GetCenter()
		if x and px then Opt().x, Opt().y, Opt().moved = x - px, y - py, true end
	end)
	-- the two pages, as tabs in the title bar
	local function TitleTab(label, isShop)
		local b = CreateFrame("Button", nil, panel)
		-- above the title bar's drag grip, which takes the mouse over the whole bar: at the same
		-- level the grip could swallow the click (the Shopping List tab didn't open)
		b:SetFrameLevel(grip:GetFrameLevel() + 2)
		b:RegisterForClicks("LeftButtonUp")
		b:SetHeight(HEAD_H - 4)
		b.t = Text(b, TitleFont(), 14, GOLD, "CENTER")
		b.t:SetPoint("CENTER", 0, 1)
		b.line = b:CreateTexture(nil, "ARTWORK")
		b.line:SetPoint("BOTTOMLEFT", 4, 0)
		b.line:SetPoint("BOTTOMRIGHT", -4, 0)
		b.line:SetHeight(2)
		b.line:SetColorTexture(EMBER[1], EMBER[2], EMBER[3], 1)
		function b:SetLabel(text)
			self.t:SetText(text)
			self:SetWidth((self.t:GetStringWidth() or 80) + 20)
		end
		function b:Paint()
			local on = (Filters().tab == "shop") == isShop
			self.line:SetShown(on)
			local c = on and GOLD or (self.over and CREAM or OFF)
			self.t:SetTextColor(c[1], c[2], c[3])
		end
		b:SetLabel(label)
		b:SetScript("OnClick", function()
			local f = Filters()
			f.tab = isShop and "shop" or f.kind
			Sheet.offset = 0
			Sheet.Refresh()
		end)
		Tip(b, isShop and "Your shopping list" or "Upgrades", isShop and "What you picked to get, grouped by where to go. Click one when you have it." or "What to get next and where it comes from.")
		return b
	end
	panel.upTab = TitleTab("UPGRADES", false)
	panel.upTab:SetPoint("BOTTOMLEFT", panel, "TOPLEFT", 6, -HEAD_H)
	panel.shopTab = TitleTab("SHOPPING LIST", true)
	panel.shopTab:SetPoint("LEFT", panel.upTab, "RIGHT", 4, 0)
	panel.title = panel.upTab.t
	-- D3's little X, cut from the window art
	local close = CreateFrame("Button", nil, panel)
	close:SetSize(22, 22)
	close:SetPoint("RIGHT", panel, "TOPRIGHT", -7, -HEAD_H / 2)
	close.t = close:CreateTexture(nil, "ARTWORK")
	close.t:SetAllPoints()
	if Art() then
		close.t:SetTexture(Art())
		Coords(close.t, 402, 10, 432, 42)
	else
		close.t:SetColorTexture(0.5, 0.15, 0.1, 1)
	end
	close:SetScript("OnClick", function() Opt().open = false Sheet.Refresh() end)
	local closeHl = close:CreateTexture(nil, "HIGHLIGHT")
	closeHl:SetAllPoints()
	closeHl:SetColorTexture(1, 0.6, 0.3, 0.25)

	local m = Margin()
	local top = HEAD_H + 9
	-- what kind of upgrade: one row of labelled buttons (with counts)
	panel.kinds = {}
	local kw = (W - 2 * m - 4 * 4) / #FILTERS
	for i, fdef in ipairs(FILTERS) do
		local b = Pill(panel, kw, 22, 11)
		b:SetPoint("TOPLEFT", m + (i - 1) * (kw + 4), -top)
		b.key = fdef.key
		b:SetScript("OnClick", function()
			local f = Filters()
			f.kind, f.tab = fdef.key, fdef.key
			Sheet.offset = 0
			Sheet.Refresh()
		end)
		Tip(b, fdef.label)
		panel.kinds[i] = b
	end
	-- search, then the two choices
	local row2 = top + 30
	local search = CreateFrame("EditBox", nil, panel)
	search:SetPoint("TOPLEFT", m, -row2)
	search:SetSize(W - 2 * m - 2 * 110 - 8, 22)
	search:SetFont(BodyFont(), 12, "")
	search:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	search:SetAutoFocus(false)
	search:SetTextInsets(8, 22, 0, 0)
	local sbg = search:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints()
	sbg:SetColorTexture(0, 0, 0, 0.6)
	Outline(search, 0.55, 0.42, 0.2, 0.5)
	search.hint = Text(search, BodyFont(), 11, OFF)
	search.hint:SetPoint("LEFT", 8, 0)
	search.hint:SetText("Search items, bosses, places")
	search.clear = CreateFrame("Button", nil, search)
	search.clear:SetSize(18, 18)
	search.clear:SetPoint("RIGHT", -2, 0)
	search.clear.t = Text(search.clear, BodyFont(), 13, TAN, "CENTER")
	search.clear.t:SetPoint("CENTER")
	search.clear.t:SetText("x")
	search.clear:SetScript("OnClick", function() search:SetText("") search:ClearFocus() end)
	search.clear:Hide()
	search:SetScript("OnTextChanged", function(self)
		local t = self:GetText() or ""
		self.hint:SetShown(t == "")
		self.clear:SetShown(t ~= "")
		Sheet.query = t:lower()
		Sheet.offset = 0
		Sheet.Refresh()
	end)
	search:SetScript("OnEscapePressed", function(self) self:SetText("") self:ClearFocus() end)
	search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	panel.search = search
	panel.sort = Pill(panel, 110, 22, 11)
	panel.sort:SetPoint("TOPRIGHT", -m, -row2)
	panel.sort:SetScript("OnClick", function(self)
		local f = Filters()
		Choose(self, SORTS, function() return f.sort end, function(k) f.sort = k end)
	end)
	Tip(panel.sort, "Sort", "Best value: gain for the time it takes. Biggest: the biggest upgrades first. Easiest: the quickest first. Click to choose.")
	panel.window = Pill(panel, 110, 22, 11)
	panel.window:SetPoint("RIGHT", panel.sort, "LEFT", -4, 0)
	panel.window:SetScript("OnClick", function(self)
		local o = Gear().Opt()
		Choose(self, WINDOWS, function() return o.levelWindow or "now" end, function(k) o.levelWindow = k end)
	end)
	Tip(panel.window, "Which upgrades count", "Usable now, the next few levels, or your own range (set both in Options > Gear upgrades > How you play). Click to choose.")
	-- ticks
	local row3 = row2 + 30
	local f0 = Filters
	panel.boe = Check(panel, "Bind on equip", function() return f0().boe end, function(v) f0().boe = v end,
		"Bind on equip", "Items you could also buy from other players, or send to an alt.")
	panel.boe:SetPoint("TOPLEFT", m + 2, -row3)
	panel.bop = Check(panel, "Bind on pickup", function() return f0().bop end, function(v) f0().bop = v end,
		"Bind on pickup", "Drops and quest rewards you have to get yourself.")
	panel.bop:SetPoint("LEFT", panel.boe, "RIGHT", 14, 0)
	panel.onePer = Check(panel, "Best per slot", function() return f0().onePerSlot end, function(v) f0().onePerSlot = v end,
		"Best per slot", "Only the best upgrade for each slot. Untick to see every upgrade, ranked.")
	panel.onePer:SetPoint("LEFT", panel.bop, "RIGHT", 14, 0)
	-- a slot's list (a badge was clicked): its name and the way back
	panel.slotChip = Pill(panel, 150, 18, 11)
	panel.slotChip:SetPoint("TOPRIGHT", -m, -row3 + 1)
	panel.slotChip.on = true
	panel.slotChip:Paint()
	panel.slotChip:SetScript("OnClick", function() Sheet.view = nil Sheet.offset = 0 Sheet.Refresh() end)
	Tip(panel.slotChip, "Back to every slot", "You clicked a slot's badge, so only that slot is listed. Click to list every slot again.")
	panel.back = panel.slotChip
	-- the shopping page's line
	panel.shopLine = Text(panel, BodyFont(), 11, TAN)
	panel.shopLine:SetPoint("TOPLEFT", m + 2, -(top + 4))
	panel.listTop = row3 + 24
	panel.shopTop = top + 24
	-- the scroll bar beside the list
	panel.track = panel:CreateTexture(nil, "ARTWORK")
	panel.track:SetColorTexture(0, 0, 0, 0.6)
	panel.track:SetWidth(3)
	panel.thumb = panel:CreateTexture(nil, "OVERLAY")
	panel.thumb:SetColorTexture(EMBER[1], EMBER[2], EMBER[3], 0.85)
	panel.thumb:SetWidth(3)

	panel.status = Text(panel, BodyFont(), 12, TAN, "CENTER")
	panel.status:SetWordWrap(true)
	panel.foot = Text(panel, BodyFont(), 11, TAN, "CENTER")
	panel.foot:SetWordWrap(true)
	panel.foot:SetPoint("BOTTOM", panel, "BOTTOM", 0, 28)
	panel.foot:SetWidth(W - 2 * m - 20)
	panel.spec = Text(panel, BodyFont(), 11, TAN, "CENTER")
	panel.spec:SetPoint("BOTTOM", panel, "BOTTOM", 0, 10)
	panel.weights = Word(panel, "weights", 11, function() if ns.Options and ns.Options.Open then ns.Options.Open("gear") end end, "Pick other weights, or edit them.")
	panel.weights:SetPoint("LEFT", panel.spec, "RIGHT", 6, 0)
	panel:SetScript("OnMouseWheel", function(_, delta)
		Sheet.offset = math.max(0, (Sheet.offset or 0) - delta)
		Sheet.Refresh()
	end)
end

local function Place()
	local opt = Opt()
	panel:SetScale(opt.scale or 1)
	panel:ClearAllPoints()
	if opt.docked ~= false and CharacterFrame then
		panel:SetFrameStrata(CharacterFrame:GetFrameStrata())
		-- past the sheet's side tabs and our Upgrades button
		local gap = 4
		local tab = _G.CharacterFrameModeTab1
		local right, tabRight = CharacterFrame:GetRight(), tab and tab:IsShown() and tab:GetRight()
		if right and tabRight and tabRight > right then
			gap = (tabRight - right) * (tab:GetEffectiveScale() / CharacterFrame:GetEffectiveScale()) + 4
		end
		panel:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", gap, 0)

	else
		panel:SetFrameStrata("MEDIUM")
		panel:SetPoint("CENTER", UIParent, "CENTER", opt.x or 0, opt.y or 0)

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

local function FilterDef(key)
	for _, fd in ipairs(FILTERS) do if fd.key == key then return fd end end
	return FILTERS[1]
end

-- The option to show for an entry under the tab: the best plannable one of the tab's kinds.
local function ShownOption(e, kinds)
	for _, o in ipairs(e.model and e.model.options or {}) do
		if o.plannable and not o.gate and kinds[o.filter] then return o end
	end
end

-- The gain a row shows: for one slot, against what's in it; an empty slot, or the whole list,
-- against your whole loadout.
local function GainOf(e)
	if Sheet.view and not e.result.newSlot then return e.slotGain or 0 end
	return e.overallGain or 0
end

local function Visible(r, kindKey)
	local f = Filters()
	local kinds = FilterDef(kindKey or f.kind).kinds
	local q = Sheet.query or ""
	local source = Sheet.view and (r.slots[Sheet.view] or {}) or r.top
	local out = {}
	for _, e in ipairs(source) do
		-- under half a percent isn't worth a trip
		if not e.future and f[BindKey(e)] and GainOf(e) >= 0.005 then
			local o = ShownOption(e, kinds)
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
	if Sheet.view then
		-- a slot's list: each item once (the same name from three vendors is one choice)
		local names, kept = {}, {}
		for _, x in ipairs(out) do
			local name = x.e.item.name or x.e.id
			if not names[name] then
				names[name] = true
				kept[#kept + 1] = x
			end
		end
		out = kept
	elseif f.onePerSlot then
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

local function ListTop()
	return Filters().tab == "shop" and panel.shopTop or panel.listTop
end

local function Room()
	return MAX_ROWS
end

-- The pane is as tall as its rows (room for the side tabs at least); the angel behind them is
-- cut to the same shape so it never stretches.
local function Fit(n)
	local h = ListTop() + math.max(2, n or 0) * (RowH() + 2) + FOOT_H + 8
	panel:SetHeight(h)
	local w = Sheet.Width() - 2
	local artW = ANGEL.x1 - ANGEL.x0
	local artH = math.min(ANGEL.y1 - ANGEL.y0, artW * (h - HEAD_H - 1) / w)
	if Art() then Coords(panel.angel, ANGEL.x0, ANGEL.y0, ANGEL.x1, ANGEL.y0 + artH) end
end

local function PlaceRow(row, i)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", panel, "TOPLEFT", Margin(), -(ListTop() + (i - 1) * (RowH() + 2)))
end

-- The scroll bar: shown when the list is longer than the pane.
local function Scroll(total, room)
	local show = total > room
	panel.track:SetShown(show)
	panel.thumb:SetShown(show)
	if not show then return end
	local h = room * (RowH() + 2) - 2
	local x = Sheet.Width() - Margin() - 3
	panel.track:ClearAllPoints()
	panel.track:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -ListTop())
	panel.track:SetHeight(h)
	local th = math.max(16, h * room / total)
	local y = (h - th) * (Sheet.offset or 0) / math.max(1, total - room)
	panel.thumb:ClearAllPoints()
	panel.thumb:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -(ListTop() + y))
	panel.thumb:SetHeight(th)
end

local function Status(text)
	panel.status:ClearAllPoints()
	panel.status:SetPoint("TOP", panel, "TOP", 0, -(ListTop() + 30))
	panel.status:SetWidth(Sheet.Width() - 80)
	panel.status:SetText(text)
	panel.status:Show()
end

local function ShowUpgrades(r)
	local list = Visible(r)
	local room = Room()
	Sheet.offset = math.max(0, math.min(Sheet.offset or 0, math.max(0, #list - room)))
	local biggest = 0
	for _, x in ipairs(list) do
		local g = GainOf(x.e)
		if g > biggest then biggest = g end
	end
	for i = 1, room do
		local x = list[i + Sheet.offset]
		if not x then break end
		local e, o = x.e, x.o
		local row = Row(i)
		row.entry, row.shop = e, false
		PlaceRow(row, i)
		row.icon:SetTexture(Icon(e.id))
		row.icon:SetDesaturated(false)
		row.name:SetText(e.item.name or ("item " .. e.id))
		row.name:SetTextColor(QualityColor(e.item.quality))
		local gain = GainOf(e)
		-- the glow: as long as this gain against the biggest listed, never a sliver
		local frac = biggest > 0 and math.max(0.12, math.min(1, gain / biggest)) or 0.12
		row.glow:SetWidth(row.groove.w * frac)
		row.glow:SetVertexColor(0.42, 0.95, 0.30, 0.7)
		row.glow:Show()
		row.gain:SetText(Score.FormatGain(gain) or "new")
		if math.abs(gain) < 0.005 then row.gain:SetText("same") end
		row.gain:SetTextColor(BRIGHT[1], BRIGHT[2], BRIGHT[3])
		row.line:SetText(o.label)
		row.when:SetText((e.atLevel and ("at " .. e.atLevel .. "  \194\183  ") or "") .. Sheet.When(o))
		local listed = Sheet.Listed(e.id)
		row.mark:SetText(listed and "on your list" or "+ add to list")
		row.mark:SetTextColor(unpack(listed and EMBER or OFF))
		row:SetScript("OnClick", function()
			if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
				local _, link = C_Item.GetItemInfo(e.id)
				if link then ChatEdit_InsertLink(link) end
				return
			end
			-- a click puts it on the list, or takes it off again
			if Sheet.Listed(e.id) then
				Plan.SetState(Sheet.EntryId(e.id), "skipped")
			else
				Plan.Add(e, o)
			end
			Sheet.Refresh()
		end)
		row:Show()
		Sheet.shownRows = i
	end
	if #list == 0 then
		Status((Sheet.query or "") ~= "" and "Nothing matches the search." or "Nothing of this kind at your level. Try another tab, or widen what's showing.")
	end
	Scroll(#list, room)
	if #list > room then
		return ("%d-%d of %d  \194\183  scroll for more"):format(Sheet.offset + 1, math.min(#list, Sheet.offset + room), #list)
	end
end

function Sheet.EntryId(itemId)
	local sv = Gear().SV()
	local charId = sv and ns.GearChar.Id(sv)
	return charId and Plan.EntryId(charId, itemId)
end

-- On this character's shopping list (wanted, not yet got)?
function Sheet.Listed(itemId)
	local sv = Gear().SV()
	local id = Sheet.EntryId(itemId)
	local v = id and sv.shopping and ns.GearSync.Value(sv.shopping[id])
	return v and v.state == "want" or false
end

local function ShowShopping()
	Plan.AutoTick()
	local flat = {}
	for _, g in ipairs(Plan.Shopping()) do
		for _, it in ipairs(g.entries) do flat[#flat + 1] = { g = g, it = it } end
	end
	local room = Room()
	Sheet.offset = math.max(0, math.min(Sheet.offset or 0, math.max(0, #flat - room)))
	for i = 1, room do
		local x = flat[i + Sheet.offset]
		if not x then break end
		local v, g, it = x.it.value, x.g, x.it
		local got = v.state == "got"
		local row = Row(i)
		row.entry, row.shop = { id = v.itemId, why = g.title }, true
		PlaceRow(row, i)
		row.icon:SetTexture(Icon(v.itemId))
		row.icon:SetDesaturated(got)
		row.name:SetText(v.name or ("item " .. v.itemId))
		row.name:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
		row.glow:SetShown(not got)
		row.glow:SetWidth(row.groove.w * 0.5)
		row.glow:SetVertexColor(0.95, 0.55, 0.2, 0.9)
		row.gain:SetText(got and "got it" or (v.gain and Score.FormatGain(v.gain) or ""))
		row.gain:SetTextColor(unpack(got and TAN or BRIGHT))
		row.line:SetText(v.line or g.title)
		row.when:SetText(got and "ticked off" or "click when you have it")
		row.mark:SetText(got and "got it" or "")
		row.mark:SetTextColor(EMBER[1], EMBER[2], EMBER[3])
		row:SetScript("OnClick", function()
			if IsShiftKeyDown() then Plan.SetState(it.entryId, "skipped") else Plan.SetState(it.entryId, got and "want" or "got") end
			Sheet.Refresh()
		end)
		row:Show()
		Sheet.shownRows = i
	end
	if #flat == 0 then Status("Nothing on your list yet. Click an upgrade to add it.") end
	Scroll(#flat, room)
end

local function Fill()
	local G2 = Gear()
	local f = Filters()
	local shop = f.tab == "shop"
	local r0 = ns.GearSources.Load() and Plan.results
	-- the title tabs: the list's size on the shopping one
	local n = 0
	for _, g in ipairs(Plan.Shopping()) do
		for _, it in ipairs(g.entries) do if it.value.state ~= "got" then n = n + 1 end end
	end
	panel.shopTab:SetLabel(n > 0 and ("SHOPPING LIST (%d)"):format(n) or "SHOPPING LIST")
	panel.upTab:Paint()
	panel.shopTab:Paint()
	-- the kind buttons, each with how many it would list
	for _, b in ipairs(panel.kinds) do
		local fdef = FilterDef(b.key)
		local count = (r0 and r0.done) and #Visible(r0, b.key) or nil
		b.t:SetText(count and (fdef.short .. "  " .. count) or fdef.short)
		b.on = f.kind == b.key
		b:Paint()
		b:SetShown(not shop)
	end
	panel.sort.t:SetText(SORT_LABEL[f.sort] or "Best value")
	local o = G2.Opt()
	local wl = { now = "Usable now", ahead = ("Up to level %d"):format(select(2, Plan.Window(ns.GearChar.Level(), o))), range = ("Levels %d-%d"):format(Plan.Window(ns.GearChar.Level(), o)) }
	panel.window.t:SetText(wl[o.levelWindow or "now"] or "Usable now")
	panel.boe:Paint()
	panel.bop:Paint()
	panel.onePer:Paint()
	panel.slotChip.t:SetText(Sheet.view and (G.SLOT[Sheet.view].label .. " only  x") or "")
	panel.slotChip:SetShown(Sheet.view ~= nil and not shop)
	panel.onePer:SetShown(not Sheet.view and not shop)
	for _, w in ipairs({ panel.search, panel.sort, panel.window, panel.boe, panel.bop }) do w:SetShown(not shop) end
	panel.shopLine:SetShown(shop)
	panel.shopLine:SetText(n == 0 and "" or "Click one when you have it. Shift-click takes it off the list.")
	for _, row in ipairs(rows) do row:Hide() end
	Sheet.shownRows = 0
	panel.status:Hide()
	panel.spec:SetText(SpecLine())
	local data = ns.GearSources.Load()
	local r = data and Results()
	local note
	if shop then
		ShowShopping()
	elseif not data then
		Status("Where upgrades come from needs SanctuaryUI Gear Data, which comes with SanctuaryUI: turn it on in the AddOns list, or reinstall SanctuaryUI. Tooltips work without it.")
	elseif not (r and r.done) then
		Status(InCombatLockdown() and "Waits for the end of combat." or ("Working it out... %d%%"):format(math.floor((((Plan.building and Plan.building.progress) or 0)) * 100)))
		Sheet.Soon(0.5)
	else
		note = ShowUpgrades(r)
		local t = r.tonight and r.tonight[1]
		if t and t.covers > 1 and not Sheet.view and not note then note = t.sentence end
	end
	local lines = {}
	if Plan.building then lines[#lines + 1] = "Updating for your new gear..." end
	if note then lines[#lines + 1] = note end
	local alts = Sheet.AltNote()
	if alts and #lines < 2 then lines[#lines + 1] = alts end
	panel.foot:SetText(table.concat(lines, "\n"))
	Fit(Sheet.shownRows)
	if Plan.building then Sheet.Soon(0.5) end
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

-- One refresh later, however many ask for it: at most one is ever waiting. (Two asks per
-- refresh while the ranking ran used to double the waiting refreshes every half second until
-- the game ran out of memory and crashed, on a gear swap with the pane open.)
local soon
function Sheet.Soon(delay)
	if soon then return end
	soon = true
	C_Timer.After(delay or 0.5, function()
		soon = nil
		if SheetShown() then Sheet.Refresh() end
	end)
end

function Sheet.Refresh()
	local opt = Opt()
	local shown = SheetShown() and Gear().Enabled() and true or false
	-- the badges need the ranking whether the pane is open or not
	if shown and not InCombatLockdown() and ns.GearSources.Load() then Results() end
	UpdateBadges(shown)
	Sheet.UpdateButton(shown)
	if shown and opt.enabled and opt.open then
		if panel and panel.builtWidth ~= Sheet.Width() then
			-- the rows and art are cut for one width: a new width gets a new pane
			panel:Hide()
			for _, row in ipairs(rows) do row:Hide() end
			panel, rows = nil, {}
		end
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

-- Dress the button like the sheet's own side tabs: their plate and round icon mask, read from
-- the first one (reading Blizzard's textures doesn't taint; nothing of theirs is changed).
local function CopyLook(dst, src)
	if not (src and dst) then return false end
	if src.GetAtlas and src:GetAtlas() then
		dst:SetAtlas(src:GetAtlas())
		return true
	end
	local tex = src.GetTexture and src:GetTexture()
	if tex then
		dst:SetTexture(tex)
		if src.GetTexCoord then dst:SetTexCoord(src:GetTexCoord()) end
		return true
	end
	return false
end

local function MakeButton()
	local b = CreateFrame("Button", "SanctuaryUIGearSheetButton", UIParent)
	local src = _G.CharacterFrameModeTab1
	local w, h = 40, 40
	if src and src.GetSize then
		local sw, sh = src:GetSize()
		if sw and sw > 10 then w, h = sw, sh end
	end
	b:SetSize(w, h)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints()
	if not CopyLook(b.bg, src and src.Background) then
		-- no side tab to copy: a dark plate with a bronze rim behind it
		local rim = b:CreateTexture(nil, "BACKGROUND", nil, -1)
		rim:SetPoint("TOPLEFT", -2, 2)
		rim:SetPoint("BOTTOMRIGHT", 2, -2)
		rim:SetColorTexture(0.55, 0.42, 0.2, 1)
		b.bg:SetColorTexture(0.05, 0.045, 0.04, 1)
	end
	-- the icon: armour, cut like the tabs' icons when there's a mask to copy
	b.icon = b:CreateTexture(nil, "ARTWORK")
	local srcIcon = src and src.Icon
	if srcIcon and srcIcon.GetSize and srcIcon:GetSize() and srcIcon:GetNumPoints() > 0 then
		local iw, ih = srcIcon:GetSize()
		b.icon:SetSize(iw, ih)
		local point, _, rel, x, y = srcIcon:GetPoint(1)
		b.icon:SetPoint(point, b, rel, x, y)
	else
		b.icon:SetPoint("TOPLEFT", 5, -5)
		b.icon:SetPoint("BOTTOMRIGHT", -5, 5)
	end
	b.icon:SetTexture("Interface\\Icons\\INV_Chest_Chain_05")
	if src and src.Mask then
		local mask = b:CreateMaskTexture()
		mask:SetAllPoints(b.icon)
		if CopyLook(mask, src.Mask) then b.icon:AddMaskTexture(mask) end
	else
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	-- the green arrow, small, on the icon's corner
	b.arrow = b:CreateTexture(nil, "OVERLAY", nil, 1)
	b.arrow:SetSize(16, 16)
	b.arrow:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 3, -3)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-greenarrow") then
		b.arrow:SetAtlas("bags-greenarrow")
	else
		b.arrow:SetTexture("Interface\\Buttons\\UI-MicroStream-Green")
		b.arrow:SetTexCoord(0, 1, 1, 0)
	end
	-- how many slots have an upgrade
	b.count = CreateFrame("Frame", nil, b)
	b.count:SetSize(18, 18)
	b.count:SetPoint("CENTER", b, "TOPRIGHT", -4, -4)
	b.count:SetFrameLevel(b:GetFrameLevel() + 3)
	local disc = b.count:CreateTexture(nil, "ARTWORK")
	disc:SetAllPoints()
	disc:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	disc:SetVertexColor(0.16, 0.45, 0.12, 1)
	local ring = b.count:CreateTexture(nil, "BORDER")
	ring:SetPoint("TOPLEFT", -1, 1)
	ring:SetPoint("BOTTOMRIGHT", 1, -1)
	ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	ring:SetVertexColor(0, 0, 0, 0.9)
	b.count.t = Text(b.count, BodyFont(), 11, CREAM, "CENTER")
	b.count.t:SetFont(BodyFont(), 11, "OUTLINE")
	b.count.t:SetPoint("CENTER", 0, 0)
	-- something new: a slow warm glow until the pane is opened
	b.glow = b:CreateTexture(nil, "OVERLAY", nil, 2)
	b.glow:SetPoint("TOPLEFT", -8, 8)
	b.glow:SetPoint("BOTTOMRIGHT", 8, -8)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-glow-white") then
		b.glow:SetAtlas("bags-glow-white")
	else
		b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	end
	b.glow:SetBlendMode("ADD")
	b.glow:SetVertexColor(0.45, 1, 0.35, 0.9)
	b.pulse = b.glow:CreateAnimationGroup()
	b.pulse:SetLooping("BOUNCE")
	local fade = b.pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.15)
	fade:SetToAlpha(0.9)
	fade:SetDuration(1.1)
	-- open: the pane is showing
	b.open = b:CreateTexture(nil, "OVERLAY", nil, 3)
	b.open:SetPoint("LEFT", b, "LEFT", -3, 0)
	b.open:SetSize(3, h - 8)
	b.open:SetColorTexture(0.85, 0.56, 0.29, 1)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(b.icon)
	hl:SetColorTexture(1, 1, 1, 0.18)
	-- the first time: say what it is, pointing at it
	b.callout = CreateFrame("Frame", nil, b)
	b.callout:SetSize(190, 44)
	b.callout:SetPoint("LEFT", b, "RIGHT", 12, 0)
	local cbg = b.callout:CreateTexture(nil, "BACKGROUND")
	cbg:SetAllPoints()
	cbg:SetColorTexture(0.05, 0.04, 0.035, 0.95)
	Outline(b.callout, 0.85, 0.56, 0.29, 1)
	local tip = b.callout:CreateTexture(nil, "BORDER")
	tip:SetSize(10, 10)
	tip:SetPoint("RIGHT", b.callout, "LEFT", 5, 0)
	tip:SetColorTexture(0.85, 0.56, 0.29, 1)
	tip:SetRotation(math.pi / 4)
	b.callout.t = Text(b.callout, BodyFont(), 11, CREAM)
	b.callout.t:SetPoint("TOPLEFT", 10, -7)
	b.callout.t:SetWidth(172)
	b.callout.t:SetWordWrap(true)
	b.callout.t:SetText("|cffd9a066New:|r your gear upgrades. Click to see what to get next and where.")
	b.callout:EnableMouse(true)
	b.callout:SetScript("OnMouseUp", function() Opt().calloutSeen = true b.callout:Hide() end)
	b:SetScript("OnClick", function()
		Opt().calloutSeen = true
		Sheet.Toggle()
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Upgrades", GOLD[1], GOLD[2], GOLD[3])
		local n = Sheet.upgradeSlots or 0
		GameTooltip:AddLine(n > 0 and ("%d slot%s could be better. Click to see what to get, and where."):format(n, n == 1 and "" or "s")
			or "What to get next for this character, where it comes from, and your shopping list.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	return b
end

function Sheet.UpdateButton(shown)
	if not (shown and Gear().Enabled() and Opt().enabled) then
		if button then button:Hide() end
		return
	end
	if not button then button = MakeButton() end
	local opt = Opt()
	button:SetFrameStrata(ABOVE[CharacterFrame:GetFrameStrata()] or "HIGH")
	button:ClearAllPoints()
	local last
	for i = 8, 1, -1 do
		local tab = _G["CharacterFrameModeTab" .. i]
		if tab and tab:IsShown() then last = tab break end
	end
	if last then
		button:SetPoint("TOP", last, "BOTTOM", 0, -6)
	else
		button:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 4, -60)
	end
	local n = Sheet.upgradeSlots or 0
	button.count:SetShown(n > 0)
	button.count.t:SetText(n > 9 and "9+" or tostring(n))
	button.arrow:SetDesaturated(n == 0)
	button.open:SetShown(opt.open and true or false)
	-- new upgrades since the pane was last opened
	if opt.open and Sheet.upgradeKey then opt.seenKey = Sheet.upgradeKey end
	local fresh = n > 0 and Sheet.upgradeKey ~= opt.seenKey and not opt.open
	button.glow:SetShown(fresh)
	if fresh and not button.pulse:IsPlaying() then button.pulse:Play() elseif not fresh then button.pulse:Stop() end
	button.callout:SetShown(not opt.calloutSeen and not opt.open)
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
		if SheetShown() then Sheet.Soon(0.6) end
	end
end
