-- Run from the repo root: lua5.1 tools/quest_leftovers_test.lua
-- Offline check for QuestLeftovers.lua: which quest items count as spent, the tooltip line,
-- and Destroy Spent's one-at-a-time delete, against stand-in quest data and bags.
SanctuaryUI = {}
local ns = SanctuaryUI
local profile = { bags = { spentQuest = true } }
ns.DB = function() return profile end
ns.Log = function() end
ns.Secret = function() return false end
ns.Art = { Apply = function() return false end }
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
NUM_BAG_SLOTS = 4

-- Frames: just enough for textures and an event frame.
local Tex = {}
Tex.__index = function(t, k) return Tex[k] or (type(k) == "string" and k:match("^%u") and function() end) or nil end
function Tex:SetShown(v) self.shown = v and true or false end
function Tex:Hide() self.shown = false end
function Tex:Show() self.shown = true end
local function Frame()
	return setmetatable({ CreateTexture = function() return setmetatable({ shown = true }, Tex) end,
		SetScript = function(self, k, f) self[k] = f end, RegisterEvent = function() end }, Tex)
end
CreateFrame = function() local f = Frame() EVENTS = f return f end
SetItemButtonDesaturated = function(b, v) b.grey = v end

-- The player: a Horde troll warrior, level 30.
FACTION, RACE, CLASS, LEVEL = "Horde", 8, 1, 30
UnitFactionGroup = function() return FACTION end
UnitRace = function() return "Troll", "Troll", RACE end
UnitClass = function() return "Warrior", "WARRIOR", CLASS end
UnitLevel = function() return LEVEL end
COMBAT = false
InCombatLockdown = function() return COMBAT end

DONE, LOG = {}, {}
C_QuestLog = {
	IsQuestFlaggedCompleted = function(q) return DONE[q] == true end,
	IsOnQuest = function(q) return LOG[q] == true end,
	GetTitleForQuestID = function(q) return TITLES[q] end,
}
TITLES = { [100] = "The Wolf's Head" }
CLASSOF = {}
C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 0, CLASSOF[id] or 12, 0 end }

