SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Raid = ns.Raid or {}
local R = ns.Raid

-- Raid frames: everyone in a raid or battleground, in one of three looks of our own (D3 never
-- had raid frames; tools/build_raid_art.py draws the pieces in its materials): Forged bars
-- (iron-rimmed glass bars), Liquid cells (square sockets the health rises in) and Slate (flat,
-- a gold hairline). The party frames keep 5-man groups; these show only in a raid.
--
-- The members come from Blizzard's secure group headers, which pick, sort and place unit buttons
-- themselves, in combat too: by group (a block per group), by role (tanks, healers, damage, no
-- role), by class, or all in one block, sorted by raid order or name. A block of tanks (main
-- tanks and players marked tank) with their targets, and a block of pets, sit apart with movers
-- of their own. Settings that move or resize buttons wait for the end of combat.
--
-- As on the party frames, secret values go straight to widgets that take them (StatusBars,
-- SetFormattedText, SetAlphaFromBoolean), and the client's aura containers draw debuffs, the
-- dispel glow and the buff watch (your heals over time and shields on each member).

local RANGE_ALPHA = 0.4
local RANGE_EVERY = 0.2
local TARGET_EVERY = 0.25 -- the tank block's targets, polled (no event for raidNtarget)
local READY_LINGER = 6
local LABEL_H = 14 -- a block's label above it
local WATCH_MAX = 4
local WHITE = "Interface\\Buttons\\WHITE8X8"
local LEADER_ICON = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local ASSIST_ICON = "Interface\\GroupFrame\\UI-Group-AssistantIcon"

-- The looks: default size, what the frame is made of, where things go.
local STYLES = {
	forged = { w = 112, h = 26, rim = "forged", gold = "forgedGold", vertical = false },
	cells = { w = 62, h = 46, rim = "cell", gold = "cellGold", vertical = true },
	slate = { w = 104, h = 22, rim = nil, vertical = false },
}
R.STYLE_ORDER = { "forged", "cells", "slate" }
R.STYLE_NAMES = { forged = "Forged bars", cells = "Liquid cells", slate = "Slate" }

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local ROLES = { "TANK", "HEALER", "DAMAGER", "NONE" }
local ROLE_LABELS = { TANK = "Tanks", HEALER = "Healers", DAMAGER = "Damage", NONE = "No role" }

-- Settings per raid size: profile.raid holds the shared settings, and raid.sizes[n] a size's own
-- copy (Options > Raid > Settings for). A raid uses its size's copy when it has one: the
-- instance's size (Warsong Gulch 10, Alterac Valley 40, Molten Core 40), or how many are in
-- the raid outside an instance. Outside a raid the stand-ins show the size picked in Options.
R.SIZES = { 5, 10, 15, 20, 25, 40 }

local function Bracket(n)
	if not n or n <= 0 then return nil end
	for _, size in ipairs(R.SIZES) do
		if n <= size then return size end
	end
	return 40
end

local function Base()
	return ns.DB().raid
end

-- The size whose settings are in use: the raid's, or (outside one) the one being edited.
function R.ActiveSize()
	if IsInRaid() then
		local _, kind, _, _, maxPlayers = GetInstanceInfo()
		if kind and kind ~= "none" and type(maxPlayers) == "number" and maxPlayers > 5 then
			return Bracket(maxPlayers)
		end
		return Bracket(GetNumGroupMembers())
	end
	return R.editSize
end

-- A size's own settings, or nil when it uses the shared ones.
function R.Own(size)
	local own = size and Base().sizes and Base().sizes[size]
	if own and not getmetatable(own) then
		-- Settings added after the copy was made read their defaults.
		setmetatable(own, { __index = ns.DEFAULTS.profile.raid })
	end
	return own
end

local function Opt()
	return R.Own(R.ActiveSize()) or Base()
end

-- The settings Options is editing: the picked size's own, else the shared ones.
function R.Edit()
	return R.Own(R.editSize) or Base()
end

local function Copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for k, v in pairs(value) do out[k] = Copy(v) end
	return out
end

-- Gives a size settings of its own, starting from the shared ones; off returns it to them.
function R.SetOwn(size, on)
	local base = Base()
	if on then
		base.sizes = base.sizes or {}
		if base.sizes[size] then return end
		local own = {}
		for k, v in pairs(base) do
			if k ~= "sizes" and k ~= "enabled" then own[k] = Copy(v) end
		end
		base.sizes[size] = own
	elseif base.sizes then
		base.sizes[size] = nil
	end
end

-- Options picked a size to edit (nil: the shared settings).
function R.SetEditSize(size)
	R.editSize = size
	R.SizeChanged()
end

-- Lays out again when the size in use changes (a raid filling up, a new instance).
function R.SizeChanged()
	local size = R.ActiveSize()
	local key = (size or 0) .. ":" .. (R.Own(size) and 1 or 0)
	if key == R.lastSizeKey then return end
	R.lastSizeKey = key
	if R.ApplySettings then R.ApplySettings() end
end

local function Secret(value)
	return issecretvalue and issecretvalue(value) or false
end

local function Readable(value)
	return value ~= nil and not Secret(value)
end

local function Bool(value)
	if Secret(value) then return false end
	return value and true or false
end

function R.Style()
	local style = Opt().style
	return STYLES[style] and style or "forged"
end

-- The current look's frame size (Options > Raid > Frames: width and height, kept per look).
function R.Size()
	local style, opt = R.Style(), Opt()
	local s = opt.size and opt.size[style]
	local base = STYLES[style]
	local w = math.floor((s and s.w or base.w) + 0.5)
	local h = math.floor((s and s.h or base.h) + 0.5)
	return w, h
end

-- What Dress last laid a view out for; a change redresses on the next update.
function R.DressKey()
	local w, h = R.Size()
	local opt = Opt()
	return table.concat({ R.Style(), w, h, opt.subScale or 0.8, opt.nameSize or 11, opt.roleIcon ~= false and 1 or 0, opt.power or "healers" }, ":")
end

function R.Enabled()
	return Base().enabled and true or false
end

---------------------------------------------------------------------------
-- Stand-ins (Options > Raid > Preview, and while frames are unlocked outside a raid): a 20-player
-- raid in its groups, with every state the frames show.

