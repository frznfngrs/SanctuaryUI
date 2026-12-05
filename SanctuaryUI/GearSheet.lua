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
local TAB = { x = 1024, w = 64, h = 96, per = 16 }
local FILTERS = {
	{ key = "all", label = "All upgrades", kinds = { quest = true, dungeon = true, raid = true, vendor = true, craft = true, world = true, ah = true } },
	{ key = "quest", label = "Quest rewards", kinds = { quest = true } },
	{ key = "dungeon", label = "Dungeons and raids", kinds = { dungeon = true, raid = true } },
	{ key = "vendor", label = "Vendors and the auction house", kinds = { vendor = true, ah = true } },
	{ key = "craft", label = "Crafted", kinds = { craft = true } },
	{ key = "shop", label = "Your shopping list" },
}
local SORTS = { value = "Best value", biggest = "Biggest", easiest = "Easiest" }
local NEXT_SORT = { value = "biggest", biggest = "easiest", easiest = "value" }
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
	r:SetSize(Sheet.Width() - 2 * Margin() + 4, RowH())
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
	r.name:SetWidth(bw)
	r.name:SetWordWrap(false)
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

local function TabCoord(index, state)
	local i = (index - 1) * 3 + state
	local col, row = i % TAB.per, math.floor(i / TAB.per)
	local x, y = TAB.x + col * TAB.w, row * TAB.h
	-- mirrored: the tabs hang off the pane's right edge
	return (x + TAB.w) / ATLAS, x / ATLAS, y / ATLAS, (y + TAB.h) / ATLAS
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
	panel.title = Text(panel, TitleFont(), 15, GOLD, "LEFT")
	panel.title:SetPoint("LEFT", panel, "TOPLEFT", 14, -HEAD_H / 2)
	panel.title:SetText("UPGRADES")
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

	local top = HEAD_H + 10
	-- search, sort
	local search = CreateFrame("EditBox", nil, panel)
	local m = Margin()
	search:SetPoint("TOPLEFT", m, -top)
	search:SetSize(W - 2 * m - 112, 20)
	search:SetFont(BodyFont(), 12, "")
	search:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	search:SetAutoFocus(false)
	search:SetTextInsets(8, 8, 0, 0)
	local sbg = search:CreateTexture(nil, "BACKGROUND")
	sbg:SetAllPoints()
	sbg:SetColorTexture(0, 0, 0, 0.55)
	local sline = search:CreateTexture(nil, "BORDER")
	sline:SetPoint("BOTTOMLEFT")
	sline:SetPoint("BOTTOMRIGHT")
	sline:SetHeight(1)
	sline:SetColorTexture(0.55, 0.42, 0.2, 0.9)
	search.hint = Text(search, BodyFont(), 11, OFF)
	search.hint:SetPoint("LEFT", 8, 0)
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
	panel.sort:SetPoint("TOPRIGHT", -m, -top - 2)

	-- the quiet line: what's showing, bind, one per slot, back
	local line = top + 26
	panel.window = Word(panel, "", 11, function()
		if Filters().tab == "shop" or Sheet.view then return end
		local o = Gear().Opt()
		local nextMode = { now = "ahead", ahead = (o.levelMin ~= 1 or o.levelMax ~= 60) and "range" or "now", range = "now" }
		o.levelWindow = nextMode[o.levelWindow or "now"] or "now"
		Sheet.offset = 0
		Sheet.Refresh()
	end, "Which upgrades count: usable now, the next few levels, or your own range (Options > Gear upgrades > How you play).")
	panel.window:SetPoint("TOPLEFT", m, -line)
	panel.boe = Word(panel, "BoE", 11, function() local f = Filters() f.boe = not f.boe Sheet.offset = 0 Sheet.Refresh() end,
		"Bind on equip: you could also buy these from other players, or send them to an alt.")
	panel.bop = Word(panel, "BoP", 11, function() local f = Filters() f.bop = not f.bop Sheet.offset = 0 Sheet.Refresh() end,
		"Bind on pickup and quest items: you have to get these yourself.")
	panel.onePer = Word(panel, "one per slot", 11, function() local f = Filters() f.onePerSlot = not f.onePerSlot Sheet.offset = 0 Sheet.Refresh() end,
		"The best upgrade for each slot only. Off: every upgrade, ranked.")
	panel.onePer:SetPoint("TOPRIGHT", -m, -line)
	panel.bop:SetPoint("RIGHT", panel.onePer, "LEFT", -12, 0)
	panel.boe:SetPoint("RIGHT", panel.bop, "LEFT", -6, 0)
	panel.back = Word(panel, "back to all", 11, function() Sheet.view = nil Sheet.offset = 0 Sheet.Refresh() end)
	panel.back:SetPoint("TOPRIGHT", -m, -line)
	panel.listTop = line + 22

	-- red side tabs on the outer edge: what kind of upgrade, or the shopping list
	panel.tabs = {}
	for i, fdef in ipairs(FILTERS) do
		local t = CreateFrame("Button", nil, panel)
		t:SetSize(40, 60)
		t:SetPoint("TOPLEFT", panel, "TOPRIGHT", -12, -(HEAD_H + 6 + (i - 1) * 54))
		t.art = t:CreateTexture(nil, "ARTWORK")
		t.art:SetAllPoints()
		local art = Art()
		if art then t.art:SetTexture(art) else t.art:SetColorTexture(0.45, 0.08, 0.05, 1) end
		t.index, t.key = i, fdef.key
		t:SetScript("OnClick", function()
			local f = Filters()
			f.tab = fdef.key
			Sheet.view = nil
			Sheet.offset = 0
			Sheet.Refresh()
		end)
		t:SetScript("OnEnter", function(self)
			self.over = true
			Sheet.PaintTabs()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(fdef.label, GOLD[1], GOLD[2], GOLD[3])
			GameTooltip:Show()
		end)
		t:SetScript("OnLeave", function(self) self.over = nil Sheet.PaintTabs() GameTooltip_Hide() end)
		panel.tabs[i] = t
	end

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

