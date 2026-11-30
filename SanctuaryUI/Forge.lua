SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Forge = ns.Forge or {}
local F = ns.Forge
BINDING_NAME_SANCTUARYUIFORGE = "The Forge: skill alerts"

-- The Forge: where skill alerts are made (/forge). D3's window, in three columns:
--
--   left    your alerts (on/off gem, icon, what each does), Forge a new alert, the recipes for
--           your class (one click adds one), Import and Export
--   middle  the alert as a sentence of gold words: WHEN / OPENS / ONLY IF / SHOW / PLAY. A word
--           opens its drawer underneath: the moments, your spellbook, how long, the conditions,
--           the sounds, and the gallery of effects (on your screen, globes and statues, your
--           bars). A new alert walks through them in order.
--   right   a preview on a shrunk copy of your screen that plays on every change, the real thing
--           on your screen, and what this kind of alert can and can't do on this client
--
-- Alerts are AlertData.lua's records in the profile; Alerts.lua and AlertFX.lua play them. The
-- window is drawn in the mockup's pixels (mockups/forge-concept.html) on a half-scale canvas,
-- like the Run Report.

local W, H = 1460, 920
local HALF = 0.5
local BASE_SCALE = 1.6
local MOST_OF_SCREEN = 0.92
local HEAD_H = 156
-- The D3 header drawn at this share of its size: the window's top stays slim.
local HEAD_SCALE = 0.62
local HEAD_EFF = math.floor(HEAD_H * HEAD_SCALE)
local ATLAS = 1024

local LEFT_X, LEFT_W = 30, 330
local MID_X, MID_W = 384, 610
local RIGHT_X, RIGHT_W = 1018, 412
local TOP = HEAD_EFF + 24
local ROW_H, ROW_PITCH, ROWS = 60, 66, 6
local RECIPE_H, RECIPE_PITCH, RECIPES = 40, 44, 4
local STAGE_W, STAGE_H = 412, 540
local REAL_H = 768 -- the screen height the stage stands for, in UI units
local CHIP_H, LINE_PITCH = 36, 43
local KW_W = 118

local GOLD = { 0.85, 0.72, 0.42 }
local GOLD2 = { 0.94, 0.84, 0.6 }
local CREAM = { 0.94, 0.89, 0.78 }
local MUTED = { 0.64, 0.58, 0.49 }
local DIM = { 0.43, 0.39, 0.32 }
local BRONZE = { 0.48, 0.35, 0.18 }
local LINE = { 0.17, 0.14, 0.1 }
local RED = { 1, 0.38, 0.32 }

local D -- ns.AlertData
local frame, canvas
local ui = { open = "show", tab = "screen", listTop = 0, recipeTop = 0, spellFilter = "" }

local function Opt() return ns.DB().alerts end

local function Secret(v) return ns.Secret(v) end

---------------------------------------------------------------------------
-- Building blocks.

local function Text(parent, role, size, color, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(fs, role, size, "")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetJustifyV("MIDDLE")
	local c = color or CREAM
	fs:SetTextColor(c[1], c[2], c[3])
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	return fs
end

local function At(region, x, y, w, h)
	region:ClearAllPoints()
	region:SetPoint("TOPLEFT", canvas, "TOPLEFT", x, -y)
	if w then region:SetWidth(w) end
	if h then region:SetHeight(h) end
	return region
end

local function Fill(parent, r, g, b, a, layer, sub)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
	t:SetColorTexture(r, g, b, a or 1)
	return t
end

-- A 1-pixel frame of lines round a region, recoloured with SetColor.
local function Border(parent, color, layer)
	local b = {}
	for i = 1, 4 do b[i] = Fill(parent, 0, 0, 0, 1, layer or "BORDER") end
	b[1]:SetPoint("TOPLEFT") b[1]:SetPoint("TOPRIGHT") b[1]:SetHeight(1)
	b[2]:SetPoint("BOTTOMLEFT") b[2]:SetPoint("BOTTOMRIGHT") b[2]:SetHeight(1)
	b[3]:SetPoint("TOPLEFT") b[3]:SetPoint("BOTTOMLEFT") b[3]:SetWidth(1)
	b[4]:SetPoint("TOPRIGHT") b[4]:SetPoint("BOTTOMRIGHT") b[4]:SetWidth(1)
	function b.SetColor(_, r, g, bb, a)
		for i = 1, 4 do b[i]:SetColorTexture(r, g, bb, a or 1) end
	end
	b:SetColor((color or BRONZE)[1], (color or BRONZE)[2], (color or BRONZE)[3])
	return b
end

local function Panel(parent, dark)
	local p = CreateFrame("Frame", nil, parent)
	p.bg = Fill(p, 0, 0, 0, dark or 0.32)
	p.bg:SetAllPoints()
	p.border = Border(p, LINE)
	return p
end

local function Heading(parent, x, y, word, note)
	local h = At(Text(parent, "title", 17, GOLD), x, y)
	h:SetText(word)
	if note then
		local n = Text(parent, "body", 14, MUTED)
		n:SetPoint("LEFT", h, "RIGHT", 12, -1)
		n:SetText(note)
		h.note = n
	end
	return h
end

-- A gallery picture: Art/forge-gallery.png, 1024x2048, 256x192 each, 4 to a row.
local function Thumb(tex, index)
	if not (ns.Art.Require("forgeGallery") and ns.Art.Apply(tex, "forgeGallery")) then
		tex:SetColorTexture(0.05, 0.045, 0.04, 1)
		return
	end
	local x, y = (index % 4) * 256, math.floor(index / 4) * 192
	tex:SetTexCoord(x / 1024, (x + 256) / 1024, y / 2048, (y + 192) / 2048)
end

local function AtlasPiece(tex, x0, y0, x1, y1)
	if ns.Art.Require("forge") and ns.Art.Apply(tex, "forge") then
		tex:SetTexCoord(x0 / ATLAS, x1 / ATLAS, y0 / ATLAS, y1 / ATLAS)
		return true
	end
	return false
end

-- The stone socket with an icon in it.
local function SizeSocket(s, size)
	s:SetSize(size, size)
	local inset = ns.Art.SOCKET_INSET
	local fw, fh = size / (1 - inset.left - inset.right), size / (1 - inset.top - inset.bottom)
	s.socket:ClearAllPoints()
	s.socket:SetPoint("TOPLEFT", -fw * inset.left, fh * inset.top)
	s.socket:SetPoint("BOTTOMRIGHT", fw * inset.right, -fh * inset.bottom)
end

local function Socket(parent, size)
	local s = CreateFrame("Frame", nil, parent)
	s.socket = s:CreateTexture(nil, "BACKGROUND")
	if ns.Art.Apply(s.socket, "socket") then
		s.socket:SetTexCoord(unpack(ns.Art.SOCKET_TEXCOORD))
	else
		s.socket:SetColorTexture(0.05, 0.05, 0.05, 0.9)
	end
	SizeSocket(s, size)
	s.icon = s:CreateTexture(nil, "ARTWORK")
	s.icon:SetAllPoints()
	s.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	return s
end

local function Gem(parent, size)
	local g = parent:CreateTexture(nil, "ARTWORK")
	g:SetSize(size, size)
	if ns.Art.Apply(g, "mote") then
		g:SetBlendMode("ADD")
	else
		g:SetColorTexture(1, 0.8, 0.3, 1)
	end
	function g.Lit(_, on)
		if on then g:SetVertexColor(1, 0.78, 0.3) g:SetAlpha(1) else g:SetVertexColor(0.5, 0.5, 0.5) g:SetAlpha(0.35) end
	end
	return g
end

-- A D3 button: dark red, a bronze line, its word in the title face.
local function RedButton(parent, w, h, word, onClick, dark)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.top = Fill(b, dark and 0.16 or 0.36, dark and 0.13 or 0.08, dark and 0.1 or 0.06, 1)
	b.top:SetPoint("TOPLEFT") b.top:SetPoint("TOPRIGHT") b.top:SetHeight(h / 2)
	b.bottom = Fill(b, dark and 0.08 or 0.19, dark and 0.065 or 0.03, dark and 0.05 or 0.02, 1)
	b.bottom:SetPoint("BOTTOMLEFT") b.bottom:SetPoint("BOTTOMRIGHT") b.bottom:SetHeight(h / 2)
	b.border = Border(b, { 0.54, 0.41, 0.2 })
	b.text = Text(b, "title", 15, GOLD2, "CENTER")
	b.text:SetPoint("CENTER")
	b.text:SetText(word)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.7, 0.35, 0.12)
	hl:SetBlendMode("ADD")
	b:SetScript("OnClick", onClick)
	return b
end

-- A gold word in the sentence (and the drawers' smaller pills). state: "normal", "open",
-- "ghost" (dashed: a choice not made), "need" (waiting for you), "on" (a pill that's picked).
local function Chip(parent, size)
	local c = CreateFrame("Button", nil, parent)
	c.size = size or 19
	c.bg = Fill(c, 0.1, 0.08, 0.06, 1)
	c.bg:SetAllPoints()
	c.border = Border(c, BRONZE)
	c.glow = c:CreateTexture(nil, "BACKGROUND", nil, -1)
	c.glow:SetPoint("TOPLEFT", -6, 6)
	c.glow:SetPoint("BOTTOMRIGHT", 6, -6)
	if ns.Art.Apply(c.glow, "buttonGlow") then c.glow:SetBlendMode("ADD") else c.glow:SetColorTexture(1, 0.8, 0.4, 0.2) end
	c.glow:Hide()
	c.icon = c:CreateTexture(nil, "ARTWORK")
	c.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	c.text = Text(c, "body", c.size, GOLD2)
	local hl = c:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.75, 0.4, 0.1)
	hl:SetBlendMode("ADD")
	-- A small x that takes the choice away again (the word itself opens its drawer).
	c.clear = CreateFrame("Button", nil, c)
	c.clear.text = Text(c.clear, "body", c.size - 3, DIM, "CENTER")
	c.clear.text:SetPoint("CENTER", 0, 1)
	c.clear.text:SetText("x")
	c.clear:SetScript("OnEnter", function(self) self.text:SetTextColor(RED[1], RED[2], RED[3]) end)
	c.clear:SetScript("OnLeave", function(self) self.text:SetTextColor(DIM[1], DIM[2], DIM[3]) end)
	c.clear:Hide()
	return c
end

local function DressChip(c, label, icon, state, h, role, clear)
	h = h or CHIP_H
	c:SetHeight(h)
	-- Pooled: whatever face and tooltip it had last time go.
	ns.Fonts.Set(c.text, role or "body", c.size, "")
	c:SetScript("OnEnter", nil)
	c:SetScript("OnLeave", nil)
	local pad = math.floor(h * 0.3)
	c.text:SetText(label)
	c.text:ClearAllPoints()
	if icon then
		c.icon:SetTexture(icon)
		c.icon:SetSize(h - 12, h - 12)
		c.icon:ClearAllPoints()
		c.icon:SetPoint("LEFT", 6, 0)
		c.icon:Show()
		c.text:SetPoint("LEFT", c.icon, "RIGHT", 7, 0)
	else
		c.icon:Hide()
		c.text:SetPoint("LEFT", pad, 0)
	end
	local w = (c.text:GetStringWidth() or 40) + pad * 2 + (icon and (h - 12 + 7 + 6 - pad) or 0)
	if clear then
		c.clear:SetSize(h - 10, h - 10)
		c.clear:ClearAllPoints()
		c.clear:SetPoint("RIGHT", c, "RIGHT", -3, 0)
		c.clear:SetScript("OnClick", clear)
		c.clear:Show()
		w = w + h - 14
	else
		c.clear:Hide()
	end
	c:SetWidth(math.ceil(w))
	state = state or "normal"
	c.state = state
	local tc = (state == "ghost") and DIM or (state == "need" and { 0.95, 0.76, 0.48 }) or GOLD2
	if state == "pill" then tc = MUTED end
	c.text:SetTextColor(tc[1], tc[2], tc[3])
	if state == "open" or state == "on" then
		c.border:SetColor(0.94, 0.84, 0.6)
		c.bg:SetColorTexture(0.17, 0.12, 0.07, 1)
	elseif state == "ghost" then
		c.border:SetColor(0.3, 0.25, 0.18)
		c.bg:SetColorTexture(0.05, 0.04, 0.03, 0.6)
	elseif state == "pill" then
		c.border:SetColor(0.23, 0.19, 0.14)
		c.bg:SetColorTexture(0.05, 0.04, 0.03, 1)
	else
		c.border:SetColor(BRONZE[1], BRONZE[2], BRONZE[3])
		c.bg:SetColorTexture(0.1, 0.08, 0.06, 1)
	end
	c.glow:SetShown(state == "open" or state == "need")
	c.glow:SetVertexColor(1, 0.78, 0.4)
	c.glow:SetAlpha(state == "need" and 0.5 or 0.35)
end

-- Pools: frames made once and handed out again on each draw.
local function Pool(make)
	return { free = 1, items = {}, make = make }
end

local function Take(pool, parent)
	local item = pool.items[pool.free]
	if not item then
		item = pool.make(parent)
		pool.items[pool.free] = item
	end
	pool.free = pool.free + 1
	item:Show()
	return item
end

local function Reset(pool)
	for i = 1, #pool.items do pool.items[i]:Hide() end
	pool.free = 1
end

local function Tip(widget, title, text)
	widget:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 0.82, 0.5)
		if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	widget:SetScript("OnLeave", GameTooltip_Hide)