-- Bags: BAG[bag][slot] = { itemID, count }
BAG = { [0] = {}, {}, {}, {}, {} }
SIZE = 16
ns.InvWindow = {
	NumSlots = function(bag) return BAG[bag] and SIZE or 0 end,
	Info = function(bag, slot)
		local e = BAG[bag] and BAG[bag][slot]
		if e then return { itemID = e[1], stackCount = e[2] or 1, hyperlink = "[item " .. e[1] .. "]", iconFileID = 1, isLocked = e.locked } end
	end,
}
CURSOR, DELETED = nil, {}
GetCursorInfo = function() if CURSOR then return "item", CURSOR[1] end end
C_Container = { PickupContainerItem = function(bag, slot) local e = BAG[bag][slot] if e and not e.locked then CURSOR = { e[1], bag, slot } end end }
DeleteCursorItem = function() DELETED[#DELETED + 1] = CURSOR[1] BAG[CURSOR[2]][CURSOR[3]] = nil CURSOR = nil end
ClearCursor = function() CURSOR = nil end
StaticPopupDialogs = {}
POPUP = nil
StaticPopup_Show = function(which, text, _, data) POPUP = { which = which, text = text, data = data } return POPUP end
C_Timer = { After = function(_, f) TIMERS[#TIMERS + 1] = f end }
TIMERS = {}
UIErrorsFrame = { AddMessage = function() end }
Enum = { TooltipDataType = { Item = 0 } }
POSTCALL = nil
TooltipDataProcessor = { AddTooltipPostCall = function(_, f) POSTCALL = f end }
GameTooltip = { lines = {}, AddLine = function(self, t) self.lines[#self.lines + 1] = t end }
ItemRefTooltip = {}

ns.QuestItemData = {
	items = {
		[1] = { 100 },        -- one Horde quest
		[2] = { 100, 101 },   -- two quests, one not done yet
		[3] = { 200 },        -- Alliance only
		[4] = { 300 },        -- repeatable
		[5] = { 100, 200 },   -- one Horde (done), one Alliance
		[6] = { 400 },        -- exclusive with 401
		[7] = { 500 },        -- mage only
		[8] = { 100 },        -- not a quest-class item
		[9] = { 600 },        -- breadcrumb leading to 601
	},
	starts = {},
	quests = {
		[100] = { f = "Horde" },
		[200] = { f = "Alliance" },
		[300] = { rep = true },
		[400] = { x = { 401 } },
		[500] = { c = 128 },
		[600] = { b = 601 },
	},
}
CLASSOF[8] = 7

assert(loadfile("SanctuaryUI/QuestLeftovers.lua"))()
local QL = ns.QuestLeftovers
QL.Init()

local fails = 0
local function check(label, got, want)
	local ok = got == want
	if not ok then fails = fails + 1 end
	print((ok and "ok   " or "FAIL ") .. label .. "  got " .. tostring(got) .. " want " .. tostring(want))
end
local function fresh() QL.Forget() end

check("nothing done: item 1 kept", QL.Spent(1), nil)
DONE[100] = true; fresh()
check("its quest done: item 1 spent", QL.Spent(1), 100)
check("one of two quests open: item 2 kept", QL.Spent(2), nil)
DONE[101] = true; fresh()
check("both done: item 2 spent", QL.Spent(2), 100)
check("another faction's quest only: item 3 never spent", QL.Spent(3), nil)
DONE[300] = true; fresh()
check("repeatable: item 4 kept", QL.Spent(4), nil)
check("Horde quest done, Alliance one ignored: item 5 spent", QL.Spent(5), 100)
check("exclusive partner open: item 6 kept", QL.Spent(6), nil)
DONE[401] = true; fresh()
check("exclusive partner done: item 6 spent", QL.Spent(6), 401)
check("another class's quest: item 7 never spent", QL.Spent(7), nil)
check("not a quest item: item 8 never spent", QL.Spent(8), nil)
check("unknown item: never spent", QL.Spent(99), nil)
check("breadcrumb open: item 9 kept", QL.Spent(9), nil)
DONE[601] = true; fresh()
check("breadcrumb's target done: item 9 spent", QL.Spent(9), 601)
DONE[101] = nil; LOG[101] = true; fresh()
check("a quest in the log: item 2 kept", QL.Spent(2), nil)
LOG[101] = nil; DONE[101] = true; fresh()

-- The Alliance side: item 3's quest done flips it; item 1's Horde quest is ignored, so
-- item 1 (only a Horde quest) is never spent for an Alliance character.
FACTION = "Alliance"; QL.ready = nil; QL.Init(); DONE[200] = true; fresh()
check("Alliance: item 3 spent", QL.Spent(3), 200)
check("Alliance: Horde-only item 1 never spent", QL.Spent(1), nil)
FACTION = "Horde"; QL.ready = nil; QL.Init(); fresh()

-- Option off
profile.bags.spentQuest = false; fresh()
check("option off: nothing spent", QL.Spent(1), nil)
profile.bags.spentQuest = true; fresh()

-- Tooltip
POSTCALL(GameTooltip, { id = 1 })
check("tooltip names the quest", GameTooltip.lines[1], "Quest done: The Wolf's Head. Probably safe to destroy.")
GameTooltip.lines = {}
POSTCALL(GameTooltip, { id = 3 })
check("no line on a kept item", GameTooltip.lines[1], nil)

-- Slot marks
local W = ns.InvWindow
local button = Frame()
button.sanctuaryQuest = setmetatable({ shown = true, fill = setmetatable({ shown = true }, Tex) }, Tex)
W.marks[1](button, W.Info(0, 1) or { itemID = 1 })
check("spent slot greyed", button.grey, true)
check("spent slot ticked", button.sanctuarySpent.tick.shown, true)
check("amber quest glow off", button.sanctuaryQuest.shown, false)
W.marks[1](button, { itemID = 3 })
check("kept slot unticked", button.sanctuarySpent.tick.shown, false)

-- Destroy Spent: bags hold 1 (spent), 3 (kept), 2 x5 (spent).
BAG[0][1] = { 1 }; BAG[0][2] = { 3 }; BAG[1][4] = { 2, 5 }
fresh()
check("count", QL.Count(), 2)
QL.DestroySpent()
check("popup for the first", POPUP and POPUP.data.itemID, 1)
check("popup mentions the rest", POPUP.text:find("1 more after this") ~= nil, true)
StaticPopupDialogs.SANCTUARYUI_DESTROY_SPENT.OnAccept(nil, POPUP.data)
check("first deleted", DELETED[1], 1)
POPUP = nil
TIMERS[#TIMERS]()
check("next popup after the delete", POPUP and POPUP.data.itemID, 2)
StaticPopupDialogs.SANCTUARYUI_DESTROY_SPENT.OnCancel(nil, POPUP.data)
POPUP = nil
QL.DestroySpent()
check("cancel stops; a new click starts over", POPUP and POPUP.data.itemID, 2)
-- The slot changed under the popup: nothing is deleted.
BAG[1][4] = { 3 }
StaticPopupDialogs.SANCTUARYUI_DESTROY_SPENT.OnAccept(nil, POPUP.data)
check("item moved: nothing deleted", #DELETED, 1)
check("item moved: cursor left empty", CURSOR, nil)
COMBAT = true; POPUP = nil; BAG[1][4] = { 2, 5 }
QL.DestroySpent()
check("no popup in combat", POPUP, nil)
COMBAT = false

-- The real data loads and knows a few items.
ns.QuestItemData = nil
assert(loadfile("SanctuaryUI/QuestItemData.lua"))()
local D = ns.QuestItemData
local n = 0
for _ in pairs(D.items) do n = n + 1 end
check("real data has items", n > 2000, true)
check("Marez's Head -> WANTED: Marez Cowl", D.items[4515] and D.items[4515][1], 684)
-- Ruzzgot's Shipment: taken in The Big Payback (95326), carried back in All's Well That Ends
-- Well (95327), which QuestieDB doesn't list for it; the follow-up must keep it.
local function has(list, q) for _, v in ipairs(list or {}) do if v == q then return true end end return false end
check("Ruzzgot's Shipment waits for the follow-up", has(D.items[268810], 95327), true)
ns.QuestItemData = D; DONE = { [95326] = true }; LOG = { [95327] = true }; fresh()
check("shipment kept while the follow-up is in the log", QL.Spent(268810), nil)
LOG = {}; fresh()
check("shipment kept while the follow-up is still to do", QL.Spent(268810), nil)
DONE[95327] = true; fresh()
check("shipment spent once the follow-up is done", QL.Spent(268810), 95326)

print(fails == 0 and "all ok" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
