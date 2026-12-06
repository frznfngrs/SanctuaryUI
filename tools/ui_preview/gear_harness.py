"""Gear Upgrades offline check: the real Gear*.lua files against a mock WoW Forever client.

    PYTHONPATH=<dir with lupa> ~/.venv/bin/python tools/ui_preview/gear_harness.py

A level-60 Fury warrior with worn gear, bags, an alt, a Pawn import, an export string, an Inbox
from the companion, combat, and the probe. Prints ok/FAIL per check; exits 1 on any FAIL.
"""
import sys
import lupa.lua51 as lupa

REPO = '/home/codym/wow3dui'
SRC = REPO + '/SanctuaryUI'
lua = lupa.LuaRuntime(unpack_returned_tuples=True)


def load(p):
    lua.execute(f'local f = assert(loadfile("{p}")) f("SanctuaryUI", {{}})')


load(REPO + '/tools/ui_preview/wow.lua')
lua.execute('dofile("' + REPO + '/tools/wow_format_guard.lua")')
lua.execute(r'''
time, date = os.time, os.date
function GetRealmName() return "Realm" end
function GetLocale() return "enUS" end
function UnitNameUnmodified() return "Forearms-Whitemale" end
strlenutf8 = string.len
function strsplit(d, s) local out = {} for p in (s .. d):gmatch("(.-)" .. d:gsub("%p", "%%%0")) do out[#out + 1] = p end return unpack(out) end
function GetCurrentRegion() return 1 end
function GetCurrentRegionName() return "US" end
function securecallfunction(f, ...) return f(...) end
function UnitFullName() return "Forearms-Whitemale", nil end
function UnitName() return "Forearms-Whitemale" end
CLASS = "WARRIOR"
function UnitClass() return "Warrior", CLASS, 1 end
function UnitRace() return "Human", "Human", 1 end
function UnitFactionGroup() return "Alliance" end
LEVEL = 60
function UnitLevel() return LEVEL end
function GetBuildInfo() return "1.60.1", "71309", "Dec 1 2026", 16001 end
function IsShiftKeyDown() return SHIFT end
function CanDualWield() return true end
function GetHitModifier() return 0 end
function GetSpellHitModifier() return 0 end
COMBAT = false
function InCombatLockdown() return COMBAT end
function issecretvalue() return false end
strmatch, strsub, strbyte, strchar, format, tconcat = string.match, string.sub, string.byte, string.char, string.format, table.concat
strfind, gsub, strlen, strrep = string.find, string.gsub, string.len, string.rep
SlashCmdList = {}
NUM_BAG_SLOTS = 4
PRINTED = {}
function geterrorhandler() return function(e) print("ERR " .. tostring(e)) end end
Enum.TooltipDataType = { Item = 0 }
POSTCALLS = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) POSTCALLS[#POSTCALLS + 1] = fn end }
C_SpecializationInfo = { GetSpecialization = function() return 2 end, GetSpecializationInfo = function(i) return 72, ({ "Arms", "Fury", "Protection" })[i], "", 0, "DAMAGER" end }

-- items: id -> { name, quality, ilvl, req, loc, class, sub, bind, set, stats = { client keys }, lines = { {text, red} }, speed }
ITEMS = {}
function ITEM(id, t) t.id = id ITEMS[id] = t end
local function Link(id, enchant) return ("|cffa335ee|Hitem:%d:%d::::::::60:::::|h[%s]|h|r"):format(id, enchant or 0, ITEMS[id].name) end
LINK = Link
LOADED = {}
C_Item = {
  GetItemInfo = function(link)
    local id = tonumber(tostring(link):match("item:(%d+)") or link)
    local t = ITEMS[id]
    if not t or (t.lazy and not LOADED[id]) then return nil end
    return t.name, Link(id), t.quality or 3, t.ilvl or 60, t.req or 60, "", "", 1, t.loc, 1234, t.sell or 100, t.class or 4, t.sub or 4, t.bind or 1, 0, t.set
  end,
  GetItemStats = function(link)
    local id = tonumber(link:match("item:(%d+)"))
    local out = {}
    for k, v in pairs(ITEMS[id].stats or {}) do out[k] = v end
    return out
  end,
  RequestLoadItemDataByID = function(id) REQUESTED = (REQUESTED or 0) + 1 end,
  GetItemSpell = function(link) local t = ITEMS[tonumber(link:match("item:(%d+)"))] if t.useSpell then return "Thing", t.useSpell end end,
}
local function Lines(id)
  local t = ITEMS[id]
  local out = { { leftText = t.name } }
  if t.unique then out[#out + 1] = { leftText = "Unique" } end
  if t.speed then out[#out + 1] = { leftText = "One-Hand", rightText = ("Speed %.2f"):format(t.speed) } end
  for _, l in ipairs(t.lines or {}) do
    out[#out + 1] = { leftText = l[1], leftColor = l[2] and { r = 1, g = 0.13, b = 0.13 } or { r = 1, g = 1, b = 1 } }
  end
  return { lines = out }
end
WORN = {}
BAGS = { [0] = {} }
C_TooltipInfo = {
  GetHyperlink = function(link) return Lines(tonumber(link:match("item:(%d+)"))) end,
  GetInventoryItem = function(_, inv) return WORN[inv] and Lines(WORN[inv]) end,
  GetBagItem = function(bag, slot) return Lines(BAGS[bag][slot]) end,
}
function GetInventoryItemLink(_, inv) return WORN[inv] and Link(WORN[inv]) end
C_Container = {
  GetContainerNumSlots = function(bag) return BAGS[bag] and 16 or 0 end,
  GetContainerItemLink = function(bag, slot) local id = BAGS[bag] and BAGS[bag][slot] return id and Link(id) end,
}

function AddTip(link)
  local tip = { lines = {} }
  function tip:GetName() return "GameTooltip" end
  function tip:GetItem() return "x", link end
  function tip:AddLine(t) self.lines[#self.lines + 1] = t end
  for _, fn in ipairs(POSTCALLS) do fn(tip, { hyperlink = link }) end
  local plain = {}
  for i, t in ipairs(tip.lines) do plain[i] = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  return plain
end
''')

