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
--   sigil     a D3 ground rune (four styles) turning on the ground under you: its texture
--             coordinates turn inside a squashed frame, so it spins flat at any speed
--   shockwave a ring of light and dust thrown out across the floor, once
--   pillar    a column of light on you, its streaks running down
--   orbit     embers circling you, dimmer and smaller on the far side
--   cursor    a ring of light following the mouse
-- The alert socket itself is Alerts.lua's (it can be moved); globe looks, the statues and the
-- bar socket's light are other modules' (Alerts.lua turns them on).

local ATLAS = 1024
local VIGNETTE = { 640, 0, 768, 128 }
local EDGE = { 784, 0, 912, 128 }
local SHOUT_Y, SHOUT_SIZE, SHOUT_FOR = 0.30, 0.052, 2.6
local BAR_PITCH = 22 -- art pixels between stacked bars
local BAR_WIDTH = 260
-- Where you stand: your character's feet, as a share of the screen's height below its middle.
local FEET_Y = -0.13
local SIGIL_W, SIGIL_TURN = 0.42, 8 -- its width; seconds a turn
local SHOCK_W, SHOCK_FOR = 0.62, 0.9
local PILLAR_W, PILLAR_FPS = 0.17, 16
local ORBIT_RX, ORBIT_RY, ORBIT_Y, ORBIT_MOTES, ORBIT_SPEED = 0.12, 0.035, -0.05, 7, 2.2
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

-- A flipbook cell: sheet slot, the cell's top left and size in a 1024 x 2048 sheet.
local SHEET_W, SHEET_H = 1024, 2048
local function Cell(tex, x, y, w, h)
	tex:SetTexCoord(x / SHEET_W, (x + w) / SHEET_W, y / SHEET_H, (y + h) / SHEET_H)
end

local function Sheet(tex, slot)
	if ns.Art.Require(slot) and ns.Art.Apply(tex, slot) then
		tex:SetBlendMode("ADD")
		return true
	end
	tex:SetColorTexture(1, 1, 1, 0.1)
	return false
end

-- Two textures crossfaded between neighbouring frames, so slow turns don't step.
local function Pair(f, slot)
	f.a = f:CreateTexture(nil, "ARTWORK")
	f.b = f:CreateTexture(nil, "ARTWORK", nil, 1)
	for _, t in ipairs({ f.a, f.b }) do
		t:SetAllPoints()
		Sheet(t, slot)
	end
end

