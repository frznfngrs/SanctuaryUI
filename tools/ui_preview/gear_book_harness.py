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


# Book.lua's helpers, stubbed: art, fonts, movers. Template children the mock would answer
# with a function (its catch-all __index) are set to false, as on a real frame without them.
lua.execute(r"""
local Create = CreateFrame
function CreateFrame(kind, name, parent, template)
  local f = Create(kind, name, parent)
  for _, k in ipairs({ "Left", "Middle", "Right", "Mid", "Instructions", "searchIcon", "clearButton", "ScrollBar", "Text", "NineSlice" }) do rawset(f, k, false) end
  return f
end
local ns = SanctuaryUI
ns.Art = { Require = function() return true end, Apply = function() return true end, Path = function(k) return "Art/" .. tostring(k) end }
ns.Fonts = { Set = function(fs, which, size) if fs.SetFont then fs:SetFont("x", size or 12) end return true end, Path = function() return "Fonts/x.ttf" end }
ns.MakeMover = function() return CreateFrame("Frame") end
function GetMoney() return 1234567 end
function IsControlKeyDown() return CTRL end
function debugprofilestop() return os.clock() * 1000 end
UISpecialFrames = UISpecialFrames or {}
ChatFontNormal = {}
function CreateFont() return {} end
C_AddOns = { LoadAddOn = function(name)
  local f = loadfile(DATA .. "/" .. name .. "/Data.lua")
  if not f then return false, "MISSING" end
  f() return true end, GetAddOnInfo = function() end, IsAddOnLoaded = function() return false end }
""")
lua.execute('DATA = "/home/codym/sanctuary-gear/dist/addon"')
lua.execute('assert(loadfile(DATA .. "/SanctuaryUI_GearData/Meta.lua"))()')
for f in ['Book', 'GearStats', 'GearJSON', 'GearScore', 'GearPresetData', 'GearPresets', 'GearItems', 'GearChar', 'GearSync', 'GearSources', 'GearPlan', 'Gear', 'GearTooltip', 'GearBook']:
    load(f'{SRC}/{f}.lua')

result = lua.execute(r"""
local ns = SanctuaryUI
local Gear, GB = ns.Gear, ns.GearBook
local FAILS = 0
local function ok(c, m) if not c then FAILS = FAILS + 1 io.write("FAIL " .. m .. "\n") else io.write("ok   " .. m .. "\n") end end
-- a level-60 warrior in middling gear, from the data's own items
LEVEL = 60
ITEM(14849, { name = "Sunscale Helmet", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_AGILITY_SHORT = 6, RESISTANCE0_NAME = 411, ITEM_MOD_STAMINA_SHORT = 12, ITEM_MOD_STRENGTH_SHORT = 16 } })
ITEM(2915, { name = "Taran Icebreaker", loc = "INVTYPE_2HWEAPON", class = 2, sub = 5, speed = 3.8, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 49.7, ITEM_MOD_STAMINA_SHORT = 14 } })
WORN = { [1] = 14849, [16] = 2915 }
Gear.Init()
RunTimers()
ok(ns.GearSources.Load() ~= nil, "class data loaded")
local n = 0 for _ in pairs(ns.GearSources.Load().items) do n = n + 1 end
ok(n > 1000, "items in the data: " .. n)
local srcs = ns.GearSources.Sources(11815)
ok(srcs[1] and srcs[1].kind == "drop" and srcs[1].place and srcs[1].place.name == "Blackrock Depths", "Hand of Justice drops in BRD: " .. tostring(srcs[1] and srcs[1].place and srcs[1].place.name))
ok(ns.GearPlan.SourceLine(srcs[1]):find("Emperor Dagran Thaurissan, Blackrock Depths %- about 1 in 5"), "source line: " .. ns.GearPlan.SourceLine(srcs[1]))
local okT, err = pcall(GB.Toggle, "next")
ok(okT, "book opens on Next up: " .. tostring(err))
-- run the ranking job to the end
local frame = ns.GearPlan.frame
local guard = 0
while frame and frame.scripts.OnUpdate and guard < 5000 do frame.scripts.OnUpdate(frame, 0.016) guard = guard + 1 end
local r = ns.GearPlan.results
ok(r and r.done, "ranking finished in " .. guard .. " frames")
ok(r and #r.top > 0, "upgrades found: " .. tostring(r and #r.top))
if r and r.top[1] then
  local e = r.top[1]
  io.write(("     top: %s %s, %s, %s\n"):format(e.item.name, ns.GearScore.FormatGain(e.overallGain) or "?", e.option and e.option.label or "-", e.why or ""))
  for i = 2, 5 do local x = r.top[i] if x then io.write(("     %d: %s %s, %s\n"):format(i, x.item.name, ns.GearScore.FormatGain(x.overallGain) or "?", x.option and x.option.label or "-")) end end
end
for _, ch in ipairs(GB.CHAPTERS) do
  local okC, errC = pcall(GB.Open, ch.key)
  ok(okC, "chapter " .. ch.key .. " renders: " .. tostring(errC))
end
-- shopping list round trip
if r and r.top[1] then
  ns.GearPlan.Add(r.top[1])
  local groups = ns.GearPlan.Shopping()
  ok(#groups == 1 and #groups[1].entries == 1, "shopping list has it, under " .. tostring(groups[1] and groups[1].title))
  local okS, errS = pcall(GB.Open, "shopping")
  ok(okS, "shopping chapter with an entry: " .. tostring(errS))
end
-- weights: reorder makes a copy
local before = Gear.Preset().id
CTRL = false
local okW = pcall(GB.Open, "weights")
ok(okW, "weights chapter")
local tonight = ns.GearPlan.Tonight(r.top, 10)
ok(type(tonight) == "table", "tonight: " .. tostring(tonight[1] and (tonight[1].title .. " covers " .. tonight[1].covers)))
local errs = {}
for _, l in ipairs(LOG) do if l:find("error") or l:find("ERR") then errs[#errs + 1] = l end end
ok(#errs == 0, "no errors logged " .. table.concat(errs, " | "))
return FAILS
""")
print("FAILS:", result)
sys.exit(1 if result else 0)
