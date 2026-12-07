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
ns.Art = { Require = function(k) return "Art/" .. tostring(k) end, Apply = function() return true end, Path = function(k) return "Art/" .. tostring(k) end }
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
for f in ['GearStats', 'GearJSON', 'GearScore', 'GearPresetData', 'GearPresets', 'GearItems', 'GearChar', 'GearSync', 'GearSources', 'GearPlanModel', 'GearPlan', 'Gear', 'GearTooltip', 'GearSheet']:
    load(f'{SRC}/{f}.lua')

result = lua.execute(r"""
local ns = SanctuaryUI
local Gear, Sheet, Plan = ns.Gear, ns.GearSheet, ns.GearPlan
local FAILS = 0
local function ok(c, m) if not c then FAILS = FAILS + 1 io.write("FAIL " .. m .. "\n") else io.write("ok   " .. m .. "\n") end end
-- the character sheet and its slot buttons (ours only reads them)
CharacterFrame = CreateFrame("Frame", "CharacterFrame")
function CharacterFrame:GetFrameStrata() return "MEDIUM" end
function CharacterFrame:GetHeight() return 424 end
CharacterFrame.shown = false
PaperDollFrame = CreateFrame("Frame", "PaperDollFrame")
function PaperDollFrame:IsVisible() return CharacterFrame.shown end
for _, n in pairs(ns.GearSheet.SLOT_BUTTON) do local b = CreateFrame("Button", n) function b:GetFrameLevel() return 3 end end
function C_Item.GetItemIconByID(id) return 1000 + id end
function C_Item.GetItemQualityColor(q) return 1, 1, 1 end
LEVEL = 60
ITEM(14849, { name = "Sunscale Helmet", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_AGILITY_SHORT = 6, RESISTANCE0_NAME = 411, ITEM_MOD_STAMINA_SHORT = 12, ITEM_MOD_STRENGTH_SHORT = 16 } })
ITEM(2915, { name = "Taran Icebreaker", loc = "INVTYPE_2HWEAPON", class = 2, sub = 5, speed = 3.8, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 49.7, ITEM_MOD_STAMINA_SHORT = 14 } })
WORN = { [1] = 14849, [16] = 2915 }
Gear.Init()
RunTimers()
local function RunJob()
  local frame = Plan.frame
  local guard = 0
  while frame and frame.scripts.OnUpdate and guard < 5000 do frame.scripts.OnUpdate(frame, 0.016) guard = guard + 1 end
  return guard
end
-- sheet closed: nothing shown
Sheet.Refresh()
ok(not (rawget(_G, "SanctuaryUIGearPanel") and SanctuaryUIGearPanel.shown), "closed sheet: no panel")
-- open the sheet: the watcher notices
CharacterFrame.shown = true
local w
for _, f in ipairs(ALL) do if f.scripts.OnUpdate and not rawget(f, "name") and f ~= Plan.frame then w = w or f end end
Sheet.Refresh()
local frames = RunJob()
local r = Plan.results
ok(r and r.done, "ranking done in " .. frames .. " frames")
Sheet.Refresh()
ok(not (rawget(_G, "SanctuaryUIGearPanel") and SanctuaryUIGearPanel.shown), "pane closed until its button is clicked")
local btn = SanctuaryUIGearSheetButton
ok(btn and btn.shown, "Upgrades button on the sheet")
ok(btn.count.shown and tonumber((btn.count.t.text or ""):match("%d+")) and Sheet.upgradeSlots > 0, "button counts slots with an upgrade: " .. tostring(btn.count.t.text))
ok(btn.glow.shown and btn.callout.shown, "new upgrades glow, and a first-time callout says what it is")
btn.scripts.OnClick(btn)
local panel = SanctuaryUIGearPanel
ok(panel and panel.shown and Gear.Opt().sheet.open == true, "button opens the pane")
ok(not btn.glow.shown and not btn.callout.shown and btn.open.shown, "opening it: glow and callout gone, open marker on")
btn.scripts.OnClick(btn)
ok(not panel.shown and not btn.glow.shown and not btn.callout.shown, "closed again: no glow for upgrades already seen")
btn.scripts.OnClick(btn)
ok(panel.w == 500, "pane width 500: " .. tostring(panel.w))
ok(panel.listTop and panel.listTop > 80, "list starts below the header and the search line: " .. tostring(panel.listTop))
do
  local shown, bad = 0, {}
  for _, f in ipairs(ALL) do
    if rawget(f, "entry") and f.shown and not rawget(f, "shop") then
      shown = shown + 1
      local g = f.gain.text or ""
      if g:find("\226\137\136") or g == "same" then bad[#bad + 1] = "gain " .. g end
      if (f.when.text or ""):find("\226\128\147") then bad[#bad + 1] = "range " .. f.when.text end
    end
  end
  ok(#bad == 0, "rows: no 'equal' rows, no hour ranges (" .. table.concat(bad, ", ") .. ")")
  ok(panel.h < 720 and panel.h >= panel.listTop + shown * 70, ("pane fits its %d rows: %d px"):format(shown, panel.h))
end
ok(#panel.kinds == 5, "five kind buttons: " .. #panel.kinds)
do
  local all, sum = tonumber(panel.kinds[1].t.text:match("(%d+)$")), 0
  ok(all and all > 0 and panel.kinds[1].on, "All is lit and counts: " .. tostring(panel.kinds[1].t.text))
  local labels = {}
  for i, b in ipairs(panel.kinds) do labels[i] = b.t.text end
  io.write("     kinds: " .. table.concat(labels, " | ") .. "\n")
  local x1 = panel.kinds[#panel.kinds].points[1][4] + panel.kinds[#panel.kinds].w
  ok(x1 <= panel.w - 11, ("kind buttons fit the pane: right edge %.0f of %d"):format(x1, panel.w))
end
ok(panel.track.shown and panel.thumb.shown, "scroll bar shown for a long list")
local mark
for _, f in ipairs(ALL) do if rawget(f, "mark") and f.shown and rawget(f, "entry") and not rawget(f, "shop") then mark = mark or f.mark.text end end
ok(mark == "+ add to list", "rows say they can go on the list: " .. tostring(mark))
local when
for _, f in ipairs(ALL) do if rawget(f, "when") and f.shown and f.when.text and f.when.text ~= "" then when = when or f.when.text end end
ok(when and (when:find("^Now") or when:find("^Soon") or when:find("^Later") or when:find("^at ")), "row says when: " .. tostring(when))
local glowW, grooveW
for _, f in ipairs(ALL) do if rawget(f, "glow") and f.shown and rawget(f, "entry") then glowW, grooveW = glowW or f.glow.w, grooveW or f.groove.w end end
ok(glowW and grooveW and glowW > 0 and glowW <= grooveW + 0.01, ("gain glow fits the groove: %s of %s"):format(tostring(glowW), tostring(grooveW)))
local p1 = panel.points[1]
ok(p1 and p1[1] == "TOPLEFT" and p1[2] == CharacterFrame and p1[3] == "TOPRIGHT", "docked to the sheet's right edge")
ok(panel.window.t.text == "Usable now", "window button: " .. tostring(panel.window.t.text))
local rowsShown = 0
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") then rowsShown = rowsShown + 1 end end
ok(rowsShown >= 5, "upgrade rows shown: " .. rowsShown)
local top = r.top[1]
io.write(("     top: %s %s, %s\n"):format(top.item.name, ns.GearScore.FormatGain(top.overallGain) or "", top.option and top.option.label or "-"))
-- badges
local badgeCount = 0
for _, f in ipairs(ALL) do if rawget(f, "slot") and rawget(f, "entries") and f.shown then badgeCount = badgeCount + 1 end end
ok(badgeCount >= 3, "slot badges: " .. badgeCount)
-- faction: an Alliance warrior sees no Horde-only item and no Horde vendor or quest giver
do
  local d = ns.GearSources.Load()
  local bad = {}
  for _, e in ipairs(r.top) do
    local row = d.items[e.id]
    if row and row[16] == "H" then bad[#bad + 1] = e.item.name end
    local s = e.option and e.option.source
    if s and s.kind == "vendor" and s.npc.side == "H" then bad[#bad + 1] = e.item.name .. " (Horde vendor)" end
    if s and s.kind == "quest" and s.otherSide then bad[#bad + 1] = e.item.name .. " (Horde quest)" end
  end
  ok(#bad == 0, "Alliance: no Horde-only picks (" .. table.concat(bad, ", ") .. ")")
  local horde = 0
  for id, row in pairs(d.items) do if row[16] == "H" then horde = horde + 1 end end
  ok(horde > 0, "the data marks Horde-only items: " .. horde)
end
-- standing still: no rebuilds (refreshes, timers, item loads, bag updates)
local starts = 0
local realStart = Plan.Start
Plan.Start = function(...) starts = starts + 1 return realStart(...) end
for i = 1, 20 do
  Sheet.Refresh()
  RunTimers()
  RunJob()
  Fire("GET_ITEM_INFO_RECEIVED", 99999, true)
  RunTimers()
end
ok(starts <= 1, "standing still: " .. starts .. " rebuilds (at most the one recheck)")
starts = 0
Fire("BAG_UPDATE_DELAYED") RunTimers() Sheet.Refresh() RunJob() RunTimers() Sheet.Refresh()
ok(starts == 0, "a bag update doesn't rebuild: " .. starts)
-- slot view: click a badge
local badge
for _, f in ipairs(ALL) do if rawget(f, "slot") and rawget(f, "entries") and f.shown then badge = badge or f end end
badge.scripts.OnClick(badge)
ok(Sheet.view == badge.slot and panel.slotChip.shown and panel.slotChip.t.text:find("^" .. ns.GearStats.SLOT[badge.slot].label .. " only"), "badge click lists the slot: " .. tostring(panel.slotChip.t.text))
local listed = 0
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") then listed = listed + 1 end end
ok(listed >= 1 and panel.back.shown, "slot rows: " .. listed .. ", back link shown")
panel.back.scripts.OnClick(panel.back)
ok(Sheet.view == nil and not panel.slotChip.shown and panel.onePer.shown, "back to all")
-- search, chips, sort, one per slot
local function shownRows() local n = 0 for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") then n = n + 1 end end return n end
Gear.Opt().sheet.filters = nil
panel.onePer.scripts.OnClick(panel.onePer)
ok(Gear.Opt().sheet.filters.onePerSlot == false and shownRows() >= 5, "one per slot off: " .. shownRows() .. " rows")
panel.search:SetText("bracers") panel.search.scripts.OnTextChanged(panel.search)
local allBracers = true
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") and not f.name.text:lower():find("bracers") and not f.line.text:lower():find("bracers") then allBracers = false end end
ok(allBracers, "search 'bracers': " .. shownRows() .. " rows, all matching")
panel.search:SetText("") panel.search.scripts.OnTextChanged(panel.search)
local questTab = panel.kinds[2]
questTab.scripts.OnClick(questTab)
local onlyQuests = true
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") and not f.line.text:find("^Reward from") then onlyQuests = false end end
ok(onlyQuests and shownRows() > 0, "Quests tab: only quest rewards (" .. shownRows() .. ")")
local vendorTab = panel.kinds[4]
vendorTab.scripts.OnClick(vendorTab)
local onlyBuys = true
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") and not (f.line.text:find("^Sold by") or f.line.text:find("auction")) then onlyBuys = false end end
ok(onlyBuys and shownRows() > 0, "Vendors tab: only things to buy (" .. shownRows() .. ")")
-- battleground quartermaster goods say whose reputation they need (an Alliance warrior, Neutral)
do
  local missing, seen = {}, 0
  for _, list in pairs(Plan.results.slots) do
    for _, e in ipairs(list) do
      for _, o in ipairs(e.model and e.model.options or {}) do
        if o.label:find("Illiyana Moonblaze") then
          seen = seen + 1
          if not o.label:find("Needs %a+ Silverwing Sentinels") or ns.GearPlanModel.tierOf(o, Plan.model.char, Plan.model.style) == "now" then
            missing[#missing + 1] = e.item.name .. ": " .. o.label
          end
        end
      end
    end
  end
  ok(seen > 0 and #missing == 0, ("Silverwing goods need the rep and aren't 'Now' (%d options; %s)"):format(seen, table.concat(missing, "; ")))
  local info = ns.GearSources.Info(19578)
  local fid, need = ns.GearSources.RepNeed(info and info.minRep)
  ok(fid == 890 and need == 7, "Berserker Bracers: Exalted Silverwing Sentinels for the Alliance: " .. tostring(fid) .. " " .. tostring(need))
end
panel.kinds[1].scripts.OnClick(panel.kinds[1])
Gear.Opt().sheet.filters.bop = false
Sheet.Refresh()
local boeOnly = true
for _, f in ipairs(ALL) do if rawget(f, "entry") and f.shown and not rawget(f, "shop") then local inf = ns.GearSources.Info(f.entry.id) local b = f.entry.item.bind or (inf and inf.bind) if not (b == 2 or b == 3) then boeOnly = false end end end
ok(boeOnly, "BoP off: only bind-on-equip left (" .. shownRows() .. ")")
Gear.Opt().sheet.filters.bop = true
panel.sort.scripts.OnClick(panel.sort)
ok(panel.sort.t.text == "Biggest", "sort switch (no menu here: steps to the next): " .. panel.sort.t.text)
local before = Sheet.offset or 0
panel.scripts.OnMouseWheel(panel, -1)
ok((Sheet.offset or 0) > before, "mouse wheel scrolls: offset " .. tostring(Sheet.offset))
panel.shopTab.scripts.OnClick(panel.shopTab)
ok(Gear.Opt().sheet.filters.tab == "shop" and panel.shopTab.line.shown and not panel.upTab.line.shown and not panel.search.shown, "shopping tab")
panel.upTab.scripts.OnClick(panel.upTab)
ok(Gear.Opt().sheet.filters.tab == "all" and panel.search.shown, "back to upgrades keeps the kind")
Plan.Start = realStart
-- worn item tooltip names the best upgrade
local l = AddTip(LINK(14849))
ok(l[1] and l[1]:find("^Best upgrade:"), "worn helm tooltip: " .. table.concat(l, " / "))
-- levelling: at 30, nothing needs a higher level, and no source above reach
LEVEL = 30
Gear.Invalidate()
Sheet.Refresh() RunJob() Sheet.Refresh()
r = Plan.results
local over, unreachable = 0, 0
for _, e in ipairs(r.top) do
  if (e.item.reqLevel or 0) > 30 then over = over + 1 end
  local s = e.option and e.option.source
  if s and s.kind == "quest" and (s.quest.minLevel or 0) > 30 then unreachable = unreachable + 1 end
  if s and s.kind == "drop" and (s.npc.minLv or 0) > 33 then unreachable = unreachable + 1 end
end
ok(#r.top > 0 and over == 0 and unreachable == 0, ("level 30, usable now: %d upgrades, %d above level, %d out of reach"):format(#r.top, over, unreachable))
io.write(("     level 30 top: %s (req %d) %s\n"):format(r.top[1].item.name, r.top[1].item.reqLevel or 0, r.top[1].option.label or ""))
Gear.Opt().levelWindow = "ahead"
Gear.Opt().levelAhead = 5
ok(Plan.Stale(), "changing the window makes the ranking stale")
Sheet.Refresh() RunJob() Sheet.Refresh()
local maxReq, ahead = 0, 0
for _, e in ipairs(Plan.results.top) do maxReq = math.max(maxReq, e.item.reqLevel or 0) if e.atLevel then ahead = ahead + 1 end end
ok(maxReq <= 35 and ahead > 0, ("next 5 levels: up to req %d, %d marked 'from level N'"):format(maxReq, ahead))
ok(panel.window.t.text == "Up to level 35", "window button: " .. panel.window.t.text)
Gear.Opt().levelWindow = "range" Gear.Opt().levelMin = 20 Gear.Opt().levelMax = 25
Sheet.Refresh() RunJob() Sheet.Refresh()
local inRange = true
for _, e in ipairs(Plan.results.top) do local q = e.item.reqLevel or 0 if q < 20 or q > 25 then inRange = false end end
ok(inRange and #Plan.results.top > 0, "range 20-25: " .. #Plan.results.top .. " upgrades, all in range")
Gear.Opt().levelWindow = "now"
-- shopping list rows
Plan.Add(Plan.results.top[1])
Sheet.Refresh()
Gear.Opt().sheet.filters.tab = "shop"
Sheet.Refresh()
local shop, shopLine = 0, nil
for _, f in ipairs(ALL) do if rawget(f, "shop") and f.shown then shop = shop + 1 shopLine = f.line.text end end
ok(shop == 1, "shopping list row on the panel")
ok(shopLine and not shopLine:find("Horde") and shopLine ~= "Elsewhere", "shopping row says where: " .. tostring(shopLine))
ok(panel.shopTab.t.text == "SHOPPING LIST (1)", "shopping count on its tab: " .. tostring(panel.shopTab.t.text))
Gear.Opt().sheet.filters.tab = "all"
-- click an upgrade: on the list (and it says so); click again: off
Sheet.offset = 0
Sheet.Refresh()
local first
for _, f in ipairs(ALL) do if rawget(f, "mark") and f.shown and rawget(f, "entry") and not rawget(f, "shop") and f.mark.text == "+ add to list" then first = first or f end end
ok(first ~= nil, "an upgrade not on the list yet")
if first then
  local id = first.entry.id
  first.scripts.OnClick(first)
  ok(Sheet.Listed(id) and first.mark.text == "on your list", "click puts it on the list: " .. tostring(first.mark.text))
  first.scripts.OnClick(first)
  ok(not Sheet.Listed(id) and first.mark.text == "+ add to list", "click again takes it off")
end
-- a gear swap with the pane open: refreshes while the ranking runs must not multiply (two per
-- refresh once doubled every half second until the game crashed)
do
  Sheet.Refresh() RunJob() RunTimers()
  Gear.Invalidate()
  Plan.Start(function() if Gear.onChange then Gear.onChange() end end)
  ok(Plan.building ~= nil, "a ranking is under way")
  local most = 0
  for round = 1, 24 do
    Sheet.Refresh() Sheet.Refresh() Sheet.Refresh()
    if Gear.onChange then Gear.onChange() Gear.onChange() end
    most = math.max(most, #TIMERS)
    RunTimers()
  end
  ok(most <= 4, ("waiting refreshes stay flat while it ranks: at most %d waiting"):format(most))
  RunJob() RunTimers() Sheet.Refresh() RunTimers()
  ok(not Plan.building and Plan.results and Plan.results.done, "the ranking still finishes")
end
-- close the panel with x, sheet closing hides all
Gear.Slash("")
ok(not panel.shown, "/sug closes the pane")
Gear.Slash("")
ok(panel.shown, "/sug opens it again")
CharacterFrame.shown = false
Sheet.Refresh()
ok(not panel.shown, "panel hides with the sheet")
local anyBadge = false
for _, f in ipairs(ALL) do if rawget(f, "slot") and rawget(f, "entries") and f.shown then anyBadge = true end end
ok(not anyBadge, "badges hide with the sheet")
local errs = {}
for _, l in ipairs(LOG) do if l:find("error") or l:find("gear panel") then errs[#errs + 1] = l end end
ok(#errs == 0, "no errors logged " .. table.concat(errs, " | "))
return FAILS
""")
print("FAILS:", result)
sys.exit(1 if result else 0)
