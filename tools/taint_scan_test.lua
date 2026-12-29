-- Run from the repo root: lua5.1 tools/taint_scan_test.lua SanctuaryUI/Blizzard.lua
-- Offline check of /sanctuary taintscan (ns.Blizzard.TaintScan) with a fake issecurevariable.
local tainted = setmetatable({}, { __mode = "k" }) -- tbl -> { key = true }
local gtaint = {}
function issecurevariable(t, k)
	if k == nil then return not gtaint[t], gtaint[t] or nil end
	local s = tainted[t] and tainted[t][k]
	return not s, s or nil
end
local function Mark(t, k, by) tainted[t] = tainted[t] or {}; tainted[t][k] = by or "SanctuaryUI" end
local function Clear(t, k) if tainted[t] then tainted[t][k] = nil end end
local hooks = {}
function hooksecurefunc(t, name, fn)
	local orig = t[name]
	t[name] = function(...) local r = orig(...); fn(...); return r end
	hooks[#hooks + 1] = name
end
function debugstack() return "[Interface/AddOns/SanctuaryUI/Somewhere.lua]:12: in function <test>" end
function InCombatLockdown() return false end
function CreateFrame() return { Hide = function() end } end
SanctuaryUI = {}
local ns = SanctuaryUI
local printed = {}
ns.Print = function(m) printed[#printed+1] = m end
local logged, errs = {}, {}
ns.LogError = function(kind, msg, stack) errs[#errs+1] = msg .. "|" .. tostring(stack) end
ns.Log = function(fmt, ...) logged[#logged+1] = string.format(fmt, ...) end
ns.DB = function() return { rows = {} } end
StaticPopupDialogs = {}
-- Edit Mode's edge cache, written by Blizzard (clean) or, in a test, as if from our code.
local writer = nil
EditModeMagnetismManager = {}
function EditModeMagnetismManager:UpdateTopLevelParentPoints()
	self.topLevelParentTop = 100
	if writer then Mark(self, "topLevelParentTop", writer) else Clear(self, "topLevelParentTop") end
end
dofile(arg[1])
-- Blizzard state
local ours = { [0] = "ud", x = 1, y = 2 }
Mark(ours, 0); Mark(ours, "x"); Mark(ours, "y")
local sys = { [0] = "ud", GetName = function() return "DebuffFrame" end, snappedToFrame = ours, settings = { a = 1 }, sanctuaryHooked = true }
Mark(sys, "sanctuaryHooked")
Mark(sys.settings, "a")
EditModeManagerFrame = { [0] = "ud", registeredSystemFrames = { sys }, editModeSystemAnchorDirty = true }
Mark(EditModeManagerFrame, "editModeSystemAnchorDirty")
SomeMixin = { Foo = function() end }
Mark(SomeMixin, "Foo")
SanctuaryUIThing = 1; gtaint.SanctuaryUIThing = true
leaked = 1; gtaint.leaked = "SanctuaryUI"
otherLeak = 1; gtaint.otherLeak = "Questie"
local quest = { mine = 1, theirs = 2 }; Mark(quest, "theirs", "TinyTooltip")
QuestThing = quest
local found = ns.Blizzard.TaintScan()
local want = { ["EditModeManagerFrame.editModeSystemAnchorDirty  (by SanctuaryUI)"] = true,
	["DebuffFrame.settings.a  (by SanctuaryUI)"] = true, ["SomeMixin.Foo  (by SanctuaryUI)"] = true,
	["_G.leaked  (by SanctuaryUI)"] = true }
local got, fails = {}, 0
for _, l in ipairs(found) do got[l] = true; if not want[l] then print("unexpected: " .. l); fails = fails + 1 end end
for l in pairs(want) do if not got[l] then print("missing: " .. l); fails = fails + 1 end end
-- every addon's with "all"
local foundAll = ns.Blizzard.TaintScan(true)
local sawOther = false
for _, l in ipairs(foundAll) do if l:find("otherLeak") or l:find("QuestThing.theirs") then sawOther = true end end
if not sawOther then print("all: other addons' values missing"); fails = fails + 1 end
-- edge watch: a clean rewrite is quiet, a rewrite in our taint is reported once with its stack
EditModeMagnetismManager:UpdateTopLevelParentPoints()
if #errs ~= 0 then print("edge watch: clean write reported"); fails = fails + 1 end
writer = "SanctuaryUI"
EditModeMagnetismManager:UpdateTopLevelParentPoints()
EditModeMagnetismManager:UpdateTopLevelParentPoints()
if #errs ~= 1 or not errs[1]:find("Somewhere.lua") then print("edge watch: ours not reported once with stack: " .. #errs); fails = fails + 1 end
writer = "Questie"
EditModeMagnetismManager:UpdateTopLevelParentPoints()
if #errs ~= 1 then print("edge watch: another addon's write reported"); fails = fails + 1 end
print(printed[1])
print(fails == 0 and "all passed" or ("FAILS " .. fails))
os.exit(fails == 0 and 0 or 1)
