-- Run from the repo root: lua5.1 tools/party_auras_test.lua [SanctuaryUI/Party.lua]
-- Offline check for #57: which aura a party row's hover place shows (the row's own filter and
-- order, not every buff by raw index), the dispellable debuffs first, and a shaman's totem
-- buffs learned from their own buffs and shown after the rest.
SanctuaryUI = { Party = {} }
local ns = SanctuaryUI
local combat, class = false, "SHAMAN"
function InCombatLockdown() return combat end
function issecretvalue(v) return type(v) == "table" and v.secret == true end
function UnitClass() return class, class end
function UnitIsUnit(a, b) return a == b end
function IsPlayerSpell(id) return ns.known[id] == true end
ns.known = {}
local SECRET = { secret = true }

local db = { party = { buffsFrom = "mine", maxBuffs = 3, maxDebuffs = 4, dispelIcons = true, totemBuffs = true } }
ns.db = { global = {} }
function ns.DB() return db end

-- The auras on each unit, by base filter; PLAYER answers from sourceUnit.
local auras = {}
function ns.ReadAuras(unit, filter)
	local list = {}
	for i, a in ipairs(auras[unit] and auras[unit][filter] or {}) do
		local copy = {}
		for k, v in pairs(a) do copy[k] = v end
		copy.index = i
		list[#list + 1] = copy
	end
	return list, "index", false
end
C_UnitAuras = {
	IsAuraFilteredOutByInstanceID = function(unit, id, filter)
		for _, a in ipairs(auras[unit].HELPFUL) do
			if a.auraInstanceID == id then return not (a.sourceUnit == "player") end
		end
		return true
	end,
}
local totems = {}
function GetTotemInfo(slot)
	local name = totems[slot]
	return name ~= nil, name or ""
end

local path = arg[1] or "SanctuaryUI/Party.lua"
local chunk = assert(loadfile(path))
chunk()
local P = ns.Party

local failures = 0
local function check(cond, what)
	if not cond then
		failures = failures + 1
		print("FAIL: " .. what)
	end
end
local function ids(list)
	local out = {}
	for i, a in ipairs(list or {}) do out[i] = a.spellId .. "@" .. a.index end
	return table.concat(out, ",")
end

-- Totem names to the start of their buffs' names.
check(P.TotemBuffStem("Mana Spring Totem") == "Mana Spring", "Mana Spring Totem stem")
check(P.TotemBuffStem("Windfury Totem III") == "Windfury", "ranked totem stem")
check(P.TotemBuffStem("Totem of Wrath") == "Totem of Wrath", "Totem of Wrath stem")
check(P.TotemBuffStem("Wrath of Air Totem") == "Wrath of Air", "Wrath of Air stem")
check(P.TotemBuffStem("") == nil and P.TotemBuffStem(nil) == nil, "no stem from nothing")

-- The bug: a member with someone's Fortitude first, then the shaman's totem buffs (cast by the
-- totem, so not PLAYER) and the shaman's own Earth Shield.
auras.party1 = {
	HELPFUL = {
		{ auraInstanceID = 10, spellId = 1243, name = "Power Word: Fortitude", sourceUnit = "party2", canApplyAura = false },
		{ auraInstanceID = 11, spellId = 25584, name = "Windfury Totem", sourceUnit = nil, canApplyAura = false },
		{ auraInstanceID = 12, spellId = 25569, name = "Mana Spring", sourceUnit = nil, canApplyAura = false },
		{ auraInstanceID = 13, spellId = 974, name = "Earth Shield", sourceUnit = "player", canApplyAura = true },
	},
	HARMFUL = {
		{ auraInstanceID = 20, spellId = 1, name = "Rend", dispelName = nil, sourceUnit = "target" },
		{ auraInstanceID = 21, spellId = 2, name = "Poison", dispelName = "Poison", sourceUnit = "target" },
		{ auraInstanceID = 22, spellId = 3, name = "Shadow Word: Pain", dispelName = "Magic", sourceUnit = "target" },
		{ auraInstanceID = 23, spellId = 4, name = "Plague", dispelName = "Disease", sourceUnit = "target" },
	},
}

-- Yours, nothing learned yet: only Earth Shield (HELPFUL index 4); the next places are empty
-- (they used to show Windfury and Mana Spring tooltips over nothing).
local shown = P.RowAuras("party1", "mine", { totems = true })
check(ids(shown) == "974@4", "yours before learning: " .. ids(shown))
check(shown[2] == nil, "an empty place has no aura")

-- Learning: a totem down, its buff on you; out of combat only.
auras.player = { HELPFUL = {
	{ auraInstanceID = 1, spellId = 25584, name = "Windfury Totem" },
	{ auraInstanceID = 2, spellId = 25569, name = "Mana Spring" },
	{ auraInstanceID = 3, spellId = 974, name = "Earth Shield" },
} }
totems[2], totems[3] = "Windfury Totem V", "Mana Spring Totem"
combat = true
check(P.LearnTotemBuffs() == false, "nothing learned in combat")
combat = false
check(P.LearnTotemBuffs() == true, "learned out of combat")
check(ns.db.global.totemBuffs[25584] and ns.db.global.totemBuffs[25569] and not ns.db.global.totemBuffs[974], "learned the totem buffs only")
check(P.LearnTotemBuffs() == false, "nothing new the second time")

-- Now the row: Earth Shield, then the totem group (sorted by instance ID).
shown = P.RowAuras("party1", "mine", { totems = true })
check(ids(shown) == "974@4,25584@2,25569@3", "yours with totems: " .. ids(shown))
-- A client that refused the totem group: the places don't pretend it's there.
shown = P.RowAuras("party1", "mine", { totems = false })
check(ids(shown) == "974@4", "no totem group: " .. ids(shown))
-- Not a shaman: no totem group.
class = "PRIEST"
shown = P.RowAuras("party1", "mine", { totems = true })
check(ids(shown) == "974@4", "priest: " .. ids(shown))
class = "SHAMAN"
-- Option off.
db.party.totemBuffs = false
check(ids(P.RowAuras("party1", "mine", { totems = true })) == "974@4", "totem buffs off")
db.party.totemBuffs = true

-- Everyone's: all four, yours first, then by instance ID.
db.party.buffsFrom = "all"
db.party.maxBuffs = 6
shown = P.RowAuras("party1", "mine", { totems = true })
check(ids(shown) == "974@4,1243@1,25584@2,25569@3", "everyone's: " .. ids(shown))
db.party.buffsFrom, db.party.maxBuffs = "mine", 3

-- Debuffs: a shaman who knows Cure Poison and Disease Cleansing Totem gets those first.
ns.known[526], ns.known[8170] = true, true
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "2@2,4@4,1@1,3@3", "dispellable first: " .. ids(shown))
-- One line only: the dispellable ones keep their places inside Most debuffs and the others
-- drop first when the row is full.
db.party.maxDebuffs = 3
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "2@2,4@4,1@1", "row of 3, others drop: " .. ids(shown))
db.party.maxDebuffs = 2
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "2@2,4@4", "row of 2, only the dispellable: " .. ids(shown))
db.party.maxDebuffs = 1
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "2@2" and #shown == 1, "row of 1, never a second line: " .. ids(shown))
db.party.maxDebuffs = 4
db.party.dispelIcons = false
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "1@1,2@2,3@3,4@4", "dispellable glow off: " .. ids(shown))
db.party.maxDebuffs = 2
shown = P.RowAuras("party1", "debuffs", { cure = true })
check(ids(shown) == "1@1,2@2", "plain row capped at Most debuffs: " .. ids(shown))
db.party.maxDebuffs = 4
db.party.dispelIcons = true
local types = P.MyDispelTypes()
check(types.Poison and types.Disease and not types.Magic, "shaman dispel types from Cure Poison and the Disease Cleansing Totem")

-- Hidden aura data (combat): no guess from here, the place falls back to the row's filter.
auras.party1.HELPFUL[1].auraInstanceID = SECRET
check(P.RowAuras("party1", "mine", { totems = true }) == nil, "secret data gives nil")
auras.party1.HELPFUL[1].auraInstanceID = 10

-- An aura the reader skipped as hidden (a gap in the indexes): no guess either.
local read = ns.ReadAuras
ns.ReadAuras = function(unit, filter)
	local list = read(unit, filter)
	table.remove(list, 1)
	return list, "slots", false
end
check(P.RowAuras("party1", "mine", { totems = true }) == nil, "a skipped aura gives nil")
ns.ReadAuras = read

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("party auras: ok")