for f in ['libs/LibStub/LibStub.lua', 'libs/CallbackHandler-1.0/CallbackHandler-1.0.lua', 'libs/AceDB-3.0/AceDB-3.0.lua',
          'libs/LibDeflate/LibDeflate.lua']:
    lua.execute(f'assert(loadfile("{SRC}/{f}"))()')
load(SRC + '/Settings.lua')
lua.execute(r'''
local ns = SanctuaryUI
ns.Migrate = ns.Migrate or function() end
ns.Refresh = function() end
LOG = {}
ns.Log = function(fmt, ...) local ok, s = pcall(string.format, fmt, ...) LOG[#LOG + 1] = ok and s or tostring(fmt) end
ns.Print = function(m) PRINTED[#PRINTED + 1] = m end
ns.Secret = function() return false end
SanctuaryUIDB = nil
ns.InitDB()
''')
lua.execute('ns_InvWindow = {} SanctuaryUI.InvWindow = ns_InvWindow')
for f in ['GearStats', 'GearJSON', 'GearScore', 'GearPresetData', 'GearPresets', 'GearItems', 'GearChar', 'GearSync', 'GearSources', 'GearPlan', 'Gear', 'GearTooltip', 'GearBags', 'GearQuest', 'GearCapture', 'GearProbe']:
    load(f'{SRC}/{f}.lua')
lua.execute('SanctuaryUI.Gear.ONLINE = true')

