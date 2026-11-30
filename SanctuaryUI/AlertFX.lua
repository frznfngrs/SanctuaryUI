SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.AlertFX = ns.AlertFX or {}
local FX = ns.AlertFX

-- Skill alerts' effects on a "screen": your real one (UIParent) or the Forge's preview stage,
-- the same code at another size. Sizes and places are shares of the screen's height, measured
-- from its centre, so the stage shows what the real screen will.
--
--   shout     the name in big letters, popping in, held, gone after a few seconds
--   bar       D3's thin progress bar draining under the alert socket, the time at its end
--   edge      the screen's four edges glowing and breathing in the alert's colour
--   vignette  one heartbeat of colour from the edges inward
--   sigil     a rune circle turning flat on the ground under you
--   cursor    a ring of light following the mouse
-- The alert socket itself is Alerts.lua's (it can be moved); globe looks, the statues and the
-- bar socket's light are other modules' (Alerts.lua turns them on).

local ATLAS = 1024
local VIGNETTE = { 640, 0, 768, 128 }
local EDGE = { 784, 0, 912, 128 }
local SHOUT_Y, SHOUT_SIZE, SHOUT_FOR = 0.30, 0.052, 2.6
local BAR_PITCH = 22 -- art pixels between stacked bars
local BAR_WIDTH = 260
local SIGIL_Y, SIGIL_W, SIGIL_SQUASH = -0.10, 0.24, 0.36
local EDGE_DEPTH = 0.13
local CURSOR_SIZE = 0.075
local FADE = 0.3

local function Out(t) return 1 - (1 - t) ^ 3 end

local function Atlas(tex, box)
	if ns.Art.Require("forge") and ns.Art.Apply(tex, "forge") then
		tex:SetTexCoord(box[1] / ATLAS, box[3] / ATLAS, box[2] / ATLAS, box[4] / ATLAS)
		return true
	end
	tex:SetColorTexture(1, 1, 1, 0.35)
	return false
end

local Screen = {}
Screen.__index = Screen

