-- Run from the repo root: lua5.1 tools/watch_judgement_test.lua
-- #53: Judgement doesn't end the seal. In combat (buffs hidden) a seal cast keeps its globe
-- aura and its button timer through Judgement, until it runs out or another seal replaces it.
local now = 1000
function GetTime() return now end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function date() return "00:00:00" end
function UnitName() return "Tester" end
function UnitClass() return "Paladin", "PALADIN" end
function UnitExists() return false end
function UnitIsUnit() return false end
function UnitCanAssist() return false end
function InCombatLockdown() return true end
UIParent = {}
local NAMES = { [20165] = "Seal of Light", [20166] = "Seal of Wisdom", [21084] = "Seal of Righteousness", [20271] = "Judgement" }
C_Spell = { GetSpellName = function(id) return NAMES[id] end }

local frames = {}
function CreateFrame()
	local f = { scripts = {} }
	function f:SetScript(k, fn) self.scripts[k] = fn end
	function f:RegisterEvent() end
	function f:RegisterUnitEvent() end
	frames[#frames + 1] = f
	return f
end

local auras, denied, icons = {}, false, 3
SanctuaryUI = {}
local ns = SanctuaryUI
ns.db = { global = {} }
function ns.DB() return { globeAuras = { testLength = 30, effects = {} } } end
function ns.Secret() return false end
function ns.Log() end
function ns.Print() end
function ns.DescribedLength() return nil end
function ns.BuffIcons() return icons end
function ns.ReadAuras()
	if denied then return {}, "denied", true end
	return auras, "test", false
end
local forgotten = {}
ns.ActiveSkill = { Forget = function(name) forgotten[#forgotten + 1] = name end }

for _, file in ipairs({ "SanctuaryUI/WatchEffects.lua", arg[1] or "SanctuaryUI/Watch.lua" }) do
	assert(loadfile(file))()
end
ns.Watch.Init()
local driver = ns.Watch.driver
local function event(name, ...) driver.scripts.OnEvent(driver, name, ...) end
local function tick(seconds)
	local stop = now + seconds
	while now < stop do
		now = now + 0.05
		driver.scripts.OnUpdate(driver)
	end
end

local fails = 0
local function check(what, got, want)
	local ok = got == want
	if not ok then fails = fails + 1 end
	print(("%s %s  got %s want %s"):format(ok and "ok  " or "FAIL", what, tostring(got), tostring(want)))
end

-- Out of combat: a reading of Seal of Wisdom teaches its 30 s length.
auras = { { spellId = 20166, name = "Seal of Wisdom", duration = 30, expirationTime = now + 30 } }
event("UNIT_AURA", "player")
tick(0.2)
check("reading: Seal of Wisdom up", ns.Watch.State("sealOfWisdom").up, true)

-- Combat: buffs hidden. Reseal, then Judgement with a buff icon going at the same moment.
denied = true
event("PLAYER_REGEN_DISABLED")
tick(0.2)
local castAt = now
event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 20166)
tick(0.5)
local st = ns.Watch.State("sealOfWisdom")
check("cast: Seal of Wisdom up", st.up, true)
local expires = st.expires
check("cast: 30 s timer", expires and math.floor(expires - castAt + 0.5), 30)
wipe(forgotten)
event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", 20271)
icons = icons - 1
tick(2)
st = ns.Watch.State("sealOfWisdom")
check("judged: seal still up", st.up, true)
check("judged: timer unchanged", st.expires, expires)
check("judged: button timer not forgotten", #forgotten, 0)
-- A second Judgement later on, too.
tick(8)
event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", 20271)
tick(2)
check("judged twice: seal still up", ns.Watch.State("sealOfWisdom").up, true)

-- Another seal replaces it.
event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-4", 20165)
tick(0.5)
check("replaced: Seal of Wisdom down", ns.Watch.State("sealOfWisdom").up, false)
check("replaced: Seal of Light up", ns.Watch.State("sealOfLight").up, true)
event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-5", 20271)
tick(2)
check("judged: Seal of Light still up", ns.Watch.State("sealOfLight").up, true)

-- And it runs out on its own time.
tick(30)
check("ran out: Seal of Light down", ns.Watch.State("sealOfLight").up, false)

-- Test mode's Judgement keeps the seal too.
ns.Watch.Test("sealOfWisdom")
ns.Watch.Test("judge")
tick(2)
check("test mode: judged seal still up", ns.Watch.State("sealOfWisdom").up, true)
ns.Watch.SetTest(false)

print(fails == 0 and "all passed" or ("FAILS " .. fails))
os.exit(fails == 0 and 0 or 1)
