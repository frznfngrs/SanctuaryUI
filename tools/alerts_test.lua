-- Run from the repo root: lua5.1 tools/alerts_test.lua
-- Skill alerts (AlertData.lua + Alerts.lua): templates and seeding, the four kinds (reaction,
-- usable, cast, buff), conditions, the preview, and share strings that only ever carry data.
local SECRET = {}
SanctuaryUI = nil

local now = 100
function GetTime() return now end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
strmatch, strsub, strbyte, strchar, strfind, strlen, strrep, strformat = string.match, string.sub, string.byte, string.char, string.find, string.len, string.rep, string.format
format = string.format
tinsert, tremove, tconcat = table.insert, table.remove, table.concat
floor = math.floor
function debugprofilestop() return os.clock() * 1000 end

-- Frames: fields by rawget, any capitalised method a no-op unless defined here.
local frames = {}
local function NewFrame(kind, name, parent)
	local f = { shown = true, scripts = {}, kind = kind, parent = parent, name = name }
	local methods = {
		SetScript = function(self, k, fn) self.scripts[k] = fn end,
		RegisterEvent = function(self, e) self.events = self.events or {} self.events[e] = true end,
		SetParent = function(self, p) self.parent = p end,
		GetParent = function(self) return self.parent end,
		RegisterUnitEvent = function(self, e) self.events = self.events or {} self.events[e] = true end,
		Show = function(self) self.shown = true end,
		Hide = function(self) self.shown = false end,
		SetShown = function(self, on) self.shown = on and true or false end,
		IsShown = function(self) return self.shown end,
		IsVisible = function(self) return self.shown end,
		CreateTexture = function() return NewFrame("Texture") end,
		CreateFontString = function()
			local fs = NewFrame("FontString")
			fs.SetText = function(self, t) self.text = t end
			return fs
		end,
		GetFrameLevel = function() return 1 end,
		SetCooldown = function(self, start, dur) self.cd = { start, dur } end,
		SetAlpha = function(self, a) self.alpha = a end,
		SetTexture = function(self, t) self.texture = t end,
		SetValue = function(self, v) self.value = v end,
		GetHeight = function() return 768 end,
		GetEffectiveScale = function() return 1 end,
		GetWidth = function() return 1366 end,
	}
	if kind == "AuraContainer" then
		f.groups = {}
		methods.AddAuraGroup = function(self, key, filter, opts) self.groups[key] = { filter = filter, opts = opts, enabled = true } end
		methods.SetAuraGroupEnabled = function(self, key, on) self.groups[key].enabled = on end
		methods.SetAuraGroupCandidateFilters = function(self, key, filters) self.groups[key].opts.candidateFilters = filters end
		methods.GetAuraGroupFrameCount = function() return 0 end
	end
	setmetatable(f, { __index = function(_, k)
		if methods[k] then return methods[k] end
		if type(k) == "string" and k:match("^%u") then return function() end end
	end })
	frames[#frames + 1] = f
	return f
end
function CreateFrame(kind, name, parent) return NewFrame(kind, name, parent) end
UIParent = NewFrame("Frame")
UISpecialFrames = {}
tinsert = table.insert
C_XMLUtil = { GetTemplateInfo = function(name) if name == "CustomAuraContainerTemplate" then return {} end end }

-- The real share libraries.
dofile("SanctuaryUI/libs/LibStub/LibStub.lua")
dofile("SanctuaryUI/libs/AceSerializer-3.0/AceSerializer-3.0.lua")
dofile("SanctuaryUI/libs/LibDeflate/LibDeflate.lua")

local db = {
	alerts = {
		enabled = true, list = {}, seeded = {}, quietOnBar = true, stanceHint = true,
		size = 64, names = true, time = true, moved = false, mx = 0, my = 0,
		skills = { riposte = false }, -- from the first version
	},
}

local litOnBar = false
local printed = {}
SanctuaryUI = {
	Secret = function(v) return v == SECRET end,
	DB = function() return db end,
	Print = function(t) printed[#printed + 1] = t end,
	Log = function() end,
	Art = { AttachRing = function(parent) return NewFrame("Frame", nil, parent) end, Apply = function() return true end,
		SOCKET_TEXCOORD = { 0, 1, 0, 1 }, SOCKET_INSET = { left = 0.1, right = 0.1, top = 0.1, bottom = 0.1 },
		UNIT = { cast = { 0, 200, 296, 14, bar = { 3, 2, 290, 10 } } }, DrawSliced = function() return 0 end,
		Require = function() return true end, Path = function() return "x" end },
	GlobeAura = { calls = {}, SetExternal = function(e, up, secs) table.insert(SanctuaryUI.GlobeAura.calls, { e = e, up = up, secs = secs }) e.st = { up = up } end,
		DropExternal = function() end },
	StatueEyes = { held = {}, Hold = function(key, who, on) SanctuaryUI.StatueEyes.held[key] = on or nil end },
	Fonts = { Set = function() end },
	ProcGlow = {
		Light = function(f) f.procLit = true end,
		Fade = function(f) f.procFading = true end,
		Douse = function(f) f.procLit = false end,
		LitOnBar = function() return litOnBar end,
		forced = {},
		Force = function(name, who, on) SanctuaryUI.ProcGlow.forced[name] = on or nil end,
	},
	SpellIDs = { Resolve = function(text)
		local ids = {}
		if text:find("Clearcasting") then ids[12536] = true end
		return ids, 0, 0
	end },
	MakeMover = function() return NewFrame("Frame") end,
	MovedPoint = function() return 0, 0 end,
	Refresh = function() end,
	ResizeAuraButtons = function() end,
}

local SPELLS = { [7384] = "Overpower", [6572] = "Revenge", [2457] = "Battle Stance", [71] = "Defensive Stance", [2458] = "Berserker Stance",
	[14251] = "Riposte", [11585] = "Overpower", [5308] = "Execute", [20660] = "Execute", [7386] = "Sunder Armor", [11597] = "Sunder Armor",
	[34428] = "Victory Rush", [1160] = "Demoralizing Shout", [12536] = "Clearcasting", [772] = "Rend" }
C_Spell = {
	GetSpellName = function(id) return SPELLS[id] end,
	GetSpellTexture = function(id) return 1000 + (type(id) == "number" and id or 0) end,
}
local usable = { Overpower = { false, false }, Execute = { false, false } }
C_Spell.IsSpellUsable = function(name)
	local u = usable[name]
	if not u then return false, false end
	return u[1], u[2]
end
local known = { [7384] = true, [6572] = true, [5308] = true }
function IsPlayerSpell(id) return known[id] or false end
function IsSpellKnown(id) return known[id] or false end
local class = "WARRIOR"
function UnitClass() return "Warrior", class end
local form = 3 -- Berserker
local FORMS = { 2457, 71, 2458 }
function GetShapeshiftForm() return form end
function GetShapeshiftFormInfo(i) return 1, true, true, FORMS[i] end
local inGroup, hasTarget, inCombat = false, true, true
function IsInGroup() return inGroup end
function UnitExists(unit) if unit == "pet" then return false end return hasTarget end
function UnitIsDead() return false end
function UnitCanAttack() return true end
function InCombatLockdown() return inCombat end
local camZoom, cursorY = 15, 400
function GetCameraZoom() return camZoom end
function GetCursorPosition() return 600, cursorY end

-- The second set of kinds: your buffs, your target's cast, range, what you can dispel.
local auras = {}
C_UnitAuras = { GetAuraDataByIndex = function(_, i)
	local a = auras[i]
	if a == SECRET then return { name = SECRET, spellId = SECRET } end
	return a
end }
local targetCast -- { name, startMS, endMS, notInterruptible }
function UnitCastingInfo()
	if targetCast then return targetCast[1], "", 0, targetCast[2], targetCast[3], false, 1, targetCast[4], 133 end
end
function UnitChannelInfo() return nil end
local inRange = {}
C_Spell.IsSpellInRange = function(name) return inRange[name] end
function UnitIsDeadOrGhost() return false end
function UnitOnTaxi() return false end
local dispels = {}
SanctuaryUI.Party = { MyDispelTypes = function() return dispels, next(dispels) ~= nil end }
SPELLS[6673], SPELLS[6552], SPELLS[100] = "Battle Shout", "Pummel", "Charge"
-- Numbers: health as a percent (hidden in combat), combo points and bag counts (plain).
local hp, hpHidden = 1, false
function UnitHealthPercent(_, _, curve)
	if hpHidden then return SECRET end
	if curve then return curve.Eval(hp) end
	return hp
end
C_CurveUtil = { CreateCurve = function()
	local c = { points = {} }
	function c:SetType(t) self.type = t end
	function c:AddPoint(x, y) self.points[#self.points + 1] = { x, y } end
	function c.Eval(x)
		local y = 0
		for _, pt in ipairs(c.points) do if x >= pt[1] then y = pt[2] end end
		return y
	end
	return c
end }
Enum = { LuaCurveType = { Step = 1 }, PowerType = { ComboPoints = 14 } }
local combo, bags = 0, {}
function GetComboPoints() return combo end
C_Item = { GetItemCount = function(item) return bags[item] or 0 end }

for _, file in ipairs({ "SanctuaryUI/AlertData.lua", "SanctuaryUI/AlertFX.lua", "SanctuaryUI/Alerts.lua" }) do
	local f = assert(io.open(file))
	assert(loadstring(f:read("*a"), file))()
	f:close()
end

local A, D = SanctuaryUI.Alerts, SanctuaryUI.AlertData
local failures = 0
local function Check(cond, what)
	if cond then
		print("ok   " .. what)
	else
		failures = failures + 1
		print("FAIL " .. what)
	end
end

A.Init()
local holder = A.holder
local events, castEvents
for _, fr in ipairs(frames) do
	if fr.scripts.OnEvent and fr.events and fr.events.UNIT_COMBAT then events = fr end
	if fr.scripts.OnEvent and fr.events and fr.events.UNIT_SPELLCAST_NOT_INTERRUPTIBLE then castEvents = fr end
end
local function Fire(event, ...)
	if castEvents and castEvents.events[event] then castEvents.scripts.OnEvent(castEvents, event, ...) end
	if events.events[event] then events.scripts.OnEvent(events, event, ...) end
end
local function Tick(dt)
	now = now + (dt or 0.06)
	holder.scripts.OnUpdate(holder)
end

-- Seeding: a warrior's first visit brings Overpower (Revenge isn't a seed).
local list = db.alerts.list
Check(#list == 1 and list[1].template == "overpower", "a warrior starts with the Overpower template")
Check(db.alerts.seeded.WARRIOR == true, "seeded once per class")
local op = list[1]
Check(D.Sentence(op) == "Overpower for 5 s after your target dodges (yours)", "the list line reads: " .. D.Sentence(op))

-- The socket showing an alert: the holder's child wearing that alert's icon.
-- An alert's socket: under the holder, or under its gate (a percent condition); a shown one
-- first when two alerts share an icon.
local function Socket(a)
	local found
	for _, fr in ipairs(frames) do
		local p = fr.parent
		if (p == holder or (p and p.parent == holder)) and fr.badge and fr.label and fr.icon and fr.icon.texture == 1000 + (a.spellID or 0) then
			if fr.shown and not fr.fading then return fr end
			found = found or fr
		end
	end
	return found
end
local function Shown(a)
	local f = Socket(a)
	return f and f.shown and not f.fading
end

Tick()
Check(not Shown(op), "nothing shows before a dodge")

-- 1. Solo, Berserker Stance: a target dodge opens Overpower with Battle Stance on the corner.
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Tick()
local f = Socket(op)
Check(Shown(op), "a target dodge in Berserker Stance shows Overpower")
Check(f and f.badge.shown, "the Battle Stance socket shows out of stance")
Check(f and f.cooldown.cd and f.cooldown.cd[2] == 5, "the sweep runs the 5 s window")
Check(SanctuaryUI.ProcGlow.forced.Overpower, "and its sockets on the bars light (the recipe's second effect)")
Tick(5) Tick(0.3) Tick(0.3)
Check(not f.shown, "gone once the 5 s are up")
Check(not SanctuaryUI.ProcGlow.forced.Overpower, "the bar light goes with it")

-- 2. Wounds and parries don't open it.
Fire("UNIT_COMBAT", "target", "WOUND", "", SECRET, 1)
Fire("UNIT_COMBAT", "target", "PARRY", "", SECRET, 1)
Tick()
Check(not f.shown, "wounds and parries leave it shut")

-- 3. In a group: whose dodge it was.
inGroup = true
Fire("PLAYER_SWING", 2.6, 0)
now = now + 1.37
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Tick() Tick(0.3)
Fire("COMBAT_TEXT_UPDATE", "SPELL_ACTIVE")
Tick()
Check(not f.shown, "in a group, a dodge 1.4 s after your swing is someone else's")
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Fire("COMBAT_TEXT_UPDATE", "SPELL_ACTIVE")
Tick()
Check(Shown(op), "a dodge with the game's reactive text in the same instant is yours")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 11585)
Tick() Tick(0.3)
Check(not f.shown, "casting Overpower (any rank) closes it")
Fire("PLAYER_SWING", 2.6, 0)
now = now + 0.37
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Tick()
Check(Shown(op), "a dodge 0.37 s after your swing's event is yours")
Fire("PLAYER_TARGET_CHANGED")
Tick() Tick(0.3)
Check(not f.shown, "a new target closes it")
inGroup = false

-- 4. A bar already lighting it.
litOnBar = true
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Tick()
Check(not Shown(op), "quiet while a bar you can see lights it")
db.alerts.quietOnBar = false
Tick()
Check(Shown(op), "shown anyway with that turned off")
db.alerts.quietOnBar, litOnBar = true, false
Fire("PLAYER_TARGET_CHANGED")
Tick() Tick(0.3)

-- 5. Battle Stance: the game's answer, once seen both ways.
Tick(7)
form = 1
Tick()
usable.Overpower = { true, false }
Tick()
Check(Shown(op), "the game says usable (and has said no before): shown with no dodge seen")
Check(not f.badge.shown, "no stance socket in Battle Stance")
usable.Overpower = { false, false }
Tick() Tick(0.3)
Check(not f.shown, "the game says no again: gone")
Fire("UNIT_COMBAT", "target", "DODGE", "", SECRET, 1)
Tick() Tick(0.3) Tick(0.3)
Check(not f.shown, "a dodge the game disagrees with closes")
form = 3

-- 6. A usable alert from the Execute template, with a combat condition, wearing a socket, its
-- shout and Fury on the health globe.
local ex = D.New("execute", "WARRIOR", list)
list[#list + 1] = ex
Check(ex.show.effects[1].kind == "shout" and ex.show.effects[2].kind == "vignette" and ex.show.color == "blood", "the Execute recipe comes with a shout and a red pulse")
ex.show.effects = { { kind = "socket" }, { kind = "shout" }, { kind = "globe", look = "fury", globe = "health" } }
ex.only.combat = "combat"
ex.show.sound = "chime"
A.ApplySettings()
Tick()
usable.Execute = { true, false }
Tick()
local exF = Socket(ex)
Check(exF and exF.shown, "Execute shows while the game says it can be pressed")
local call = SanctuaryUI.GlobeAura.calls[#SanctuaryUI.GlobeAura.calls]
Check(call and call.up and call.e.choice == "fury" and call.e.globe == "health" and call.e.tint == "blood", "Fury goes on on the health globe, blood red")
Tick()
local shoutOn = false
for _, fr in ipairs(frames) do if fr.glow and fr.text and fr.shown and (fr.alpha or 0) > 0 then shoutOn = true end end
Check(shoutOn, "the shout is on the screen")
inCombat = false
Tick() Tick(0.3)
Check(exF and not exF.shown, "and not out of combat when it's 'only in combat'")
call = SanctuaryUI.GlobeAura.calls[#SanctuaryUI.GlobeAura.calls]
Check(call and call.up == false and call.e.choice == "fury", "and Fury goes off with it")
inCombat = true
usable.Execute = { false, true }
Tick() Tick(0.3)
Check(exF and not exF.shown, "short of rage: not shown by default")
ex.trigger.power = true
Tick()
Check(exF and exF.shown, "short of rage: shown with 'even when short of power'")
usable.Execute = { false, false }
ex.trigger.power = false

-- 7. A cast timer: Sunder Armor, 30 s, ends on a new target.
local sa = D.New("sunder", "WARRIOR", list)
sa.show.effects = { { kind = "socket" }, { kind = "bar" } }
list[#list + 1] = sa
A.ApplySettings()
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 11597)
Tick()
local saF = Socket(sa)
Check(saF and saF.shown and math.abs(saF.cooldown.cd[2] - 30) < 0.001, "casting Sunder Armor (a higher rank) runs a 30 s timer")
Tick(10)
Check(saF and saF.shown and saF.time.text == "20", "20 seconds left after 10")
local barFill
for _, fr in ipairs(frames) do if fr.fill and fr.label and fr.time and fr.fill.value and fr.shown then barFill = fr.fill.value end end
Check(barFill and math.abs(barFill - 20 / 30) < 0.02, "its timer bar is two thirds full")
Fire("PLAYER_TARGET_CHANGED")
Tick() Tick(0.3)
Check(saF and not saF.shown, "a new target ends it")

-- 8. A buff alert: a group of the client's container with the buff's IDs.
inCombat = false
class = "MAGE"
A.ApplySettings()
Fire("PLAYER_ENTERING_WORLD")
local cc
for _, a in ipairs(list) do if a.template == "clearcastingMage" then cc = a end end
Check(cc ~= nil, "a mage's first visit brings Clearcasting")
local box
for _, fr in ipairs(frames) do if fr.kind == "AuraContainer" then box = fr end end
local g = box and cc and box.groups[cc.id]
Check(g and g.filter == "HELPFUL" and g.opts.candidateFilters.includeSpellIDs[12536], "it's a container group filtered to Clearcasting's IDs")
Check(g and g.opts.maxFrameCount == 1 and g.enabled, "one button, switched on")
Check(box and not box.groups[op.id], "the warrior's alerts aren't on a mage")
A.SetPreview(true)
Check(g and g.enabled == false, "preview turns the real buff group off (a stand-in shows instead)")
A.SetPreview(false)
Check(g and g.enabled == true, "and back on after")
inCombat = true
cc.on = false
A.ApplySettings()
Check(g and g.enabled == true, "a change made in combat waits")
inCombat = false
Fire("PLAYER_REGEN_ENABLED")
Check(g and g.enabled == false, "and applies when combat ends")
class = "WARRIOR"
inCombat = true
A.ApplySettings()

-- 9. Share strings: round trip, and only data comes in.
local text = D.Encode({ op, ex })
Check(type(text) == "string" and text:sub(1, 7) == "!SUIA1!", "an export string starts !SUIA1!")
local back = D.Decode(text)
Check(back and #back == 2 and back[1].name == "Overpower" and back[1].trigger.outcomes["target:DODGE"], "it comes back with the same alerts")
local _, why = D.Decode("!SUI1!abc")
Check(why and why:find("whole profile"), "a profile string is pointed to the profile importer")
local ser = LibStub("AceSerializer-3.0")
local deflate = LibStub("LibDeflate")
local evil = { v = 1, alerts = {
	{ name = "|cffff0000Red|r |Hitem:1|h", trigger = { kind = "reaction", seconds = "lots", outcomes = { ["target:DODGE"] = true, ["evil"] = true } },
		show = { sound = "explode", text = 7 }, only = { combat = "never" }, onUpdate = "print('hi')" },
	{ name = "no kind", trigger = { kind = "script" } },
	"not a table",
} }
local evilText = D.PREFIX .. deflate:EncodeForPrint(deflate:CompressDeflate(ser:Serialize(evil)))
local got = D.Decode(evilText)
local e = got and got[1]
Check(got and #got == 1, "entries that aren't alerts are dropped")
Check(e and not e.name:find("|"), "escape codes are taken out of names")
Check(e and e.trigger.seconds == 5 and not e.trigger.outcomes.evil and e.trigger.outcomes["target:DODGE"], "wrong types and unknown outcomes are dropped")
Check(e and e.show.sound == "none" and e.show.text == "" and e.only.combat == "any", "unknown sounds and conditions fall back")
Check(e and e.onUpdate == nil, "unknown fields never come in")

-- 10. Old skill toggles: Riposte was turned off in the first version, so a rogue isn't given it.
class = "ROGUE"
A.ApplySettings()
Fire("PLAYER_ENTERING_WORLD")
local hasRiposte = false
for _, a in ipairs(list) do if a.template == "riposte" then hasRiposte = true end end
Check(not hasRiposte, "a template turned off in the first version isn't seeded")

-- 11. Move it: placing shows the previews, and every way out ends them.
class = "WARRIOR"
inCombat = false
A.ApplySettings()
local function Previewing()
	for _, fr in ipairs(frames) do
		if fr.parent == holder and fr.badge and fr.shown and not fr.fading then return true end
	end
	return false
end
for _, way in ipairs({ "done", "escape", "combat", "forge" }) do
	A.PlaceStart()
	for _ = 1, 40 do Tick(0.1) end
	local on = Previewing()
	if way == "done" then holder.done.scripts.OnClick(holder.done)
	elseif way == "escape" then holder.done:Hide() holder.done.scripts.OnHide(holder.done)
	elseif way == "combat" then Fire("PLAYER_REGEN_DISABLED")
	else A.PlaceDone(true) end
	for _ = 1, 20 do Tick(0.1) end
	Check(on and not A.Placing() and not Previewing(), "Move it previews, and " .. way .. " stops it")
end

-- 12. Ground effects follow the camera's distance, and Fit to me sets where your feet are.
inCombat = false
db.alerts.ground = { feet = 1.95, scale = 1 }
local reopened = 0
SanctuaryUI.Forge = { Open = function() reopened = reopened + 1 end }
local function Named(name)
	for _, fr in ipairs(frames) do if fr.name == name then return fr end end
end
local before = #frames
camZoom = 15
Check(A.FitStart() == true, "Fit to me starts out of combat")
Tick(0.1)
local ring
for i = before + 1, #frames do
	if rawget(frames[i], "atY") then ring = frames[i] end
end
local fitFrame = Named("SanctuaryUIAlertsFit")
local near = function(a, b) return a and math.abs(a - b) < 0.01 end
Check(ring and near(ring.atY, -768 * 1.95 / 15), "at 15 yards the sigil sits where it always did")
local w15 = ring and ring.atW
camZoom = 30
Tick(0.1)
Check(ring and near(ring.atY, -768 * 1.95 / 30) and near(ring.atW, w15 / 2), "zoomed out twice as far, it sits half as low and half as big")
camZoom = 0.5
Tick(0.1)
Check(ring and ring.alpha == 0, "in first person it hides")
camZoom = 30
Tick(0.1)
local grip = fitFrame and fitFrame.grip
cursorY = 400
grip.scripts.OnMouseDown(grip, "LeftButton")
local y0 = ring.atY
cursorY = 350
fitFrame.scripts.OnUpdate(fitFrame) -- the fit screen's own frame update reads the drag
Tick(0.1)
grip.scripts.OnMouseUp(grip)
Check(near(ring.atY, y0 - 50) and db.alerts.ground.feet > 1.95, "dragging the ring down moves your feet down")
grip.scripts.OnMouseWheel(grip, 1)
Check(near(db.alerts.ground.scale, 1.08), "the wheel over it sizes it")
camZoom = 15
Tick(0.1)
Check(near(ring.atY, (y0 - 50) * 2), "the fit holds at another zoom")
fitFrame:Hide()
fitFrame.scripts.OnHide(fitFrame)
Tick(0.5)
Check(not A.Fitting() and ring.shown == false and reopened == 1, "Escape ends fitting and opens the Forge again")
A.FitStart()
Fire("PLAYER_REGEN_DISABLED")
Check(not A.Fitting() and reopened == 1, "combat ends fitting quietly")
inCombat = true
Check(A.FitStart() == false, "fitting waits for combat to end")
inCombat = false

-- 13. The second set: a missing buff, range, your target's cast, a debuff to cleanse.
class, inCombat, hasTarget = "WARRIOR", false, true
local bs = D.New("battleShoutMissing", "WARRIOR", list)
list[#list + 1] = bs
A.ApplySettings()
auras = {}
Tick()
Check(Shown(bs) and Socket(bs).icon and bs.only.combat == "calm", "no Battle Shout out of combat: it shows")
auras = { { name = "Battle Shout", spellId = 6673 } }
Fire("UNIT_AURA", "player")
Tick() Tick(0.3)
Check(not Shown(bs), "with it up, it goes")
bs.only.combat = "any"
auras = {}
Fire("UNIT_AURA", "player")
Tick()
Check(Shown(bs), "it fell off: shown again")
inCombat = true
auras = { SECRET }
Fire("UNIT_AURA", "player")
Tick(1.2) Tick()
Check(Shown(bs), "in combat, buffs hidden: it holds what it knew")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 6673)
Tick() Tick(0.3)
Check(not Shown(bs), "and casting Battle Shout clears it")
bs.on = false

local ch = D.New("chargeRange", "WARRIOR", list)
ch.only.combat = "any"
list[#list + 1] = ch
known[100] = true
A.ApplySettings()
inRange.Charge = false
Tick()
Check(not Shown(ch), "out of Charge range: nothing")
inRange.Charge = true
Tick()
Check(Shown(ch), "in Charge range: it shows")
ch.trigger.range = "out"
Tick() Tick(0.3)
Check(not Shown(ch), "set to 'out of range', in range shows nothing")
inRange.Charge = false
Tick()
Check(Shown(ch), "and out of range it shows")
hasTarget = false
Tick() Tick(0.3)
Check(not Shown(ch), "no target, no range")
hasTarget = true
ch.on = false

local pm = D.New("pummel", "WARRIOR", list)
list[#list + 1] = pm
A.ApplySettings()
targetCast = nil
Tick()
Check(not Shown(pm), "your target isn't casting: nothing")
targetCast = { "Fireball", now * 1000, (now + 3) * 1000, false }
Tick()
local pmF = Socket(pm)
Check(Shown(pm) and pmF.cooldown.cd and math.abs(pmF.cooldown.cd[2] - 3) < 0.01, "it casts: Pummel shows, counting down the cast")
Check(SanctuaryUI.ProcGlow.forced.Pummel, "and Pummel lights on the bars")
pm.trigger.interrupt = true
targetCast[4] = true
Tick() Tick(0.3)
Check(not Shown(pm), "'only ones I can interrupt': a cast that can't be isn't shown")
targetCast[4] = SECRET
Fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "target")
Tick() Tick(0.3)
Check(not Shown(pm), "when that's hidden, the game's events still say so")
Fire("UNIT_SPELLCAST_INTERRUPTIBLE", "target")
Tick()
Check(Shown(pm), "and when it turns interruptible it shows")
targetCast = nil
Tick() Tick(0.3)
Check(not Shown(pm) and not SanctuaryUI.ProcGlow.forced.Pummel, "the cast ends: gone, bar light too")
pm.on = false

inCombat = false
dispels = { Poison = true }
local cl = D.New("cleanseMe", nil, list)
list[#list + 1] = cl
A.ApplySettings()
local cg = box and box.groups[cl.id .. ":cleanse"]
Check(cg and cg.filter == "HARMFUL" and cg.opts.candidateFilters.includeDispelTypes.Poison and cg.enabled,
	"a cleanse alert is a game-drawn group for the debuffs you can remove")
cl.trigger.cleanse, cl.trigger.types = "pick", { Curse = true }
A.ApplySettings()
Check(cg and cg.opts.candidateFilters.includeDispelTypes.Curse and not cg.opts.candidateFilters.includeDispelTypes.Poison,
	"or for the kinds picked")
Check(D.Sentence(cl) == "While a curse is on you", "its sentence: " .. D.Sentence(cl))
local back = D.Decode(D.Encode({ cl, pm, ch }))
Check(back and back[1].trigger.kind == "cleanse" and back[1].trigger.types.Curse and back[2].trigger.interrupt and back[3].trigger.range == "out",
	"the new kinds and their settings survive export and import")
Check(D.EffectAllowed(cl, "socket") and not D.EffectAllowed(cl, "bar"), "a cleanse alert takes only what the game can draw")

-- 14. Numbers: a percent read plainly out of combat, faded by the game in it; counts.
inCombat, hasTarget = false, true
for _, a in ipairs(list) do a.on = false end
local lo = D.New("execute", "WARRIOR", list)
lo.show.effects = { { kind = "socket" }, { kind = "globe", look = "fury", globe = "health" } }
lo.show.sound = "chime"
lo.only.pctKind, lo.only.pctUnit, lo.only.pctOp, lo.only.pct = "health", "player", "below", 35
list[#list + 1] = lo
A.ApplySettings()
usable.Execute = { true, false }
hp = 0.8
Tick() Tick(0.3)
Check(not Shown(lo), "my health at 80%, 'below 35%': nothing (read plainly out of combat)")
hp = 0.2
Tick()
local loF = Socket(lo)
Check(Shown(lo) and loF.parent ~= holder and (loF.parent.alpha or 1) == 1, "at 20% it shows, inside its gate, wide open")
inCombat, hpHidden = true, true
local played = 0
PlaySound = function() played = played + 1 end
lo.only.pct = 30
A.ApplySettings()
Tick() Tick(0.3)
Check(Shown(lo) and loF.parent.alpha == SECRET, "in combat, hidden: the game's own answer becomes the gate's alpha")
local fury = SanctuaryUI.GlobeAura.calls[#SanctuaryUI.GlobeAura.calls]
Check(played == 0, "and no sound (the addon can't know when it crosses)")
inCombat, hpHidden = false, false
usable.Execute = { false, false }
Tick() Tick(0.3)
lo.only.pctKind = "off"

lo.only.countKind, lo.only.countOp, lo.only.count = "combo", "atleast", 5
usable.Execute = { true, false }
combo = 3
Tick() Tick(0.3)
Check(not Shown(lo), "3 combo points, 'at least 5': nothing")
combo = 5
Tick()
Check(Shown(lo) and loF.parent == holder, "5: it shows (no gate without a percent)")
lo.only.countKind, lo.only.countItem, lo.only.countOp, lo.only.count = "item", "Heavy Shot", "below", 50
bags["Heavy Shot"] = 200
Tick() Tick(0.3)
Check(not Shown(lo), "200 Heavy Shot, 'fewer than 50': nothing")
bags["Heavy Shot"] = 20
Tick()
Check(Shown(lo), "20 left: it shows")
Check(D.CountWords(lo.only) == "fewer than 50 Heavy Shot" and D.PctWords({ pctKind = "power", pctUnit = "target", pctOp = "above", pct = 75 }) == "my target's power above 75%",
	"the words: " .. tostring(D.CountWords(lo.only)))
local back2 = D.Decode(D.Encode({ lo }))
Check(back2 and back2[1].only.countItem == "Heavy Shot" and back2[1].only.count == 50 and back2[1].only.countOp == "below", "count settings survive export and import")
usable.Execute = { false, false }
lo.on = false

-- The socket's look: per alert, kept through export, old saves read as before.
lo.show.size, lo.show.time, lo.show.count, lo.show.countSize, lo.show.countX, lo.show.countY, lo.show.nameSize = 96, "bar", "ABOVE", 1.4, -6, 4, 0
local back3 = D.Decode(D.Encode({ lo }))[1]
Check(back3.show.size == 96 and back3.show.time == "bar" and back3.show.count == "ABOVE" and back3.show.countSize == 1.4
	and back3.show.countX == -6 and back3.show.countY == 4 and back3.show.nameSize == 0, "the socket's look survives export and import")
local old = D.Clean({ name = "x", trigger = { kind = "cast" }, show = { timer = false } })
Check(old.show.time == "none" and old.show.size == 0 and old.show.count == "BOTTOMRIGHT" and old.show.nameSize == 1, "an old alert with its timer off reads as no time, usual size")
local weird = D.Clean({ name = "x", trigger = { kind = "cast" }, show = { size = 5000, time = "spin", count = "LEFT", countSize = 99, nameSize = 0.1 } })
Check(weird.show.size == D.SOCKET_MAX and weird.show.time == "sweep" and weird.show.count == "BOTTOMRIGHT" and weird.show.countSize == 3 and weird.show.nameSize == 0.5, "bad look values are clamped or dropped")
local size, time = D.SocketLook({ show = { timer = false } }, 64)
Check(size == 64 and time == "none", "a look missing from an alert follows the usual size and its timer")

print(failures == 0 and "all passed" or (failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