-- A screen to play effects on. barAnchor: what bars hang under (the alerts' socket row).
function FX.NewScreen(parent, barAnchor)
	return setmetatable({ parent = parent, barAnchor = barAnchor, items = {}, order = 0 }, Screen)
end

function Screen:H()
	local h = self.parent:GetHeight()
	if not h or h <= 0 then h = 768 end
	return h
end

---------------------------------------------------------------------------
-- Builders: one frame per alert and kind, kept for reuse.

local BUILD = {}

function BUILD.shout(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f:SetSize(10, 10)
	f.text = f:CreateFontString(nil, "OVERLAY")
	f.text:SetPoint("CENTER")
	f.glow = f:CreateFontString(nil, "ARTWORK")
	f.glow:SetPoint("CENTER", 0, -1)
	return f
end

function BUILD.bar(S)
	local piece = ns.Art.UNIT.cast
	local f = CreateFrame("Frame", nil, S.parent)
	f.fill = CreateFrame("StatusBar", nil, f)
	f.fill:SetMinMaxValues(0, 1)
	local white = ns.Art.Path("castFillWhite")
	f.fill:SetStatusBarTexture(white or ns.Art.Path("castFill") or "Interface\\Buttons\\WHITE8X8")
	local bg = f.fill:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.02, 0.015, 0.01, 0.95)
	f.art = CreateFrame("Frame", nil, f)
	f.art:SetPoint("TOPLEFT")
	f.art:SetFrameLevel(f.fill:GetFrameLevel() + 3)
	local extra = ns.Art.DrawSliced(f.art, "cast", BAR_WIDTH, 1) or 0
	f:SetSize(f.art:GetWidth() or BAR_WIDTH, piece[4])
	f.fill:SetPoint("TOPLEFT", f, "TOPLEFT", piece.bar[1], -piece.bar[2])
	f.fill:SetSize(piece.bar[3] + extra, piece.bar[4])
	f.label = f.art:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(f.label, "body", 10, "OUTLINE")
	f.label:SetPoint("LEFT", f.fill, "LEFT", 4, 0)
	f.label:SetTextColor(1, 0.95, 0.85)
	f.time = f.art:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(f.time, "body", 10, "OUTLINE")
	f.time:SetPoint("RIGHT", f.fill, "RIGHT", -3, 0)
	f.time:SetTextColor(1, 0.92, 0.78)
	return f
end

function BUILD.edge(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f:SetAllPoints(S.parent)
	f.sides = {}
	local u0, v0, u1, v1 = EDGE[1] / ATLAS, EDGE[2] / ATLAS, EDGE[3] / ATLAS, EDGE[4] / ATLAS
	for _, side in ipairs({ "top", "bottom", "left", "right" }) do
		local t = f:CreateTexture(nil, "OVERLAY")
		Atlas(t, EDGE)
		t:SetBlendMode("ADD")
		-- The fade runs from the screen's edge inward on every side.
		if side == "bottom" then t:SetTexCoord(u0, u1, v1, v0)
		elseif side == "left" then t:SetTexCoord(u0, v0, u1, v0, u0, v1, u1, v1)
		elseif side == "right" then t:SetTexCoord(u0, v1, u1, v1, u0, v0, u1, v0) end
		f.sides[side] = t
	end
	return f
end

function BUILD.vignette(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f:SetAllPoints(S.parent)
	f.tex = f:CreateTexture(nil, "OVERLAY")
	f.tex:SetAllPoints()
	Atlas(f.tex, VIGNETTE)
	return f
end

function BUILD.sigil(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	if not ns.Art.Apply(f.tex, "auraRing") then f.tex:SetColorTexture(1, 1, 1, 0.2) end
	f.tex:SetBlendMode("ADD")
	f.angle = 0
	return f
end

function BUILD.cursor(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f.tex = f:CreateTexture(nil, "OVERLAY")
	f.tex:SetAllPoints()
	if not ns.Art.Apply(f.tex, "auraRing") then f.tex:SetColorTexture(1, 1, 1, 0.2) end
	f.tex:SetBlendMode("ADD")
	return f
end

---------------------------------------------------------------------------
-- Placing and tinting, when an effect starts (and when the screen changes size).

local PLACE = {}

function PLACE.shout(S, f, item)
	local H = S:H()
	f:ClearAllPoints()
	f:SetPoint("CENTER", S.parent, "CENTER", 0, H * SHOUT_Y)
	local size = math.max(8, math.floor(H * SHOUT_SIZE))
	ns.Fonts.Set(f.text, "title", size, "OUTLINE")
	ns.Fonts.Set(f.glow, "title", size, "THICKOUTLINE")
	local c = item.color
	f.text:SetText(item.label)
	f.text:SetTextColor(0.75 + c[1] * 0.25, 0.75 + c[2] * 0.25, 0.75 + c[3] * 0.25)
	f.glow:SetText(item.label)
	f.glow:SetTextColor(c[1], c[2], c[3], 0.7)
end

function PLACE.bar(S, f, item)
	local c = item.color
	f.fill:SetStatusBarColor(c[1], c[2], c[3], 1)
	f.label:SetText(item.label)
	f:SetScale(S.barScale or 1)
end

function PLACE.edge(S, f, item)
	local depth = S:H() * EDGE_DEPTH
	local c = item.color
	for side, t in pairs(f.sides) do
		t:ClearAllPoints()
		if side == "top" then
			t:SetPoint("TOPLEFT") t:SetPoint("TOPRIGHT") t:SetHeight(depth)
		elseif side == "bottom" then
			t:SetPoint("BOTTOMLEFT") t:SetPoint("BOTTOMRIGHT") t:SetHeight(depth)
		elseif side == "left" then
			t:SetPoint("TOPLEFT") t:SetPoint("BOTTOMLEFT") t:SetWidth(depth)
		else
			t:SetPoint("TOPRIGHT") t:SetPoint("BOTTOMRIGHT") t:SetWidth(depth)
		end
		t:SetVertexColor(c[1], c[2], c[3])
	end
end

function PLACE.vignette(S, f, item)
	local c = item.color
	f.tex:SetVertexColor(c[1], c[2], c[3])
end

function PLACE.sigil(S, f, item)
	local H = S:H()
	f:ClearAllPoints()
	f:SetPoint("CENTER", S.parent, "CENTER", 0, H * SIGIL_Y)
	f:SetSize(H * SIGIL_W, H * SIGIL_W * SIGIL_SQUASH)
	local c = item.color
	f.tex:SetVertexColor(c[1], c[2], c[3])
end

function PLACE.cursor(S, f, item)
	local s = S:H() * CURSOR_SIZE
	f:SetSize(s, s)
	local c = item.color
	f.tex:SetVertexColor(c[1], c[2], c[3])
end

---------------------------------------------------------------------------

-- Start (or keep going) one effect of one alert. info: { color = {r,g,b}, label, from, untilT }.
function Screen:Start(id, kind, info)
	if not BUILD[kind] then return end
	local key = id .. ":" .. kind
	local item = self.items[key]
	local now = GetTime()
	if not item then
		self.order = self.order + 1
		item = { kind = kind, id = id, order = self.order }
		self.items[key] = item
	end
	if not item.frame then item.frame = BUILD[kind](self) end
	local fresh = not item.on
	item.on, item.stopping = true, nil
	item.color, item.label = info.color, info.label or ""
	item.from, item.untilT = info.from or now, info.untilT
	if fresh then
		item.start = now
		item.frame:SetAlpha(0)
		item.frame:Show()
	end
	PLACE[kind](self, item.frame, item)
end

function Screen:Stop(id, kind)
	local item = self.items[id .. ":" .. kind]
	if item and item.on and not item.stopping then item.stopping = GetTime() end
end

function Screen:StopAll(id, instant)
	for _, item in pairs(self.items) do
		if item.id == id then
			if instant then
				item.on, item.stopping = false, nil
				if item.frame then item.frame:Hide() end
			elseif item.on and not item.stopping then
				item.stopping = GetTime()
			end
		end
	end
end

-- Which kinds an alert has running here.
function Screen:Running(id)
	local kinds = {}
	for _, item in pairs(self.items) do
		if item.id == id and item.on and not item.stopping then kinds[item.kind] = true end
	end
	return kinds
end

local ANIMATE = {}

-- Returns the alpha before any stop fade; false: done (a one-shot that has finished).
function ANIMATE.shout(S, f, item, now)
	local t = now - item.start
	if t >= SHOUT_FOR then return false end
	local pop = t < 0.22 and (1.6 - 0.6 * Out(t / 0.22)) or 1
	local H = S:H()
	f:SetScale(pop)
	f:ClearAllPoints()
	f:SetPoint("CENTER", S.parent, "CENTER", 0, H * SHOUT_Y / pop)
	local a = math.min(1, t / 0.12)
	if t > SHOUT_FOR - 0.6 then a = a * (SHOUT_FOR - t) / 0.6 end
	f.glow:SetAlpha(0.55 + 0.25 * math.sin(now * 9))
	return a
end

function ANIMATE.bar(S, f, item, now, slot)
	f:ClearAllPoints()
	local anchor = S.barAnchor or S.parent
	f:SetPoint("TOP", anchor, S.barAnchor and "BOTTOM" or "CENTER", 0, -(S.barGap or 30) / (S.barScale or 1) - (slot - 1) * BAR_PITCH)
	if item.untilT and item.untilT > item.from then
		local left = math.max(0, item.untilT - now)
		f.fill:SetValue(left / (item.untilT - item.from))
		f.time:SetText(left < 1 and ("%.1f"):format(left) or ("%d"):format(math.ceil(left)))
	else
		f.fill:SetValue(1)
		f.time:SetText("")
	end
	return math.min(1, (now - item.start) / 0.15)
end

function ANIMATE.edge(S, f, item, now)
	local fade = math.min(1, (now - item.start) / 0.2)
	return fade * (0.55 + 0.45 * math.sin((now - item.start) * 2 * math.pi / 1.8 + 1.57))
end

function ANIMATE.vignette(S, f, item, now)
	local t = now - item.start
	if t >= 1.6 then return false end
	if t < 0.08 then return t / 0.08 * 0.9 end
	local a = 0.25 + 0.65 * math.exp(-(t - 0.08) * 5)
	if t > 0.7 then a = a * math.max(0, 1 - (t - 0.7) / 0.9) end
	return a
end

function ANIMATE.sigil(S, f, item, now)
	local dt = now - (item.last or now)
	item.last = now
	f.angle = (f.angle + dt * 1.1) % (2 * math.pi)
	f.tex:SetRotation(f.angle)
	local fade = math.min(1, (now - item.start) / 0.3)
	return fade * (0.75 + 0.25 * math.sin(now * 3))
end

function ANIMATE.cursor(S, f, item, now)
	f:ClearAllPoints()
	if S.parent == UIParent and GetCursorPosition then
		local x, y = GetCursorPosition()
		local scale = UIParent:GetEffectiveScale()
		f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
	else
		f:SetPoint("CENTER", S.parent, "CENTER", S:H() * 0.32, S:H() * 0.12)
	end
	local fade = math.min(1, (now - item.start) / 0.2)
	return fade * (0.6 + 0.4 * math.sin(now * 8))
end

function Screen:Update(now)
	local bars = {}
	for _, item in pairs(self.items) do
		if item.on and item.kind == "bar" then bars[#bars + 1] = item end
	end
	table.sort(bars, function(a, b) return a.order < b.order end)
	local slotOf = {}
	for i, item in ipairs(bars) do slotOf[item] = i end
	for _, item in pairs(self.items) do
		if item.on then
			local f = item.frame
			local a = ANIMATE[item.kind](self, f, item, now, slotOf[item])
			if a == false then
				item.on, item.stopping = false, nil
				f:Hide()
			else
				if item.stopping then
					local left = 1 - (now - item.stopping) / FADE
					if left <= 0 then
						item.on, item.stopping = false, nil
						f:Hide()
						left = 0
					end
					a = a * math.max(0, left)
				end
				f:SetAlpha(a)
			end
		end
	end
end

-- Size changed (UI scale, the Forge's stage): place everything that is running again.
function Screen:Relayout()
	for _, item in pairs(self.items) do
		if item.on and item.frame then PLACE[item.kind](self, item.frame, item) end
	end
end

FX.KINDS = { shout = true, bar = true, edge = true, vignette = true, sigil = true, cursor = true }

-- The alert's colour as r, g, b.
function FX.Color(a)
	local c = ns.AlertData.COLORS[a.show and a.show.color or "ice"] or ns.AlertData.COLORS.ice
	return { c[1], c[2], c[3] }
end