end

---------------------------------------------------------------------------
-- The alerts.

local function MyClass()
	local _, class = UnitClass("player")
	return class
end

local function Mine()
	return ns.Alerts.Mine()
end

local function Current()
	for _, a in ipairs(Mine()) do
		if a.id == ui.selected then return a end
	end
	local first = Mine()[1]
	ui.selected = first and first.id or nil
	return first
end

local Render -- below

-- Saved: the engine takes the change now, the window draws it, the preview replays.
local function Changed(noReplay)
	if ns.Alerts.ApplySettings then ns.Alerts.ApplySettings() end
	if not noReplay then ui.playFrom = GetTime() end
	Render()
end

local function SpellIcon(spell)
	if spell == nil or spell == "" then return nil end
	local fn = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
	local ok, icon = pcall(fn, tonumber(spell) or spell)
	return ok and icon and not Secret(icon) and icon or nil
end

local function IconOf(a)
	return (ns.Alerts.IconOf and ns.Alerts.IconOf(a)) or 134400
end

local function Add(a)
	local list = Opt().list
	a.id = D.NewID(list)
	list[#list + 1] = a
	ui.selected = a.id
	return a
end

local function Remove(id)
	local list = Opt().list
	for i, a in ipairs(list) do
		if a.id == id then
			table.remove(list, i)
			break
		end
	end
	ui.selected = nil
end

local function HasEffect(a, kind, extra)
	for i, e in ipairs(a.show.effects) do
		if e.kind == kind and (not extra or e[extra[1]] == extra[2]) then return i end
	end
	return nil
end

-- What the alert's colour and words reach, as names for the hint ("the socket's glow, Fury").
local TAKES_COLOR = { socket = "the socket's glow", shout = "the shout", bar = "the bar", edge = "the edge glow",
	vignette = "the screen pulse", sigil = "the sigil", cursor = "the cursor ring", shockwave = "the shockwave",
	pillar = "the pillar", orbit = "the embers" }
local TAKES_WORDS = { socket = "the socket", shout = "the shout", bar = "the bar" }

local function Reach(a, map)
	local parts = {}
	for _, e in ipairs(a.show.effects) do
		local word = map[e.kind]
		if map == TAKES_COLOR and e.kind == "globe" then
			local l = D.LOOK_BY_KEY[e.look]
			word = l and l.name
		end
		if word then parts[#parts + 1] = word end
	end
	if #parts == 0 then return nil end
	if #parts == 1 then return parts[1] end
	return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

local function Timed(a)
	return a.trigger.kind == "reaction" or a.trigger.kind == "cast"
end

-- The drawer to go to after this one, while a new alert is being walked through.
local function NextStep(a, from)
	if from == "when" and a.trigger.kind == "cleanse" then return "show" end
	if from == "when" then return (a.spell == "" or a.spell == nil) and "spell" or (Timed(a) and "secs" or "show") end
	if from == "spell" then return Timed(a) and "secs" or "show" end
	if from == "secs" then return "show" end
	return ui.open
end

---------------------------------------------------------------------------
-- The left column: your alerts and the recipes.

local rows, recipeRows = {}, {}

local function MakeRow(parent, h, small)
	local r = CreateFrame("Button", nil, parent)
	r:SetSize(LEFT_W, h)
	r.bg = Fill(r, 0.03, 0.025, 0.02, 0.75)
	r.bg:SetAllPoints()
	r.border = Border(r, { 0.17, 0.14, 0.1 })
	r.socket = Socket(r, small and 28 or 40)
	r.socket:SetPoint("LEFT", small and 10 or 30, 0)
	if not small then
		r.gem = CreateFrame("Button", nil, r)
		r.gem:SetSize(22, 22)
		r.gem:SetPoint("LEFT", 4, 0)
		r.gem.tex = Gem(r.gem, 22)
		r.gem.tex:SetAllPoints()
		Tip(r.gem, "On or off")
	end
	r.name = Text(r, "body", small and 16 or 18, CREAM)
	r.name:SetPoint("TOPLEFT", r.socket, "TOPRIGHT", 12, small and 2 or 1)
	r.name:SetPoint("RIGHT", -24, 0)
	r.name:SetWidth(LEFT_W - (small and 74 or 104))
	r.name:SetHeight(small and 18 or 21)
	r.desc = Text(r, "body", small and 12 or 13, MUTED)
	r.desc:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
	r.desc:SetPoint("RIGHT", -10, 0)
	r.desc:SetWidth(LEFT_W - (small and 60 or 90))
	r.desc:SetHeight(small and 15 or 32)
	r.desc:SetJustifyV("TOP")
	if small then
		r.plus = Text(r, "title", 22, GOLD, "CENTER")
		r.plus:SetPoint("RIGHT", -8, 0)
		r.plus:SetText("+")
	end
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.75, 0.4, 0.06)
	hl:SetBlendMode("ADD")
	r.pointer = r:CreateTexture(nil, "OVERLAY")
	r.pointer:SetSize(10, 14)
	r.pointer:SetPoint("RIGHT", r, "LEFT", -2, 0)
	r.pointer:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
	r.pointer:Hide()
	return r
end

local function BuildLeft()
	frame.forgeNew = RedButton(canvas, LEFT_W, 46, "FORGE A NEW ALERT", function() F.New() end)
	At(frame.forgeNew, LEFT_X, TOP)
	frame.listHead = Heading(canvas, LEFT_X, TOP + 68, "YOUR ALERTS", "")
	for i = 1, ROWS do
		local r = MakeRow(canvas, ROW_H)
		At(r, LEFT_X, TOP + 100 + (i - 1) * ROW_PITCH)
		r:SetScript("OnClick", function(self)
			if self.alert then
				ui.selected = self.alert.id
				ui.open = "show"
				ui.playFrom = GetTime()
				Render()
			end
		end)
		r.gem:SetScript("OnClick", function()
			local a = r.alert
			if a then
				a.on = not a.on
				Changed(true)
			end
		end)
		r:EnableMouseWheel(true)
		r:SetScript("OnMouseWheel", function(_, delta) F.ScrollList(-delta) end)
		rows[i] = r
	end
	frame.listMore = Text(canvas, "body", 13, DIM, "CENTER")
	At(frame.listMore, LEFT_X, TOP + 100 + ROWS * ROW_PITCH - 4, LEFT_W, 16)
	frame.empty = Text(canvas, "body", 15, MUTED)
	At(frame.empty, LEFT_X + 6, TOP + 110, LEFT_W - 12, 60)
	frame.empty:SetText("No alerts for your class yet. Forge one, or add a recipe below.")

	local recipeY = TOP + 100 + ROWS * ROW_PITCH + 22
	frame.recipeHead = Heading(canvas, LEFT_X, recipeY, "RECIPES", "ready-made, one click")
	for i = 1, RECIPES do
		local r = MakeRow(canvas, RECIPE_H, true)
		At(r, LEFT_X, recipeY + 32 + (i - 1) * RECIPE_PITCH)
		r:SetScript("OnClick", function(self)
			if not self.recipe then return end
			local a = D.New(self.recipe.key, MyClass(), Opt().list)
			if a then
				Add(a)
				ui.open = "show"
				Changed()
			end
		end)
		r:EnableMouseWheel(true)
		r:SetScript("OnMouseWheel", function(_, delta) F.ScrollRecipes(-delta) end)
		recipeRows[i] = r
	end
	frame.import = RedButton(canvas, (LEFT_W - 10) / 2, 38, "IMPORT", function() F.ShowShare("import") end, true)
	At(frame.import, LEFT_X, H - 58)
	frame.export = RedButton(canvas, (LEFT_W - 10) / 2, 38, "EXPORT", function() F.ShowShare("export") end, true)
	At(frame.export, LEFT_X + (LEFT_W + 10) / 2, H - 58)
end

local function Recipes()
	local list = {}
	for _, t in ipairs(D.TEMPLATES) do
		if t.class == nil or t.class == MyClass() then list[#list + 1] = t end
	end
	return list
end

function F.ScrollList(step)
	ui.listTop = math.max(0, math.min(#Mine() - ROWS, ui.listTop + step))
	Render()
end

function F.ScrollRecipes(step)
	ui.recipeTop = math.max(0, math.min(#Recipes() - RECIPES, ui.recipeTop + step))
	Render()
end

local function RenderLeft()
	local list = Mine()
	local class = MyClass()
	frame.listHead.note:SetText(LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class or "")
	ui.listTop = math.max(0, math.min(ui.listTop, #list - ROWS))
	for i, r in ipairs(rows) do
		local a = list[ui.listTop + i]
		r.alert = a
		r:SetShown(a ~= nil)
		if a then
			local sel = a.id == ui.selected
			r.socket.icon:SetTexture(IconOf(a))
			r.name:SetText(a.name ~= "" and a.name or "(no name)")
			r.desc:SetText(D.Sentence(a))
			r.gem.tex:Lit(a.on)
			r.border:SetColor(sel and 0.61 or 0.17, sel and 0.48 or 0.14, sel and 0.24 or 0.1)
			r.bg:SetColorTexture(sel and 0.14 or 0.03, sel and 0.1 or 0.025, sel and 0.05 or 0.02, 0.8)
			r.pointer:SetShown(sel)
			r.name:SetTextColor(a.on and CREAM[1] or MUTED[1], a.on and CREAM[2] or MUTED[2], a.on and CREAM[3] or MUTED[3])
		end
	end
	local hidden = #list - ROWS
	frame.listMore:SetText(hidden > 0 and ("scroll for %d more"):format(hidden) or "")
	frame.empty:SetShown(#list == 0)

	local recipes = Recipes()
	ui.recipeTop = math.max(0, math.min(ui.recipeTop, #recipes - RECIPES))
	frame.recipeHead:SetShown(#recipes > 0)
	frame.recipeHead.note:SetShown(#recipes > 0)
	for i, r in ipairs(recipeRows) do
		local t = recipes[ui.recipeTop + i]
		r.recipe = t
		r:SetShown(t ~= nil)
		if t then
			r.socket.icon:SetTexture(SpellIcon(t.id) or SpellIcon(t.name) or 134400)
			r.name:SetText(D.TemplateName(t))
			r.desc:SetText(t.note or "")
		end
	end
end

---------------------------------------------------------------------------
-- The middle: the alert's name, its sentence, and the drawer.

local chips = nil -- Pool, made in BuildMiddle
local drawer = {}

local function BuildMiddle()
	frame.title = Text(canvas, "title", 34, GOLD2)
	At(frame.title, MID_X, TOP - 2, MID_W - 220, 44)
	frame.rename = CreateFrame("Button", nil, canvas)
	frame.rename:SetAllPoints(frame.title)
	Tip(frame.rename, "Rename", "Click to give this alert a name of its own.")
	frame.nameBox = CreateFrame("EditBox", nil, canvas)
	At(frame.nameBox, MID_X, TOP + 2, MID_W - 220, 36)
	frame.nameBox:SetAutoFocus(false)
	frame.nameBox:SetMaxLetters(48)
	ns.Fonts.Set(frame.nameBox, "body", 24, "")
	frame.nameBox:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	local nb = Fill(frame.nameBox, 0.02, 0.02, 0.015, 1)
	nb:SetAllPoints()
	Border(frame.nameBox, BRONZE)
	frame.nameBox:SetTextInsets(8, 8, 0, 0)
	frame.nameBox:Hide()
	frame.rename:SetScript("OnClick", function()
		local a = Current()
		if not a then return end
		frame.nameBox:SetText(a.name or "")
		frame.nameBox:Show()
		frame.nameBox:SetFocus()
		frame.nameBox:HighlightText()
	end)
	local function Done(self, save)
		local a = Current()
		if save and a then
			local text = self:GetText():gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", "")
			if text ~= "" then a.name = text end
		end
		self:ClearFocus()
		self:Hide()
		Changed(true)
	end
	frame.nameBox:SetScript("OnEnterPressed", function(self) Done(self, true) end)
	frame.nameBox:SetScript("OnEscapePressed", function(self) Done(self, false) end)
	frame.nameBox:SetScript("OnEditFocusLost", function(self) if self:IsShown() then Done(self, true) end end)

	frame.onOff = RedButton(canvas, 64, 32, "ON", function()
		local a = Current()
		if a then
			a.on = not a.on
			Changed(true)
		end
	end, true)
	At(frame.onOff, MID_X + MID_W - 210, TOP + 6)
	frame.copy = RedButton(canvas, 66, 32, "COPY", function()
		local a = Current()
		if not a then return end
		local c = D.Copy(a)
		c.name = (a.name ~= "" and a.name or "Alert") .. " (copy)"
		Add(c)
		Changed()
	end, true)
	At(frame.copy, MID_X + MID_W - 140, TOP + 6)
	Tip(frame.copy, "Copy", "A second alert just like this one, to change.")
	frame.delete = RedButton(canvas, 66, 32, "DELETE", function()
		local a = Current()
		if a then StaticPopup_Show("SANCTUARYUI_FORGE_DELETE", a.name ~= "" and a.name or "this alert") end
	end, true)
	At(frame.delete, MID_X + MID_W - 66, TOP + 6)

	frame.sentence = Panel(canvas, 0.3)
	At(frame.sentence, MID_X, TOP + 52, MID_W, 250)
	chips = Pool(function(parent) return Chip(parent) end)
	frame.keywords = {}
	for i = 1, 8 do
		local kw = Text(frame.sentence, "title", 15, GOLD)
		kw:SetSize(KW_W, CHIP_H)
		frame.keywords[i] = kw
	end
	frame.words = Pool(function(parent) return Text(parent, "body", 19, MUTED) end)
	frame.hint = Text(canvas, "body", 13, MUTED)

	frame.drawer = Panel(canvas, 0.55)
	frame.drawer.border:SetColor(0.42, 0.33, 0.16)
	frame.drawerTitle = Text(frame.drawer, "title", 15, GOLD)
	frame.drawerTitle:SetPoint("TOPLEFT", 16, -14)
	frame.drawerTitle:SetHeight(18)
	drawer.pills = Pool(function(parent) return Chip(parent, 15) end)
	drawer.labels = Pool(function(parent) return Text(parent, "title", 13, MUTED) end)
	drawer.notes = Pool(function(parent) return Text(parent, "body", 14, MUTED) end)
	drawer.cards = Pool(function(parent)
		local c = CreateFrame("Button", nil, parent)
		c.bg = Fill(c, 0.03, 0.025, 0.02, 1)
		c.bg:SetAllPoints()
		c.border = Border(c, { 0.23, 0.18, 0.13 })
		c.pic = c:CreateTexture(nil, "ARTWORK")
		c.pic:SetPoint("TOPLEFT", 1, -1)
		c.pic:SetPoint("TOPRIGHT", -1, -1)
		c.name = Text(c, "body", 15, CREAM)
		c.desc = Text(c, "body", 12, MUTED)
		c.check = Gem(c, 24)
		c.check:SetPoint("TOPRIGHT", -2, -2)
		c.shade = Fill(c, 0, 0, 0, 0.6, "OVERLAY")
		c.shade:SetAllPoints()
		c.tag = Text(c, "title", 11, { 0.79, 0.69, 0.54 }, "CENTER")
		c.tag:SetPoint("TOPLEFT", 6, -6)
		local hl = c:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.75, 0.4, 0.08)
		hl:SetBlendMode("ADD")
		return c
	end)
	drawer.triggers = Pool(function(parent)
		local t = CreateFrame("Button", nil, parent)
		t.bg = Fill(t, 0.03, 0.025, 0.02, 1)
		t.bg:SetAllPoints()
		t.border = Border(t, { 0.23, 0.18, 0.13 })
		t.socket = Socket(t, 40)
		t.socket:SetPoint("TOPLEFT", 12, -12)
		t.name = Text(t, "body", 18, CREAM)
		t.name:SetPoint("TOPLEFT", t.socket, "TOPRIGHT", 12, 2)
		t.name:SetPoint("RIGHT", -10, 0)
		t.name:SetHeight(22)
		t.desc = Text(t, "body", 13, MUTED)
		t.desc:SetPoint("TOPLEFT", t.name, "BOTTOMLEFT", 0, -2)
		t.desc:SetPoint("RIGHT", -10, 0)
		t.desc:SetHeight(36)
		t.desc:SetJustifyV("TOP")
		t.tag = Text(t, "title", 11, { 0.79, 0.69, 0.54 }, "RIGHT")
		t.tag:SetPoint("TOPRIGHT", -8, -8)
		local hl = t:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.75, 0.4, 0.07)
		hl:SetBlendMode("ADD")
		return t
	end)
	drawer.spells = Pool(function(parent)
		local s = CreateFrame("Button", nil, parent)
		s:SetSize(140, 40)
		s.bg = Fill(s, 0.03, 0.025, 0.02, 1)
		s.bg:SetAllPoints()
		s.border = Border(s, { 0.17, 0.14, 0.1 })
		s.socket = Socket(s, 28)
		s.socket:SetPoint("LEFT", 6, 0)
		s.name = Text(s, "body", 14, CREAM)
		s.name:SetPoint("LEFT", s.socket, "RIGHT", 8, 0)
		s.name:SetPoint("RIGHT", -4, 0)
		s.name:SetHeight(36)
		local hl = s:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints()
		hl:SetColorTexture(1, 0.75, 0.4, 0.08)
		hl:SetBlendMode("ADD")
		return s
	end)
	drawer.search = CreateFrame("EditBox", nil, frame.drawer)
	drawer.search:SetAutoFocus(false)
	drawer.search:SetHeight(34)
	ns.Fonts.Set(drawer.search, "body", 17, "")
	drawer.search:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	drawer.search:SetTextInsets(10, 10, 0, 0)
	local sb = Fill(drawer.search, 0.02, 0.02, 0.015, 1)
	sb:SetAllPoints()
	Border(drawer.search, { 0.29, 0.24, 0.16 })
	drawer.search.hint = Text(drawer.search, "body", 16, DIM)
	drawer.search.hint:SetPoint("LEFT", 10, 0)
	drawer.search:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown(self:GetText() == "")
		if not user then return end
		ui.spellFilter = self:GetText()
		ui.scroll = 0
		F.RenderDrawer()
	end)
	drawer.search:SetScript("OnEnterPressed", function(self)
		local a = Current()
		local text = self:GetText():gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", "")
		if a and text ~= "" then
			a.spell, a.spellID = text, tonumber(text)
			if a.name == "New alert" or a.name == "" then a.name = D.SpellLabel(a) or text end
			ui.open = NextStep(a, "spell")
			self:ClearFocus()
			Changed()
		end
	end)
	drawer.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	drawer.search:Hide()
	drawer.words = CreateFrame("EditBox", nil, frame.drawer)
	drawer.words:SetAutoFocus(false)
	drawer.words:SetHeight(30)
	drawer.words:SetMaxLetters(48)
	ns.Fonts.Set(drawer.words, "body", 15, "")
	drawer.words:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	drawer.words:SetTextInsets(8, 8, 0, 0)
	local wb = Fill(drawer.words, 0.02, 0.02, 0.015, 1)
	wb:SetAllPoints()
	Border(drawer.words, { 0.29, 0.24, 0.16 })
	local function SaveWords(self)
		local a = Current()
		local text = self:GetText():gsub("|", "/")
		if a and a.show.text ~= text then
			a.show.text = text
			Changed()
		end
	end
	drawer.words:SetScript("OnEnterPressed", function(self) SaveWords(self) self:ClearFocus() end)
	drawer.words:SetScript("OnEditFocusLost", SaveWords)
	drawer.words:SetScript("OnTextChanged", function(self, user)
		if not user then return end
		self.typed = (self.typed or 0) + 1
		local mine = self.typed
		C_Timer.After(0.5, function() if self.typed == mine and self:HasFocus() then SaveWords(self) end end)
	end)
	drawer.words:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	drawer.words:Hide()
	-- The item a count condition counts (a name or an ID), saved as it's typed.
	drawer.item = CreateFrame("EditBox", nil, frame.drawer)
	drawer.item:SetAutoFocus(false)
	drawer.item:SetHeight(30)
	drawer.item:SetMaxLetters(60)
	ns.Fonts.Set(drawer.item, "body", 15, "")
	drawer.item:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	drawer.item:SetTextInsets(8, 8, 0, 0)
	local ib = Fill(drawer.item, 0.02, 0.02, 0.015, 1)
	ib:SetAllPoints()
	Border(drawer.item, { 0.29, 0.24, 0.16 })
	drawer.item.hint = Text(drawer.item, "body", 14, DIM)
	drawer.item.hint:SetPoint("LEFT", 8, 0)
	drawer.item.hint:SetText("Item name or ID (Heavy Shot, 6265...)")
	local function SaveItem(self)
		local a = Current()
		local text = self:GetText():gsub("|", "/")
		if a and a.only.countItem ~= text then
			a.only.countItem = text
			Changed(true)
		end
	end
	drawer.item:SetScript("OnEnterPressed", function(self) SaveItem(self) self:ClearFocus() F.RenderDrawer() end)
	drawer.item:SetScript("OnEditFocusLost", SaveItem)
	drawer.item:SetScript("OnTextChanged", function(self, user)
		self.hint:SetShown(self:GetText() == "")
		if not user then return end
		self.typed = (self.typed or 0) + 1
		local mine = self.typed
		C_Timer.After(0.5, function() if self.typed == mine and self:HasFocus() then SaveItem(self) end end)
	end)
	drawer.item:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	drawer.item:Hide()
	frame.drawer:EnableMouseWheel(true)
	frame.drawer:SetScript("OnMouseWheel", function(_, delta)
		ui.scroll = math.max(0, (ui.scroll or 0) - delta)
		F.RenderDrawer()
	end)
end

-- Lays out the sentence: a keyword, then its words and chips, wrapping inside the box.
local function SentenceLine(i, y, kw, parts)
	local box = frame.sentence
	local label = frame.keywords[i]
	label:ClearAllPoints()
	label:SetPoint("TOPLEFT", box, "TOPLEFT", 16, -y)
	label:SetText(kw)
	label:Show()
	local x, maxX = 16 + KW_W, MID_W - 14
	for _, p in ipairs(parts) do
		local w
		local item
		if p.word then
			item = Take(frame.words, box)
			ns.Fonts.Set(item, "body", p.small and 15 or 19, "")
			item:SetText(p.word)
			item:SetTextColor(MUTED[1], MUTED[2], MUTED[3])
			w = (item:GetStringWidth() or 30) + 2
			if p.small then
				item:SetWidth(maxX - x)
				w = maxX - x
			end
		else
			item = Take(chips, box)
			DressChip(item, p.label, p.icon, p.state, nil, nil, p.clear)
			item:SetScript("OnClick", p.click)
			w = item:GetWidth()
		end
		if x + w > maxX and x > 16 + KW_W then
			x, y = 16 + KW_W, y + LINE_PITCH
		end
		item:ClearAllPoints()
		item:SetPoint("TOPLEFT", box, "TOPLEFT", x, -y)
		if p.word then item:SetHeight(CHIP_H) end
		x = x + w + 8
	end
	return y + LINE_PITCH
end

local function OpenDrawer(key)
	return function()
		ui.open = key
		ui.scroll = 0
		Render()
	end
end

local CONDITION_WORDS = {
	combat = function(v) return v ~= "any" and D.COMBAT_NAMES[v] end,
	target = function(v) return v ~= "any" and D.TARGET_NAMES[v] end,
	group = function(v) return v ~= "any" and D.GROUP_NAMES[v] end,
	place = function(v) return v ~= "any" and D.PLACE_NAMES[v] end,
}

local function RenderSentence(a)
	Reset(chips)
	Reset(frame.words)
	for _, kw in ipairs(frame.keywords) do kw:Hide() end
	local t = a.trigger
	local open = ui.open
	local function S(key) return open == key and "open" or "normal" end
	local y, line = 14, 0
	local function Line(kw, parts)
		line = line + 1
		y = SentenceLine(line, y, kw, parts)
	end

	-- WHEN
	local when = {}
	if t.kind == "" then
		when[1] = { label = "pick a moment", state = "need", click = OpenDrawer("when") }
	else
		when[1] = { label = D.WhenWords(a) or "pick what", state = S("when"), click = OpenDrawer("when") }
		if t.kind == "reaction" and (t.outcomes["target:DODGE"] or t.outcomes["target:PARRY"] or t.outcomes["target:BLOCK"]) then
			when[2] = { label = t.yours and "your own attacks only" or "anyone's attacks", state = t.yours and "normal" or "ghost",
				click = function() t.yours = not t.yours Changed() end }
		end
	end
	Line("WHEN", when)

	-- The spell, and how long
	if t.kind == "cleanse" then
		Line("DEBUFF", { { label = D.CleanseWords(a), icon = IconOf(a), state = S("when"), click = OpenDrawer("when") } })
	elseif t.kind ~= "" then
		local spell = D.SpellLabel(a)
		local pick = ({ missing = "pick a buff", targetcast = "the skill that answers it", range = "pick a skill" })[t.kind] or "pick a spell"
		local parts = { { label = spell or pick, icon = spell and IconOf(a) or nil,
			state = spell and S("spell") or (t.kind == "targetcast" and "ghost" or "need"), click = OpenDrawer("spell") } }
		if Timed(a) then
			parts[#parts + 1] = { word = "for" }
			parts[#parts + 1] = { label = D.Seconds(t.seconds):gsub(" s$", " seconds"), state = S("secs"), click = OpenDrawer("secs") }
		end
		if t.kind == "cast" then
			parts[#parts + 1] = { label = t.targetBound and "until a new target" or "on any target", state = t.targetBound and "normal" or "ghost",
				click = function() t.targetBound = not t.targetBound Changed() end }
		elseif t.kind == "usable" then
			parts[#parts + 1] = { label = t.power and "even short of power" or "with the power for it", state = t.power and "normal" or "ghost",
				click = function() t.power = not t.power Changed() end }
		elseif t.kind == "missing" then
			parts[#parts + 1] = { word = "is missing" }
		elseif t.kind == "targetcast" then
			parts[#parts + 1] = { label = t.interrupt and "casts I can interrupt" or "any cast", state = t.interrupt and "normal" or "ghost",
				click = function() t.interrupt = not t.interrupt Changed() end }
		elseif t.kind == "range" then
			parts[#parts + 1] = { label = t.range == "out" and "out of range" or "in range", state = "normal",
				click = function() t.range = t.range == "out" and "in" or "out" Changed() end }
		end
		local kw = ({ reaction = "OPENS", usable = "SKILL", cast = "CASTING", buff = "BUFF", missing = "BUFF",
			targetcast = "ANSWER", range = "RANGE" })[t.kind]
		Line(kw, parts)
	end

	-- ONLY IF
	local only = {}
	if D.GameDrawn(t.kind) then
		only[1] = { word = "the game shows these itself, so no conditions", small = true }
	else
		for _, key in ipairs({ "combat", "target", "group", "place" }) do
			local words = CONDITION_WORDS[key](a.only[key])
			if words then
				only[#only + 1] = { label = words:lower(), state = S("only"), click = OpenDrawer("only"),
					clear = function() a.only[key] = "any" Changed() end }
			end
		end
		if a.only.stance and a.only.stance > 0 then
			only[#only + 1] = { label = "in " .. (D.SpellName(a.only.stance) or "a stance"), state = S("only"), click = OpenDrawer("only"),
				clear = function() a.only.stance = 0 Changed() end }
		end
		local pct = D.PctWords(a.only)
		if pct then
			only[#only + 1] = { label = pct, state = S("only"), click = OpenDrawer("only"),
				clear = function() a.only.pctKind = "off" Changed() end }
		end
		local count = D.CountWords(a.only)
		if count then
			only[#only + 1] = { label = count, state = S("only"), click = OpenDrawer("only"),
				clear = function() a.only.countKind = "off" Changed() end }
		end
		if #only == 0 then only[1] = { label = "any time", state = open == "only" and "open" or "ghost", click = OpenDrawer("only") } end
	end
	Line("ONLY IF", only)

	-- SHOW
	local show = {}
	for i, e in ipairs(a.show.effects) do
		show[#show + 1] = { label = D.EffectName(e), state = S("show"), click = function()
			ui.open = "show"
			ui.tab = D.EFFECTS[e.kind] and D.EFFECTS[e.kind].tab or "screen"
			ui.effect = i
			Render()
		end, clear = function()
			table.remove(a.show.effects, i)
			ui.effect = nil
			Changed()
		end }
	end
	show[#show + 1] = { label = "+ add an effect", state = "ghost", click = OpenDrawer("show") }
	Line("SHOW", show)

	-- LOOK: the socket's size, its time, its stacks and its name.
	if HasEffect(a, "socket") then
		local size, time, spot, _, _, _, nameScale = D.SocketLook(a, Opt().size)
		local look = {
			{ label = (a.show.size or 0) > 0 and (size .. " px") or "usual size", state = S("look"), click = OpenDrawer("look") },
			{ label = time == "none" and "no time" or D.TIME_NAMES[time]:lower(), state = S("look"), click = OpenDrawer("look") },
		}
		if D.GameDrawn(t.kind) then
			look[#look + 1] = { label = "stacks " .. D.COUNT_NAMES[spot]:lower(), state = S("look"), click = OpenDrawer("look") }
		end
		local nameWord = nameScale <= 0 and "no name" or nameScale < 1 and "small name" or nameScale > 1.6 and "huge name"
			or nameScale > 1 and "large name" or "name"
		look[#look + 1] = { label = nameWord, state = S("look"), click = OpenDrawer("look") }
		Line("LOOK", look)
	end

	-- PLAY
	if D.GameDrawn(t.kind) then
		Line("PLAY", { { word = "the game shows these itself, so no sound", small = true } })
	else
		Line("PLAY", { { label = D.SOUND_NAMES[a.show.sound] or "None", state = a.show.sound == "none" and (open == "sound" and "open" or "ghost") or S("sound"), click = OpenDrawer("sound"),
			clear = a.show.sound ~= "none" and function() a.show.sound = "none" Changed() end or nil } })
	end

	frame.sentence:SetHeight(y + 4)
	local hints = {
		when = "What should it watch for? Pick one, and the rest of the sentence follows.",
		spell = (t.kind == "buff" or t.kind == "missing") and "Type the buff's name (or several, commas between) and press Enter."
			or t.kind == "targetcast" and "The skill you answer a cast with (its icon shows, and it can light on your bars). Optional."
			or t.kind == "range" and "The skill whose range counts: Charge for charge range, a melee skill for melee range."
			or "Which skill? Type to search your spellbook, or click one.",
		secs = "How long it stays up after the moment.",
		only = "Narrow it down, or leave it at any time.",
		show = "Stack as many effects as you like; each plays at once.",
		sound = "One sound as it appears. Click to hear it.",
		look = "The big socket's size, how its time shows, where its stacks sit and its name.",
	}
	frame.hint:ClearAllPoints()
	frame.hint:SetPoint("TOPLEFT", frame.sentence, "BOTTOMLEFT", 2, -4)
	frame.hint:SetWidth(MID_W)
	frame.hint:SetHeight(34)
	frame.hint:SetJustifyV("TOP")
	local hint = hints[ui.open] or ""
	if ui.open == "show" then
		local tints, says = Reach(a, TAKES_COLOR), Reach(a, TAKES_WORDS)
		if tints then hint = "Colour tints " .. tints .. "." end
		if says then hint = hint .. " Words are what " .. says .. (says:find(" and ") and " say." or " says.") end
	end
	frame.hint:SetText(hint)
	-- The drawer fills the rest of the column (its height worked out here: read back from the
	-- frame it can still be last draw's).
	local top = TOP + 52 + y + 4 + 42
	ui.drawerH = H - 22 - top
	frame.drawer:ClearAllPoints()
	frame.drawer:SetPoint("TOPLEFT", canvas, "TOPLEFT", MID_X, -top)
	frame.drawer:SetSize(MID_W, ui.drawerH)
end

---------------------------------------------------------------------------
-- The drawers.

local TRIGGER_CARDS = {
	{ kind = "reaction", icon = 7384 },
	{ kind = "usable", icon = 5308 },
	{ kind = "cast", icon = 7386 },
	{ kind = "buff", icon = 12536 },
	{ kind = "missing", icon = 6673 },
	{ kind = "cleanse", icon = 136066 },
	{ kind = "targetcast", icon = 6552 },
	{ kind = "range", icon = 100 },
}

-- Your spellbook's spells (not passives), one per name, as { name, icon, id }.
local function Spellbook()
	local out, seen = {}, {}
	local function Put(name, icon, id)
		if name and not Secret(name) and not seen[name] then
			seen[name] = true
			out[#out + 1] = { name = name, icon = icon, id = id }
		end
	end
	if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and Enum and Enum.SpellBookSpellBank then
		local bank = Enum.SpellBookSpellBank.Player
		for i = 1, C_SpellBook.GetNumSpellBookSkillLines() do
			local line = C_SpellBook.GetSpellBookSkillLineInfo(i)
			if line and not line.shouldHide then
				for j = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
					local ok, item = pcall(C_SpellBook.GetSpellBookItemInfo, j, bank)
					if ok and item and not item.isPassive and item.spellID then Put(item.name, item.iconID, item.spellID) end
				end
			end
		end
	elseif GetNumSpellTabs then
		for t = 1, GetNumSpellTabs() do
			local _, _, offset, count = GetSpellTabInfo(t)
			for i = offset + 1, offset + count do
				local name = GetSpellBookItemName(i, "spell")
				if name and not (IsPassiveSpell and IsPassiveSpell(i, "spell")) then
					local _, id = GetSpellBookItemInfo(i, "spell")
					Put(name, GetSpellBookItemTexture(i, "spell"), id)
				end
			end
		end
	end
	table.sort(out, function(x, y) return x.name < y.name end)
	return out
end

local function DrawerTitle(text)
	frame.drawerTitle:SetText(text)
end

local function Label(text, x, y)
	local l = Take(drawer.labels, frame.drawer)
	l:ClearAllPoints()
	l:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", x, -y)
	l:SetText(text)
	return l
end

local function Note(text, x, y, w)
	local n = Take(drawer.notes, frame.drawer)
	n:ClearAllPoints()
	n:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", x, -y)
	n:SetWidth(w or (MID_W - 32))
	n:SetHeight(40)
	n:SetJustifyV("TOP")
	n:SetText(text)
	return n
end

-- A row of pills from x, y; wraps. Returns the y under them.
local function Pills(list, x, y, maxX)
	local x0 = x
	maxX = maxX or (MID_W - 16)
	for _, p in ipairs(list) do
		local c = Take(drawer.pills, frame.drawer)
		DressChip(c, p.label, p.icon, p.on and "on" or "pill", 32)
		c:SetScript("OnClick", p.click)
		if x + c:GetWidth() > maxX and x > x0 then
			x, y = x0, y + 40
		end
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", x, -y)
		x = x + c:GetWidth() + 8
	end
	return y + 40
end

local function DrawWhen(a)
	DrawerTitle("WHAT SHOULD IT WATCH FOR?")
	local cw, ch = (MID_W - 42) / 2, 70
	for i, def in ipairs(TRIGGER_CARDS) do
		local c = Take(drawer.triggers, frame.drawer)
		c:SetSize(cw, ch)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", 16 + ((i - 1) % 2) * (cw + 10), -(44 + math.floor((i - 1) / 2) * (ch + 8)))
		c.socket.icon:SetTexture(SpellIcon(def.icon) or def.icon)
		c.name:SetWidth(cw - 70)
		c.desc:SetWidth(cw - 70)
		local later = false
		c.name:SetText(later and def.later or D.KIND_NAMES[def.kind])
		c.desc:SetText(later and def.desc or D.KIND_HELP[def.kind])
		c.tag:SetText(later and "NEXT" or "")
		c:SetAlpha(later and 0.5 or 1)
		local on = a.trigger.kind == def.kind
		c.border:SetColor(on and 0.94 or 0.23, on and 0.84 or 0.18, on and 0.6 or 0.13)
		c:SetScript("OnClick", (not later) and function()
			local t = a.trigger
			if t.kind ~= def.kind then
				t.kind = def.kind
				if def.kind == "reaction" and not next(t.outcomes) then t.outcomes["target:DODGE"] = true end
				if def.kind == "cast" and t.seconds == 5 then t.seconds = 10 end
				if def.kind == "range" and t.range ~= "out" then t.range = "in" end
				if def.kind == "cleanse" and t.cleanse ~= "pick" then
					-- Nothing of your own to cleanse with: warn about all four kinds instead.
					local _, any = ns.Party and ns.Party.MyDispelTypes and ns.Party.MyDispelTypes()
					if not any then
						t.cleanse = "pick"
						for _, dt in ipairs(D.DISPEL_TYPES) do t.types[dt] = true end
					end
				end
				if D.GameDrawn(def.kind) then
					-- Only what the client can run itself.
					local keep = {}
					for _, e in ipairs(a.show.effects) do
						if D.EffectAllowed(a, e.kind) then keep[#keep + 1] = e end
					end
					if #keep == 0 then keep[1] = { kind = "socket" } end
					a.show.effects = keep
				end
			end
			ui.open = NextStep(a, "when")
			Changed()
		end or nil)
	end
	local t = a.trigger
	local below = 44 + 4 * (ch + 8) + 6
	if t.kind == "cleanse" then
		Label("WHICH DEBUFFS", 16, below)
		local list = { { label = "The ones I can cleanse", on = t.cleanse ~= "pick", click = function()
			t.cleanse = "mine"
			Changed()
		end } }
		for _, dt in ipairs(D.DISPEL_TYPES) do
			list[#list + 1] = { label = D.DISPEL_NAMES[dt], on = t.cleanse == "pick" and t.types[dt] == true, click = function()
				if t.cleanse ~= "pick" then
					t.cleanse = "pick"
					wipe(t.types)
				end
				t.types[dt] = (not t.types[dt]) or nil
				Changed()
			end }
		end
		local y = Pills(list, 16, below + 22)
		local _, any = ns.Party and ns.Party.MyDispelTypes and ns.Party.MyDispelTypes()
		if t.cleanse ~= "pick" and not any then
			Note("|cffff6060You know no cleansing spell, so this would never show: pick the kinds to be warned of.|r", 16, y + 6)
		end
	elseif t.kind == "targetcast" then
		Label("WHICH CASTS", 16, below)
		Pills({
			{ label = "Any cast", on = not t.interrupt, click = function() t.interrupt = false Changed() end },
			{ label = "Only ones I can interrupt", on = t.interrupt, click = function() t.interrupt = true Changed() end },
		}, 16, below + 22)
	elseif t.kind == "range" then
		Label("SHOW IT WHILE MY TARGET IS", 16, below)
		Pills({
			{ label = "In range", on = t.range ~= "out", click = function() t.range = "in" Changed() end },
			{ label = "Out of range", on = t.range == "out", click = function() t.range = "out" Changed() end },
		}, 16, below + 22)
	elseif t.kind == "missing" then
		Note("Out of combat it reads your buffs exactly. In combat the game hides them, so it keeps what it knew as the fight began, and clears when you cast the buff.", 16, below)
	end
	if a.trigger.kind == "reaction" then
		local y = below
		Label("AFTER ANY OF THESE", 16, y)
		local list = {}
		for _, key in ipairs(D.OUTCOME_ORDER) do
			list[#list + 1] = { label = D.OUTCOMES[key], on = a.trigger.outcomes[key], click = function()
				a.trigger.outcomes[key] = (not a.trigger.outcomes[key]) or nil
				Changed()
			end }
		end
		Pills(list, 16, y + 22)
	end
end

-- A suggestion from the class lists (AlertSpells.lua) fills in what it knows.
local function UseSuggestion(a, sg)
	local t = a.trigger
	a.spell, a.spellID = sg.name, sg.id
	if a.name == "New alert" or a.name == "" then a.name = sg.name end
	local filled = false
	if Timed(a) and sg.secs then
		t.seconds = sg.secs
		filled = true
	end
	if t.kind == "cast" and sg.targetBound ~= nil then t.targetBound = sg.targetBound end
	if t.kind == "reaction" then
		if sg.outcomes then
			t.outcomes = {}
			for _, k in ipairs(sg.outcomes) do t.outcomes[k] = true end
		end
		if sg.yours ~= nil then t.yours = sg.yours end
		t.stance = sg.stance or 0
	end
	ui.open = filled and "show" or NextStep(a, "spell")
	Changed()
end

local function DrawSpell(a)
	local buff = a.trigger.kind == "buff" or a.trigger.kind == "missing"
	local class = MyClass()
	DrawerTitle(({ buff = "WHICH BUFFS?", missing = "WHICH BUFF SHOULD BE UP?", targetcast = "WHICH SKILL ANSWERS IT?",
		range = "WHOSE RANGE?" })[a.trigger.kind] or "WHICH SKILL?")
	local s = drawer.search
	s:ClearAllPoints()
	s:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", 16, -42)
	s:SetPoint("RIGHT", frame.drawer, "RIGHT", -16, 0)
	s:Show()
	drawer.usedSearch = true
	s.hint:SetText(buff and "Type buff names or spell IDs, commas between, then Enter" or "Type to narrow the lists; Enter uses what you typed (a name or a spell ID)")
	if not s:HasFocus() then
		local want = buff and (a.spell or "") or (ui.spellFilter or "")
		if s:GetText() ~= want then s:SetText(want) end
	end
	s.hint:SetShown(s:GetText() == "")
	-- What's typed narrows the lists (for buffs, only while typing: the box holds the chosen ones).
	local filter = (buff and not s:HasFocus()) and "" or (ui.spellFilter or ""):lower()
	if buff then filter = filter:match("([^,]*)$"):gsub("^%s+", "") end
	local y = 88

	-- Suggested for your class, for this kind of alert.
	local list = {}
	for _, sg in ipairs(D.Suggestions(class, a.trigger.kind)) do
		if filter == "" or sg.name:lower():find(filter, 1, true) then
			list[#list + 1] = { label = sg.name, icon = sg.icon, on = D.SpellLabel(a) == sg.name, click = function() UseSuggestion(a, sg) end }
		end
	end
	if #list > 0 then
		Label(("SUGGESTED FOR %s"):format((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class or ""):upper()), 16, y)
		y = Pills(list, 16, y + 20) + 4
	end

	-- Your class's talents as Forever has them (the client's own list): for buffs the ones
	-- you've taken, for anything the ones matching what's typed.
	local talents = D.Talents()
	if talents and (buff or filter ~= "") then
		local tl = {}
		for _, t in ipairs(talents) do
			local match = filter ~= "" and t.name:lower():find(filter, 1, true)
			if (match or (filter == "" and t.rank > 0)) and #tl < 16 then
				tl[#tl + 1] = { label = t.name, icon = t.icon, on = D.SpellLabel(a) == t.name, click = function()
					a.spell, a.spellID = t.name, nil
					if a.name == "New alert" or a.name == "" then a.name = t.name end
					ui.spellFilter = ""
					drawer.search:ClearFocus()
					ui.open = NextStep(a, "spell")
					Changed()
				end }
			end
		end
		if #tl > 0 then
			Label(filter ~= "" and "TALENTS" or "YOUR TALENTS", 16, y)
			y = Pills(tl, 16, y + 20) + 4
		end
	end

	if buff then
		local n, looking, unknown = ns.Alerts.BuffLookup(a)
		local status
		if (a.spell or "") == "" then status = "Pick one above, or type a buff's name."
		elseif looking > 0 then status = "Looking the names up (a few seconds)..."
		elseif unknown > 0 then status = ("|cffff6060%d of the names matched no spell: check the spelling.|r"):format(unknown)
		else status = ("Watching: %s (%d spell IDs, every rank)."):format(a.spell, n) end
		Note(status, 16, y + 4)
		return
	end

	-- Your spellbook, below.
	local book = {}
	for _, sp in ipairs(Spellbook()) do
		if filter == "" or sp.name:lower():find(filter, 1, true) then book[#book + 1] = sp end
	end
	Label("YOUR SPELLBOOK", 16, y)
	y = y + 22
	local cols, cw = 4, (MID_W - 32 - 3 * 8) / 4
	local rowsFit = math.max(1, math.floor(((ui.drawerH or 400) - y - 10) / 46))
	local per = cols * rowsFit
	ui.scroll = math.max(0, math.min(ui.scroll or 0, math.ceil(#book / cols) - rowsFit))
	for i = 1, math.min(per, #book - (ui.scroll or 0) * cols) do
		local sp = book[(ui.scroll or 0) * cols + i]
		local c = Take(drawer.spells, frame.drawer)
		c:SetWidth(cw)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", 16 + ((i - 1) % cols) * (cw + 8), -(y + math.floor((i - 1) / cols) * 46))
		c.socket.icon:SetTexture(sp.icon or 134400)
		c.name:SetText(sp.name)
		c.name:SetWidth(cw - 46)
		local on = D.SpellLabel(a) == sp.name
		c.border:SetColor(on and 0.79 or 0.17, on and 0.63 or 0.14, on and 0.35 or 0.1)
		c:SetScript("OnClick", function()
			a.spell, a.spellID = sp.name, sp.id
			if a.name == "New alert" or a.name == "" then a.name = sp.name end
			ui.open = NextStep(a, "spell")
			Changed()
		end)
	end
	if #book == 0 then Note("Nothing in your spellbook by that name. Press Enter to use it anyway (a name or a spell ID).", 16, y + 4) end
	if #book > per then
		local n = Note(("%d more: scroll"):format(#book - per), MID_W - 130, y - 22, 114)
		n:SetJustifyH("RIGHT")
		n:SetHeight(18)
	end
end

local function DrawSecs(a)
	DrawerTitle("HOW LONG")
	local list = {}
	for _, n in ipairs({ 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 45, 60, 90, 120 }) do
		list[#list + 1] = { label = n .. " seconds", on = a.trigger.seconds == n, click = function()
			a.trigger.seconds = n
			ui.open = NextStep(a, "secs")
			Changed()
		end }
	end
	local y = Pills(list, 16, 44)
	Note(a.trigger.kind == "reaction" and "Overpower, Revenge, Riposte and their kind stay usable for 5 seconds."
		or "A debuff's or shout's usual length. The game hides the real one on your target in combat.", 16, y + 6)
end

local function DrawOnly(a)
	DrawerTitle("ONLY IF...")
	if D.GameDrawn(a.trigger.kind) then
		Note("The game shows these alerts itself, exactly, even in combat; the price is that the addon can't add conditions to them.", 16, 44)
		return
	end
	local only = a.only
	local function Set(key, v) return function() only[key] = v Changed() end end
	-- Two pages: when and where, then the numbers (health, power, counts).
	local numbers = ui.onlyTab == "numbers"
	local y = Pills({
		{ label = "WHEN & WHERE", on = not numbers, click = function() ui.onlyTab = "basic" F.RenderDrawer() end },
		{ label = "NUMBERS: HEALTH, POWER, COUNTS", on = numbers, click = function() ui.onlyTab = "numbers" F.RenderDrawer() end },
	}, 16, 40) + 8
	local function Row(title, key, names, order)
		Label(title, 16, y)
		local list = {}
		for _, v in ipairs(order) do
			list[#list + 1] = { label = names[v], on = only[key] == v, click = Set(key, v) }
		end
		y = Pills(list, 140, y - 6)
	end

	if not numbers then
		Row("COMBAT", "combat", D.COMBAT_NAMES, { "any", "combat", "calm" })
		Row("TARGET", "target", D.TARGET_NAMES, { "any", "enemy", "boss" })
		Row("GROUP", "group", D.GROUP_NAMES, { "any", "group", "solo" })
		Row("WHERE", "place", D.PLACE_NAMES, { "any", "instance", "world" })
		Label("STANCE", 16, y)
		local list = { { label = "Any", on = (only.stance or 0) == 0, click = Set("stance", 0) } }
		for i = 1, (GetNumShapeshiftForms and GetNumShapeshiftForms() or 0) do
			local ok, icon, _, _, id = pcall(GetShapeshiftFormInfo, i)
			if ok and id and not Secret(id) then
				list[#list + 1] = { label = D.SpellName(id) or ("form " .. i), icon = icon, on = only.stance == id, click = Set("stance", id) }
			end
		end
		Pills(list, 140, y - 6)
		return
	end

	-- Health or power, as a percent: whose, which, below or above, how much.
	Label("WHOSE", 16, y)
	local list = { { label = "Off", on = only.pctKind == "off", click = Set("pctKind", "off") } }
	for _, unit in ipairs({ "player", "target", "focus" }) do
		list[#list + 1] = { label = D.PCT_UNITS[unit], on = only.pctKind ~= "off" and only.pctUnit == unit, click = function()
			only.pctUnit = unit
			if only.pctKind == "off" then only.pctKind = "health" end
			Changed()
		end }
	end
	y = Pills(list, 96, y - 6)
	if only.pctKind ~= "off" then
		Label("WHICH", 16, y)
		y = Pills({
			{ label = "Health", on = only.pctKind == "health", click = Set("pctKind", "health") },
			{ label = "Power (mana, rage, energy)", on = only.pctKind == "power", click = Set("pctKind", "power") },
		}, 96, y - 6)
		Label("IS", 16, y)
		list = {
			{ label = "below", on = only.pctOp ~= "above", click = Set("pctOp", "below") },
			{ label = "above", on = only.pctOp == "above", click = Set("pctOp", "above") },
		}
		for _, n in ipairs(D.PCT_STEPS) do
			list[#list + 1] = { label = n .. "%", on = only.pct == n, click = Set("pct", n) }
		end
		y = Pills(list, 96, y - 6)
	end

	-- A count the game doesn't hide: combo points, an item in your bags.
	y = y + 6
	Label("COUNT", 16, y)
	list = {}
	for _, kind in ipairs({ "off", "combo", "item" }) do
		list[#list + 1] = { label = D.COUNT_KINDS[kind], on = only.countKind == kind, click = Set("countKind", kind) }
	end
	y = Pills(list, 96, y - 6)
	if only.countKind == "item" then
		local box = drawer.item
		drawer.usedItem = true
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", 96, -(y - 2))
		box:SetWidth(MID_W - 116)
		box:Show()
		if not box:HasFocus() and box:GetText() ~= (only.countItem or "") then box:SetText(only.countItem or "") end
		box.hint:SetShown(box:GetText() == "")
		y = y + 38
	end
	if only.countKind ~= "off" then
		Label("IS", 16, y)
		list = {
			{ label = "at least", on = only.countOp ~= "below", click = Set("countOp", "atleast") },
			{ label = "fewer than", on = only.countOp == "below", click = Set("countOp", "below") },
		}
		for _, n in ipairs(only.countKind == "combo" and D.COUNT_STEPS or D.ITEM_STEPS) do
			list[#list + 1] = { label = tostring(n), on = only.count == n, click = Set("count", n) }
		end
		y = Pills(list, 96, y - 6)
	end
	-- The fine print, when there's room for it.
	if y + 44 > (ui.drawerH or 400) then return end
	Note(only.pctKind ~= "off"
		and "In combat the game hides health and power from addons. There the alert fades in and out by it, the game working the number out itself: no sound then, and globe looks, statues and bar lights wait."
		or "Health and power work in combat as a fade (the game hides the numbers from addons). Combo points and items count exactly, always.", 16, y + 4)
end

local function DrawSound(a)
	DrawerTitle("A SOUND AS IT APPEARS")
	if D.GameDrawn(a.trigger.kind) then
		Note("The game runs these alerts itself, so they can't play a sound.", 16, 44)
		return
	end
	local list = {}
	for _, key in ipairs(D.SOUND_ORDER) do
		list[#list + 1] = { label = key == "none" and "None" or ("> " .. D.SOUND_NAMES[key]), on = a.show.sound == key, click = function()
			a.show.sound = key
			local sound = D.SOUNDS[key]
			if sound and PlaySound then
				local kit = SOUNDKIT and SOUNDKIT[sound[2]] or sound[1]
				if not pcall(PlaySound, kit, "SFX") then pcall(PlaySound, sound[1], "SFX") end
			end
			Changed(true)
		end }
	end
	Pills(list, 16, 44)
end

local function DrawLook(a)
	DrawerTitle("THE SOCKET'S LOOK")
	local sh = a.show
	local function Set(key, v) return function() sh[key] = v if key == "time" then sh.timer = v ~= "none" end Changed() end end
	local x0 = 132
	local function Row(title, list, y)
		Label(title, 16, y + 8)
		return Pills(list, x0, y)
	end
	local y = 44
	local sizes = { { label = "Usual (" .. Opt().size .. ")", on = (sh.size or 0) == 0, click = Set("size", 0) } }
	for _, n in ipairs({ 32, 40, 48, 56, 64, 80, 96, 128 }) do
		sizes[#sizes + 1] = { label = tostring(n), on = sh.size == n, click = Set("size", n) }
	end
	y = Row("SIZE", sizes, y)
	local _, time, spot, scale, cx, cy, nameScale = D.SocketLook(a, Opt().size)
	local times = {}
	for _, st in ipairs(D.TIME_STYLES) do
		times[#times + 1] = { label = st.name, on = time == st.key, click = Set("time", st.key) }
	end
	y = Row("TIME", times, y)
	local names = { { label = "Hidden", on = nameScale <= 0, click = Set("nameSize", 0) } }
	for _, n in ipairs({ { 0.75, "Small" }, { 1, "Usual" }, { 1.4, "Large" }, { 2, "Huge" } }) do
		names[#names + 1] = { label = n[2], on = math.abs(nameScale - n[1]) < 0.01, click = Set("nameSize", n[1]) }
	end
	y = Row("NAME", names, y)
	if D.GameDrawn(a.trigger.kind) then
		local spots = {}
		for _, c in ipairs(D.COUNT_SPOTS) do
			spots[#spots + 1] = { label = c.name, on = spot == c.key, click = function()
				sh.count, sh.countX, sh.countY = c.key, 0, 0
				Changed()
			end }
		end
		y = Row("STACKS", spots, y)
		local sizes2 = {}
		for _, n in ipairs({ { 0.75, "Small" }, { 1, "Usual" }, { 1.4, "Large" }, { 2, "Huge" } }) do
			sizes2[#sizes2 + 1] = { label = n[2], on = math.abs(scale - n[1]) < 0.01, click = Set("countSize", n[1]) }
		end
		local function Nudge(dx, dy)
			return function()
				sh.countX = math.max(-60, math.min(60, cx + dx))
				sh.countY = math.max(-60, math.min(60, cy + dy))
				Changed()
			end
		end
		y = Row("STACK SIZE", sizes2, y)
		local moves = {}
		for _, n in ipairs({ { "Left", -2, 0 }, { "Right", 2, 0 }, { "Up", 0, 2 }, { "Down", 0, -2 } }) do
			moves[#moves + 1] = { label = n[1], click = Nudge(n[2], n[3]) }
		end
		if cx ~= 0 or cy ~= 0 then
			moves[#moves + 1] = { label = "Back to its spot", click = function() sh.countX, sh.countY = 0, 0 Changed() end }
		end
		y = Row("NUDGE", moves, y)
		Note("The game draws buff sockets: one that has already shown since your last /reload keeps its old look until the next.", 16, y + 2)
	end
end

-- The gallery's cards for the open tab: { key, name, desc, thumb, has, toggle, blocked }.
local function GalleryItems(a)
	local items = {}
	local buff = D.GameDrawn(a.trigger.kind)
	local function Toggle(effect, match)
		return function()
			local i = HasEffect(a, effect.kind, match)
			if i then
				table.remove(a.show.effects, i)
				ui.effect = nil
			elseif #a.show.effects < 8 then
				a.show.effects[#a.show.effects + 1] = effect
				ui.effect = #a.show.effects
			end
			Changed()
		end
	end
	if ui.tab == "screen" then
		for _, kind in ipairs(D.SCREEN_ORDER) do
			local info = D.EFFECTS[kind]
			if kind == "sigil" then
				-- One card per style; an alert wears one sigil, so picking another swaps it.
				for _, st in ipairs(D.SIGIL_STYLES) do
					local has = HasEffect(a, "sigil", { "style", st.key })
					items[#items + 1] = { name = "Sigil: " .. st.name, desc = "a rune circle turning on the ground at your feet (" .. st.desc .. ")",
						thumb = st.thumb, has = has, blocked = buff, toggle = function()
							local other = HasEffect(a, "sigil")
							if has then
								table.remove(a.show.effects, has)
							elseif other then
								a.show.effects[other].style = st.key
							elseif #a.show.effects < 8 then
								a.show.effects[#a.show.effects + 1] = { kind = "sigil", style = st.key }
							end
							ui.effect = nil
							Changed()
						end }
				end
			else
				items[#items + 1] = { name = info.name, desc = info.desc, thumb = info.thumb, has = HasEffect(a, kind),
					toggle = Toggle({ kind = kind }), blocked = buff and not D.BUFF_EFFECTS[kind] }
			end
		end
	elseif ui.tab == "console" then
		for _, l in ipairs(D.LOOKS) do
			items[#items + 1] = { name = l.name, desc = l.desc, thumb = l.thumb, has = HasEffect(a, "globe", { "look", l.key }),
				toggle = Toggle({ kind = "globe", look = l.key, globe = l.globe or (a.trigger.kind == "reaction" and "power" or "power") }, { "look", l.key }), blocked = buff }
		end
		for _, s in ipairs(D.STATUES) do
			items[#items + 1] = { name = s.name, desc = s.desc, thumb = s.thumb, has = HasEffect(a, "statue", { "statue", s.key }),
				toggle = Toggle({ kind = "statue", statue = s.key }, { "statue", s.key }), blocked = buff }
		end
	else
		local info = D.EFFECTS.barglow
		items[#items + 1] = { name = info.name, desc = info.desc, thumb = info.thumb, has = HasEffect(a, "barglow"),
			toggle = Toggle({ kind = "barglow" }), blocked = buff }
	end
	return items
end

local function DrawShow(a)
	DrawerTitle("")
	local tabs = { { "screen", "ON YOUR SCREEN" }, { "console", "GLOBES & STATUES" }, { "bars", "YOUR BARS" } }
	local x = 16
	for _, t in ipairs(tabs) do
		local c = Take(drawer.pills, frame.drawer)
		DressChip(c, t[2], nil, ui.tab == t[1] and "on" or "pill", 32, "title")
		c:SetScript("OnClick", function() ui.tab, ui.scroll = t[1], 0 F.RenderDrawer() end)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", x, -14)
		x = x + c:GetWidth() + 6
	end
	local items = GalleryItems(a)
	-- Six to a row, picture and name; what each does is in its tooltip.
	local cols, gap = 6, 7
	local cw = (MID_W - 32 - (cols - 1) * gap) / cols
	local ch = cw * 0.75 + 24
	local drawerH = ui.drawerH or 400
	local rowsFit = math.max(1, math.floor((drawerH - 56 - 56) / (ch + gap)))
	local rowCount = math.ceil(#items / cols)
	ui.scroll = math.max(0, math.min(ui.scroll or 0, rowCount - rowsFit))
	for i = 1, #items do
		local row = math.floor((i - 1) / cols) - (ui.scroll or 0)
		if row >= 0 and row < rowsFit then
			local it = items[i]
			local c = Take(drawer.cards, frame.drawer)
			c:SetSize(cw, ch)
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", 16 + ((i - 1) % cols) * (cw + gap), -(56 + row * (ch + gap)))
			c.pic:SetHeight(cw * 0.75)
			Thumb(c.pic, it.thumb)
			c.name:ClearAllPoints()
			c.name:SetPoint("TOPLEFT", c.pic, "BOTTOMLEFT", 7, -4)
			c.name:SetPoint("RIGHT", -4, 0)
			c.name:SetHeight(20)
			c.name:SetWidth(cw - 10)
			ns.Fonts.Set(c.name, "body", 14, "")
			if c.name.SetWordWrap then c.name:SetWordWrap(false) end
			c.name:SetText(it.name)
			c.desc:Hide()
			c.check:SetShown(it.has ~= nil)
			c.border:SetColor(it.has and 0.94 or 0.23, it.has and 0.84 or 0.18, it.has and 0.6 or 0.13)
			c.shade:SetShown(it.blocked)
			local debuff = a.trigger.kind == "cleanse"
			c.tag:SetText(it.blocked and (debuff and "NOT FOR DEBUFFS" or "NOT FOR BUFFS") or "")
			c:SetScript("OnClick", (not it.blocked) and it.toggle or nil)
			if it.blocked and debuff then
				Tip(c, it.name, "Not for debuff alerts. In combat this client hides auras from addons, so the game itself "
					.. "has to draw a debuff alert, and it can only give it a socket, an edge glow and a shout: "
					.. "nothing that needs the debuff's time, like a timer bar.")
			elseif it.blocked then
				Tip(c, it.name, "Not for buff alerts. In combat this client hides buffs from addons, so the game itself "
					.. "has to draw a buff alert, and it can only give it a socket, an edge glow and a shout: "
					.. "nothing that needs the buff's time, like a timer bar.\n\nA buff you cast yourself can have "
					.. "everything: make it a \"You cast a spell\" alert with the buff's length.")
			else
				Tip(c, it.name, (it.desc and (it.desc:gsub("^%l", string.upper) .. ".") or "") .. (it.has and "\nClick to take it off." or "\nClick to add it."))
			end
		end
	end
	if rowCount > rowsFit then
		local below = #items - (ui.scroll + rowsFit) * cols
		local n = Note(below > 0 and ("%d more: scroll"):format(below) or "scroll up", MID_W - 110, 22, 96)
		n:SetJustifyH("RIGHT")
		n:SetHeight(18)
	end

	-- The settings row: colour (when an effect takes it), then the chosen globe look's globe,
	-- else the words (when an effect says any).
	local y = drawerH - 50
	local sx = 16
	local colorful = Reach(a, TAKES_COLOR) ~= nil
	if colorful then
		Label("COLOUR", 16, y + 8)
		sx = 90
	end
	for _, key in ipairs(colorful and D.COLOR_ORDER or {}) do
		local col = D.COLORS[key]
		local c = Take(drawer.pills, frame.drawer)
		DressChip(c, " ", nil, a.show.color == key and "on" or "pill", 26)
		c:SetWidth(26)
		c.bg:SetColorTexture(col[1], col[2], col[3], 1)
		c:SetScript("OnClick", function() a.show.color = key Changed() end)
		Tip(c, col.name)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", sx, -(y + 2))
		sx = sx + 31
	end
	if colorful then sx = sx + 14 end
	local e = ui.effect and a.show.effects[ui.effect]
	if e and e.kind == "globe" then
		Label("ON THE", sx, y + 8)
		Pills({
			{ label = "health globe", on = e.globe == "health", click = function() e.globe = "health" Changed() end },
			{ label = "resource globe", on = e.globe ~= "health", click = function() e.globe = "power" Changed() end },
		}, sx + 64, y)
	elseif Reach(a, TAKES_WORDS) then
		Label("WORDS", sx, y + 8)
		local w = drawer.words
		w:ClearAllPoints()
		w:SetPoint("TOPLEFT", frame.drawer, "TOPLEFT", sx + 62, -(y + 1))
		w:SetWidth(MID_W - 16 - (sx + 62))
		if not w:HasFocus() then w:SetText(a.show.text or "") end
		w:Show()
		drawer.usedWords = true
		Tip(w, "Words", "What the socket, shout and bar say. Blank: the spell's name. Enter saves.")
	end
end

function F.RenderDrawer()
	if not frame then return end
	Reset(drawer.pills)
	Reset(drawer.labels)
	Reset(drawer.notes)
	Reset(drawer.cards)
	Reset(drawer.triggers)
	Reset(drawer.spells)
	-- The text boxes stay up across redraws (hiding one drops its focus mid-word); a drawer
	-- that doesn't use one hides it after.
	drawer.usedSearch, drawer.usedWords, drawer.usedItem = false, false, false
	local a = Current()
	if not a then
		DrawerTitle("")
	else
		local open = ui.open
		if a.trigger.kind == "" then open = "when" end
		if open == "when" then DrawWhen(a)
		elseif open == "spell" then DrawSpell(a)
		elseif open == "secs" then DrawSecs(a)
		elseif open == "only" then DrawOnly(a)
		elseif open == "sound" then DrawSound(a)
		elseif open == "look" then DrawLook(a)
		else DrawShow(a) end
	end
	if not drawer.usedSearch then drawer.search:ClearFocus() drawer.search:Hide() end
	if not drawer.usedWords then drawer.words:ClearFocus() drawer.words:Hide() end
	if not drawer.usedItem then drawer.item:ClearFocus() drawer.item:Hide() end
end

---------------------------------------------------------------------------
-- The preview stage: your screen, shrunk, playing the alert.

local stage = {}

local function BuildRight()
	Heading(canvas, RIGHT_X, TOP, "PREVIEW", "plays here, or on your real screen")
	local s = CreateFrame("Frame", nil, canvas)
	At(s, RIGHT_X, TOP + 34, STAGE_W, STAGE_H)
	if s.SetClipsChildren then s:SetClipsChildren(true) end
	stage.frame = s
	local base = Fill(s, 0.16, 0.13, 0.1, 1)
	base:SetAllPoints()
	local shade = s:CreateTexture(nil, "BACKGROUND", nil, 1)
	shade:SetAllPoints()
	if AtlasPiece(shade, 640, 0, 768, 128) then shade:SetVertexColor(0, 0, 0) shade:SetAlpha(0.85) else shade:Hide() end
	local ground = Fill(s, 0.1, 0.08, 0.06, 0.6, "BACKGROUND", 2)
	ground:SetPoint("TOPLEFT", 0, -STAGE_H * 0.58)
	ground:SetPoint("BOTTOMRIGHT")
	Border(s, { 0.23, 0.18, 0.13 }, "OVERLAY")
	local hero = s:CreateTexture(nil, "ARTWORK")
	hero:SetSize(72, 96)
	hero:SetPoint("CENTER", s, "CENTER", 0, -STAGE_H * 0.04)
	if not AtlasPiece(hero, 920, 0, 1016, 128) then hero:SetColorTexture(0.05, 0.04, 0.03, 1) end
	local you = Text(s, "body", 13, DIM, "CENTER")
	you:SetPoint("TOP", hero, "BOTTOM", 0, -2)
	you:SetText("you")
	local pin = Text(s, "body", 12, DIM)
	pin:SetPoint("TOPLEFT", 8, -6)
	pin:SetText("your screen, shrunk")
	local hud = s:CreateTexture(nil, "ARTWORK", nil, 2)
	hud:SetPoint("BOTTOMLEFT")
	hud:SetPoint("BOTTOMRIGHT")
	hud:SetHeight(STAGE_W * 74 / 512)
	if not AtlasPiece(hud, 0, 560, 512, 634) then hud:SetColorTexture(0.08, 0.07, 0.06, 1) end

	-- The alert socket where the real one sits (its default place: 150 over the screen's middle).
	local k = STAGE_H / REAL_H
	stage.k = k
	local sock = Socket(s, 64 * k)
	sock:SetPoint("CENTER", s, "CENTER", 0, 150 * k)
	sock:SetFrameLevel(s:GetFrameLevel() + 6)
	sock.cooldown = CreateFrame("Cooldown", nil, sock, "CooldownFrameTemplate")
	sock.cooldown:SetAllPoints()
	sock.cooldown:SetReverse(true)
	if sock.cooldown.SetDrawBling then sock.cooldown:SetDrawBling(false) end
	if sock.cooldown.SetHideCountdownNumbers then sock.cooldown:SetHideCountdownNumbers(true) end
	sock.label = Text(sock, "title", 11, { 0.8, 0.93, 1 }, "CENTER")
	sock.label:SetPoint("TOP", sock, "BOTTOM", 0, -4)
	sock.label:SetWidth(200)
	local over = CreateFrame("Frame", nil, sock)
	over:SetAllPoints()
	over:SetFrameLevel(sock.cooldown:GetFrameLevel() + 2)
	sock.time = Text(over, "body", 14, { 1, 1, 1 }, "CENTER")
	sock.count = Text(over, "body", 14, { 1, 1, 1 }, "CENTER")
	sock.bar = ns.Alerts.MakeTimeBar(sock)
	sock.badge = Socket(sock, 22)
	sock.badge:SetPoint("CENTER", sock, "BOTTOMRIGHT", -2, 2)
	sock.badge:SetFrameLevel(sock:GetFrameLevel() + 4)
	sock:Hide()
	stage.socket = sock
	stage.screen = ns.AlertFX.NewScreen(s, sock)
	stage.screen.barScale = k * 0.9
	stage.screen.barGap = 22

	-- Globe and statue effects: their picture over the globe they play on.
	stage.insets = {}
	for _, side in ipairs({ "left", "right", "middle" }) do
		local inset = CreateFrame("Frame", nil, s)
		inset:SetSize(150, 130)
		inset:SetFrameLevel(s:GetFrameLevel() + 8)
		local pic = inset:CreateTexture(nil, "ARTWORK")
		pic:SetPoint("TOPLEFT", 1, -1)
		pic:SetPoint("TOPRIGHT", -1, -1)
		pic:SetHeight(110)
		inset.pic = pic
		local cap = Fill(inset, 0.07, 0.05, 0.03, 1)
		cap:SetPoint("BOTTOMLEFT") cap:SetPoint("BOTTOMRIGHT") cap:SetHeight(20)
		inset.text = Text(inset, "body", 12, GOLD2)
		inset.text:SetPoint("BOTTOMLEFT", 5, 2)
		inset.text:SetPoint("RIGHT", -4, 0)
		inset.text:SetHeight(18)
		Border(inset, { 0.61, 0.48, 0.24 }, "OVERLAY")
		local bottom = side == "middle" and 12 or 66
		if side == "left" then inset:SetPoint("BOTTOMLEFT", s, "BOTTOMLEFT", 6, bottom)
		elseif side == "right" then inset:SetPoint("BOTTOMRIGHT", s, "BOTTOMRIGHT", -6, bottom)
		else inset:SetPoint("BOTTOM", s, "BOTTOM", 0, bottom + 54) end
		inset:Hide()
		stage.insets[side] = inset
	end

	local bw = (STAGE_W - 24) / 4
	stage.play = RedButton(canvas, bw, 38, "PLAY IT", function() ui.playFrom = GetTime() end)
	At(stage.play, RIGHT_X, TOP + 34 + STAGE_H + 12)
	stage.real = RedButton(canvas, bw, 38, "ON MY SCREEN", function()
		local a = Current()
		if a then ns.Alerts.PreviewAlert(a.id) end
	end, true)
	At(stage.real, RIGHT_X + bw + 8, TOP + 34 + STAGE_H + 12)
	Tip(stage.real, "On my screen", "Plays this alert for real for a few seconds: on your screen, your globes, statues and bars.")
	stage.move = RedButton(canvas, bw, 38, "MOVE IT", function()
		-- Just the alert sockets' box, with the Forge out of the way until it's placed.
		if ns.Alerts.PlaceStart and ns.Alerts.PlaceStart() then frame:Hide() end
	end, true)
	At(stage.move, RIGHT_X + 2 * (bw + 8), TOP + 34 + STAGE_H + 12)
	Tip(stage.move, "Move it", "Shows the Skill alerts box on your screen: drag it where you want the sockets, then click Done (or press Escape) to come back here. Ground effects stay at your feet: Fit to me places those.")
	stage.fit = RedButton(canvas, bw, 38, "FIT TO ME", function()
		if ns.Alerts.FitStart and ns.Alerts.FitStart() then frame:Hide() end
	end, true)
	At(stage.fit, RIGHT_X + 3 * (bw + 8), TOP + 34 + STAGE_H + 12)
	Tip(stage.fit, "Fit to me", "Puts a ring where ground effects (sigil, shockwave, pillar, orbit) think your feet are: drag it onto your feet and wheel over it to size it. They follow your zoom from then on. Steep camera angles throw them off a little: the game doesn't tell addons the camera's tilt.")
	-- Four to a row: each word shrinks until it fits inside its button (ON MY SCREEN is the long
	-- one). Again on every open: the face may not have loaded yet, or the Fonts page changed it.
	function stage.FitWords()
		for _, b in ipairs({ stage.play, stage.real, stage.move, stage.fit }) do
			local size = 13
			ns.Fonts.Set(b.text, "title", size, "")
			while size > 9 and (b.text:GetStringWidth() or 0) > bw - 14 do
				size = size - 1
				ns.Fonts.Set(b.text, "title", size, "")
			end
		end
	end
	stage.FitWords()

	stage.truth = Text(canvas, "body", 14, MUTED)
	At(stage.truth, RIGHT_X, TOP + 34 + STAGE_H + 64, RIGHT_W, 150)
	stage.truth:SetJustifyV("TOP")
end

local PREVIEW_ON = 5

local function StageInsets(a, on)
	for _, inset in pairs(stage.insets) do inset:Hide() end
	if not on then return end
	for _, e in ipairs(a.show.effects) do
		local side, thumb, caption
		if e.kind == "globe" then
			local l = D.LOOK_BY_KEY[e.look]
			side = e.globe == "health" and "left" or "right"
			thumb, caption = l and l.thumb, D.EffectName(e)
		elseif e.kind == "statue" then
			local s = D.STATUE_BY_KEY[e.statue]
			side = e.statue == "gargoyle" and "left" or "right"
			thumb, caption = s and s.thumb, s and s.name
		elseif e.kind == "barglow" then
			side, thumb, caption = "middle", D.EFFECTS.barglow.thumb, "lights " .. (D.SpellLabel(a) or "it") .. " on your bars"
		end
		local inset = side and stage.insets[side]
		if inset and thumb and not inset:IsShown() then
			Thumb(inset.pic, thumb)
			inset.text:SetText(caption or "")
			inset:Show()
		end
	end
end

local function StageUpdate(now)
	local a = Current()
	local sock = stage.socket
	if not a or not ui.playFrom then
		sock:Hide()
		stage.screen:StopAll(stage.playingID or "", true)
		StageInsets(nil, false)
		stage.screen:Update(now)
		return
	end
	local t = now - ui.playFrom
	local secs = Timed(a) and math.min(a.trigger.seconds, 8) or PREVIEW_ON
	local on = t >= 0 and t < secs
	-- Another alert picked, or this one changed (it replays from the start): begin again.
	if stage.on and (stage.playingID ~= a.id or stage.startedAt ~= ui.playFrom) then
		stage.screen:StopAll(stage.playingID, true)
		if ns.ProcGlow.Douse then ns.ProcGlow.Douse(sock) end
		sock:Hide()
		StageInsets(nil, false)
		stage.on = false
	end
	if on and not stage.on then
		stage.on, stage.playingID, stage.startedAt = true, a.id, ui.playFrom
		local label = (a.show.text ~= "" and a.show.text) or D.SpellLabel(a) or a.name
		local untilT = Timed(a) and ui.playFrom + secs or nil
		local info = { color = ns.AlertFX.Color(a), label = label, from = ui.playFrom, untilT = untilT }
		for _, e in ipairs(a.show.effects) do
			if ns.AlertFX.KINDS[e.kind] then
				info.style = e.style
				stage.screen:Start(a.id, e.kind, info)
			end
		end
		if HasEffect(a, "socket") then
			local size, time = D.SocketLook(a, Opt().size)
			local k = stage.k
			SizeSocket(sock, size * k)
			ns.Alerts.LookParts(sock, { bar = sock.bar, time = sock.time, count = sock.count, label = sock.label },
				a, size * k, Opt().names)
			-- Buffs carry stacks: a sample count shows where they sit.
			sock.count:SetText(D.GameDrawn(a.trigger.kind) and "3" or "")
			sock.time:SetText("")
			-- Buffs run to the buff's real time; the stage plays a short one.
			sock.untilT = untilT or (D.GameDrawn(a.trigger.kind) and ui.playFrom + secs) or nil
			sock.timeStyle = time
			local sweep = time == "sweep" or time == "both"
			sock.icon:SetTexture(IconOf(a))
			sock.label:SetText(label)
			if sock.untilT and sweep then sock.cooldown:SetCooldown(ui.playFrom, secs) else sock.cooldown:Clear() end
			local stanceIcon = a.trigger.kind == "reaction" and a.trigger.stance > 0 and SpellIcon(a.trigger.stance)
			sock.badge:SetShown(stanceIcon and Opt().stanceHint and true or false)
			if stanceIcon then sock.badge.icon:SetTexture(stanceIcon) end
			sock:Show()
			local c = ns.AlertFX.Color(a)
			if ns.ProcGlow.Light then ns.ProcGlow.Light(sock, c) end
			sock.label:SetTextColor(0.55 + c[1] * 0.45, 0.55 + c[2] * 0.45, 0.55 + c[3] * 0.45)
			sock.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
		else
			sock:Hide()
		end
		StageInsets(a, true)
	elseif not on and stage.on then
		stage.on = false
		stage.screen:StopAll(a.id)
		if ns.ProcGlow.Fade then ns.ProcGlow.Fade(sock) end
		sock:Hide()
		StageInsets(a, false)
		-- Again after a pause, while the window is open.
		ui.playFrom = now + 1.2
	end
	if stage.on and sock:IsShown() and sock.untilT then
		local left = math.max(0, sock.untilT - now)
		local style = sock.timeStyle
		local numbers = style == "number" or style == "both" or (style == "sweep" and Opt().time and not D.GameDrawn(a.trigger.kind))
		sock.time:SetText(numbers and (left < 1 and ("%.1f"):format(left) or ("%d"):format(math.ceil(left))) or "")
		if style == "bar" then sock.bar:SetValue(left / math.max(0.01, sock.untilT - ui.playFrom)) end
	end
	stage.screen:Update(now)
end

---------------------------------------------------------------------------
-- Share: alert strings out and in.

local share

local function BuildShare()
	share = CreateFrame("Frame", nil, canvas)
	share:SetFrameLevel(canvas:GetFrameLevel() + 30)
	At(share, MID_X - 40, TOP + 40, MID_W + 80, 560)
	share:EnableMouse(true)
	local bg = Fill(share, 0.05, 0.04, 0.03, 0.98)
	bg:SetAllPoints()
	Border(share, { 0.61, 0.48, 0.24 })
	share.title = Text(share, "title", 20, GOLD)
	share.title:SetPoint("TOPLEFT", 20, -18)
	share.note = Text(share, "body", 15, MUTED)
	share.note:SetPoint("TOPLEFT", 20, -48)
	share.note:SetWidth(MID_W + 40)
	share.note:SetHeight(44)
	share.note:SetJustifyV("TOP")
	local scroll = CreateFrame("ScrollFrame", nil, share, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 20, -100)
	scroll:SetPoint("BOTTOMRIGHT", -40, 80)
	local box = CreateFrame("EditBox", nil, scroll)
	box:SetMultiLine(true)
	box:SetAutoFocus(false)
	box:SetWidth(MID_W + 20)
	ns.Fonts.Set(box, "body", 13, "")
	box:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
	scroll:SetScrollChild(box)
	local boxBg = Fill(share, 0.02, 0.02, 0.015, 1, "BORDER")
	boxBg:SetPoint("TOPLEFT", scroll, -4, 4)
	boxBg:SetPoint("BOTTOMRIGHT", scroll, 24, -4)
	share.box = box
	share.status = Text(share, "body", 15, CREAM)
	share.status:SetPoint("BOTTOMLEFT", 20, 30)
	share.status:SetWidth(MID_W - 200)
	share.status:SetHeight(40)
	box:SetScript("OnTextChanged", function(self, user)
		if share.mode ~= "import" or not user then return end
		local list, why = D.Decode(self:GetText())
		share.incoming = list
		if list then
			local names = {}
			for _, a in ipairs(list) do names[#names + 1] = a.name ~= "" and a.name or "(no name)" end
			share.status:SetText(("%d alerts: %s"):format(#list, table.concat(names, ", ")))
			share.status:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
		else
			share.status:SetText(self:GetText() == "" and "" or why)
			share.status:SetTextColor(RED[1], RED[2], RED[3])
		end
		share.add:SetShown(list ~= nil)
	end)
	box:SetScript("OnEscapePressed", function() share:Hide() end)
	share.add = RedButton(share, 150, 40, "ADD THEM", function()
		if not share.incoming then return end
		for _, a in ipairs(share.incoming) do Add(a) end
		share:Hide()
		Changed()
	end)
	share.add:SetPoint("BOTTOMRIGHT", -180, 24)
	share.close = RedButton(share, 140, 40, "CLOSE", function() share:Hide() end, true)
	share.close:SetPoint("BOTTOMRIGHT", -24, 24)
	share:Hide()
end

function F.ShowShare(mode)
	if not frame then return end
	share.mode = mode
	share.incoming = nil
	share.add:Hide()
	if mode == "export" then
		local list = Mine()
		share.title:SetText("EXPORT")
		share.note:SetText("Your class's alerts as one line of text, for a friend or another character. It's only settings: nothing in it can run. Ctrl+C copies it.")
		share.box:SetText(#list > 0 and (D.Encode(list) or "") or "")
		share.status:SetText(("%d alerts."):format(#list))
		share.status:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
		share:Show()
		share.box:SetFocus()
		share.box:HighlightText()
	else
		share.title:SetText("IMPORT")
		share.note:SetText("Paste an alert string (Ctrl+V). The alerts are added to yours; nothing you have changes. A string is only ever settings: nothing in it can run.")
		share.box:SetText("")
		share.status:SetText("")
		share:Show()
		share.box:SetFocus()
	end
end

---------------------------------------------------------------------------
-- The whole window.

Render = function()
	if not frame or not frame:IsShown() then return end
	RenderLeft()
	local a = Current()
	local has = a ~= nil
	for _, w in ipairs({ frame.sentence, frame.drawer, frame.onOff, frame.copy, frame.delete, frame.rename, frame.hint }) do
		w:SetShown(has)
	end
	frame.title:SetText(has and (a.name ~= "" and a.name or "New alert"):upper() or "")
	frame.none:SetShown(not has)
	if has then
		frame.onOff.text:SetText(a.on and "ON" or "OFF")
		RenderSentence(a)
		F.RenderDrawer()
		stage.truth:SetText((a.trigger.kind ~= "" and D.KIND_TRUTH[a.trigger.kind] or "Pick a moment to watch for.")
			.. "\n\nRage, health and cooldowns are hidden in combat on this client, so \"when rage is over 30\" or \"when it's off cooldown\" can't be a trigger.")
	else
		stage.truth:SetText("")
	end
end

local function Position()
	local scale = ns.Art.D3Scale(BASE_SCALE * (Opt().forgeScale or 1))
	local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
	if sw and sh and sw > 0 and sh > 0 then
		scale = math.min(scale, sw * MOST_OF_SCREEN / (W * HALF), sh * MOST_OF_SCREEN / (H * HALF))
	end
	frame:SetScale(scale)
	frame:ClearAllPoints()
	local pos = Opt().forgePos
	if type(pos) == "table" and pos.moved then
		frame:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 0, pos.y or 0)
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	end
end

local function Build()
	D = ns.AlertData
	ns.Art.Require("forge")
	frame = CreateFrame("Frame", "SanctuaryUIForge", UIParent)
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetSize(W * HALF, H * HALF)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:Hide()
	tinsert(UISpecialFrames, "SanctuaryUIForge") -- Escape closes it

	canvas = CreateFrame("Frame", nil, frame)
	canvas:SetScale(HALF)
	canvas:SetPoint("TOPLEFT")
	canvas:SetSize(W, H)

	-- The body: the bag window's dark stone, tiled, inside a bronze line.
	local edge = Fill(canvas, 0.03, 0.027, 0.023, 1, "BACKGROUND", -8)
	edge:SetPoint("TOPLEFT", 0, -10)
	edge:SetPoint("BOTTOMRIGHT")
	local line = Fill(canvas, 0.29, 0.24, 0.16, 1, "BACKGROUND", -7)
	line:SetPoint("TOPLEFT", 3, -13)
	line:SetPoint("BOTTOMRIGHT", -3, 3)
	local TW, TH = 560, 270
	local BODY_Y = HEAD_EFF - 16
	local bodyH = H - BODY_Y - 12
	for ty = 0, math.ceil(bodyH / TH) - 1 do
		for tx = 0, math.ceil((W - 24) / TW) - 1 do
			local w, h = math.min(TW, W - 24 - tx * TW), math.min(TH, bodyH - ty * TH)
			local t = canvas:CreateTexture(nil, "BACKGROUND", nil, -6)
			t:SetPoint("TOPLEFT", 12 + tx * TW, -(BODY_Y + ty * TH))
			t:SetSize(w, h)
			if ns.Art.Apply(t, "bagFrame") then
				local x0, x1, y0, y1 = 14, 14 + w, 170, 170 + h
				if tx % 2 == 1 then x0, x1 = 574, 574 - w end
				if ty % 2 == 1 then y0, y1 = 440, 440 - h end
				t:SetTexCoord(x0 / ATLAS, x1 / ATLAS, y0 / ATLAS, y1 / ATLAS)
			else
				t:SetColorTexture(0.05, 0.05, 0.05, 1)
			end
		end
	end
	-- Column rules.
	for _, x in ipairs({ MID_X - 14, RIGHT_X - 14 }) do
		local r = Fill(canvas, 0.17, 0.14, 0.1, 1, "BACKGROUND", -5)
		r:SetPoint("TOPLEFT", x, -(HEAD_EFF + 10))
		r:SetSize(1, H - HEAD_EFF - 24)
	end

	-- The header: D3's, with crossed hammers in the medallion.
	local head = CreateFrame("Frame", nil, canvas)
	head:SetScale(HEAD_SCALE)
	head:SetPoint("TOPLEFT")
	local HW = W / HEAD_SCALE -- the header's own width, in its own (scaled) pixels
	head:SetSize(HW, HEAD_H)
	head:SetFrameLevel(canvas:GetFrameLevel() + 4)
	head:EnableMouse(true)
	head:RegisterForDrag("LeftButton")
	head:SetScript("OnDragStart", function() frame:StartMoving() end)
	head:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		frame:SetUserPlaced(false)
		local point, _, _, x, y = frame:GetPoint(1)
		Opt().forgePos = { point = point or "CENTER", x = x or 0, y = y or 0, moved = true }
	end)
	if ns.RunReport and ns.RunReport.LayHeader then
		ns.RunReport.LayHeader(head, HW, ns.Art.Path("forge") and "forge" or "bagFrame")
	end
	local left = Text(head, "title", 50, GOLD2, "RIGHT")
	left:SetPoint("RIGHT", head, "TOPLEFT", HW / 2 - 110, -82)
	left:SetText("THE FORGE")
	local right = Text(head, "title", 44, CREAM, "LEFT")
	right:SetPoint("LEFT", head, "TOPLEFT", HW / 2 + 110, -82)
	right:SetText("SKILL ALERTS")
	local close = CreateFrame("Button", nil, head)
	close:SetSize(54, 54)
	close:SetPoint("TOPRIGHT", -14, -10)
	local glow = close:CreateTexture(nil, "HIGHLIGHT")
	glow:SetAllPoints()
	glow:SetColorTexture(1, 0.6, 0.3, 0.25)
	glow:SetBlendMode("ADD")
	close:SetScript("OnClick", function() frame:Hide() end)

	BuildLeft()
	BuildMiddle()
	BuildRight()
	BuildShare()
	frame.none = Text(canvas, "body", 20, MUTED, "CENTER")
	At(frame.none, MID_X, TOP + 200, MID_W, 80)
	frame.none:SetText("Forge a new alert, or add a recipe from the left.")

	frame:SetScript("OnUpdate", function()
		local now = GetTime()
		local ok, err = pcall(StageUpdate, now)
		if not ok and not frame.said then
			frame.said = true
			ns.Log("forge stage: %s", tostring(err))
		end
	end)
	frame:SetScript("OnHide", function()
		if share then share:Hide() end
		ui.playFrom = nil
		if stage.socket then stage.socket:Hide() end
		if stage.screen and stage.playingID then stage.screen:StopAll(stage.playingID, true) end
		stage.on = false
		StageInsets(nil, false)
	end)
end

StaticPopupDialogs["SANCTUARYUI_FORGE_DELETE"] = {
	text = "Delete the alert %s?",
	button1 = YES or "Yes",
	button2 = NO or "No",
	OnAccept = function()
		local a = Current()
		if a then
			Remove(a.id)
			Changed(true)
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

-- Open the Forge; with an alert's id, on that alert.
function F.Open(id)
	if not ns.AlertData or not ns.Alerts or not ns.Alerts.Mine then
		ns.Print("the Forge loads after a full restart of the game (new files).")
		return
	end
	if not frame then Build() end
	if stage.FitWords then stage.FitWords() end
	if ns.Alerts.Placing and ns.Alerts.Placing() then ns.Alerts.PlaceDone(true) end
	if ns.Alerts.Fitting and ns.Alerts.Fitting() then ns.Alerts.FitDone(true) end
	if D.Refresh then D.Refresh() end
	if id then ui.selected = id end
	Position()
	frame:Show()
	frame:Raise()
	ui.playFrom = GetTime() + 0.3
	Render()
end

function F.Toggle()
	if frame and frame:IsShown() then frame:Hide() else F.Open() end
end

-- A new blank alert, walked through from "pick a moment".
function F.New()
	local a = D.New("blank", MyClass(), Opt().list)
	Add(a)
	ui.open, ui.spellFilter = "when", ""
	ui.listTop = math.max(0, #Mine() - ROWS)
	Changed(true)
end

function F.IsOpen()
	return frame ~= nil and frame:IsShown()
end

-- For the offline preview (tools/ui_preview): what the window shows.
function F.Debug()
	return { frame = frame, ui = ui, stage = stage }
end
