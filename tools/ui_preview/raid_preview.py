"""Offline check of the raid frames (Raid.lua): the real Lua in lupa against wow.lua. Draws the
preview raid in each look and grouping with the real art, then drives a mock secure header
(buttons made through the header's CallMethod, units set as attributes) through roster, health,
target and role events and asserts what the buttons show.

Run: PYTHONPATH=~/.cache/sanctuary-preview-py ~/.venv/bin/python tools/ui_preview/raid_preview.py [out_dir]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "shots")
sys.argv = [sys.argv[0], OUT]
src = open(os.path.join(HERE, "render.py")).read()
exec(compile(src[:src.index("def errors():")], "render.py", "exec"))
os.makedirs(OUT, exist_ok=True)

lua.execute(r'''
local ns = SanctuaryUI
local proto = getmetatable(UIParent)
local old = proto.__index
local function Fit(self)
	local f = self.fill
	if not f then return end
	local lo, hi, v = self.min or 0, self.max or 1, self.value or 0
	f.frac = (hi > lo) and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0
	f.vertical = self.orient == "VERTICAL"
end
MISSING = {}
local extra = {
	SetStatusBarTexture = function(self, p)
		if not self.fill then
			self.fill = self:CreateTexture(nil, "ARTWORK")
			self.fill.fillOf = self
		end
		self.fill.tex = p
		Fit(self)
	end,
	GetStatusBarTexture = function(self) return self.fill end,
	SetStatusBarColor = function(self, r, g, b, a) if self.fill then self.fill.colorTex = { r, g, b, a or 1 } self.fill.tex = nil end end,
	SetOrientation = function(self, o) self.orient = o Fit(self) end,
	SetMinMaxValues = function(self, a, b) self.min, self.max = a, b Fit(self) end,
	GetMinMaxValues = function(self) return self.min, self.max end,
	SetValue = function(self, v) self.value = v Fit(self) end,
	GetValue = function(self) return self.value end,
	SetClipsChildren = function(self, v) self.clips = v end,
	SetFormattedText = function(self, f, ...) self.text = string.format(f, ...) end,
	SetText = function(self, t)
		if self.kind == "FontString" and not self.font then error("FontString:SetText(): Font not set", 2) end
		return old(self, "SetText")(self, t)
	end,
	SetAlphaFromBoolean = function(self, b, t, f) self.alpha = b and t or f end,
	GetAlpha = function(self) return self.alpha or 1 end,
	IsShown = function(self) return self.shown end,
	IsVisible = function(self) local w = self while w do if not w.shown then return false end w = w.parent end return true end,
	GetParent = function(self) return self.parent end,
	SetParent = function(self, p) self.parent = p end,
	SetDrawLayer = function(self, layer, sub) self.sub = sub end,
	SetAttribute = function(self, k, v)
		self.attrs = self.attrs or {}
		self.attrs[k] = v
		if self.scripts.OnAttributeChanged then self.scripts.OnAttributeChanged(self, k, v) end
	end,
	GetAttribute = function(self, k) return self.attrs and self.attrs[k] end,
	SetWidth = function(self, w) self.w = w if self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self, w, self.h) end end,
	IsProtected = function() return false end,
	IsForbidden = function() return false end,
	GetChildren = function(self)
		local list = {}
		for _, w in ipairs(ALL) do if w.parent == self and w.kind ~= "Texture" and w.kind ~= "FontString" then list[#list + 1] = w end end
		return unpack(list)
	end,
}
proto.__index = function(t, k)
	if extra[k] then return extra[k] end
	local m = old(t, k)
	return m
end
ns.Fonts = ns.Fonts or {}
ns.Fonts.Set = function(fs, role, size) fs:SetFont(role, size) end
ns.Fonts.Path = function(role) return role end
ns.Or = function(v, d) if v == nil then return d end return v end
ns.LogError = function(_, m) print("LOGERR " .. m) ERRORS[#ERRORS + 1] = m end
ns.MovedPoint = function() return 400, 600 end
ns.MakeMover = function(anchor) return CreateFrame("Frame", nil, anchor) end
-- As Core.lua.
ns.IsUnlocked = function(group) return not ns.DB().locked or (group ~= nil and ns.moveOnly == group) end
ns.Unlocked = function(group) return ns.IsUnlocked(group) and not InCombatLockdown() end
ns.IncomingHeals = function() return 0, 0, false end
ns.SpellIDs = { Resolve = function(text)
	if text == "Renew" then return { [139] = true, [6074] = true }, 0, 0 end
	if text == "Power Word: Shield" then return { [17] = true }, 0, 0 end
	return {}, 0, 1
end }
ns.Party = { MyDispelTypes = function() return { Magic = true, Disease = true }, true end }
ns.Refresh = function() ns.Raid.ApplySettings() end
ns.Blizzard = { Replaced = function() end }
function SetRaidTargetIconTexture(t, i) t.tex = "raid" .. i end
RAID_CLASS_COLORS = {
	WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
	ROGUE = { r = 1, g = 0.96, b = 0.41 }, PRIEST = { r = 1, g = 1, b = 1 }, SHAMAN = { r = 0, g = 0.44, b = 0.87 },
	MAGE = { r = 0.25, g = 0.78, b = 0.92 }, WARLOCK = { r = 0.53, g = 0.53, b = 0.93 }, DRUID = { r = 1, g = 0.49, b = 0.04 },
}
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
-- Units: the player and a raid roster the mock header hands out.
UNITS = {
	player = { name = "Talickk", class = "WARRIOR", hp = 3600, max = 3600, role = "TANK" },
}
function UnitExists(u) return UNITS[u] ~= nil end
function UnitName(u) return UNITS[u] and UNITS[u].name end
function UnitClass(u) local d = UNITS[u] return d and d.class, d and d.class end
function UnitHealth(u) return UNITS[u] and UNITS[u].hp or 0 end
function UnitHealthMax(u) return UNITS[u] and UNITS[u].max or 1 end
function UnitPower(u) return 70 end
function UnitPowerMax(u) return 100 end
function UnitPowerType(u) return 0, "MANA" end
function UnitIsConnected(u) return not (UNITS[u] and UNITS[u].offline) end
function UnitIsDead(u) return UNITS[u] and UNITS[u].hp == 0 or false end
function UnitIsGhost() return false end
function UnitIsPlayer(u) return UNITS[u] and not UNITS[u].npc or false end
function UnitGroupRolesAssigned(u) return UNITS[u] and UNITS[u].role or "NONE" end
function UnitIsGroupLeader(u) return UNITS[u] and UNITS[u].leader or false end
function UnitIsGroupAssistant() return false end
function GetRaidTargetIndex(u) return UNITS[u] and UNITS[u].mark end
function UnitIsUnit(a, b) return a == b or (a == "target" and TARGET == b) end
function UnitThreatSituation(u) return UNITS[u] and UNITS[u].threat or 0 end
function UnitInRange(u) return not (UNITS[u] and UNITS[u].far), true end
function UnitGUID(u) return UNITS[u] and ("G-" .. UNITS[u].name) end
function UnitIsFriend() return false end
function UnitReaction() return 2 end
function IsInRaid() return INRAID end
function GetNumGroupMembers() return 20 end
function RegisterStateDriver(f, k, v) f.driver = v end
function UnregisterStateDriver(f) f.driver = nil end
function GetReadyCheckStatus() return nil end
PowerBarColor = { MANA = { r = 0, g = 0.4, b = 1 } }
ClickCastFrames = {}
''')
load(SRC + "/Raid.lua")
lua.execute(r'''
local ns = SanctuaryUI
PROFILE.locked = true
ns.Raid.Init()
''')


def shot(name, settings, K=1.6):
    lua.execute("local o = SanctuaryUI.DB().raid " + settings + " SanctuaryUI.Raid.preview = true SanctuaryUI.Raid.Layout()")
    draw(f"{OUT}/raid-{name}.png", "SanctuaryUIRaidPreview", K=K)


shot("forged-groups", 'o.style = "forged" o.groupBy = "group" o.pets.enabled = true')
shot("forged-roles", 'o.groupBy = "role" o.pets.enabled = false')
shot("cells-groups", 'o.style = "cells" o.groupBy = "group"')
shot("cells-roles", 'o.groupBy = "role"')
shot("slate-groups", 'o.style = "slate" o.groupBy = "group"')
shot("slate-class-across", 'o.groupBy = "class" o.grow = "across" o.perLine = 8')
shot("forged-one-block-big", 'o.style = "forged" o.groupBy = "none" o.allOrder = "role" o.grow = "down" o.perLine = 10 o.size = { forged = { w = 150, h = 34 } } o.healthText = "percent"')
shot("cells-size-40", 'o.style = "cells" o.groupBy = "group" o.grow = "down" o.perLine = 5 o.size = {} o.healthText = "missing" SanctuaryUI.Raid.editSize = 40')
shot("forged-size-5", 'o.style = "forged" SanctuaryUI.Raid.editSize = 5')
lua.execute("SanctuaryUI.Raid.editSize = nil")
shot("forged-split", 'o.style = "forged" o.groupBy = "group" o.split = true o.blocks = { Group3 = { moved = true } }')
lua.execute("local o = SanctuaryUI.DB().raid o.split = false o.blocks = {}")

# The secure header path: a mock header makes buttons through CallMethod, the roster comes in
# as unit attributes.
lua.execute(r'''
local ns, R = SanctuaryUI, SanctuaryUI.Raid
local o = ns.DB().raid
o.size = {} o.style = "forged" o.groupBy = "role" o.grow = "down" o.perLine = 5 o.healthText = "missing"
R.preview = false
INRAID = true
R.Layout()
local h = assert(R.headers.RoleHEALER, "healer block made")
assert(h.attrs.roleFilter == "HEALER" and h.attrs.strictFiltering == true, "role filter")
assert(h.attrs.groupFilter:find("1,2,3") and h.attrs.groupFilter:find("PRIEST"), "groups and classes in the strict filter")
assert(h.attrs.showRaid == true, "shown in raids")
assert(R.headers.Group1 == nil or R.headers.Group1.attrs.showRaid == false, "group blocks off in role mode")
-- The header making a button: the CONFIG snippet sets size and click types, then calls back.
local b = CreateFrame("Button", "SanctuaryUIRaidRoleHEALERUnitButton1", h)
b:SetAttribute("unitsuffix", nil)
h.initialConfigFunction(h, b:GetName())
assert(b.v, "button built")
UNITS.raid3 = { name = "Lysandra", class = "PRIEST", hp = 2000, max = 3000, role = "HEALER", far = true }
b:SetAttribute("unit", "raid3")
assert(b.unit == "raid3", "tracks its unit")
assert(R.byUnit.raid3[b], "mapped")
assert(b.v.name.text == "Lysandra", "name: " .. tostring(b.v.name.text))
assert(b.v.hp.text and b.v.hp.text:find("^%-"), "missing health text: " .. tostring(b.v.hp.text))
assert(b.v.role.shown, "role medallion shown")
assert(b.v.power.shown, "healer gets the resource strip")
b.scripts.OnUpdate = nil
R.events.scripts.OnUpdate(R.events, 1)
assert(b.v.body.alpha < 1, "out of range fades")
UNITS.raid3.hp = 3000
Fire("UNIT_HEALTH", "raid3")
assert(b.v.hp.alpha == 0, "full health hides the text")
UNITS.raid3.hp = 0
Fire("UNIT_HEALTH", "raid3")
assert(b.v.status.text == "Dead", "dead")
TARGET = "raid3"
Fire("PLAYER_TARGET_CHANGED")
local goldShown = false
for _, t in pairs(b.v.gold.parts) do if t.shown then goldShown = true end end
assert(goldShown, "gold rim on your target")
-- The header moves someone else onto the button.
UNITS.raid7 = { name = "Brontar", class = "DRUID", hp = 1000, max = 4000, role = "TANK", threat = 3 }
b:SetAttribute("unit", "raid7")
assert(R.byUnit.raid3[b] == nil and R.byUnit.raid7[b], "remapped")
assert(b.v.name.text == "Brontar" and b.v.corner.shown, "new unit drawn, aggro flag")
-- Tank targets: unitsuffix.
local th = R.headers.TankTargets
assert(th and th.attrs.unitsuffix == "target", "tank targets header")
local tb = CreateFrame("Button", "SanctuaryUIRaidTankTargetsUnitButton1", th)
th.initialConfigFunction(th, tb:GetName())
tb:SetAttribute("unitsuffix", "target")
UNITS.raid7target = { name = "Onyxia", class = "WARRIOR", hp = 50, max = 100, npc = true }
tb:SetAttribute("unit", "raid7")
assert(tb.unit == "raid7target" and tb.isTarget, "target unit: " .. tostring(tb.unit))
assert(tb.v.name.text == "Onyxia", "target named")
-- Switching look redresses the made buttons.
o.style = "cells"
R.ApplySettings()
assert(b.v.style == "cells", "redressed")
o.enabled = false
R.ApplySettings()
assert(R.anchor.driver == nil and not R.anchor.shown, "off: hidden, no driver")
''')
print("header path ok")

# Settings per raid size: a size's own copy is used by raids of that size, others share.
lua.execute(r'''
local ns, R = SanctuaryUI, SanctuaryUI.Raid
local o = ns.DB().raid
o.enabled = true o.style = "forged" o.groupBy = "group" o.size = {}
INRAID = false
R.SetEditSize(40)
assert(R.Edit() == o, "no own settings yet: edits the shared ones")
R.SetOwn(40, true)
local own = R.Own(40)
assert(own and own ~= o and rawget(own, "sizes") == nil and rawget(own, "enabled") == nil, "own copy, without sizes or enabled")
assert(own.tanks ~= o.tanks and own.tanks.enabled == o.tanks.enabled, "deep copy")
assert(R.Edit() == own, "edits the size's own")
own.style = "cells"
assert(R.Style() == "cells", "stand-ins show the size being edited")
R.SetEditSize(nil)
assert(R.Style() == "forged", "shared")
-- In a raid: the instance's size, else the member count.
INRAID = true
GetInstanceInfo = function() return "Alterac Valley", "pvp", 0, "", 40 end
assert(R.ActiveSize() == 40 and R.Style() == "cells", "AV uses 40's")
GetInstanceInfo = function() return "Warsong Gulch", "pvp", 0, "", 10 end
assert(R.ActiveSize() == 10 and R.Style() == "forged", "WSG has none: shared")
GetInstanceInfo = function() return "", "none", 0, "", 0 end
GetNumGroupMembers = function() return 27 end
assert(R.ActiveSize() == 40, "27 out in the world rounds to 40")
R.SetOwn(40, false)
assert(R.Own(40) == nil and R.Style() == "forged", "back to shared")
INRAID = false
o.style = "forged"
''')
print("sizes ok")

# Blocks moved one by one, and moving the raid frames alone.
lua.execute(r'''
local ns, R = SanctuaryUI, SanctuaryUI.Raid
local o = ns.DB().raid
o.enabled = true o.style = "forged" o.groupBy = "group" o.grow = "down" o.size = {} o.groups = {}
o.split = true o.blocks = {}
INRAID = false
R.preview = false
R.Layout()
assert(#R.blockKeys == 8, "a block anchor per group: " .. #R.blockKeys)
local g1, g2 = R.blockAnchors.Group1, R.blockAnchors.Group2
assert(R.headers.Group1:GetParent() == g1, "header rides its block anchor")
assert(g1.points[1][2] == R.anchor, "first block starts the line")
assert(g2.points[1][2] == g1 and g2.points[1][3] == "TOPRIGHT", "next block follows in line")
-- Moving group 1 takes it out of the line; group 2 starts it.
o.blocks.Group1 = { moved = true, mx = 300, my = 300 }
R.Layout()
assert(g1.points[1][2] == UIParent, "moved block placed on its own")
assert(g2.points[1][2] == R.anchor, "the line closes up")
-- A moved block keeps its top-left corner when its size changes (MovedPoint mock: 400, 600).
o.blocks.Group1.mw, o.blocks.Group1.mh = 100, 200
for _, size in ipairs({ { 100, 200 }, { 100, 120 } }) do
	g1:SetSize(size[1], size[2])
	R.Place()
	local p = g1.points[1]
	assert(p[1] == "TOPLEFT" and p[4] == 350 and p[5] == 700, "moved block pinned by its corner: " .. tostring(p[1]) .. " " .. p[4] .. "," .. p[5])
end
-- Movers: hidden while locked, shown when only the raid frames move (ActionBar passes
-- ns.Unlocked("raid") in).
PROFILE.locked = true
R.UpdateMovers(ns.Unlocked("raid"))
assert(not g1.mover.shown and not R.mover.shown, "locked: no movers")
ns.moveOnly = "party"
R.UpdateMovers(ns.Unlocked("raid"))
assert(not g1.mover.shown and not R.Previewing(), "another frame moving: none here")
ns.moveOnly = "raid"
R.UpdateMovers(ns.Unlocked("raid"))
assert(g1.mover.shown and g2.mover.shown, "raid-only move shows the block movers")
assert(not R.mover.shown, "the whole-raid mover steps aside for blocks")
assert(R.Previewing(), "stand-ins while moving")
R.UpdateMovers(false)
assert(not g1.mover.shown, "combat hides them")
ns.moveOnly = nil
-- Off again: headers back on the raid anchor.
o.split = false
R.Layout()
assert(R.headers.Group1:GetParent() == R.anchor, "back on the raid anchor")
R.UpdateMovers(true)
assert(not g1.mover.shown and R.mover.shown, "not split: the whole-raid mover, no block movers")
o.blocks = {}
''')
print("blocks ok")
errs, printed = lua.eval("ERRORS"), lua.eval("PRINTED")
errs = [errs[i] for i in range(1, len(errs) + 1)]
print("errors:", len(errs), errs[:5])