local PREVIEW = {
	{ "Talickk", "WARRIOR", "TANK", 1, 0.94, leader = true, aggro = 3, mark = 8, absorb = 0.12 },
	{ "Lysandra", "PRIEST", "HEALER", 1, 0.81, watch = { 1, 2 } },
	{ "Thessa", "MAGE", "DAMAGER", 1, 1 },
	{ "Gorrim", "ROGUE", "DAMAGER", 1, 0, state = "dead" },
	{ "Ashka", "SHAMAN", "DAMAGER", 1, 0.66, ready = "waiting" },
	{ "Brontar", "DRUID", "TANK", 2, 0.58, assist = true, mark = 7, aggro = 2, watch = { 1 } },
	{ "Veyl", "PALADIN", "HEALER", 2, 0.72, heal = 0.15 },
	{ "Pell", "HUNTER", "DAMAGER", 2, 0.15, debuff = "Magic" },
	{ "Durn", "WARRIOR", "DAMAGER", 2, 0.9 },
	{ "Kaelis", "WARLOCK", "DAMAGER", 2, 1 },
	{ "Moraxx", "DRUID", "HEALER", 3, 1 },
	{ "Sorrow", "WARLOCK", "DAMAGER", 3, 0.55, debuff = "Curse" },
	{ "Ibbit", "MAGE", "DAMAGER", 3, 0, state = "offline" },
	{ "Nym", "HUNTER", "DAMAGER", 3, 0.84 },
	{ "Ragna", "SHAMAN", "DAMAGER", 3, 1, ready = "notready" },
	{ "Quill", "PRIEST", "HEALER", 4, 0.38, far = true },
	{ "Ollo", "ROGUE", "DAMAGER", 4, 0.28, debuff = "Poison" },
	{ "Fennick", "MAGE", "DAMAGER", 4, 1 },
	{ "Zara", "WARLOCK", "NONE", 4, 0.96, far = true },
	{ "Hask", "HUNTER", "DAMAGER", 4, 0.73 },
}
-- Groups 5 to 8, for the 25 and 40 sizes.
do
	local names = { "Brannoc", "Elowen", "Mirrik", "Saela", "Torvak", "Ysolde", "Grent", "Halvi", "Corwin", "Nessa",
		"Ulric", "Tamsin", "Orla", "Vex", "Juno", "Rurik", "Ilsa", "Dorn", "Faye", "Kester" }
	local classes = { "WARRIOR", "PRIEST", "MAGE", "ROGUE", "HUNTER", "PALADIN", "WARLOCK", "DRUID", "SHAMAN", "MAGE" }
	local roles = { WARRIOR = "DAMAGER", PRIEST = "HEALER", PALADIN = "HEALER", DRUID = "HEALER" }
	local health = { 1, 0.86, 0.64, 1, 0.92, 0.45, 1, 0.78, 1, 0.33 }
	for i, name in ipairs(names) do
		local class = classes[(i - 1) % #classes + 1]
		PREVIEW[#PREVIEW + 1] = { name, class, roles[class] or "DAMAGER", 4 + math.ceil(i / 5), health[(i - 1) % #health + 1] }
	end
end

-- How many stand-ins show: the size being edited, else twenty.
local function PreviewCount()
	return R.ActiveSize() or 20
end

local PREVIEW_TARGETS = { { "Onyxia", 0.62, mark = 8 }, { "Onyxian Whelp", 0.3 } }
local PREVIEW_PETS = { { "Wolf", "HUNTER", 0.8 }, { "Imp", "WARLOCK", 1 }, { "Voidwalker", "WARLOCK", 0.45 } }

local function PV(b)
	return b.pv
end

---------------------------------------------------------------------------
-- Colours

local DISPEL_COLORS = {
	None = { 0.8, 0.1, 0.08 },
	Magic = { 0.2, 0.6, 1.0 },
	Curse = { 0.6, 0.0, 1.0 },
	Disease = { 0.6, 0.4, 0.0 },
	Poison = { 0.0, 0.6, 0.0 },
	Bleed = { 0.6, 0.0, 0.1 },
}

local function ColorMap()
	local map = {}
	for key, c in pairs(DISPEL_COLORS) do
		map[key] = CreateColor and CreateColor(c[1], c[2], c[3]) or { r = c[1], g = c[2], b = c[3] }
	end
	return map
end

local function GlobeRed()
	local c = ns.Globes and ns.Globes.HEALTH_COLOR or { 0.86, 0.07, 0.05 }
	return c[1], c[2], c[3]
end

local function ClassColorOf(class)
	if Readable(class) then
		local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
		if c then return c end
	end
	if Secret(class) and C_ClassColor and C_ClassColor.GetClassColor then
		local ok, color = pcall(C_ClassColor.GetClassColor, class)
		if ok then return color end
	end
	return nil
end

local function ClassOf(b)
	local pv = PV(b)
	if pv then return pv.class end
	if b.isTarget then
		if not Bool(UnitIsPlayer(b.unit)) then return nil end
	end
	return select(2, UnitClass(b.unit))
end

local TARGET_COLORS = { friend = { 0.13, 0.45, 0.16 }, neutral = { 0.85, 0.62, 0.18 }, tapped = { 0.45, 0.45, 0.45 } }

local function HealthColorOf(b)
	local opt = Opt()
	if b.isPet and opt.healthColor ~= "dark" then
		local pv = PV(b)
		local c = ClassColorOf(pv and pv.class or (b.unit and select(2, UnitClass(b.unit))))
		if c and Readable(c.r) then return c.r * 0.7, c.g * 0.7, c.b * 0.7 end
		return GlobeRed()
	end
	if b.isTarget and not PV(b) and not Bool(UnitIsPlayer(b.unit)) then
		if Bool(UnitIsTapDenied and UnitIsTapDenied(b.unit)) then return unpack(TARGET_COLORS.tapped) end
		if Bool(UnitIsFriend("player", b.unit)) then return unpack(TARGET_COLORS.friend) end
		local reaction = UnitReaction("player", b.unit)
		if Readable(reaction) and reaction == 4 then return unpack(TARGET_COLORS.neutral) end
		return GlobeRed()
	end
	if b.isTarget and PV(b) then return GlobeRed() end
	if opt.healthColor == "globe" then return GlobeRed() end
	if opt.healthColor == "dark" then return 0.22, 0.2, 0.19 end
	local c = ClassColorOf(ClassOf(b))
	if c and Readable(c.r) and Readable(c.g) and Readable(c.b) then return c.r, c.g, c.b end
	return GlobeRed()
end

local function PowerColorOf(token, powerType)
	local colors = ns.Globes and ns.Globes.POWER_COLORS
	local c = Readable(token) and colors and colors[token]
	if c then return c[1], c[2], c[3] end
	local info = PowerBarColor and ((Readable(token) and PowerBarColor[token]) or (Readable(powerType) and PowerBarColor[powerType]))
	if info and info.r then return info.r, info.g, info.b end
	return 0.18, 0.36, 1.0
end

---------------------------------------------------------------------------
-- Art helpers

local function Coord(tex, key, px, py, pw, ph)
	tex:SetTexCoord(ns.Art.RaidCoord(key, px, py, pw, ph))
end

local function ArtReady()
	if R.artReady == nil then R.artReady = ns.Art.Require("raid") and true or false end
	return R.artReady
end

-- A 9-slice of a raid atlas piece: eight edges and corners plus the middle (unless hollow),
-- stretched over owner with corners of m pixels on screen.
local NINE = {
	{ "TOPLEFT", 0, 0 }, { "TOP", 1, 0 }, { "TOPRIGHT", 2, 0 },
	{ "LEFT", 0, 1 }, { "CENTER", 1, 1 }, { "RIGHT", 2, 1 },
	{ "BOTTOMLEFT", 0, 2 }, { "BOTTOM", 1, 2 }, { "BOTTOMRIGHT", 2, 2 },
}

local function MakeNine(parent, layer, sub, hollow)
	local nine = { parts = {} }
	for i, spec in ipairs(NINE) do
		if not (hollow and spec[1] == "CENTER") then
			local tex = parent:CreateTexture(nil, layer, nil, sub or 0)
			nine.parts[i] = tex
		end
	end
	return nine
end

-- key: the piece; m: the corner size on screen (outset: how far past owner's edges).
local function DressNine(nine, owner, key, m, outset)
	local r = ns.Art.RAID[key]
	local path = ArtReady() and ns.Art.Path("raid")
	local s = r.slice or 6
	local o = outset or 0
	local cols = { { 0, s }, { s, r[3] - 2 * s }, { r[3] - s, s } }
	local rows = { { 0, s }, { s, r[4] - 2 * s }, { r[4] - s, s } }
	for i, spec in ipairs(NINE) do
		local tex = nine.parts[i]
		if tex then
			local cx, cy = cols[spec[2] + 1], rows[spec[3] + 1]
			if path then
				tex:SetTexture(path)
				Coord(tex, key, cx[1], cy[1], cx[2], cy[2])
			else
				tex:SetColorTexture(0.3, 0.28, 0.25, 0.9)
			end
			tex:ClearAllPoints()
			local col, row = spec[2], spec[3]
			-- Corners: fixed m x m; edges stretch between them; the middle fills the rest.
			if col == 0 then
				tex:SetPoint("LEFT", owner, "LEFT", -o, 0)
				tex:SetWidth(m)
			elseif col == 2 then
				tex:SetPoint("RIGHT", owner, "RIGHT", o, 0)
				tex:SetWidth(m)
			else
				tex:SetPoint("LEFT", owner, "LEFT", m - o, 0)
				tex:SetPoint("RIGHT", owner, "RIGHT", -(m - o), 0)
			end
			if row == 0 then
				tex:SetPoint("TOP", owner, "TOP", 0, o)
				tex:SetHeight(m)
			elseif row == 2 then
				tex:SetPoint("BOTTOM", owner, "BOTTOM", 0, -o)
				tex:SetHeight(m)
			else
				tex:SetPoint("TOP", owner, "TOP", 0, -(m - o))
				tex:SetPoint("BOTTOM", owner, "BOTTOM", 0, m - o)
			end
		end
	end
end

local function NineCall(nine, method, ...)
	for _, tex in pairs(nine.parts) do tex[method](tex, ...) end
end

---------------------------------------------------------------------------
-- A member's view: built once per button, dressed for the look in use (Dress), filled by the
-- updates below.

local function Text(parent, role, size, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	ns.Fonts.Set(fs, role, size, "OUTLINE")
	fs:SetShadowColor(0, 0, 0, 1)
	fs:SetShadowOffset(1, -1)
	fs:SetWordWrap(false)
	return fs
end

local function Build(b)
	local v = {}
	b.v = v
	-- Everything sits on body, so the range fade (the button's alpha) takes it all.
	local body = CreateFrame("Frame", nil, b)
	body:SetAllPoints()
	body:EnableMouse(false)
	v.body = body

	v.well = MakeNine(body, "BACKGROUND", 0)
	v.slateBg = body:CreateTexture(nil, "BACKGROUND", nil, 1)
	v.slateBg:SetAllPoints()

	-- Health: an invisible StatusBar the client fills (secret values and all), and the liquid
	-- texture shown through a clip that follows its fill, so the art never stretches.
	local bar = CreateFrame("StatusBar", nil, body)
	bar:SetStatusBarTexture(WHITE)
	bar:GetStatusBarTexture():SetAlpha(0)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(1)
	v.health = bar
	local clip = CreateFrame("Frame", nil, bar)
	if clip.SetClipsChildren then clip:SetClipsChildren(true) end
	v.clip = clip
	v.fill = clip:CreateTexture(nil, "ARTWORK")
	v.fill:SetAllPoints(bar)

	-- Heals on the way and shields, after the health's edge, inside the bar's own rect.
	local over = CreateFrame("Frame", nil, bar)
	over:SetAllPoints(bar)
	if over.SetClipsChildren then over:SetClipsChildren(true) end
	v.overClip = over
	v.heal = CreateFrame("StatusBar", nil, over)
	v.heal:SetStatusBarTexture(WHITE)
	v.heal:SetStatusBarColor(0.45, 1, 0.5, 0.45)
	v.absorb = CreateFrame("StatusBar", nil, over)
	v.absorb:SetStatusBarTexture(WHITE)
	v.absorb:SetStatusBarColor(0.9, 0.95, 1, 0.55)

	local power = CreateFrame("StatusBar", nil, body)
	power:SetStatusBarTexture(WHITE)
	power:SetMinMaxValues(0, 1)
	power:SetValue(1)
	v.power = power
	v.powerBg = power:CreateTexture(nil, "BACKGROUND")
	v.powerBg:SetAllPoints()
	v.powerBg:SetColorTexture(0, 0, 0, 0.6)

	local top = CreateFrame("Frame", nil, body)
	top:SetAllPoints()
	top:SetFrameLevel(bar:GetFrameLevel() + 3)
	v.top = top
	v.gloss = top:CreateTexture(nil, "ARTWORK", nil, 1)
	v.rim = MakeNine(top, "ARTWORK", 3, true)
	v.gold = MakeNine(top, "ARTWORK", 4, true)
	v.hair = {}
	for i = 1, 4 do v.hair[i] = top:CreateTexture(nil, "ARTWORK", nil, 3) end

	v.name = Text(top, "body", 11)
	v.hp = Text(top, "body", 9)
	v.status = Text(top, "body", 9)
	v.status:SetTextColor(0.75, 0.7, 0.62)

	v.role = top:CreateTexture(nil, "OVERLAY", nil, 1)
	v.leader = top:CreateTexture(nil, "OVERLAY", nil, 2)
	v.mark = top:CreateTexture(nil, "OVERLAY", nil, 2)
	v.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
	v.ready = top:CreateTexture(nil, "OVERLAY", nil, 3)
	v.corner = top:CreateTexture(nil, "OVERLAY", nil, 1)
	v.select = top:CreateTexture(nil, "OVERLAY", nil, 0) -- slate's target line
	return v
end

local function PlaceText(v, style, w, h, opt)
	local nameSize = math.max(7, math.floor((opt.nameSize or 11) + 0.5))
	ns.Fonts.Set(v.name, "body", nameSize, "OUTLINE")
	ns.Fonts.Set(v.hp, "body", math.max(7, nameSize - 2), "OUTLINE")
	ns.Fonts.Set(v.status, "body", math.max(7, nameSize - 2), "OUTLINE")
	for _, fs in ipairs({ v.name, v.hp, v.status }) do fs:ClearAllPoints() end
	local iconSize = v.iconSize
	if style == "cells" then
		v.name:SetPoint("TOP", v.body, "TOP", 0, -math.floor(h * 0.18))
		v.name:SetWidth(w - 8)
		v.name:SetJustifyH("CENTER")
		v.hp:SetPoint("TOP", v.name, "BOTTOM", 0, -1)
		v.status:SetPoint("TOP", v.name, "BOTTOM", 0, -1)
	else
		local left = (opt.roleIcon ~= false and not v.noRole) and (iconSize + 5) or 5
		local mid = v.powerShown and -1 or 0
		v.name:SetPoint("LEFT", v.body, "LEFT", left, mid)
		v.name:SetPoint("RIGHT", v.body, "RIGHT", -30, mid)
		v.name:SetJustifyH("LEFT")
		v.hp:SetPoint("RIGHT", v.body, "RIGHT", -5, mid)
		v.status:SetPoint("RIGHT", v.body, "RIGHT", -5, mid)
	end
end

-- Lays the view out for the look and size. Out of combat only for the secure buttons (their
-- own size is set by the header; these are our children).
local function Dress(b)
	local v = b.v
	local style, opt = R.Style(), Opt()
	local w, h = R.Size()
	if b.isPet or b.isTarget then
		local k = opt.subScale or 0.8
		w, h = math.floor(w * k + 0.5), math.floor(h * k + 0.5)
	end
	local S = STYLES[style]
	local path = ArtReady() and ns.Art.Path("raid")
	v.style, v.w, v.h = style, w, h
	v.noRole = (b.isPet or b.isTarget) and true or false
	v.iconSize = math.max(8, math.min(math.floor(h * 0.55), 16))

	local powerMode = opt.power or "healers"
	local thick = (style == "slate") and 1 or (style == "cells" and 4 or 3) -- rim thickness on screen
	local inset = (style == "slate") and 1 or thick
	local powerH = math.max(2, math.floor(h * 0.1))
	v.powerH, v.inset = powerH, inset

	-- Well behind the fill.
	if style == "slate" then
		NineCall(v.well, "Hide")
		v.slateBg:Show()
		v.slateBg:SetColorTexture(0.065, 0.055, 0.05, 0.9)
	else
		v.slateBg:Hide()
		DressNine(v.well, v.body, "well", 5, 0)
		NineCall(v.well, "Show")
	end

	-- Health rect, power strip under it.
	local bar = v.health
	bar:ClearAllPoints()
	bar:SetPoint("TOPLEFT", v.body, "TOPLEFT", inset, -inset)
	bar:SetPoint("BOTTOMRIGHT", v.body, "BOTTOMRIGHT", -inset, inset + powerH + 1)
	bar:SetOrientation(S.vertical and "VERTICAL" or "HORIZONTAL")
	v.power:ClearAllPoints()
	v.power:SetPoint("BOTTOMLEFT", v.body, "BOTTOMLEFT", inset, inset)
	v.power:SetPoint("BOTTOMRIGHT", v.body, "BOTTOMRIGHT", -inset, inset)
	v.power:SetHeight(powerH)

	-- The clip follows the fill's edge: right edge (bars) or top edge (cells).
	local tex = bar:GetStatusBarTexture()
	v.clip:ClearAllPoints()
	if S.vertical then
		v.clip:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT")
		v.clip:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT")
		v.clip:SetPoint("TOP", tex, "TOP")
	else
		v.clip:SetPoint("TOPLEFT", bar, "TOPLEFT")
		v.clip:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT")
		v.clip:SetPoint("RIGHT", tex, "RIGHT")
	end
	if path then
		v.fill:SetTexture(path)
		Coord(v.fill, S.vertical and "fillV" or "fillH")
	else
		v.fill:SetTexture(WHITE)
	end

	-- Heals and shields start at the health's edge and run the bar's length.
	for _, sb in ipairs({ v.heal, v.absorb }) do
		sb:ClearAllPoints()
		sb:SetOrientation(S.vertical and "VERTICAL" or "HORIZONTAL")
	end
	if S.vertical then
		v.heal:SetPoint("BOTTOMLEFT", tex, "TOPLEFT")
		v.heal:SetPoint("BOTTOMRIGHT", tex, "TOPRIGHT")
		v.heal:SetHeight(math.max(1, h - 2 * inset - powerH - 1))
		v.absorb:SetPoint("BOTTOMLEFT", v.heal:GetStatusBarTexture(), "TOPLEFT")
		v.absorb:SetPoint("BOTTOMRIGHT", v.heal:GetStatusBarTexture(), "TOPRIGHT")
		v.absorb:SetHeight(math.max(1, h - 2 * inset - powerH - 1))
	else
		v.heal:SetPoint("TOPLEFT", tex, "TOPRIGHT")
		v.heal:SetPoint("BOTTOMLEFT", tex, "BOTTOMRIGHT")
		v.heal:SetWidth(math.max(1, w - 2 * inset))
		v.absorb:SetPoint("TOPLEFT", v.heal:GetStatusBarTexture(), "TOPRIGHT")
		v.absorb:SetPoint("BOTTOMLEFT", v.heal:GetStatusBarTexture(), "BOTTOMRIGHT")
		v.absorb:SetWidth(math.max(1, w - 2 * inset))
	end

	-- Gloss over the glass.
	v.gloss:ClearAllPoints()
	v.gloss:SetPoint("TOPLEFT", bar, "TOPLEFT")
	v.gloss:SetPoint("TOPRIGHT", bar, "TOPRIGHT")
	v.gloss:SetHeight(math.max(2, (h - 2 * inset) * 0.55))
	if path and style ~= "slate" then
		v.gloss:SetTexture(path)
		Coord(v.gloss, "gloss")
		v.gloss:Show()
	else
		v.gloss:Hide()
	end

	-- Rim (forged, cells) or hairline (slate); the gold copy shows on your target.
	if S.rim then
		local m = style == "cells" and 9 or 6
		DressNine(v.rim, v.body, S.rim, m, 0)
		DressNine(v.gold, v.body, S.gold, m, 0)
		NineCall(v.rim, "Show")
		for _, t in ipairs(v.hair) do t:Hide() end
	else
		NineCall(v.rim, "Hide")
		NineCall(v.gold, "Hide")
		local hair = v.hair
		for _, t in ipairs(hair) do
			t:ClearAllPoints()
			t:SetColorTexture(0.62, 0.5, 0.3, 0.95)
			t:Show()
		end
		hair[1]:SetPoint("TOPLEFT"); hair[1]:SetPoint("TOPRIGHT"); hair[1]:SetHeight(1)
		hair[2]:SetPoint("BOTTOMLEFT"); hair[2]:SetPoint("BOTTOMRIGHT"); hair[2]:SetHeight(1)
		hair[3]:SetPoint("TOPLEFT"); hair[3]:SetPoint("BOTTOMLEFT"); hair[3]:SetWidth(1)
		hair[4]:SetPoint("TOPRIGHT"); hair[4]:SetPoint("BOTTOMRIGHT"); hair[4]:SetWidth(1)
	end
	v.select:ClearAllPoints()
	v.select:SetPoint("TOPLEFT", -1, 1)
	v.select:SetPoint("BOTTOMRIGHT", 1, -1)
	v.select:SetColorTexture(1, 0.82, 0.35, 0)
	v.select:SetDrawLayer("ARTWORK", 2)

	-- Icons.
	local icon = v.iconSize
	v.role:ClearAllPoints()
	v.role:SetSize(icon, icon)
	if style == "cells" then
		v.role:SetPoint("BOTTOMLEFT", v.body, "BOTTOMLEFT", inset, inset + powerH + 1)
	else
		v.role:SetPoint("LEFT", v.body, "LEFT", inset + 1, 0)
	end
	v.leader:ClearAllPoints()
	v.leader:SetSize(math.floor(icon * 0.75), math.floor(icon * 0.75))
	v.leader:SetPoint("CENTER", v.body, "TOPLEFT", inset + icon * 0.45, -1)
	v.mark:ClearAllPoints()
	v.mark:SetSize(icon, icon)
	if style == "cells" then
		v.mark:SetPoint("TOPRIGHT", v.body, "TOPRIGHT", -inset - 1, -inset - 1)
	else
		v.mark:SetPoint("CENTER", v.body, "TOP", 0, -1)
	end
	v.ready:ClearAllPoints()
	v.ready:SetSize(icon + 4, icon + 4)
	v.ready:SetPoint("CENTER", v.body, "CENTER")
	v.corner:ClearAllPoints()
	v.corner:SetSize(math.max(8, math.floor(h * 0.4)), math.max(8, math.floor(h * 0.4)))
	v.corner:SetPoint("TOPRIGHT", v.body, "TOPRIGHT", 0, 0)
	if path then
		v.corner:SetTexture(path)
		Coord(v.corner, "corner")
	else
		v.corner:SetColorTexture(1, 1, 1, 1)
	end
	v.corner:SetVertexColor(0.95, 0.15, 0.1)
	v.corner:Hide()

	v.powerShown = nil
	PlaceText(v, style, w, h, opt)
	b.dressedFor = R.DressKey()
end

---------------------------------------------------------------------------
-- Health text: percent, hitpoints or missing (the party frames' formats).

local curves = {}
local function Curve(key, points)
	if curves[key] == nil then
		curves[key] = false
		if C_CurveUtil and C_CurveUtil.CreateCurve then
			local ok, curve = pcall(C_CurveUtil.CreateCurve)
			if ok and curve then
				for _, p in ipairs(points) do pcall(curve.AddPoint, curve, p[1], p[2]) end
				curves[key] = curve
			end
		end
	end
	return curves[key] or nil
end
local FULL_POINTS = { { 0, 1 }, { 0.9995, 1 }, { 1, 0 } }

local function Num(value)
	local f = AbbreviateNumbers or AbbreviateLargeNumbers
	if f then
		local ok, text = pcall(f, value)
		if ok and type(text) ~= "nil" then return text end
	end
	return value
end

-- Hidden at full health, by a curve when health is secret.
local function HideAtFull(fs, unit, health, maxHealth)
	if Readable(health) and Readable(maxHealth) then
		fs:SetAlpha(health >= maxHealth and 0 or 1)
		return
	end
	local curve = UnitHealthPercent and Curve("full", FULL_POINTS)
	local got, alpha = false, nil
	if curve then got, alpha = pcall(UnitHealthPercent, unit, true, curve) end
	if not (got and type(alpha) ~= "nil" and pcall(fs.SetAlpha, fs, alpha)) then fs:SetAlpha(1) end
end

local function SetHealthText(fs, unit, health, maxHealth, pv)
	local mode = Opt().healthText or "missing"
	fs:SetAlpha(1)
	if mode == "none" then
		fs:SetText("")
		return
	end
	if pv then
		if mode == "percent" then
			fs:SetFormattedText("%d%%", math.floor(pv.health * 100 + 0.5))
		elseif mode == "current" then
			fs:SetText(Num(math.floor(pv.health * 4200)))
		else
			fs:SetText(pv.health < 1 and ("-" .. Num(math.floor((1 - pv.health) * 4200))) or "")
		end
		if mode ~= "missing" and pv.health >= 1 and Opt().hideFull ~= false then fs:SetText("") end
		return
	end
	local ok = false
	if mode == "percent" then
		if UnitHealthPercent then
			local curve = CurveConstants and CurveConstants.ScaleTo100
			local got, pct = pcall(UnitHealthPercent, unit, true, curve)
			if got and type(pct) ~= "nil" then
				ok = curve and pcall(fs.SetFormattedText, fs, "%.0f%%", pct) or false
			end
		end
		if not ok and Readable(health) and Readable(maxHealth) and maxHealth > 0 then
			ok = pcall(fs.SetFormattedText, fs, "%.0f%%", health / maxHealth * 100)
		end
		if Opt().hideFull ~= false then HideAtFull(fs, unit, health, maxHealth) end
	elseif mode == "current" then
		ok = pcall(fs.SetFormattedText, fs, "%s", Num(ns.Or(health, 0)))
		if Opt().hideFull ~= false then HideAtFull(fs, unit, health, maxHealth) end
	else
		local missing
		if Readable(health) and Readable(maxHealth) then
			missing = math.max(0, maxHealth - health)
		elseif UnitHealthMissing then
			local got, value = pcall(UnitHealthMissing, unit, true)
			if got then missing = value end
		end
		ok = type(missing) ~= "nil" and pcall(fs.SetFormattedText, fs, "-%s", Num(missing))
		HideAtFull(fs, unit, health, maxHealth)
	end
	if not ok then fs:SetText("") end
end

---------------------------------------------------------------------------
-- Updates

local function Fill(bar, value, maxValue)
	if Readable(maxValue) then
		bar:SetMinMaxValues(0, maxValue > 0 and maxValue or 1)
	else
		pcall(bar.SetMinMaxValues, bar, 0, ns.Or(maxValue, 1))
	end
	if not pcall(bar.SetValue, bar, ns.Or(value, 0)) then bar:SetValue(0) end
end

local STATE_TEXT = { dead = DEAD or "Dead", ghost = "Ghost", offline = PLAYER_OFFLINE or "Offline" }

local function State(b, unit, pv)
	if pv then return pv.state end
	if not b.isTarget or Bool(UnitIsPlayer(unit)) then
		local connected = UnitIsConnected(unit)
		if Readable(connected) and not connected then return "offline" end
	end
	local ghost = UnitIsGhost(unit)
	if Readable(ghost) and ghost then return "ghost" end
	local dead = UnitIsDead(unit)
	if Readable(dead) and dead then return "dead" end
	return nil
end

local UpdatePower

local function UpdateHealth(b)
	local v, unit, pv = b.v, b.unit, PV(b)
	if not v or (not pv and not (unit and UnitExists(unit))) then return end
	local health, maxHealth
	if pv then
		maxHealth = 1000
		health = math.floor(pv.health * maxHealth + 0.5)
	else
		health, maxHealth = UnitHealth(unit), UnitHealthMax(unit)
	end
	local state = State(b, unit, pv)
	local changed = b.state ~= state
	b.state = state
	if changed then UpdatePower(b) end
	local r, g, bl = HealthColorOf(b)
	if state == "offline" then r, g, bl = 0.32, 0.32, 0.32 end
	if state then health = 0 end
	v.fill:SetVertexColor(r, g, bl)
	Fill(v.health, health, maxHealth)

	local amount, shield = 0, 0
	if pv then
		amount, shield = (pv.heal or 0) * maxHealth, (pv.absorb or 0) * maxHealth
	elseif not state and Opt().healPrediction ~= false and ns.IncomingHeals then
		amount, shield = ns.IncomingHeals(unit, health, maxHealth)
	end
	local top = ns.Or(maxHealth, 1)
	for _, pair in ipairs({ { v.heal, amount }, { v.absorb, shield } }) do
		pcall(pair[1].SetMinMaxValues, pair[1], 0, top)
		if not pcall(pair[1].SetValue, pair[1], ns.Or(pair[2], 0)) then pair[1]:SetValue(0) end
	end

	v.status:SetText(state and STATE_TEXT[state] or "")
	if state then
		v.hp:SetText("")
	else
		SetHealthText(v.hp, unit, health, maxHealth, pv)
	end
end

local function Role(b)
	local pv = PV(b)
	if pv then return pv.role end
	if not UnitGroupRolesAssigned then return nil end
	local role = UnitGroupRolesAssigned(b.unit)
	return Readable(role) and role or nil
end

function UpdatePower(b)
	local v, pv = b.v, PV(b)
	if not v then return end
	local mode = Opt().power or "healers"
	local show = mode == "all" or (mode == "healers" and Role(b) == "HEALER")
	if b.isPet or b.isTarget then show = false end
	if v.powerShown ~= show then
		v.powerShown = show
		v.power:SetShown(show)
		v.health:ClearAllPoints()
		v.health:SetPoint("TOPLEFT", v.body, "TOPLEFT", v.inset, -v.inset)
		v.health:SetPoint("BOTTOMRIGHT", v.body, "BOTTOMRIGHT", -v.inset, v.inset + (show and v.powerH + 1 or 0))
		PlaceText(v, v.style, v.w, v.h, Opt())
	end
	if not show then return end
	if pv then
		local token = (pv.class == "WARRIOR") and "RAGE" or (pv.class == "ROGUE" and "ENERGY" or "MANA")
		v.power:SetStatusBarColor(PowerColorOf(token))
		Fill(v.power, b.state and 0 or 70, 100)
		return
	end
	local unit = b.unit
	if not (unit and UnitExists(unit)) then return end
	local powerType, token = UnitPowerType(unit)
	v.power:SetStatusBarColor(PowerColorOf(token, powerType))
	if b.state then
		Fill(v.power, 0, 1)
	else
		Fill(v.power, UnitPower(unit), UnitPowerMax(unit))
	end
end

local function ShortName(name)
	if not Readable(name) or type(name) ~= "string" then return name end
	local first = name:match("^[^%s%-]+") or name
	local most = Opt().nameLength or 0
	if most > 0 and #first > most then
		-- utf8-safe enough for names: cut on a character start
		local cut = most
		while cut > 1 and first:byte(cut + 1) and first:byte(cut + 1) >= 0x80 and first:byte(cut + 1) < 0xC0 do cut = cut - 1 end
		first = first:sub(1, cut)
	end
	return first
end

local function UpdateName(b)
	local v, pv = b.v, PV(b)
	if not v then return end
	local name = pv and pv.name or UnitName(b.unit)
	if not pcall(v.name.SetText, v.name, ShortName(name)) then v.name:SetText("") end
	local c = Opt().nameColor == "class" and ClassColorOf(ClassOf(b))
	if c and Readable(c.r) and Opt().healthColor ~= "class" then
		v.name:SetTextColor(c.r, c.g, c.b)
	else
		v.name:SetTextColor(0.95, 0.9, 0.8)
	end
end

local READY_TEXTURES = {
	ready = READY_CHECK_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Ready",
	notready = READY_CHECK_NOT_READY_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-NotReady",
	waiting = READY_CHECK_WAITING_TEXTURE or "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

local function UpdateReady(b)
	local v, pv = b.v, PV(b)
	if not v or b.isTarget or b.isPet then return end
	local status = b.readyHold
	if not status then
		if pv then status = pv.ready
		elseif GetReadyCheckStatus then status = GetReadyCheckStatus(b.unit) end
	end
	if not pv and not b.readyHold and Readable(status) then b.readyLast = status end
	local path = Readable(status) and READY_TEXTURES[status]
	if path then
		v.ready:SetTexture(path)
		v.ready:Show()
	else
		v.ready:Hide()
	end
end

local function UpdateIcons(b)
	local v, pv = b.v, PV(b)
	if not v then return end
	local unit = b.unit
	local opt = Opt()
	-- Role medallion.
	local role = (not b.isTarget and not b.isPet) and Role(b) or nil
	local medal = opt.roleIcon ~= false and role and ns.Art.RAID[role] and ArtReady()
	if medal then
		v.role:SetTexture(ns.Art.Path("raid"))
		Coord(v.role, role)
		v.role:Show()
	elseif opt.roleIcon ~= false and role and role ~= "NONE" and GetTexCoordsForRoleSmallCircle then
		v.role:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
		local ok, l, r, t, bt = pcall(GetTexCoordsForRoleSmallCircle, role)
		if ok and l then v.role:SetTexCoord(l, r, t, bt) end
		v.role:Show()
	else
		v.role:Hide()
	end
	-- Leader crown, or the assistant's badge.
	local leader, assist
	if pv then
		leader, assist = pv.leader, pv.assist
	elseif not b.isTarget and not b.isPet then
		leader = Bool(UnitIsGroupLeader and UnitIsGroupLeader(unit))
		assist = not leader and Bool(UnitIsGroupAssistant and UnitIsGroupAssistant(unit))
	end
	if leader then
		v.leader:SetTexture(LEADER_ICON)
		v.leader:Show()
	elseif assist then
		v.leader:SetTexture(ASSIST_ICON)
		v.leader:Show()
	else
		v.leader:Hide()
	end
	-- Raid marker.
	local index = pv and pv.mark
	if not pv and GetRaidTargetIndex then index = GetRaidTargetIndex(unit) end
	if opt.marks ~= false and Readable(index) and SetRaidTargetIconTexture then
		SetRaidTargetIconTexture(v.mark, index)
		v.mark:Show()
	else
		v.mark:Hide()
	end
	UpdateReady(b)
end

-- Gold rim (or line) on your target.
local function UpdateSelected(b)
	local v, pv = b.v, PV(b)
	if not v then return end
	local gold
	if pv then gold = pv.selected else gold = Bool(UnitIsUnit("target", b.unit)) end
	gold = gold and Opt().targetGold ~= false
	local S = STYLES[v.style]
	if S.rim then
		NineCall(v.gold, "SetShown", gold and true or false)
		NineCall(v.rim, "SetShown", not gold)
		v.select:SetAlpha(0)
	else
		v.select:SetAlpha(gold and 0.9 or 0)
	end
end

-- The aggro flag: red with aggro, orange as they near it.
local function UpdateThreat(b)
	local v, pv = b.v, PV(b)
	if not v then return end
	local status
	if pv then status = pv.aggro
	elseif Opt().threat ~= false and UnitThreatSituation and not b.isTarget then status = UnitThreatSituation(b.unit) end
	if not Readable(status) or status < 2 then
		v.corner:Hide()
		return
	end
	if status >= 3 then
		v.corner:SetVertexColor(0.95, 0.12, 0.08)
	else
		v.corner:SetVertexColor(1, 0.55, 0.1)
	end
	v.corner:Show()
end

local function UpdateRange(b)
	if not b:IsShown() then return end
	local v = b.v
	if not v then return end
	if Opt().rangeFade == false or b.isTarget then
		v.body:SetAlpha(1)
		return
	end
	local pv = PV(b)
	if pv then
		v.body:SetAlpha((pv.far or pv.state == "offline") and RANGE_ALPHA or 1)
		return
	end
	if b.state == "offline" then
		v.body:SetAlpha(RANGE_ALPHA)
		return
	end
	if not UnitInRange then return end
	local inRange, checked = UnitInRange(b.unit)
	if Secret(inRange) then
		local body = v.body
		if not (body.SetAlphaFromBoolean and pcall(body.SetAlphaFromBoolean, body, inRange, 1, RANGE_ALPHA)) then body:SetAlpha(1) end
		return
	end
	if Secret(checked) then checked = true end
	v.body:SetAlpha((checked and not inRange) and RANGE_ALPHA or 1)
end

function R.UpdateButton(b)
	if not b.v then return end
	local pv = PV(b)
	if not pv and not (b.unit and UnitExists(b.unit)) then return end
	-- Only our own children change here, so this is safe in combat too.
	if b.dressedFor ~= R.DressKey() then Dress(b) end
	UpdateHealth(b)
	UpdatePower(b)
	UpdateName(b)
	UpdateIcons(b)
	UpdateSelected(b)
	UpdateThreat(b)
	UpdateRange(b)
end

---------------------------------------------------------------------------
-- Auras, through the client's aura containers (see the party frames): debuffs in a row on the
-- frame (the ones you can remove first, glowing), a glow round the frame while a debuff you can
-- remove is on them, and the buff watch: your chosen heals over time and shields as gems.

local function HasTemplate(name)
	if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return false end
	local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
	return ok and info ~= nil
end

local HAS_CONTAINERS = HasTemplate("CustomAuraContainerTemplate")
local PRESERVE = (Enum and Enum.CustomAuraButtonDispelTypeTextureStyle and Enum.CustomAuraButtonDispelTypeTextureStyle.PreserveAsset)
	or (DispelTypeTextureStyle and DispelTypeTextureStyle.PreserveAsset) or 3

local function SortArgs()
	return AuraContainerSortMethod and AuraContainerSortMethod.Default or 0,
		AuraContainerSortDirection and AuraContainerSortDirection.Normal or 0
end

local function DebuffSize()
	local _, h = R.Size()
	local size = Opt().debuffSize or 0
	if size <= 0 then
		size = R.Style() == "cells" and math.max(9, math.min(16, math.floor(h * 0.3))) or math.max(10, math.min(18, math.floor(h * 0.5)))
	end
	return size
end

-- Where the debuff row sits: on bars, right of the name and left of the health text, centred;
-- on cells, along the bottom rim at the right (over the resource strip, under the health text).
local function DebuffPoint(v, size)
	if v.style == "cells" then
		return "BOTTOMRIGHT", v.body, "BOTTOMRIGHT", -v.inset - 1, v.inset
	end
	return "BOTTOMRIGHT", v.body, "RIGHT", -34, -math.floor(size / 2)
end

local function GroupLayout(size)
	return {
		elementSpacing = 1, lineSpacing = 1, groupLineSpacing = 1, forceNewLine = false,
		elementWidth = size, elementHeight = size,
	}
end

local function MyDispelTypes()
	if ns.Party and ns.Party.MyDispelTypes then return ns.Party.MyDispelTypes() end
	return {}, false
end

local function DressDebuff(button, cure)
	local size = DebuffSize()
	button:SetSize(size, size)
	if cure and ns.Art.AddDispelGlow then
		ns.Art.AddDispelGlow(button, size, { showWhenHarmful = true, customDispelColorMap = ColorMap(), reach = 0.25, alpha = 0.7, under = true })
	end
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
	button:SetIcon(icon)
	local border = button:CreateTexture(nil, "BACKGROUND")
	border:SetAllPoints()
	border:SetColorTexture(1, 1, 1, 1)
	local c = DISPEL_COLORS.None
	border:SetVertexColor(c[1], c[2], c[3])
	if button.AddDispelTypeTexture then
		pcall(button.AddDispelTypeTexture, button, border, { style = PRESERVE, showWhenHarmful = true, showWithoutDispelType = true, customDispelColorMap = ColorMap() })
	end
	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetAllPoints(icon)
	cooldown:SetReverse(true)
	cooldown:EnableMouse(false)
	if cooldown.SetDrawEdge then cooldown:SetDrawEdge(false) end
	if cooldown.SetDrawBling then cooldown:SetDrawBling(false) end
	if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(true) end
	button:SetDurationCooldown(cooldown)
	local over = CreateFrame("Frame", nil, button)
	over:SetAllPoints()
	over:SetFrameLevel(cooldown:GetFrameLevel() + 1)
	local count = over:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", 2, -1)
	button:SetApplicationCount(count)
	button:EnableMouse(false)
end

-- The halo round the frame while a debuff you can remove is on them: the glow piece's edges
-- and corners, all handed to the client, which shows them and tints them by the debuff's type.
local function DressDispel(b, slot)
	slot:EnableMouse(false)
	slot:ClearAllPoints()
	slot:SetAllPoints(b)
	local nine = MakeNine(slot, "OVERLAY", 0, true)
	DressNine(nine, slot, "glow", 10, 6)
	local pulse = slot:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	for _, tex in pairs(nine.parts) do
		tex:SetBlendMode("ADD")
		if slot.AddDispelTypeTexture then
			pcall(slot.AddDispelTypeTexture, slot, tex, { style = PRESERVE, showWhenHarmful = true, showWithoutDispelType = false, customDispelColorMap = ColorMap() })
		end
		local fade = pulse:CreateAnimation("Alpha")
		fade:SetTarget(tex)
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0.35)
		fade:SetDuration(0.55)
	end
	if slot.AddAuraShownAnimation then pcall(slot.AddAuraShownAnimation, slot, pulse) end
end

-- A watched buff: a gem in its colour with the time left swept over it.
local WATCH_COLORS = {
	{ 0.35, 1, 0.45 }, { 1, 0.92, 0.45 }, { 0.75, 0.45, 1 }, { 0.4, 0.75, 1 },
}

local function WatchColor(i)
	local w = Opt().watch and Opt().watch[i]
	local c = (w and w.color) or WATCH_COLORS[i]
	return c[1], c[2], c[3]
end

local function DressWatch(b, slot, i)
	slot:EnableMouse(false)
	slot:ClearAllPoints()
	slot:SetAllPoints(b.v.watchSpots[i])
	local gem = slot:CreateTexture(nil, "ARTWORK")
	gem:SetAllPoints()
	if ArtReady() then
		gem:SetTexture(ns.Art.Path("raid"))
		Coord(gem, "gem")
	else
		gem:SetColorTexture(1, 1, 1, 1)
	end
	gem:SetVertexColor(WatchColor(i))
	b.watchGems = b.watchGems or {}
	b.watchGems[i] = gem
	local cooldown = CreateFrame("Cooldown", nil, slot, "CooldownFrameTemplate")
	cooldown:SetAllPoints()
	cooldown:SetReverse(true)
	cooldown:EnableMouse(false)
	if cooldown.SetDrawEdge then cooldown:SetDrawEdge(false) end
	if cooldown.SetDrawBling then cooldown:SetDrawBling(false) end
	if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(true) end
	if cooldown.SetSwipeColor then cooldown:SetSwipeColor(0, 0, 0, 0.65) end
	if slot.SetDurationCooldown then pcall(slot.SetDurationCooldown, slot, cooldown) end
	if slot.SetIcon then
		-- The slot wants an icon; a hidden one, as the gem is the whole look.
		local icon = slot:CreateTexture(nil, "BACKGROUND")
		icon:SetSize(1, 1)
		icon:SetAlpha(0)
		pcall(slot.SetIcon, slot, icon)
	end
end

-- The spell IDs each watch line names (names resolve through the spell lookup StatueEyes runs).
local function WatchIDs(i)
	local w = Opt().watch and Opt().watch[i]
	local text = w and w.spells
	if not text or text == "" or not ns.SpellIDs then return nil end
	local ids = ns.SpellIDs.Resolve(text)
	if not ids or next(ids) == nil then return nil end
	return ids
end

local function MakeAuras(b)
	if not HAS_CONTAINERS or b.auraBox then return end
	local method, direction = SortArgs()
	local ok, err = pcall(function()
		local box = CreateFrame("AuraContainer", nil, b.v.top, "CustomAuraContainerTemplate")
		box:SetSize(1, 1)
		local okCure = pcall(box.AddAuraGroup, box, "cure", "HARMFUL", {
			maxFrameCount = 0, sortMethod = method, sortDirection = direction,
			candidateFilters = { includeDispelTypes = {} },
			initializeFrame = function(button) DressDebuff(button, true) end, layout = GroupLayout(DebuffSize()),
		})
		b.hasCure = okCure
		box:AddAuraGroup("debuffs", "HARMFUL", {
			maxFrameCount = 3, sortMethod = method, sortDirection = direction,
			initializeFrame = function(button) DressDebuff(button, false) end, layout = GroupLayout(DebuffSize()),
		})
		b.auraBox = box
	end)
	if not ok and ns.LogError then ns.LogError("raid", "debuff container: " .. tostring(err)) end

	ok, err = pcall(function()
		local box = CreateFrame("AuraContainer", nil, b.v.top, "CustomAuraContainerTemplate")
		box:SetSize(1, 1)
		box:SetAllPoints(b)
		box:AddAuraSlot("dispel", "HARMFUL", {
			candidateFilters = { includeDispelTypes = MyDispelTypes() },
			initializeFrame = function(slot) DressDispel(b, slot) end,
		})
		b.v.watchSpots = {}
		for i = 1, WATCH_MAX do
			local spot = CreateFrame("Frame", nil, b.v.top)
			spot:SetSize(8, 8)
			b.v.watchSpots[i] = spot
			box:AddAuraSlot("w" .. i, "HELPFUL|PLAYER", {
				candidateFilters = { includeSpellIDs = {} },
				initializeFrame = function(slot) DressWatch(b, slot, i) end,
			})
		end
		b.slotBox = box
	end)
	if not ok and ns.LogError then ns.LogError("raid", "slot container: " .. tostring(err)) end
end

-- Where the watch gems go: a row along the top right (bars) or the top left (cells).
local function PlaceWatch(b)
	local v = b.v
	if not v.watchSpots then return end
	local _, h = R.Size()
	local size = math.max(6, math.min(12, math.floor(h * 0.36)))
	local cells = v.style == "cells"
	for i, spot in ipairs(v.watchSpots) do
		spot:ClearAllPoints()
		spot:SetSize(size, size)
		if cells then
			spot:SetPoint("TOPLEFT", v.body, "TOPLEFT", v.inset + 1 + (i - 1) * (size + 1), -v.inset - 1)
		else
			spot:SetPoint("TOPRIGHT", v.body, "TOPRIGHT", -v.inset - 1 - (i - 1) * (size + 1) - (v.corner:GetWidth() * 0.5), -v.inset)
		end
	end
end

-- Filters, counts and places: out of combat only.
local function ConfigureAuras(b)
	if not (b.auraBox or b.slotBox) or InCombatLockdown() then return end
	local opt, unit = Opt(), b.unit
	local pv = PV(b)
	local standIn = pv and "player" or unit
	local size = DebuffSize()
	local box = b.auraBox
	if box then
		local mode = opt.debuffs or "all"
		local types, any = MyDispelTypes()
		local cureOn = mode ~= "none" and opt.dispelIcons ~= false and any
		local most = opt.maxDebuffs or 3
		pcall(function()
			box:SetAuraGroupCandidateFilters("cure", { includeDispelTypes = types or {} })
			box:SetAuraGroupLayout("cure", GroupLayout(size))
			box:SetAuraGroupMaxFrameCount("cure", cureOn and most or 0)
			box:SetAuraGroupEnabled("cure", cureOn and true or false)
			box:SetAuraGroupCandidateFilters("debuffs", cureOn and { excludeDispelTypes = types } or nil)
		end)
		local allOn = mode == "all"
		pcall(function()
			box:SetAuraGroupEnabled("debuffs", allOn)
			box:SetAuraGroupMaxFrameCount("debuffs", allOn and most or 0)
			box:SetAuraGroupFilterString("debuffs", pv and "HELPFUL" or "HARMFUL")
			box:SetAuraGroupLayout("debuffs", GroupLayout(size))
		end)
		local dirs = AnchorUtil and AnchorUtil.FlowDirection or { Left = -1, Right = 1, Up = 1, Down = -1 }
		pcall(function()
			box:ClearAllPoints()
			local v = b.v
			box:SetPoint(DebuffPoint(v, size))
			box:SetFlowLayoutAnchorPoint("BOTTOMRIGHT")
			box:SetFlowLayoutGrowthDirection(dirs.Left, dirs.Up)
			box:SetFlowLayoutMaximumLineSize(most * (size + 1) * 2)
			box:SetUnit(standIn)
			box:SetShown(mode ~= "none")
			box:UpdateAllAuras()
		end)
	end
	local slots = b.slotBox
	if slots then
		local types = MyDispelTypes()
		pcall(function()
			slots:SetAuraSlotCandidateFilters("dispel", { includeDispelTypes = types })
			slots:SetAuraSlotEnabled("dispel", opt.dispelGlow ~= false)
		end)
		PlaceWatch(b)
		for i = 1, WATCH_MAX do
			local ids = (opt.watchOn ~= false) and not b.isPet and not b.isTarget and WatchIDs(i)
			pcall(function()
				slots:SetAuraSlotCandidateFilters("w" .. i, { includeSpellIDs = ids or {} })
				slots:SetAuraSlotEnabled("w" .. i, ids and true or false)
			end)
			if b.watchGems and b.watchGems[i] and not (b.watchGems[i].IsForbidden and b.watchGems[i]:IsForbidden()) then
				pcall(b.watchGems[i].SetVertexColor, b.watchGems[i], WatchColor(i))
			end
		end
		pcall(function()
			slots:SetUnit(standIn)
			slots:UpdateAllAuras()
		end)
	end
end

-- A button's unit changed (the header moved someone): the containers follow. SetUnit works in
-- combat; the filters stay as they were.
local function AurasFollow(b)
	local unit = PV(b) and "player" or b.unit
	if not unit then return end
	for _, box in ipairs({ b.auraBox, b.slotBox }) do
		if box then pcall(box.SetUnit, box, unit) end
	end
end

---------------------------------------------------------------------------
-- Buttons: the headers' (secure) and the preview's stand-ins share the view.

R.buttons = R.buttons or {} -- every secure button
R.byUnit = R.byUnit or {}

local function Track(b, unit)
	local old = b.unit
	if old == unit then return false end
	if old and R.byUnit[old] then R.byUnit[old][b] = nil end
	b.unit = unit
	if unit then
		R.byUnit[unit] = R.byUnit[unit] or {}
		R.byUnit[unit][b] = true
	end
	return true
end

local function ShowTooltip(self)
	if GameTooltip:IsForbidden() or not self.unit or PV(self) then return end
	GameTooltip_SetDefaultAnchor(GameTooltip, self)
	GameTooltip:SetUnit(self.unit)
	GameTooltip:Show()
end

local function UnitOf(b)
	local unit = b:GetAttribute("unit")
	if not unit then return nil end
	local suffix = b:GetAttribute("unitsuffix")
	if suffix then unit = unit .. suffix end
	return unit
end

-- Called by the header (CallMethod from its initial config) for each button it makes.
function R.SetupButton(b, header)
	if not b or b.v then return end
	b.isTarget = header.isTargets and true or false
	b.isPet = header.isPets and true or false
	b.header = header
	R.buttons[#R.buttons + 1] = b
	b:RegisterForClicks("AnyUp")
	b:SetScript("OnEnter", ShowTooltip)
	b:SetScript("OnLeave", GameTooltip_Hide)
	ClickCastFrames = ClickCastFrames or {}
	ClickCastFrames[b] = true
	Build(b)
	Dress(b)
	MakeAuras(b)
	b:HookScript("OnAttributeChanged", function(self, name)
		if name ~= "unit" and name ~= "unitsuffix" then return end
		if Track(self, UnitOf(self)) then
			AurasFollow(self)
			self.memberGUID = nil
			if self:IsShown() then R.UpdateButton(self) end
		end
	end)
	b:HookScript("OnShow", function(self)
		Track(self, UnitOf(self))
		AurasFollow(self)
		R.UpdateButton(self)
	end)
	Track(b, UnitOf(b))
	if not InCombatLockdown() then ConfigureAuras(b) end
end

---------------------------------------------------------------------------
-- Headers. Each block is a SecureGroupHeader; the anchor holds them and shows only in a raid.

local CONFIG = [[
	local header = self:GetParent()
	self:SetWidth(header:GetAttribute("unitWidth"))
	self:SetHeight(header:GetAttribute("unitHeight"))
	self:SetAttribute("*type1", "target")
	self:SetAttribute("*type2", "togglemenu")
	self:SetAttribute("unitsuffix", header:GetAttribute("unitsuffix"))
	header:CallMethod("initialConfigFunction", self:GetName())
]]

R.headers = R.headers or {}

-- How many buttons a block makes up front (out of combat), so joins in combat rarely have to.
local SPAWN = { group = 5, TANK = 8, HEALER = 12, DAMAGER = 30, NONE = 15, class = 10, all = 40, tanks = 8, targets = 8, pets = 15 }

local function NewHeader(key, parent, template, spawn)
	local h = CreateFrame("Frame", "SanctuaryUIRaid" .. key, parent, template or "SecureGroupHeaderTemplate")
	h:SetAttribute("template", "SecureUnitButtonTemplate")
	h:SetAttribute("initialConfigFunction", CONFIG)
	h.initialConfigFunction = function(self, name) R.SetupButton(_G[name], self) end
	h:SetAttribute("showRaid", true)
	h:SetAttribute("showParty", false)
	h:SetAttribute("showSolo", false)
	h:SetAttribute("showPlayer", true)
	h:SetAttribute("minWidth", 0.1)
	h:SetAttribute("minHeight", 0.1)
	local w, hh = R.Size()
	h:SetAttribute("unitWidth", w)
	h:SetAttribute("unitHeight", hh)
	h.key = key
	h.spawn = spawn or 5
	-- The block's label, shown while it has anyone in it.
	local label = (parent == R.anchor and R.labelRoot or parent):CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(label, "title", 10, "OUTLINE")
	label:SetTextColor(0.86, 0.73, 0.43)
	label:SetPoint("BOTTOMLEFT", h, "TOPLEFT", 1, 2)
	label:Hide()
	h.label = label
	h:HookScript("OnSizeChanged", function(self, width)
		self.label:SetShown(self.wantLabel and width and width > 1 and self:IsVisible() or false)
	end)
	h:HookScript("OnHide", function(self) self.label:Hide() end)
	h:HookScript("OnShow", function(self) self.label:SetShown(self.wantLabel and self:GetWidth() > 1 or false) end)
	R.headers[key] = h
	return h
end

-- Make a header's buttons now (out of combat): show it as if solo with a negative starting
-- index, as oUF does, then put it back.
local function Spawn(h)
	if h.spawned or InCombatLockdown() then return end
	h.spawned = true
	local parent = h:GetParent()
	h:SetParent(UIParent)
	h:Show()
	h:SetAttribute("showSolo", true)
	h:SetAttribute("startingIndex", -(h.spawn - 1))
	h:SetAttribute("startingIndex", 1)
	h:SetAttribute("showSolo", false)
	h:SetParent(parent)
end

local CLASS_LIST = table.concat(CLASSES, ",")
local ALL_ROLES = "MAINTANK,MAINASSIST,TANK,HEALER,DAMAGER,NONE"

local function ShownGroups()
	local opt, list = Opt(), {}
	for g = 1, 8 do
		if not opt.groups or opt.groups[g] ~= false then list[#list + 1] = tostring(g) end
	end
	return list
end

-- The blocks the current grouping makes: { key, label, attributes }.
local function Blocks()
	local opt = Opt()
	local by = opt.groupBy or "group"
	local groups = ShownGroups()
	local groupList = table.concat(groups, ",")
	local blocks = {}
	if by == "group" then
		for _, g in ipairs(groups) do
			blocks[#blocks + 1] = { key = "Group" .. g, label = "Group " .. g, spawn = SPAWN.group,
				attrs = { groupFilter = g, roleFilter = false, strictFiltering = false, groupBy = false } }
		end
	elseif by == "role" then
		for _, role in ipairs(ROLES) do
			if role ~= "NONE" or opt.noRoleBlock ~= false then
				blocks[#blocks + 1] = { key = "Role" .. role, label = ROLE_LABELS[role], role = role, spawn = SPAWN[role],
					attrs = { groupFilter = groupList .. "," .. CLASS_LIST, roleFilter = role, strictFiltering = true, groupBy = false } }
			end
		end
	elseif by == "class" then
		for _, class in ipairs(CLASSES) do
			local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
			blocks[#blocks + 1] = { key = "Class" .. class, label = name, spawn = SPAWN.class,
				attrs = { groupFilter = groupList .. "," .. class, roleFilter = ALL_ROLES, strictFiltering = true, groupBy = false } }
		end
	else
		blocks[#blocks + 1] = { key = "All", label = "Raid", spawn = SPAWN.all,
			attrs = { groupFilter = groupList, roleFilter = false, strictFiltering = false,
				groupBy = (opt.allOrder == "role" and "ASSIGNEDROLE") or (opt.allOrder == "class" and "CLASS") or (opt.allOrder == "group" and "GROUP") or false,
				groupingOrder = (opt.allOrder == "role" and "TANK,HEALER,DAMAGER,NONE") or (opt.allOrder == "class" and CLASS_LIST) or "1,2,3,4,5,6,7,8" } }
	end
	return blocks
end

-- Members run down (blocks side by side) or across (blocks stacked).
local function FlowAttrs(h, across, perLine)
	local gap = Opt().spacing or 2
	if across then
		h:SetAttribute("point", "LEFT")
		h:SetAttribute("xOffset", gap)
		h:SetAttribute("yOffset", 0)
		h:SetAttribute("columnAnchorPoint", "TOP")
	else
		h:SetAttribute("point", "TOP")
		h:SetAttribute("xOffset", 0)
		h:SetAttribute("yOffset", -gap)
		h:SetAttribute("columnAnchorPoint", "LEFT")
	end
	h:SetAttribute("columnSpacing", gap)
	h:SetAttribute("unitsPerColumn", perLine)
	h:SetAttribute("maxColumns", math.ceil(40 / perLine))
end

local function SetAttrs(h, attrs)
	for k, value in pairs(attrs) do
		if value == false then value = nil end
		h:SetAttribute(k, value)
	end
end

-- Resize a header's buttons (out of combat): our children follow on the next update.
local function SizeButtons(h, w, hh)
	h:SetAttribute("unitWidth", w)
	h:SetAttribute("unitHeight", hh)
	local i = 1
	while true do
		local child = h:GetAttribute("child" .. i)
		if not child then break end
		child:SetSize(w, hh)
		i = i + 1
	end
end

local function Off(h)
	if not h then return end
	h:SetAttribute("showRaid", false)
	h.wantLabel = false
	h.label:Hide()
end

local function Sort(h)
	h:SetAttribute("sortMethod", Opt().sortBy == "name" and "NAME" or "INDEX")
end

---------------------------------------------------------------------------
-- Blocks moved one by one (Options > Raid > Position > Move blocks one by one): each block
-- sits on an anchor of its own with its own mover. Blocks not moved yet keep the line from
-- the raid's anchor, closing up round the ones that were.

R.blockAnchors = {}
R.blockKeys = {}
R.blockUsed = {}

function R.Split()
	return Opt().split and true or false
end

local function BlockPlace(key)
	local opt = Opt()
	opt.blocks = opt.blocks or {}
	opt.blocks[key] = opt.blocks[key] or { moved = false, mx = 0, my = 0 }
	return opt.blocks[key]
end


local function BlockAnchor(key, label)
	local a = R.blockAnchors[key]
	if a then return a end
	a = CreateFrame("Frame", "SanctuaryUIRaidBlock" .. key, UIParent, "SecureHandlerStateTemplate")
	a:SetFrameStrata("LOW")
	a:SetSize(40, 20)
	a:Hide()
	a.key = key
	a.mover = ns.MakeMover(a, "Raid: " .. (label or key), function() return BlockPlace(key) end,
		"Moves this block alone. Reset them all in /sanctuary > Raid > Position.", UIParent)
	-- Its stand-ins, outside the anchor (which only shows in a raid).
	a.pv = CreateFrame("Frame", nil, R.previewRoot)
	a.pv:SetPoint("TOPLEFT", a, "TOPLEFT")
	a.pv:SetSize(10, 10)
	R.blockAnchors[key] = a
	return a
end

local function PlaceAnchor(anchor, opt, default)
	anchor:ClearAllPoints()
	if opt and opt.moved then
		anchor:SetPoint("CENTER", UIParent, "BOTTOMLEFT", ns.MovedPoint(anchor, opt))
	else
		default(anchor)
	end
end

local function PlaceBlocks()
	local opt = Opt()
	local across = opt.grow == "across"
	local gap = opt.blockGap or 10
	local prev
	for _, key in ipairs(R.blockKeys) do
		local a = BlockAnchor(key)
		a:SetScale(opt.scale or 1)
		local place = BlockPlace(key)
		if place.moved then
			-- Pinned by the top-left corner it had when dragged, so a block that gains or
			-- loses players grows and shrinks downward instead of round its middle.
			local w, h = a:GetSize()
			local x, y = ns.MovedPoint(a, place)
			a:ClearAllPoints()
			a:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x - (place.mw or w) / 2, y + (place.mh or h) / 2)
		else
			a:ClearAllPoints()
			if not prev then
				a:SetPoint("TOPLEFT", R.anchor, "TOPLEFT")
			elseif across then
				a:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
			else
				a:SetPoint("TOPLEFT", prev, "TOPRIGHT", gap, 0)
			end
			prev = a
		end
	end
end

-- In a raid each block's anchor takes its header's size (out of combat), so the blocks after
-- it in the line and its mover fit what's really there.
function R.FitBlocks()
	if InCombatLockdown() or not IsInRaid() or not R.Split() then return end
	local labelH = Opt().headers ~= false and LABEL_H or 0
	for _, key in ipairs(R.blockKeys) do
		local h, a = R.headers[key], R.blockAnchors[key]
		if h and a then
			local w, hh = h:GetSize()
			a:SetSize(math.max(1, w or 1), math.max(1, (hh or 0) + labelH))
			-- Moved before sizes were kept: pin the corner where it shows now.
			local place = BlockPlace(key)
			if place.moved and not place.mw then place.mw, place.mh = a:GetSize() end
		end
	end
	PlaceBlocks()
end

function R.ResetBlockPositions()
	R.Edit().blocks = {}
	ns.Refresh()
end

-- unlocked: everything unlocked, or the raid frames moving alone (Options > Raid > Position).
function R.UpdateMovers(unlocked)
	if not R.mover then return end
	local on = unlocked and R.Enabled() or false
	local split = R.Split()
	local opt = Opt()
	R.mover:SetShown(on and not split)
	R.tankMover:SetShown(on and opt.tanks and opt.tanks.enabled and true or false)
	R.petMover:SetShown(on and opt.pets and opt.pets.enabled and true or false)
	for key, a in pairs(R.blockAnchors) do
		a.mover:SetShown(on and split and R.blockUsed[key] or false)
	end
end

function R.Layout()
	if InCombatLockdown() or not R.anchor then return end
	local opt = Opt()
	local enabled = R.Enabled()
	local w, hh = R.Size()
	local across = opt.grow == "across"
	local perLine = math.max(1, math.min(40, opt.perLine or 5))
	local gap = opt.blockGap or 10
	local labels = opt.headers ~= false
	local labelH = labels and LABEL_H or 0

	R.anchor:SetScale(opt.scale or 1)
	R.tankAnchor:SetScale(opt.scale or 1)
	R.petAnchor:SetScale(opt.scale or 1)

	-- Main blocks.
	local wanted = {}
	local prev
	local split = R.Split()
	R.blockKeys, R.blockUsed = {}, {}
	for _, block in ipairs(enabled and Blocks() or {}) do
		local h = R.headers[block.key] or NewHeader(block.key, R.anchor, nil, block.spawn)
		h.isBlock = true
		wanted[h] = true
		SizeButtons(h, w, hh)
		FlowAttrs(h, across, block.role and perLine or (block.key:match("^Group") and 5 or perLine))
		Sort(h)
		SetAttrs(h, block.attrs)
		h.label:SetText(block.label:upper())
		h.wantLabel = labels
		h:ClearAllPoints()
		if split then
			local a = BlockAnchor(block.key, block.label)
			if h:GetParent() ~= a then h:SetParent(a) end
			h:SetPoint("TOPLEFT", a, "TOPLEFT", 0, -labelH)
			R.blockKeys[#R.blockKeys + 1] = block.key
			R.blockUsed[block.key] = true
		elseif h:GetParent() ~= R.anchor then
			h:SetParent(R.anchor)
		end
		if split then
			-- placed with its anchor
		elseif not prev then
			h:SetPoint("TOPLEFT", R.anchor, "TOPLEFT", 0, -labelH)
		elseif across then
			h:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -(gap + labelH))
		else
			h:SetPoint("TOPLEFT", prev, "TOPRIGHT", gap, 0)
		end
		h:SetAttribute("showRaid", true)
		Spawn(h)
		h:Show()
		prev = h
	end
	for _, h in pairs(R.headers) do
		if not wanted[h] and h.isBlock then Off(h) end
	end

	-- Tanks and their targets.
	local tanks, targets = R.headers.Tanks, R.headers.TankTargets
	local tanksOn = enabled and opt.tanks and opt.tanks.enabled
	if tanksOn then
		tanks = tanks or NewHeader("Tanks", R.tankAnchor, nil, SPAWN.tanks)
		SizeButtons(tanks, w, hh)
		FlowAttrs(tanks, false, 10)
		tanks:SetAttribute("sortMethod", "INDEX")
		SetAttrs(tanks, { roleFilter = "MAINTANK,TANK", groupFilter = false, strictFiltering = false, groupBy = "ROLE", groupingOrder = "MAINTANK,MAINASSIST" })
		tanks.label:SetText("TANKS")
		tanks.wantLabel = labels
		tanks:ClearAllPoints()
		tanks:SetPoint("TOPLEFT", R.tankAnchor, "TOPLEFT", 0, -labelH)
		tanks:SetAttribute("showRaid", true)
		Spawn(tanks)
		tanks:Show()
		if opt.tanks.targets ~= false then
			if not targets then
				targets = NewHeader("TankTargets", R.tankAnchor, nil, SPAWN.targets)
				targets.isTargets = true
				targets:SetAttribute("unitsuffix", "target")
			end
			local k = opt.subScale or 0.8
			SizeButtons(targets, math.floor(w * k + 0.5), hh)
			FlowAttrs(targets, false, 10)
			targets:SetAttribute("sortMethod", "INDEX")
			SetAttrs(targets, { roleFilter = "MAINTANK,TANK", groupFilter = false, strictFiltering = false, groupBy = "ROLE", groupingOrder = "MAINTANK,MAINASSIST" })
			targets.label:SetText("")
			targets.wantLabel = false
			targets:ClearAllPoints()
			targets:SetPoint("TOPLEFT", tanks, "TOPRIGHT", 4, 0)
			targets:SetAttribute("showRaid", true)
			Spawn(targets)
			targets:Show()
		else
			Off(targets)
		end
	else
		Off(tanks)
		Off(targets)
	end

	-- Pets.
	local pets = R.headers.Pets
	local petsOn = enabled and opt.pets and opt.pets.enabled
	if petsOn then
		if not pets then
			pets = NewHeader("Pets", R.petAnchor, "SecureGroupPetHeaderTemplate", SPAWN.pets)
			pets.isPets = true
		end
		local k = opt.subScale or 0.8
		SizeButtons(pets, math.floor(w * k + 0.5), math.floor(hh * k + 0.5))
		FlowAttrs(pets, across, perLine)
		SetAttrs(pets, { groupFilter = table.concat(ShownGroups(), ","), roleFilter = false, strictFiltering = false })
		pets.label:SetText("PETS")
		pets.wantLabel = labels
		pets:ClearAllPoints()
		pets:SetPoint("TOPLEFT", R.petAnchor, "TOPLEFT", 0, -labelH)
		pets:SetAttribute("showRaid", true)
		Spawn(pets)
		pets:Show()
	else
		Off(pets)
	end

	-- Every made button: the look, the auras.
	for _, b in ipairs(R.buttons) do
		Dress(b)
		ConfigureAuras(b)
	end

	R.Visibility()
	R.PreviewLayout()
	R.Place()
	R.FitBlocks()
	if ns.ActionBar and ns.ActionBar.UpdateMovers then ns.ActionBar.UpdateMovers() end
end

---------------------------------------------------------------------------
-- Where the blocks go, and when they show.

function R.Place()
	if InCombatLockdown() or not R.anchor then return end
	local opt = Opt()
	PlaceAnchor(R.anchor, opt, function(a) a:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -150) end)
	PlaceAnchor(R.tankAnchor, opt.tanks and opt.tanks.place, function(a) a:SetPoint("TOPLEFT", R.anchor, "TOPRIGHT", 24, 0) end)
	PlaceAnchor(R.petAnchor, opt.pets and opt.pets.place, function(a) a:SetPoint("TOPLEFT", R.anchor, "BOTTOMLEFT", 0, -16) end)
	PlaceBlocks()
end

local DRIVER = "[group:raid] show; hide"

function R.Visibility()
	if InCombatLockdown() or not R.anchor then return end
	for _, a in pairs(R.blockAnchors) do
		if R.Enabled() and R.blockUsed[a.key] then
			RegisterStateDriver(a, "visibility", DRIVER)
		else
			UnregisterStateDriver(a, "visibility")
			a:Hide()
		end
	end
	for _, a in ipairs({ R.anchor, R.tankAnchor, R.petAnchor }) do
		if R.Enabled() then
			RegisterStateDriver(a, "visibility", DRIVER)
		else
			UnregisterStateDriver(a, "visibility")
			a:Hide()
		end
	end
end

---------------------------------------------------------------------------
-- Preview: stand-in frames laid out the way the headers would, outside a raid.

function R.Previewing()
	return R.Enabled() and (R.preview or ns.IsUnlocked("raid")) and not IsInRaid() and true or false
end

local function PreviewButton(i, parent)
	R.pvButtons = R.pvButtons or {}
	local b = R.pvButtons[i]
	if b then
		b:SetParent(parent)
		return b
	end
	b = CreateFrame("Frame", nil, parent)
	b:EnableMouse(false)
	Build(b)
	R.pvButtons[i] = b
	return b
end

local function PreviewData(entry, kind)
	if kind == "target" then
		return { name = entry[1], health = entry[2], mark = entry.mark }
	elseif kind == "pet" then
		return { name = entry[1], class = entry[2], health = entry[3] }
	end
	return {
		name = entry[1], class = entry[2], role = entry[3], group = entry[4], health = entry[5],
		state = entry.state, leader = entry.leader, assist = entry.assist, aggro = entry.aggro, mark = entry.mark,
		absorb = entry.absorb, heal = entry.heal, far = entry.far, ready = entry.ready, watch = entry.watch,
		debuff = entry.debuff, selected = entry[1] == "Veyl",
	}
end

-- The stand-ins in the current grouping's blocks: { label, { data... } }.
local function PreviewBlocks()
	local opt = Opt()
	local by = opt.groupBy or "group"
	local shown = {}
	for _, g in ipairs(ShownGroups()) do shown[tonumber(g)] = true end
	local members = {}
	for i, e in ipairs(PREVIEW) do
		if i <= PreviewCount() and shown[e[4]] then members[#members + 1] = PreviewData(e) end
	end
	if opt.sortBy == "name" then
		table.sort(members, function(a, b) return a.name < b.name end)
	end
	local blocks = {}
	if by == "group" then
		for g = 1, 8 do
			if shown[g] then
				local list = {}
				for _, m in ipairs(members) do if m.group == g then list[#list + 1] = m end end
				if #list > 0 then blocks[#blocks + 1] = { "GROUP " .. g, list, 5, key = "Group" .. g } end
			end
		end
	elseif by == "role" then
		for _, role in ipairs(ROLES) do
			if role ~= "NONE" or opt.noRoleBlock ~= false then
				local list = {}
				for _, m in ipairs(members) do if m.role == role then list[#list + 1] = m end end
				if #list > 0 then blocks[#blocks + 1] = { ROLE_LABELS[role]:upper(), list, key = "Role" .. role } end
			end
		end
	elseif by == "class" then
		for _, class in ipairs(CLASSES) do
			local list = {}
			for _, m in ipairs(members) do if m.class == class then list[#list + 1] = m end end
			local name = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or class
			if #list > 0 then blocks[#blocks + 1] = { name:upper(), list, key = "Class" .. class } end
		end
	else
		local order = opt.allOrder
		if order == "role" then
			local rank = { TANK = 1, HEALER = 2, DAMAGER = 3, NONE = 4 }
			table.sort(members, function(a, b)
				if rank[a.role] ~= rank[b.role] then return rank[a.role] < rank[b.role] end
				return opt.sortBy == "name" and a.name < b.name or false
			end)
		elseif order == "class" then
			table.sort(members, function(a, b)
				if a.class ~= b.class then return a.class < b.class end
				return a.name < b.name
			end)
		end
		blocks[#blocks + 1] = { "RAID", members, key = "All" }
	end
	return blocks
end

-- Lays stand-ins out like FlowAttrs: perLine per column (or row), blocks side by side or stacked.
local function FlowPreview(list, parent, at, w, h, across, perLine, labelText, labels, index)
	local opt = Opt()
	local gap = opt.spacing or 2
	local labelH = labels and LABEL_H or 0
	R.pvLabels = R.pvLabels or {}
	local label = R.pvLabels[index]
	if not label then
		label = R.previewRoot:CreateFontString(nil, "OVERLAY")
		ns.Fonts.Set(label, "title", 10, "OUTLINE")
		label:SetTextColor(0.86, 0.73, 0.43)
		R.pvLabels[index] = label
	end
	label:ClearAllPoints()
	label:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", at[1] + 1, at[2] - labelH + 2)
	label:SetText(labelText or "")
	label:SetShown(labels and labelText ~= nil)
	local cols = math.ceil(#list / perLine)
	for i, data in ipairs(list) do
		local b = PreviewButton(R.pvCount + i, parent)
		local line, slot = math.floor((i - 1) / perLine), (i - 1) % perLine
		local x, y
		if across then
			x, y = slot * (w + gap), line * (h + gap)
		else
			x, y = line * (w + gap), slot * (h + gap)
		end
		b:ClearAllPoints()
		b:SetSize(w, h)
		b:SetPoint("TOPLEFT", parent, "TOPLEFT", at[1] + x, at[2] - labelH - y)
		b.pv = data
		b.unit = "player"
		b.isTarget, b.isPet = data.kind == "target", data.kind == "pet"
		Dress(b)
		if not b.isPet and not b.isTarget and data.watch then
			-- Stand-in watch gems, drawn plainly (the real ones are the client's).
			b.pvGems = b.pvGems or {}
			for gi = 1, WATCH_MAX do
				local gem = b.pvGems[gi]
				if not gem then
					gem = b.v.top:CreateTexture(nil, "OVERLAY")
					b.pvGems[gi] = gem
				end
				gem:Hide()
			end
			local size = math.max(6, math.min(12, math.floor(h * 0.36)))
			for n, wi in ipairs(data.watch) do
				local gem = b.pvGems[n]
				if Opt().watchOn ~= false and Opt().watch and Opt().watch[wi] and (Opt().watch[wi].spells or "") ~= "" then
					gem:ClearAllPoints()
					gem:SetSize(size, size)
					if b.v.style == "cells" then
						gem:SetPoint("TOPLEFT", b.v.body, "TOPLEFT", b.v.inset + 1 + (n - 1) * (size + 1), -b.v.inset - 1)
					else
						gem:SetPoint("TOPRIGHT", b.v.body, "TOPRIGHT", -b.v.inset - 1 - (n - 1) * (size + 1) - math.max(8, math.floor(h * 0.4)) * 0.5, -b.v.inset)
					end
					if ArtReady() then
						gem:SetTexture(ns.Art.Path("raid"))
						Coord(gem, "gem")
					else
						gem:SetColorTexture(1, 1, 1, 1)
					end
					gem:SetVertexColor(WatchColor(wi))
					gem:Show()
				end
			end
		elseif b.pvGems then
			for _, gem in ipairs(b.pvGems) do gem:Hide() end
		end
		-- A stand-in debuff square and dispel glow.
		if not b.pvDebuff then
			b.pvDebuff = b.v.top:CreateTexture(nil, "OVERLAY", nil, 4)
			b.pvGlow = MakeNine(b.v.top, "OVERLAY", 5, true)
		end
		if data.debuff and Opt().debuffs ~= "none" then
			local c = DISPEL_COLORS[data.debuff]
			local size = DebuffSize()
			b.pvDebuff:ClearAllPoints()
			b.pvDebuff:SetSize(size, size)
			b.pvDebuff:SetPoint(DebuffPoint(b.v, size))
			b.pvDebuff:SetColorTexture(c[1], c[2], c[3], 1)
			b.pvDebuff:Show()
			if Opt().dispelGlow ~= false then
				DressNine(b.pvGlow, b, "glow", 10, 6)
				NineCall(b.pvGlow, "SetBlendMode", "ADD")
				NineCall(b.pvGlow, "SetVertexColor", c[1], c[2], c[3])
				NineCall(b.pvGlow, "Show")
			else
				NineCall(b.pvGlow, "Hide")
			end
		else
			b.pvDebuff:Hide()
			NineCall(b.pvGlow, "Hide")
		end
		b:Show()
		R.UpdateButton(b)
	end
	R.pvCount = R.pvCount + #list
	local width, height
	if across then
		width = math.min(#list, perLine) * (w + gap) - gap
		height = cols * (h + gap) - gap + labelH
	else
		width = cols * (w + gap) - gap
		height = math.min(#list, perLine) * (h + gap) - gap + labelH
	end
	return math.max(0, width), math.max(0, height)
end

function R.PreviewLayout()
	if not R.previewRoot then return end
	R.pvCount = 0
	for _, label in ipairs(R.pvLabels or {}) do label:Hide() end
	-- Laid out even when hidden: it sizes the anchors, so the movers cover the blocks.
	local on = R.Previewing()
	R.previewRoot:SetShown(on)
	if R.Enabled() then
		local opt = Opt()
		local w, h = R.Size()
		local across = opt.grow == "across"
		local perLine = math.max(1, math.min(40, opt.perLine or 5))
		local gap = opt.blockGap or 10
		local labels = opt.headers ~= false
		local x, y, maxW, maxH = 0, 0, 0, 0
		local index = 0
		local split = R.Split()
		local sized = {}
		for _, block in ipairs(PreviewBlocks()) do
			index = index + 1
			local a = split and block.key and R.blockAnchors[block.key]
			local bw, bh
			if a then
				bw, bh = FlowPreview(block[2], a.pv, { 0, 0 }, w, h, across, block[3] or perLine, block[1], labels, index)
				a.pv:SetSize(math.max(1, bw), math.max(1, bh))
				if not InCombatLockdown() and not IsInRaid() then a:SetSize(math.max(1, bw), math.max(1, bh)) end
				sized[block.key] = true
			else
				bw, bh = FlowPreview(block[2], R.previewMain, { x, -y }, w, h, across, block[3] or perLine, block[1], labels, index)
			end
			if across then
				y = y + bh + gap
				maxW = math.max(maxW, bw)
				maxH = y - gap
			else
				x = x + bw + gap
				maxW = x - gap
				maxH = math.max(maxH, bh)
			end
		end
		-- Blocks with no stand-ins fold away in the line.
		for _, key in ipairs(split and R.blockKeys or {}) do
			local a = R.blockAnchors[key]
			if a and not sized[key] and not InCombatLockdown() and not IsInRaid() then a:SetSize(0.1, 0.1) end
		end
		R.previewMain:SetSize(math.max(40, maxW), math.max(20, maxH))
		if not InCombatLockdown() then R.anchor:SetSize(math.max(40, maxW), math.max(20, maxH)) end
		-- Tanks and their targets.
		local tanksOn = opt.tanks and opt.tanks.enabled
		R.previewTanks:SetShown(tanksOn and true or false)
		if tanksOn then
			local list = {}
			for i, e in ipairs(PREVIEW) do
				if i <= PreviewCount() and e[3] == "TANK" then list[#list + 1] = PreviewData(e) end
			end
			index = index + 1
			local tw, th = FlowPreview(list, R.previewTanks, { 0, 0 }, w, h, false, 10, "TANKS", labels, index)
			local total = tw
			if opt.tanks.targets ~= false then
				local tl = {}
				for i, e in ipairs(PREVIEW_TARGETS) do
					local d = PreviewData(e, "target")
					d.kind = "target"
					tl[i] = d
				end
				index = index + 1
				local k = opt.subScale or 0.8
				local tw2 = FlowPreview(tl, R.previewTanks, { tw + 4, 0 }, math.floor(w * k + 0.5), h, false, 10, nil, labels, index)
				total = tw + 4 + tw2
			end
			R.previewTanks:SetSize(math.max(20, total), math.max(20, th))
			if not InCombatLockdown() then R.tankAnchor:SetSize(math.max(20, total), math.max(20, th)) end
		end
		local petsOn = opt.pets and opt.pets.enabled
		R.previewPets:SetShown(petsOn and true or false)
		if petsOn then
			local list = {}
			for i, e in ipairs(PREVIEW_PETS) do
				local d = PreviewData(e, "pet")
				d.kind = "pet"
				list[i] = d
			end
			index = index + 1
			local k = opt.subScale or 0.8
			local pw, ph = FlowPreview(list, R.previewPets, { 0, 0 }, math.floor(w * k + 0.5), math.floor(h * k + 0.5), across, perLine, "PETS", labels, index)
			R.previewPets:SetSize(math.max(20, pw), math.max(20, ph))
			if not InCombatLockdown() then R.petAnchor:SetSize(math.max(20, pw), math.max(20, ph)) end
		end
	end
	for i = R.pvCount + 1, #(R.pvButtons or {}) do
		R.pvButtons[i]:Hide()
		R.pvButtons[i].pv = nil
	end
end

function R.SetPreview(on)
	R.preview = on and true or false
	if InCombatLockdown() then return end
	R.PreviewLayout()
end

---------------------------------------------------------------------------
-- Events

local UNIT_EVENTS = {
	UNIT_HEALTH = "health", UNIT_MAXHEALTH = "health", UNIT_HEAL_PREDICTION = "health",
	UNIT_ABSORB_AMOUNT_CHANGED = "health", UNIT_CONNECTION = "all", UNIT_FLAGS = "health",
	UNIT_POWER_UPDATE = "power", UNIT_MAXPOWER = "power", UNIT_DISPLAYPOWER = "power",
	UNIT_NAME_UPDATE = "name", UNIT_THREAT_SITUATION_UPDATE = "threat", UNIT_PET = "all",
}

local GROUP_EVENTS = {
	"GROUP_ROSTER_UPDATE", "PLAYER_TARGET_CHANGED", "RAID_TARGET_UPDATE", "PARTY_LEADER_CHANGED",
	"PLAYER_ROLES_ASSIGNED", "READY_CHECK", "READY_CHECK_CONFIRM", "READY_CHECK_FINISHED",
	"PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED",
}

local function ForUnit(unit, fn)
	local set = unit and R.byUnit[unit]
	if not set then return end
	for b in pairs(set) do
		if b.unit == unit and b:IsShown() then fn(b) end
	end
end

local function ForShown(fn)
	for _, b in ipairs(R.buttons) do
		if b:IsShown() and b.unit then fn(b) end
	end
end

local readyHoldUntil
local function OnEvent(_, event, unit)
	local kind = UNIT_EVENTS[event]
	if kind then
		ForUnit(unit, function(b)
			if kind == "health" then UpdateHealth(b)
			elseif kind == "power" then UpdatePower(b)
			elseif kind == "name" then UpdateName(b)
			elseif kind == "threat" then UpdateThreat(b)
			else R.UpdateButton(b) end
		end)
		return
	end
	if event == "PLAYER_TARGET_CHANGED" then
		ForShown(UpdateSelected)
	elseif event == "RAID_TARGET_UPDATE" or event == "PARTY_LEADER_CHANGED" then
		ForShown(UpdateIcons)
	elseif event == "PLAYER_ROLES_ASSIGNED" then
		ForShown(function(b)
			UpdateIcons(b)
			UpdatePower(b)
		end)
	elseif event == "READY_CHECK" or event == "READY_CHECK_CONFIRM" then
		readyHoldUntil = nil
		ForShown(function(b) b.readyHold = nil; UpdateReady(b) end)
	elseif event == "READY_CHECK_FINISHED" then
		readyHoldUntil = GetTime() + READY_LINGER
		ForShown(function(b)
			b.readyHold = b.readyLast or "notready"
			if b.readyHold == "waiting" then b.readyHold = "notready" end
			UpdateReady(b)
		end)
	elseif event == "SPELLS_CHANGED" or event == "PLAYER_REGEN_ENABLED" then
		if not InCombatLockdown() then
			if R.layoutPending then
				R.layoutPending = nil
				R.Layout()
			else
				for _, b in ipairs(R.buttons) do ConfigureAuras(b) end
			end
		end
	elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
		R.SizeChanged()
		if not InCombatLockdown() then R.PreviewLayout() end
		-- The headers resize on the same event; fit the moved blocks' anchors after them.
		if C_Timer and R.Split() then C_Timer.After(0.2, R.FitBlocks) end
		ForShown(R.UpdateButton)
	end
end

local rangeClock, targetClock = 0, 0
local function OnUpdate(_, elapsed)
	rangeClock = rangeClock + elapsed
	targetClock = targetClock + elapsed
	if rangeClock >= RANGE_EVERY then
		rangeClock = 0
		ForShown(UpdateRange)
		if readyHoldUntil and GetTime() >= readyHoldUntil then
			readyHoldUntil = nil
			ForShown(function(b)
				b.readyHold, b.readyLast = nil, nil
				UpdateReady(b)
			end)
		end
	end
	if targetClock >= TARGET_EVERY then
		targetClock = 0
		ForShown(function(b)
			if not b.isTarget then return end
			local guid = UnitGUID(b.unit)
			if Secret(guid) then guid = nil end
			if guid ~= b.memberGUID then
				b.memberGUID = guid
				R.UpdateButton(b)
			else
				UpdateHealth(b)
				UpdateSelected(b)
				UpdateIcons(b)
			end
		end)
	end
end

---------------------------------------------------------------------------
-- Settings

function R.ApplySettings()
	if not R.anchor then return end
	if InCombatLockdown() then
		R.layoutPending = true
		return
	end
	R.artReady = nil
	R.Layout()
	if ns.Blizzard and ns.Blizzard.Replaced then ns.Blizzard.Replaced() end
end

function R.ResetPosition()
	R.Edit().moved = false
	ns.Refresh()
end

function R.ResetTankPosition()
	R.Edit().tanks.place.moved = false
	ns.Refresh()
end

function R.ResetPetPosition()
	R.Edit().pets.place.moved = false
	ns.Refresh()
end

-- Buff watch: each class's usual heals over time and shields, filled in once.
local WATCH_DEFAULTS = {
	PRIEST = { "Renew", "Power Word: Shield" },
	DRUID = { "Rejuvenation", "Regrowth" },
	PALADIN = { "Blessing of Freedom" },
	SHAMAN = { "Water Walking" },
}

local function SeedWatch()
	local opt = Base()
	opt.watch = opt.watch or {}
	if opt.watchSeeded then return end
	opt.watchSeeded = true
	local _, class = UnitClass("player")
	for i, name in ipairs(WATCH_DEFAULTS[class] or {}) do
		if i <= WATCH_MAX and i <= 2 then
			opt.watch[i] = opt.watch[i] or {}
			if (opt.watch[i].spells or "") == "" and (class == "PRIEST" or class == "DRUID") then
				opt.watch[i].spells = name
			end
		end
	end
	for i = 1, WATCH_MAX do
		opt.watch[i] = opt.watch[i] or {}
		opt.watch[i].color = opt.watch[i].color or { unpack(WATCH_COLORS[i]) }
		opt.watch[i].spells = opt.watch[i].spells or ""
	end
end

-- For Options: what a watch line resolves to.
function R.DescribeWatch(i)
	local w = R.Edit().watch and R.Edit().watch[i]
	local text = w and w.spells or ""
	if text == "" or not ns.SpellIDs then return "" end
	local ids, looking, unknown = ns.SpellIDs.Resolve(text)
	local n = 0
	for _ in pairs(ids or {}) do n = n + 1 end
	if (looking or 0) > 0 then return "Looking up..." end
	if n == 0 then return "|cffd06050No spell by that name.|r" end
	return ("%d spell rank%s%s"):format(n, n == 1 and "" or "s", (unknown or 0) > 0 and (", " .. unknown .. " not found") or "")
end

function R.Init()
	SeedWatch()
	local anchor = CreateFrame("Frame", "SanctuaryUIRaid", UIParent, "SecureHandlerStateTemplate")
	anchor:SetFrameStrata("LOW")
	anchor:SetSize(300, 200)
	R.anchor = anchor
	R.labelRoot = anchor
	local tankAnchor = CreateFrame("Frame", "SanctuaryUIRaidTanks", UIParent, "SecureHandlerStateTemplate")
	tankAnchor:SetFrameStrata("LOW")
	tankAnchor:SetSize(120, 60)
	R.tankAnchor = tankAnchor
	local petAnchor = CreateFrame("Frame", "SanctuaryUIRaidPets", UIParent, "SecureHandlerStateTemplate")
	petAnchor:SetFrameStrata("LOW")
	petAnchor:SetSize(120, 60)
	R.petAnchor = petAnchor

	-- The stand-ins live outside the anchors (which only show in a raid).
	local root = CreateFrame("Frame", "SanctuaryUIRaidPreview", UIParent)
	root:SetFrameStrata("LOW")
	root:SetAllPoints(UIParent)
	root:EnableMouse(false)
	root:Hide()
	R.previewRoot = root
	local function Holder(follow)
		local f = CreateFrame("Frame", nil, root)
		f:SetPoint("TOPLEFT", follow, "TOPLEFT")
		f:SetSize(10, 10)
		return f
	end
	R.previewMain = Holder(anchor)
	R.previewTanks = Holder(tankAnchor)
	R.previewPets = Holder(petAnchor)

	R.mover = ns.MakeMover(anchor, "Raid", Opt, "Reset its position in /sanctuary > Raid.", UIParent)
	R.tankMover = ns.MakeMover(tankAnchor, "Raid tanks", function() return Opt().tanks.place end, "Reset its position in /sanctuary > Raid > Tanks.", UIParent)
	R.petMover = ns.MakeMover(petAnchor, "Raid pets", function() return Opt().pets.place end, "Reset its position in /sanctuary > Raid > Pets.", UIParent)

	local events = CreateFrame("Frame", nil, UIParent)
	for _, event in ipairs(GROUP_EVENTS) do pcall(events.RegisterEvent, events, event) end
	for event in pairs(UNIT_EVENTS) do pcall(events.RegisterEvent, events, event) end
	events:SetScript("OnEvent", OnEvent)
	events:SetScript("OnUpdate", OnUpdate)
	R.events = events
	if ns.OnHotChanged then
		ns.OnHotChanged(function() ForShown(UpdateHealth) end)
	end
	R.Layout()
end

-- For /sanctuary check and the tests.
function R.Status()
	local shown = 0
	for _, b in ipairs(R.buttons) do if b:IsShown() then shown = shown + 1 end end
	return ("Raid frames: %s, %s, %d buttons made, %d shown%s"):format(
		R.Enabled() and "on" or "off", R.STYLE_NAMES[R.Style()], #R.buttons, shown,
		HAS_CONTAINERS and "" or ", no aura containers")
end