-- Addon art draws over the world, so a ring on the ground would cross your legs: a mask fixed
-- to the frame (Art/alert-ground-mask.png) fades its far half where you stand.
local function GroundMask(f, tex)
	if not (f.CreateMaskTexture and ns.Art.Require("alertGroundMask") and ns.Art.Path("alertGroundMask")) then return end
	pcall(function()
		local mask = f:CreateMaskTexture()
		mask:SetTexture(ns.Art.Path("alertGroundMask"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(f)
		tex:AddMaskTexture(mask)
	end)
end

function BUILD.sigil(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	f.tex:SetBlendMode("ADD")
	GroundMask(f, f.tex)
	return f
end

function BUILD.shockwave(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	Sheet(f.tex, "alertShock")
	GroundMask(f, f.tex)
	return f
end

function BUILD.pillar(S)
	local f = CreateFrame("Frame", nil, S.parent)
	Pair(f, "alertPillar")
	return f
end

function BUILD.orbit(S)
	local f = CreateFrame("Frame", nil, S.parent)
	f:SetAllPoints(S.parent)
	f.motes = {}
	for i = 1, ORBIT_MOTES do
		local m = f:CreateTexture(nil, "OVERLAY")
		if not ns.Art.Apply(m, "mote") then m:SetColorTexture(1, 1, 1, 0.6) end
		m:SetBlendMode("ADD")
		f.motes[i] = m
	end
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

-- Where your feet are and how big things look there, as the camera sees them now: feetY (UI
-- units from the screen's middle) and k (size against the default), or nil in first person.
-- On your screen both follow the camera's distance: feet sit ground.feet / distance screen
-- heights below the middle (the camera aims at your middle), and things shrink as 1 / distance.
-- "Fit to me" (Alerts.lua) measures ground.feet and ground.scale. On the Forge's stage, fixed.
local REF_DISTANCE = 15
FX.REF_DISTANCE = REF_DISTANCE

function FX.CameraDistance()
	local ok, d = pcall(GetCameraZoom)
	if ok and type(d) == "number" and not ns.Secret(d) then return d end
	return nil
end

local function Ground(S)
	local H = S:H()
	if S.parent ~= UIParent then return H * FEET_Y, 1 end
	local g = ns.DB().alerts.ground or {}
	local d = FX.CameraDistance() or REF_DISTANCE
	if d < 1.2 then return nil end
	d = math.max(d, 1.5)
	return -H * (g.feet or -FEET_Y * REF_DISTANCE) / d, (g.scale or 1) * REF_DISTANCE / d
end
FX.Ground = Ground

-- Sizes and places a ground effect for this frame; false when there's no ground to show it on.
local function Feet(S, f, w, h, anchor, below)
	local feet, k = Ground(S)
	if not feet then return false end
	local y = feet - (below or 0) * k
	if f.atY ~= y or f.atW ~= w * k or f.atH ~= h * k then -- only when the camera moved
		f.atY, f.atW, f.atH = y, w * k, h * k
		f:ClearAllPoints()
		f:SetPoint(anchor or "CENTER", S.parent, "CENTER", 0, y)
		f:SetSize(w * k, h * k)
	end
	return true, k
end

local function Color(texs, c, k)
	k = k or 1
	for _, t in ipairs(texs) do t:SetVertexColor(c[1] * k, c[2] * k, c[3] * k) end
end

function PLACE.sigil(S, f, item)
	local st = ns.AlertData.SIGIL_BY_KEY[item.style or "runes"] or ns.AlertData.SIGIL_STYLES[1]
	if f.style ~= st.key then
		f.style = st.key
		-- Clamped to black: the texture turns inside its frame, and nothing may wrap in.
		if ns.Art.Require(st.slot) and ns.Art.Path(st.slot) then
			f.tex:SetTexture(ns.Art.Path(st.slot), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		else
			f.tex:SetColorTexture(1, 1, 1, 0.1)
		end
		f.tex:SetBlendMode("ADD")
	end
	Color({ f.tex }, item.color)
end

function PLACE.shockwave(S, f, item)
	Color({ f.tex }, item.color)
end

function PLACE.pillar(S, f, item)
	Color({ f.a, f.b }, item.color)
end

function PLACE.orbit(S, f, item)
	Color(f.motes, item.color)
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
	-- An alert faded by a hidden value draws inside its gate frame (Alerts.lua Gate).
	local parent = info.gate or self.parent
	if item.frame:GetParent() ~= parent then item.frame:SetParent(parent) end
	local fresh = not item.on
	item.on, item.stopping = true, nil
	item.color, item.label, item.style = info.color, info.label or "", info.style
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

-- Frame pos (fractional) of a loop of n frames into the pair, crossfaded.
local function Crossfade(f, pos, n, cellOf)
	local i = math.floor(pos) % n
	local k = pos - math.floor(pos)
	cellOf(f.a, i)
	cellOf(f.b, (i + 1) % n)
	f.a:SetAlpha(1 - k)
	f.b:SetAlpha(k)
end

-- The sheets (tools/build_alert_fx.py): the shockwave 2 x 8 cells of 512x256, the pillar 4 x 4
-- of 256x512, both 1024x2048. (The sigils are single textures, turned: tools/build_alert_d3fx.py.)
local function ShockCell(tex, i) Cell(tex, (i % 2) * 512, math.floor(i / 2) * 256, 512, 256) end
local function PillarCell(tex, i) Cell(tex, (i % 4) * 256, math.floor(i / 4) * 512, 256, 512) end

-- The texture's coordinates turned by angle about its middle: the circle spins flat inside its
-- squashed frame, so it stays on the ground.
local function Turn(tex, angle)
	local c, s = math.cos(angle), math.sin(angle)
	local function P(x, y) return 0.5 + x * c - y * s, 0.5 + x * s + y * c end
	local ulx, uly = P(-0.5, -0.5)
	local llx, lly = P(-0.5, 0.5)
	local urx, ury = P(0.5, -0.5)
	local lrx, lry = P(0.5, 0.5)
	tex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry)
end

function ANIMATE.sigil(S, f, item, now)
	local w = S:H() * SIGIL_W
	if not Feet(S, f, w, w * 0.45) then return 0 end
	local t = now - item.start
	Turn(f.tex, t / SIGIL_TURN * 2 * math.pi)
	local fade = math.min(1, t / 0.4)
	return fade * (0.85 + 0.15 * math.sin(now * 2.4))
end

function ANIMATE.shockwave(S, f, item, now)
	local t = now - item.start
	if t >= SHOCK_FOR then return false end
	local w = S:H() * SHOCK_W
	if not Feet(S, f, w, w / 2) then return 0 end
	ShockCell(f.tex, math.min(15, math.floor(t / SHOCK_FOR * 16)))
	return 1
end

function ANIMATE.pillar(S, f, item, now)
	-- The pool at the column's foot sits on your feet.
	local w = S:H() * PILLAR_W
	if not Feet(S, f, w, w * 2, "BOTTOM", w * 0.16) then return 0 end
	local t = now - item.start
	Crossfade(f, t * PILLAR_FPS, 16, PillarCell)
	return math.min(1, t / 0.35)
end

function ANIMATE.orbit(S, f, item, now)
	local H = S:H()
	local feet, k = Ground(S)
	if not feet then return 0 end
	local mid = feet + (ORBIT_Y - FEET_Y) * H * k -- your middle, above your feet
	local t = now - item.start
	for i, m in ipairs(f.motes) do
		local a = t * ORBIT_SPEED + i * 2 * math.pi / #f.motes
		local near = math.sin(a) -- 1 in front of you, -1 behind
		local size = H * (0.022 + 0.012 * near) * k
		m:ClearAllPoints()
		m:SetPoint("CENTER", S.parent, "CENTER", H * ORBIT_RX * k * math.cos(a), mid - H * ORBIT_RY * k * near)
		m:SetSize(size, size)
		-- Behind you (the far side, crossing your middle) it all but vanishes.
		local hidden = near < 0 and math.abs(math.cos(a)) < 0.3
		m:SetAlpha(hidden and 0.08 or (0.55 + 0.45 * near))
	end
	return math.min(1, t / 0.3)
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

FX.KINDS = { shout = true, bar = true, edge = true, vignette = true, sigil = true, cursor = true,
	shockwave = true, pillar = true, orbit = true }

-- The alert's colour as r, g, b.
function FX.Color(a)
	local c = ns.AlertData.COLORS[a.show and a.show.color or "ice"] or ns.AlertData.COLORS.ice
	return { c[1], c[2], c[3] }
end