function Sheet.PaintTabs()
	if not panel then return end
	local f = Filters()
	for _, t in ipairs(panel.tabs) do
		local state = (f.tab == t.key) and 2 or (t.over and 1 or 0)
		if Art() then t.art:SetTexCoord(TabCoord(t.index, state)) end
		t:SetFrameLevel(panel:GetFrameLevel() + (state == 2 and 4 or 2))
	end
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

local function Visible(r)
	local f = Filters()
	local kinds = FilterDef(f.tab).kinds or FILTERS[1].kinds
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

local function Room()
	return MAX_ROWS
end

-- The pane is as tall as its rows (room for the side tabs at least); the angel behind them is
-- cut to the same shape so it never stretches.
local function Fit(n)
	local h = panel.listTop + math.max(2, n or 0) * (RowH() + 2) + FOOT_H + 8
	h = math.max(h, HEAD_H + 6 + 6 * 54 + 6)
	panel:SetHeight(h)
	local w = Sheet.Width() - 2
	local artW = ANGEL.x1 - ANGEL.x0
	local artH = math.min(ANGEL.y1 - ANGEL.y0, artW * (h - HEAD_H - 1) / w)
	if Art() then Coords(panel.angel, ANGEL.x0, ANGEL.y0, ANGEL.x1, ANGEL.y0 + artH) end
end

local function PlaceRow(row, i)
	row:ClearAllPoints()
	row:SetPoint("TOPLEFT", panel, "TOPLEFT", Margin() - 2, -(panel.listTop + (i - 1) * (RowH() + 2)))
end

local function Status(text)
	panel.status:ClearAllPoints()
	panel.status:SetPoint("TOP", panel, "TOP", 0, -(panel.listTop + 30))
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
		row:SetScript("OnClick", function()
			if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
				local _, link = C_Item.GetItemInfo(e.id)
				if link then ChatEdit_InsertLink(link) end
				return
			end
			Plan.Add(e, o)
			Gear().Say("%s is on your shopping list.", e.item.name or "it")
			Sheet.Refresh()
		end)
		row:Show()
		Sheet.shownRows = i
	end
	if #list == 0 then
		Status((Sheet.query or "") ~= "" and "Nothing matches the search." or "Nothing of this kind at your level. Try another tab, or widen what's showing.")
	end
	if #list > room then
		return ("%d-%d of %d  \194\183  scroll for more"):format(Sheet.offset + 1, math.min(#list, Sheet.offset + room), #list)
	end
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
		row:SetScript("OnClick", function()
			if IsShiftKeyDown() then Plan.SetState(it.entryId, "skipped") else Plan.SetState(it.entryId, got and "want" or "got") end
			Sheet.Refresh()
		end)
		row:Show()
		Sheet.shownRows = i
	end
	if #flat == 0 then Status("Nothing on your list yet. Click an upgrade to add it.") end
end

local function Fill()
	local G2 = Gear()
	local f = Filters()
	panel.sort:SetLabel("Sort: " .. SORTS[f.sort])
	panel.window:SetLabel(Sheet.view and (G.SLOT[Sheet.view].label .. " upgrades") or ("Showing: " .. Plan.WindowLabel(ns.GearChar.Level(), G2.Opt())))
	panel.boe.t:SetTextColor(unpack(f.boe and AMBER or OFF))
	panel.bop.t:SetTextColor(unpack(f.bop and AMBER or OFF))
	panel.onePer.t:SetTextColor(unpack(f.onePerSlot and AMBER or OFF))
	local shop = f.tab == "shop"
	panel.back:SetShown(Sheet.view ~= nil and not shop)
	panel.onePer:SetShown(not Sheet.view and not shop)
	panel.boe:SetShown(not shop)
	panel.bop:SetShown(not shop)
	panel.window:SetShown(true)
	if shop then
		local n = 0
		for _, g in ipairs(Plan.Shopping()) do n = n + #g.entries end
		panel.window:SetLabel(n == 0 and "Your list is empty" or ("%d on your list  \194\183  click one when you have it"):format(n))
	end
	panel.search:SetShown(not shop)
	panel.sort:SetShown(not shop)
	panel.title:SetText(shop and "SHOPPING LIST" or "UPGRADES")
	Sheet.PaintTabs()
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
		Status("Where upgrades come from needs the SanctuaryUI Gear Data addon (WowUp: github.com/frznfngrs/SanctuaryUI-GearData). Tooltips work without it.")
	elseif not (r and r.done) then
		Status(InCombatLockdown() and "Waits for the end of combat." or ("Working it out... %d%%"):format(math.floor((((Plan.building and Plan.building.progress) or 0)) * 100)))
		C_Timer.After(0.5, function() if panel:IsShown() then Sheet.Refresh() end end)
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
