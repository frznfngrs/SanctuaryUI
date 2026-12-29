-- Run from the repo root: lua5.1 tools/heal_probe_test.lua
-- The healer mark probe with hidden spell IDs: marks light, last a minute, survive the plate
-- going away, aren't put out by later attacks, and never put a player's name in the log.
-- Secrets are tables that throw when compared by order, concatenated or formatted as numbers.
local meta = { __tostring = function() error("secret read") end, __concat = function() error("secret read") end }
local function Hide(v) return setmetatable({ hidden = v }, meta) end
local function IsHidden(v) return getmetatable(v) == meta end
local now, log, timers = 100, {}, {}
SanctuaryUI = {
	Secret = IsHidden,
	Log = function(fmt, ...) log[#log + 1] = fmt:format(...) end,
	Print = function() end,
}
function GetTime() return now end
function wipe(t) for k in pairs(t) do t[k] = nil end end
function IsInInstance() return true, "pvp" end
function InCombatLockdown() return true end
C_Timer = { After = function(s, fn) timers[#timers + 1] = { now + s, fn } end }
local scripts
local function Region()
	local r = { shown = true, alpha = 1 }
	for _, m in ipairs({ "SetSize", "SetPoint", "SetFrameStrata", "SetText", "SetTextColor", "SetTexture", "RegisterEvent", "UnregisterAllEvents" }) do r[m] = function() end end
	function r:Show() self.shown = true end
	function r:Hide() self.shown = false end
	function r:SetAlphaFromBoolean(v, a, b)
		local real = v
		if IsHidden(v) then real = v.hidden end
		assert(type(real) == "boolean")
		self.alpha, self.secretAlpha = real and a or b, IsHidden(v)
	end
	function r:GetAlpha() return self.secretAlpha and Hide(self.alpha) or self.alpha end
	r.CreateTexture, r.CreateFontString = Region, Region
	r.scripts = {}
	function r:SetScript(k, fn) self.scripts[k] = fn end
	return r
end
local made = {}
function CreateFrame() local r = Region() made[#made + 1] = r return r end
local units, plates = {}, {}
C_NamePlate = { GetNamePlateForUnit = function(u) return plates[u] end }
function UnitExists(u) return units[u] ~= nil end
function UnitIsPlayer(u) return units[u].player end
function UnitCanAttack(_, u) return units[u].enemy end
function UnitName(u) return units[u].name, nil end
function UnitClass() return Hide("Priest"), Hide("PRIEST") end
function UnitGUID() return Hide("guid") end
local HELP, HARM = { [1] = true, [2] = false }, { [1] = false, [2] = true }
C_Spell = {
	IsSpellHelpful = function(id) return Hide(HELP[id.hidden]) end,
	IsSpellHarmful = function(id) return Hide(HARM[id.hidden]) end,
}
function GetNumBattlefieldScores() return 1 end
function RequestBattlefieldScoreData() end
C_PvP = { GetScoreInfo = function() return { name = "Enemyname", classToken = "PRIEST", healingDone = Hide(5), talentSpec = Hide("Holy") } end }

dofile("SanctuaryUI/HealProbe.lua")
local driver = made[1]
local function Fire(...) driver.scripts.OnEvent(driver, ...) end
local function Lit(o) for _, m in ipairs(o.marks) do if m.shown and m.alpha == 1 then return true end end return false end
local function Wait(s)
	now = now + s
	for i = #timers, 1, -1 do if timers[i][1] <= now then table.remove(timers, i)[2]() end end
	driver.scripts.OnUpdate(driver, s)
end
local function Cast(unit, id)
	Fire("UNIT_SPELLCAST_START", unit, "g", Hide(id))
	Wait(2)
	Fire("UNIT_SPELLCAST_SUCCEEDED", unit, "g", Hide(id))
	Fire("UNIT_SPELLCAST_STOP", unit, "g", Hide(id))
end

units.nameplate1 = { player = true, enemy = true, name = "Enemyname" }
units.nameplate2 = { player = true, enemy = false, name = "Friendname" }
plates.nameplate1, plates.nameplate2 = Region(), Region()
SanctuaryUI.HealProbe.Run()
assert(#made == 2, "only the enemy gets marks")
local o = made[2]
assert(not Lit(o))
Cast("nameplate1", 2)
assert(not Lit(o), "an attack lights nothing")
Fire("UNIT_SPELLCAST_START", "nameplate1", "g", Hide(1))
assert(o.heal.shown and o.heal.alpha == 1 and o.harm.alpha == 0, "HEAL while casting")
Wait(2)
Fire("UNIT_SPELLCAST_STOP", "nameplate1", "g", Hide(1))
assert(not o.heal.shown and Lit(o), "the mark outlives the cast")
Cast("nameplate1", 2) Cast("nameplate1", 2)
assert(Lit(o), "attacks don't put it out")
Fire("UPDATE_BATTLEFIELD_SCORE")
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
assert(not o.shown)
units.nameplate3, plates.nameplate3 = units.nameplate1, Region()
Fire("NAME_PLATE_UNIT_ADDED", "nameplate3")
assert(Lit(made[3]), "remembered by name on a new plate")
Wait(61)
assert(not Lit(made[3]), "gone after a minute")
Fire("UNIT_SPELLCAST_SUCCEEDED", "nameplate3", "g", Hide(1))
assert(made[3].heal.shown and not Lit(made[3]), "an instant flashes, isn't kept")
Wait(2)
assert(not made[3].heal.shown)
SanctuaryUI.HealProbe.Run()
local all = table.concat(log, "\n")
assert(not all:find("Enemyname") and not all:find("Friendname"), "no names in the log")
assert(not all:find("error"), all)
assert(all:find("helpful SECRET") and all:find("with a class: yes"), all)
print(all)
print("heal probe: ok")
