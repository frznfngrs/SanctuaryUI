-- Run from the repo root: lua5.1 tools/alts_test.lua
-- Offline check for Alts.lua (#64): bag and bank scans, who-holds-what in item tooltips,
-- the gold tooltip and forgetting a character, against stand-in bags and saved data.
SanctuaryUI = {}
local ns = SanctuaryUI
local profile = { bags = { altItems = true, altGold = true } }
ns.DB = function() return profile end
ns.db = { global = { alts = {} } }
ns.Log = function() end
ns.Print = function() end
ns.Secret = function() return false end
NUM_BAG_SLOTS = 4
NUM_BANKBAGSLOTS = 7
BANK_CONTAINER = -1
RAID_CLASS_COLORS = { WARRIOR = { colorStr = "ffc79c6e" }, MAGE = { colorStr = "ff3fc7eb" } }

local fails = 0
local function check(cond, what)
	if not cond then
		fails = fails + 1
		print("FAIL: " .. what)
	end
end

NAME, REALM, MONEY, COMBAT = "Brakka", "Doomhowl", 123456, false
UnitName = function() return NAME end
GetRealmName = function() return REALM end
UnitClass = function() return "Warrior", NAME == "Brakka" and "WARRIOR" or "MAGE" end
UnitFactionGroup = function() return "Horde" end
GetMoney = function() return MONEY end
GetMoneyString = function(c) return tostring(c) .. "c" end
InCombatLockdown = function() return COMBAT end
time = os.time

-- Bags: CONTAINERS[bag] = { [slot] = { itemID, stackCount } }
CONTAINERS = {}
C_Container = {
	GetContainerNumSlots = function(bag) return CONTAINERS[bag] and 16 or 0 end,
	GetContainerItemInfo = function(bag, slot) return CONTAINERS[bag] and CONTAINERS[bag][slot] end,
}

local events
CreateFrame = function()
	local f = { RegisterEvent = function() end }
	f.SetScript = function(self, k, fn) self[k] = fn end
	events = f
	return f
end
Enum = { TooltipDataType = { Item = 0 } }
local postCall
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postCall = fn end }

-- A tooltip that records lines.
local function Tip()
	local t = { lines = {} }
	function t:AddLine(text) self.lines[#self.lines + 1] = text end
	function t:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. " = " .. r end
	function t:SetOwner() end
	function t:SetText(text) self.lines = { text } end
	function t:Show() end
	return t
end
GameTooltip = Tip()
ItemRefTooltip = Tip()

local function Load(path)
	local chunk = assert(loadfile(path))
	chunk()
end
Load("SanctuaryUI/Alts.lua")
local A = ns.Alts

local PEACEBLOOM, LINEN = 2447, 2589

-- Brakka logs in with 5 Peacebloom in the backpack and 20 Linen in bag 2.
CONTAINERS[0] = { [1] = { itemID = PEACEBLOOM, stackCount = 5 } }
CONTAINERS[2] = { [4] = { itemID = LINEN, stackCount = 20 }, [5] = { itemID = LINEN, stackCount = 3 } }
A.Init()
local me = ns.db.global.alts.Doomhowl.Brakka
check(me and me.bags[PEACEBLOOM] == 5, "backpack counted")
check(me.bags[LINEN] == 23, "stacks of one item add up")
check(me.money == 123456, "gold remembered")
check(me.class == "WARRIOR", "class remembered")

-- Alone, nothing worth saying.
check(A.Holders(PEACEBLOOM) == nil, "only you, only bags: no tooltip lines")

-- Bank opens: 7 Peacebloom in the base bank.
CONTAINERS[-1] = { [1] = { itemID = PEACEBLOOM, stackCount = 7 } }
events.OnEvent(events, "BANKFRAME_OPENED")
check(me.bank and me.bank[PEACEBLOOM] == 7, "bank read while open")
local rows, total = A.Holders(PEACEBLOOM)
check(rows and #rows == 1 and total == 12, "your own bank is worth a line")

-- Closing the bank empties the containers: the counts stay.
CONTAINERS[-1] = nil
events.OnEvent(events, "BANKFRAME_CLOSED")
events.OnEvent(events, "BAG_UPDATE_DELAYED")
check(me.bank[PEACEBLOOM] == 7, "closing the bank keeps its counts")

-- In combat the bags wait.
COMBAT = true
CONTAINERS[0][2] = { itemID = PEACEBLOOM, stackCount = 1 }
events.OnEvent(events, "BAG_UPDATE_DELAYED")
check(me.bags[PEACEBLOOM] == 5, "no bag scan in combat")
COMBAT = false
events.OnEvent(events, "PLAYER_REGEN_ENABLED")
check(me.bags[PEACEBLOOM] == 6, "bag scan after combat")

-- An alt on the same realm and one elsewhere.
ns.db.global.alts.Doomhowl.Zelna = { class = "MAGE", money = 900000, bags = { [PEACEBLOOM] = 2 }, bank = { [LINEN] = 40 } }
ns.db.global.alts.Elsewhere = { Farr = { class = "MAGE", money = 5, bags = { [PEACEBLOOM] = 99 } } }
rows, total = A.Holders(PEACEBLOOM)
check(#rows == 2 and total == 15, "two holders on this realm, other realms left out")
check(rows[1].name == "Brakka" and rows[2].name == "Zelna", "most first")

local tip = Tip()
postCall(tip, { id = PEACEBLOOM }) -- not GameTooltip: ignored
check(#tip.lines == 0, "only the game's item tooltips")
GameTooltip.lines = {}
postCall(GameTooltip, { id = LINEN })
local text = table.concat(GameTooltip.lines, "\n")
check(text:find("Zelna", 1, true) and text:find("(bank)", 1, true), "alt's bank line")
check(text:find("Total = 63", 1, true), "total line")

profile.bags.altItems = false
GameTooltip.lines = {}
postCall(GameTooltip, { id = LINEN })
check(#GameTooltip.lines == 0, "item counts off")

-- Gold.
A.MoneyTooltip({})
text = table.concat(GameTooltip.lines, "\n")
check(text:find("Gold on Doomhowl", 1, true), "gold title")
check(text:find("Total = 1023456c", 1, true), "gold total for the realm")
check(not text:find("Farr", 1, true), "other realms' gold left out")
local zelnaAt, brakkaAt = text:find("Zelna", 1, true), text:find("Brakka", 1, true)
check(zelnaAt and brakkaAt and zelnaAt < brakkaAt, "richest first")

-- Forgetting.
check(A.Others().Zelna and not A.Others().Brakka, "Others leaves you out")
A.Forget("Brakka")
check(ns.db.global.alts.Doomhowl.Brakka, "can't forget yourself")
A.Forget("Zelna")
check(ns.db.global.alts.Doomhowl.Zelna == nil, "forgot Zelna")

if fails == 0 then print("alts: all passed") else print("alts: " .. fails .. " failed") os.exit(1) end