lua.execute('OUT_DIR = "/tmp/claude-1000/-home-codym-wow3dui/f56e2346-5aad-42b4-9a39-5c11ad915d29/scratchpad"')
result = lua.execute(r'''
local ns = SanctuaryUI
local Gear = ns.Gear
local FAILS = 0
local function ok(c, m) if not c then FAILS = FAILS + 1 io.write("FAIL " .. m .. "\n") else io.write("ok   " .. m .. "\n") end end
local function has(lines, pat) for _, l in ipairs(lines) do if l:find(pat) then return l end end end
local function show(lines) return table.concat(lines, " / ") end

-- worn gear (a Fury warrior, dual wielding)
ITEM(100, { name = "Barbaric Iron Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 15, ITEM_MOD_STAMINA_SHORT = 20, RESISTANCE0_NAME = 400 } })
ITEM(101, { name = "Chest of Hits", loc = "INVTYPE_CHEST", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 20, ITEM_MOD_HIT_RATING_SHORT = 20 } })
ITEM(102, { name = "Plain Band", loc = "INVTYPE_FINGER", class = 4, sub = 0, stats = { ITEM_MOD_STAMINA_SHORT = 8 } })
ITEM(103, { name = "Strong Band", loc = "INVTYPE_FINGER", class = 4, sub = 0, stats = { ITEM_MOD_STRENGTH_SHORT = 12 } })
ITEM(104, { name = "Mace", loc = "INVTYPE_WEAPON", class = 2, sub = 4, speed = 2.7, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 40, ITEM_MOD_STRENGTH_SHORT = 5 } })
ITEM(105, { name = "Dagger", loc = "INVTYPE_WEAPON", class = 2, sub = 15, speed = 1.8, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 35 } })
WORN = { [1] = 100, [5] = 101, [11] = 102, [12] = 103, [16] = 104, [17] = 105 }
-- candidates
ITEM(200, { name = "Lionheart Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 18, ITEM_MOD_STAMINA_SHORT = 22, ITEM_MOD_CRIT_RATING_SHORT = 28, RESISTANCE0_NAME = 420 } })
ITEM(201, { name = "Cloth Hood", loc = "INVTYPE_HEAD", sub = 1, stats = { ITEM_MOD_INTELLECT_SHORT = 20 }, bind = 2 })
ITEM(202, { name = "Mage Only Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 40 }, lines = { { "Classes: Mage", true } } })
ITEM(211, { name = "Too High Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 40 }, lines = { { "Requires Level 63", true } } })
ITEM(212, { name = "Exalted Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 40 }, lines = { { "Requires Timbermaw Hold - Exalted", true } } })
ITEM(203, { name = "Linen Cloth", loc = "", class = 7, sub = 0 })
ITEM(204, { name = "Third Band", loc = "INVTYPE_FINGER", class = 4, sub = 0, stats = { ITEM_MOD_STRENGTH_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 5 } })
ITEM(205, { name = "Big Axe", loc = "INVTYPE_2HWEAPON", class = 2, sub = 1, speed = 3.6, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 60, ITEM_MOD_STRENGTH_SHORT = 25 } })
ITEM(206, { name = "Odd Trinket", loc = "INVTYPE_TRINKET", class = 4, sub = 0, stats = { ITEM_MOD_STRENGTH_SHORT = 10 }, useSpell = 999, lines = { { "Use: Increases attack power by 200 for 20 sec." } } })
ITEM(207, { name = "Lazy Boots", loc = "INVTYPE_FEET", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 10 }, lazy = true })
ITEM(208, { name = "Weaker Helm", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 5, ITEM_MOD_STAMINA_SHORT = 5 } })
ITEM(209, { name = "Caster Wand Thing", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 16, ITEM_MOD_STAMINA_SHORT = 20, RESISTANCE0_NAME = 400 }, lines = { { "Equip: Restores 5 mana per 5 sec." } } })
BAGS[0] = { 200, 204 }

Gear.Init()
RunTimers()
ok(SanctuaryUIGear and SanctuaryUIGear.schema == 1, "saved variable made")
ok(ns.GearChar.SpecKey() == "WARRIOR:FURY", "spec " .. tostring(ns.GearChar.SpecKey()))
local p, auto = Gear.Preset()
ok(p and p.id == "builtin:WARRIOR:fury:raid" and auto, "auto preset " .. tostring(p and p.id))
ok(PRINTED[1] and PRINTED[1]:find("Hover any item"), "welcome line: " .. tostring(PRINTED[1]))
ok(#POSTCALLS == 1, "tooltip hooked once")

local l = AddTip(LINK(200))
ok(has(l, "^Upgrade %+%d+%.%d%%") and has(l, "Head: Barbaric Iron Helm"), "helm upgrade line: " .. show(l))
l = AddTip(LINK(208))
ok(has(l, "^Downgrade %-") , "downgrade line: " .. show(l))
l = AddTip(LINK(100))
ok(#l == 0, "worn item: no line (" .. show(l) .. ")")
l = AddTip(LINK(202))
ok(l[1] == "Can't use", "can't use: " .. show(l))
l = AddTip(LINK(211))
ok(has(l, "Usable at level 63") and has(l, "Upgrade"), "too high: compared, with the level: " .. show(l))
l = AddTip(LINK(212))
ok(has(l, "Needs Exalted Timbermaw Hold"), "reputation need: " .. show(l))
l = AddTip(LINK(203))
ok(#l == 0, "not gear: no line")
l = AddTip(LINK(204))
ok(has(l, "Ring 1: Plain Band") and has(l, "overall"), "ring compares with the weaker one: " .. show(l))
l = AddTip(LINK(205))
ok(has(l, "Mace %+ Dagger"), "two-hander against both hands: " .. show(l))
l = AddTip(LINK(206))
ok(has(l, "%(%+%?%)") and has(l, "effect we can't score"), "unrated effect: " .. show(l))
l = AddTip(LINK(207))
ok(#l == 0 and (REQUESTED or 0) >= 1, "not cached yet: asked for it, no line")
LOADED[207] = true
Fire("GET_ITEM_INFO_RECEIVED", 207, true)
RunTimers()
l = AddTip(LINK(207))
ok(has(l, "new slot"), "loaded later, fills the empty feet slot: " .. show(l))
SHIFT = true
l = AddTip(LINK(200))
ok(has(l, "Critical strike") and has(l, "overall"), "shift: stat swing and overall: " .. show(l))
SHIFT = false
l = AddTip(LINK(209))
ok(has(l, "Upgrade") or has(l, "equal"), "equip line not a stat for warriors: " .. show(l))
local rec = ns.GearItems.Get(LINK(209))
ok(rec.stats.MANA_REGENERATION == 5, "mp5 line read from text when stats lack it")

-- rating an effect
Gear.RateEffect(206, 25)
l = AddTip(LINK(206))
ok(not has(l, "%(%+%?%)"), "rated effect drops +?: " .. show(l))

-- combat: cached lines only, nothing new worked out
AddTip(LINK(200))
COMBAT = true
l = AddTip(LINK(200))
ok(has(l, "Upgrade"), "combat: cached line still shows")
ITEM(210, { name = "New In Combat", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_STRENGTH_SHORT = 50 } })
l = AddTip(LINK(210))
ok(#l == 0, "combat: nothing new worked out")
COMBAT = false

-- Pawn import switches weights
local okI, msg = Gear.Import('( Pawn: v1: "Int lover": Intellect=5, Strength=0.1 )')
ok(okI, "pawn import: " .. tostring(msg))
p, auto = Gear.Preset()
ok(p.name == "Int lover" and not auto, "now on the imported weights")
l = AddTip(LINK(201))
ok(has(l, "Upgrade"), "cloth hood is an upgrade under Int weights: " .. show(l))
okI, msg = Gear.Import('( Pawn: v1: "Int lover": Intellect=5 )')
ok(Gear.Preset().name == "Int lover (2)", "duplicate name gets (2): " .. tostring(Gear.Preset().name))

-- export / import a string
local s = ns.GearSync.ExportPreset(Gear.Preset())
ok(type(s) == "string" and s:sub(1, 6) == "!SUG1!", "export string")
local payload = ns.GearSync.Decode(s)
ok(payload and payload.kind == "preset" and payload.preset.stats.INTELLECT == 5, "export decodes")
local bad = ns.GearSync.Decode("!SUG1!garbage")
ok(bad == nil, "garbage refused")
local evil = ns.GearSync.CleanPreset({ name = "x|cffff0000y", stats = { STRENGTH = "1", HIT_RATING = 1e9, ["bad key"] = 1, AGILITY = 2 }, caps = { { stat = "HIT_RATING", targetPercent = 500, over = 7 } }, run = "os.exit()" })
ok(evil.name == "xcffff0000y" and evil.stats.STRENGTH == 1 and evil.stats.HIT_RATING == 1e6 and evil.stats["bad key"] == nil and evil.caps[1].targetPercent == 100 and evil.caps[1].over == 1 and evil.run == nil, "untrusted preset cleaned")
Gear.Choose("auto")

-- inbox from the companion: a web edit of a setting and the active preset
local sv = SanctuaryUIGear
local myId = ns.GearChar.Id(sv)
SanctuaryUIGearInbox = { schema = 1, rev = 5, generatedAt = os.time(), state = {
  settings = { arrowMin = { v = 6, c = "9999999999999-0000-web" } },
  activePreset = { [myId] = { v = "builtin:WARRIOR:arms:raid", c = "9999999999999-0001-web" } },
} }
PRINTED = {}
SanctuaryUIGear = sv
Gear.Init()
ok(ns.GearSync.Setting(sv, "arrowMin") == 6, "inbox setting applied")
ok(Gear.Preset().id == "builtin:WARRIOR:arms:raid", "inbox preset choice applied: " .. tostring(Gear.Preset().id))
ok(PRINTED[1] and PRINTED[1]:find("applied 2 changes from the web"), "login line: " .. tostring(PRINTED[1]))
PRINTED = {}
Gear.Init()
ok(not PRINTED[1] or not PRINTED[1]:find("applied"), "same inbox not applied twice")
Gear.Choose("auto")

-- an alt: a mage with a bad hood
sv.chars["alt-1"] = { charId = "alt-1", name = "Spellsy-Whitemale", class = "MAGE", level = 60, specKey = "MAGE:FIRE",
  equipped = { HEAD = { link = LINK(208), itemId = 208 } } }
Gear.Invalidate()
l = AddTip(LINK(201))
ok(has(l, "Also an upgrade for Spellsy"), "BoE cloth hood flagged for the mage alt: " .. show(l))

-- snapshot
local snap = ns.GearChar.Snapshot(sv)
ok(snap and snap.equipped.HEAD.itemId == 100 and #snap.bags == 2 and snap.class == "WARRIOR", "snapshot taken")

-- slash
PRINTED = {}
Gear.Slash("score " .. LINK(200))
ok(PRINTED[2] and PRINTED[2]:find("Lionheart Helm scores"), "/sug score: " .. tostring(PRINTED[2]))
PRINTED = {}
Gear.Slash("sync")
ok(PRINTED[1] and PRINTED[1]:find("applied web rev 5"), "/sug sync: " .. tostring(PRINTED[1]))

-- probe runs with most APIs missing
local okP, lines = pcall(ns.GearProbe.Run)
ok(okP and #lines > 15, "probe ran (" .. (okP and #lines or tostring(lines)) .. " lines)")
if okP then for i = 1, 4 do io.write("     " .. tostring(lines[i]) .. "\n") end end

-- capture: loot, vendor, quest, item stats
local sv2 = SanctuaryUIGear
local before = #sv2.obs
function GetNumLootItems() return 2 end
function GetLootSlotLink(i) return i == 1 and LINK(200) or nil end
function GetLootSourceInfo(i) return "Creature-0-4372-0-1-9019-000012AB", 1 end
function GetInstanceInfo() return "Blackrock Depths", "party", 1, "Normal", 5, 0, false, 230 end
-- nothing is noted while the web side isn't out (Gear.ONLINE false)
ns.Gear.ONLINE = false
Fire("LOOT_OPENED")
RunTimers()
ok(#sv2.obs == before, "no capture while there's no server")
ns.Gear.ONLINE = true
Fire("LOOT_OPENED")
RunTimers()
local o = sv2.obs[#sv2.obs]
ok(o and o.t == "loot" and o.npc == 9019 and o.inst == 230 and o.items[1] and o.items[1].id == 200 and o.opened == 1, "loot observation: npc 9019 in BRD, Lionheart Helm")
Fire("LOOT_OPENED") RunTimers()
ok(sv2.obs[#sv2.obs] == o, "the same corpse isn't counted twice")
function UnitGUID(u) return u == "npc" and "Creature-0-4372-0-1-1234-00001" or "G-Forearms" end
function GetMerchantNumItems() return 2 end
function GetMerchantItemLink(i) return i == 1 and LINK(204) or LINK(203) end
C_MerchantFrame = { GetItemInfo = function(i) return { price = 12345, numAvailable = -1 } end }
Fire("MERCHANT_SHOW") RunTimers()
o = sv2.obs[#sv2.obs]
ok(o and o.t == "vendor" and o.npc == 1234 and #o.items == 1 and o.items[1].cost == 12345, "vendor observation: only the gear, with its price")
function GetQuestID() return 777 end
function GetNumQuestChoices() return 2 end
function GetNumQuestRewards() return 0 end
function GetQuestItemLink(kind, i) return LINK(i == 1 and 200 or 208) end
Fire("QUEST_COMPLETE") RunTimers()
o = sv2.obs[#sv2.obs]
ok(o and o.t == "quest" and o.q == 777 and #o.choices == 2, "quest observation")
local itemObs = 0
for _, x in ipairs(sv2.obs) do if x.t == "item" then itemObs = itemObs + 1 end end
ok(itemObs > 0, "item observations from items read: " .. itemObs)
local flat = ns.GearJSON.Encode(sv2.obs)
ok(not flat:find("Forearms") and not flat:find("Whitemale"), "no names in observations")
SanctuaryUIDB.profiles.Default.gear.contribute = false
local n0 = #sv2.obs
Fire("QUEST_DETAIL") RunTimers()
function GetQuestID() return 778 end
Fire("QUEST_COMPLETE") RunTimers()
ok(#sv2.obs == n0, "sharing off: nothing noted")
SanctuaryUIDB.profiles.Default.gear.contribute = true

-- bag arrow
local btn = CreateFrame("Button")
btn.BagID, btn.SlotID = 0, 1
ns.InvWindow.onSlot(btn, { hyperlink = LINK(200) })
ok(rawget(btn, "sanctuaryUpgrade") and rawget(btn, "sanctuaryUpgrade").shown, "bag arrow on an upgrade")
ns.InvWindow.onSlot(btn, { hyperlink = LINK(208) })
ok(not rawget(btn, "sanctuaryUpgrade").shown, "no arrow on a downgrade")

-- quest reward mark
local b1, b2 = CreateFrame("Button"), CreateFrame("Button")
function b1:IsVisible() return true end
function b2:IsVisible() return true end
QuestInfoRewardsFrame = { RewardButtons = { b1, b2 } }
function GetQuestItemLink(kind, i) return LINK(i == 1 and 208 or 200) end
ns.GearQuest.Update()
local m
for _, w in ipairs(ALL) do if rawget(w, "button") == b2 then m = w end end
ok(m and m.shown and rawget(m, "text") and m.text.text and m.text.text:find("Best for you"), "best quest reward marked: " .. tostring(m and m.text.text))

-- a character string for the portal
local cs, cerr = Gear.ExportCharacter()
ok(type(cs) == "string" and cs:sub(1, 6) == "!SUG1!", "character export: " .. tostring(cerr))
local back = ns.GearSync.Decode(cs)
ok(back and back.kind == "character" and back.character.class == "WARRIOR" and back.character.equipped.HEAD.itemId == 100 and back.items["100"].stats.STRENGTH == 15,
  "character export carries class, gear and live stats")
ok(not cs:find("Whitemale") and back.character.name == "Forearms" and back.character.charIndex == nil, "no surname, realm or local index in it")
local fh = io.open(OUT_DIR .. "/character.txt", "wb") fh:write(cs) fh:close()

-- levelling preset below 60
LEVEL = 30
Gear.Invalidate()
ok(Gear.Preset().id == "builtin:WARRIOR:fury:leveling", "level 30 uses the levelling preset")
return FAILS
''')
print('FAILS:', result)
sys.exit(1 if result else 0)
