SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.CombatText = ns.CombatText or {}
local C = ns.CombatText

-- Scrolling combat text in Diablo III's manner: your hits spray off the mob's nameplate in white,
-- crits pop in gold with a red sigil and fly up to hold above you, damage and heals on you rise
-- off the health globe, procs over the resource globe.
--
-- How your own hits are known on Forever (CombatLogProbe.lua, 2026-12-01, solo and in a party):
--   * Addons can't read the combat log, but the client fires COMBAT_LOG_MESSAGE for each line it
--     writes to the combat log chat tab. The text is a |K token nobody can read; the colour (r, g, b)
--     is plain, and with the filter's lineColorPriority 3 it is the colour of the line's event type.
--   * So a filter of ours passes only your own actions, one colour per event type. A line in
--     SPELL_DAMAGE's colour means "you just hit something with a spell".
--   * UNIT_COMBAT on the mob (target or nameplate) brings the number: the amount is secret but
--     drawable, the CRITICAL flag and the event word are plain. Spells, DoT ticks and damage
--     shields land in the same instant as their line. White swings (and auto shots) don't: their
--     line comes with the swing and the mob's WOUND 0.15-1.6 s later, so a swing claims the next
--     physical hit on your target within SWING_WINDOW. In a group someone else's hit can fall in
--     that gap; that's the one weak spot (an option hides auto attacks in groups).
--   * An addon can't apply a combat log filter itself (ADDON_ACTION_FORBIDDEN). Blizzard applies
--     its saved current filter when Blizzard_CombatLog loads, so ours goes into its saved list
--     inside a popup's accept, right before a reload, along with the CVars that turn off
--     Blizzard's own damage numbers over mobs. Turning "Your hits" off puts both back.
--   * Blizzard switches filtered events off while the combat log tab is hidden; they're switched
--     back on every second (SetFilteredEventsEnabled has no restriction).
-- Damage and heals on you come from Blizzard's own combat text feed (COMBAT_TEXT_UPDATE): the
-- kind is plain, amounts and names are secret but drawable. Blizzard's own scrolling text is
-- made invisible (alpha 0, never hidden) while ours shows.

local FILTER_NAME = "SanctuaryUI combat text"
local PROBE_NAME = "SanctuaryUI probe" -- CombatLogProbe.lua's filter: replaced by ours if current
local SWING_WINDOW = 1.6 -- seconds after a swing's line that its hit may arrive (traced 0.37-1.55 s, 2-hander)
local SWING_MIN = 0.03 -- a hit sooner than this after the swing's line is someone else's
local POOL = 60
local PHYSICAL = 1

-- Your own events the filter passes, each with its own line colour (a 0.25 grid, a fixed blue).
local EVENTS = {
	"SWING_DAMAGE", "RANGE_DAMAGE", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "DAMAGE_SHIELD",
	"SPELL_HEAL", "SPELL_PERIODIC_HEAL",
	"SWING_MISSED", "RANGE_MISSED", "SPELL_MISSED", "SPELL_PERIODIC_MISSED",
	"SPELL_INTERRUPT",
	"PARTY_KILL", -- added in filter version 2: says a killing blow was yours
}
local FILTER_VERSION = 2
local BLUE = 0.41
local COLOR = {}
for i, event in ipairs(EVENTS) do
	COLOR[event] = { r = ((i - 1) % 4) * 0.25 + 0.1, g = math.floor((i - 1) / 4) * 0.25 + 0.1, b = BLUE, a = 1 }
end

local DELAYED = { SWING_DAMAGE = true, RANGE_DAMAGE = true } -- the hit arrives after the line
local DELAYED_MISS = { SWING_MISSED = true, RANGE_MISSED = true }
local SAME_DAMAGE = { SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, DAMAGE_SHIELD = true }
local SAME_MISS = { SPELL_MISSED = true, SPELL_PERIODIC_MISSED = true }
local SAME_HEAL = { SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true }

-- UNIT_COMBAT words for a hit that didn't land, and how they read.
local AVOID = { DODGE = "Dodge", PARRY = "Parry", MISS = "Miss", BLOCK = "Block", RESIST = "Resist",
	IMMUNE = "Immune", EVADE = "Evade", ABSORB = "Absorb", DEFLECT = "Deflect", REFLECT = "Reflect" }

-- Blizzard's damage numbers over mobs, turned off while ours show (their names vary by client;
-- only the ones this client has are touched).
local DAMAGE_CVARS = {
	"floatingCombatTextCombatDamage", "floatingCombatTextCombatDamage_v2",
	"floatingCombatTextCombatLogPeriodicSpells", "floatingCombatTextCombatLogPeriodicSpells_v2",
	"floatingCombatTextPetMeleeDamage", "floatingCombatTextPetMeleeDamage_v2",
	"floatingCombatTextPetSpellDamage", "floatingCombatTextPetSpellDamage_v2",
	"floatingCombatTextCombatDamageAllAutos",
}

local WHITE = { 1, 1, 1 } -- each kind's own colour is in combatText.events
local SIGIL_RGB = { 1, 0.3, 0.12 }

local function Opt()
	return ns.DB().combatText
end

local function Plain(value)
	return value ~= nil and not ns.Secret(value)
end

local function Ask(fn, ...)
	if not fn then return nil end
	local ok, value = pcall(fn, ...)
	if not ok or not Plain(value) then return nil end
	return value
end

-- /sanctuary combattext trace: every line, unit event and pairing written to the log.
local function Trace(fmt, ...)
	if not C.tracing then return end
	local was = ns.forceLog
	ns.forceLog = true
	ns.Log("combat text trace: " .. fmt, ...)
	ns.forceLog = was
end

local function V(value)
	if value == nil then return "nil" end
	if ns.Secret(value) then return "SECRET" end
	return tostring(value)
end

local GetCVarValue = function(name)
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	local ok, value = pcall(get, name)
	return ok and value or nil
end

-- --------------------------------------------------------------------------- the combat log filter

local function SavedFilters()
	local saved = Blizzard_CombatLog_Filters
	if type(saved) ~= "table" or type(saved.filters) ~= "table" then return nil end
	return saved
end

local function FindFilter(name)
	local saved = SavedFilters()
	if not saved then return nil end
	for i, filter in ipairs(saved.filters) do
		if type(filter) == "table" and filter.name == name then return i, saved.currentFilter == i end
	end
end

-- "current": ours is the combat log's filter. "installed": saved, but another is picked.
-- "missing": not saved. "unavailable": Blizzard's combat log isn't loaded.
function C.FilterState()
	if not SavedFilters() or not COMBATLOG_FILTER_MINE then return "unavailable" end
	local index, current = FindFilter(FILTER_NAME)
	if not index then return "missing" end
	return current and "current" or "installed"
end

local function BuildFilter()
	local filter = type(DEFAULT_COMBATLOG_FILTER_TEMPLATE) == "table" and CopyTable(DEFAULT_COMBATLOG_FILTER_TEMPLATE) or {}
	filter.settings = CopyTable(filter.settings or COMBATLOG_DEFAULT_SETTINGS or {})
	filter.colors = CopyTable(filter.colors or COMBATLOG_DEFAULT_COLORS or {})
	filter.name, filter.quickButtonName = FILTER_NAME, "Sanctuary"
	filter.sanctuaryVersion = FILTER_VERSION
	filter.tooltip = "SanctuaryUI's scrolling combat text reads your own actions from this filter. Click it to switch back if you picked another."
	filter.hasQuickButton = true
	filter.quickButtonDisplay = { solo = true, party = true, raid = true }
	filter.settings.lineColoring = true
	filter.settings.lineColorPriority = 3
	filter.settings.lineHighlighting = false
	local colors = filter.colors
	colors.eventColoring = {}
	colors.highlightedEvents = {}
	colors.unitColoring = colors.unitColoring or {}
	colors.schoolColoring = colors.schoolColoring or {}
	colors.defaults = colors.defaults or {}
	local eventList = {}
	for _, event in ipairs(EVENTS) do
		eventList[event] = true
		colors.eventColoring[event] = CopyTable(COLOR[event])
	end
	filter.filters = { { eventList = eventList, sourceFlags = { [COMBATLOG_FILTER_MINE] = true }, destFlags = nil } }
	return filter
end

-- The damage CVars this client has, and the ones not yet off.
local function DamageCVars()
	local have, on = {}, {}
	for _, name in ipairs(DAMAGE_CVARS) do
		local value = GetCVarValue(name)
		if value ~= nil then
			have[#have + 1] = name
			if value ~= "0" then on[#on + 1] = name end
		end
	end
	return have, on
end

-- Our filter is picked but was saved by an older version (it lacks events added since).
function C.FilterOutdated()
	local index = FindFilter(FILTER_NAME)
	if not index then return false end
	return (SavedFilters().filters[index].sanctuaryVersion or 1) < FILTER_VERSION
end

-- Everything "Your hits" needs is in place.
function C.Ready()
	if C.FilterState() ~= "current" or C.FilterOutdated() then return false end
	local _, on = DamageCVars()
	return #on == 0 or not Opt().hideWorldNumbers
end

-- Done in the popup's accept, right before the reload (see the top).
local function Install()
	local saved = SavedFilters()
	local index = FindFilter(FILTER_NAME)
	local previous = saved.currentFilter
	local probe = FindFilter(PROBE_NAME)
	if probe and probe == previous then previous = saved.filters[probe].sanctuaryPrevious or 1 end
	if index then
		previous = saved.filters[index].sanctuaryPrevious or previous
	else
		index = #saved.filters + 1
	end
	local filter = BuildFilter()
	filter.sanctuaryPrevious = previous
	saved.filters[index] = filter
	saved.currentFilter = index
	ns.Log("combat text: filter installed as %d (was %s)", index, tostring(previous))
	if Opt().hideWorldNumbers then
		local backup = Opt().cvarBackup
		local _, on = DamageCVars()
		local set = C_CVar and C_CVar.SetCVar or SetCVar
		for _, name in ipairs(on) do
			if backup[name] == nil then backup[name] = GetCVarValue(name) end
			pcall(set, name, "0")
		end
	end
	if GetCVarValue("enableFloatingCombatText") == "0" then
		Opt().cvarBackup.enableFloatingCombatText = "0"
		pcall(C_CVar and C_CVar.SetCVar or SetCVar, "enableFloatingCombatText", "1")
	end
end

local function Uninstall()
	local saved = SavedFilters()
	local index = FindFilter(FILTER_NAME)
	if saved and index then
		local previous = saved.filters[index].sanctuaryPrevious or 1
		local wasCurrent = saved.currentFilter == index
		table.remove(saved.filters, index)
		if wasCurrent then
			if previous > index then previous = previous - 1 end
			if previous < 1 or previous > #saved.filters then previous = 1 end
			saved.currentFilter = previous
		elseif saved.currentFilter > index then
			saved.currentFilter = saved.currentFilter - 1
		end
		ns.Log("combat text: filter removed, combat log back on filter %d", saved.currentFilter)
	end
	local backup = Opt().cvarBackup
	local set = C_CVar and C_CVar.SetCVar or SetCVar
	for name, value in pairs(backup) do
		if GetCVarValue(name) ~= nil then pcall(set, name, value) end
	end
	wipe(backup)
end

local pendingChange
local SETUP_TEXT = "Combat text: to show your own hits, SanctuaryUI reads a combat log filter of its own (your combat log tab will list only your own actions) and turns off Blizzard's damage numbers over enemies.\n\nBlizzard only takes these at a reload. Reload now?"

-- (Only a new key in StaticPopupDialogs: reassigning the global itself would taint it.)
StaticPopupDialogs.SANCTUARYUI_COMBATTEXT_RELOAD = {
	text = "%s",
	button1 = "Reload",
	button2 = "Not now",
	OnAccept = function()
		local change = pendingChange
		pendingChange = nil
		if not change or InCombatLockdown() or not SavedFilters() then return end
		local ok, err = pcall(change == "install" and Install or Uninstall)
		if not ok then
			ns.Print("combat text: " .. tostring(err))
			return
		end
		ReloadUI()
	end,
	OnCancel = function() pendingChange = nil end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

-- Ask to set up "Your hits" (install) or take it down (uninstall), with a reload.
function C.AskSetup(change, message)
	if InCombatLockdown() then
		ns.Print("combat text: that needs a reload, so it waits until you're out of combat.")
		return
	end
	if not SavedFilters() then
		ns.Print("combat text: Blizzard's combat log isn't loaded, so your hits can't be read.")
		return
	end
	if change == "uninstall" and C.FilterState() == "missing" and not next(Opt().cvarBackup) then return end
	pendingChange = change
	local text = message
	if not text and change == "install" then
		text = SETUP_TEXT
	elseif not text then
		text = "Combat text: put your old combat log filter and Blizzard's damage numbers back?\n\nThat needs a reload."
	end
	StaticPopup_Show("SANCTUARYUI_COMBATTEXT_RELOAD", text)
end

-- Another addon that takes the combat log filter at every load (ours can't stay picked).
local RIVALS = { "ForeverCombatText" }
function C.Rival()
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	if not loaded then return nil end
	for _, name in ipairs(RIVALS) do
		local ok, on = pcall(loaded, name)
		if ok and on then return name end
	end
end

function C.Status()
	local state = C.FilterState()
	if not Opt().outgoing then return "Off." end
	local rival = C.Rival()
	if rival then return ("|cffff6060%s is on and picks its own combat log filter at every load. Turn one of them off.|r"):format(rival) end
	if state == "unavailable" then return "|cffff6060Blizzard's combat log isn't loaded, so your hits can't be read.|r" end
	if state == "missing" then return "|cffffb040Not set up yet: press Set up (it reloads).|r" end
	if state == "installed" then
		return "|cffffb040Another combat log filter is picked. Click Sanctuary on the combat log tab's buttons, or press Set up.|r"
	end
	if C.FilterOutdated() then return "|cffffb040An update to the Sanctuary filter is waiting (it marks your killing blows): press Set up (it reloads).|r" end
	if not C.Ready() then return "|cffffb040Blizzard's damage numbers over enemies are on: press Set up to turn them off.|r" end
	return "|cff80ff80Set up: your hits are read from the combat log.|r"
end

-- --------------------------------------------------------------------------- drawing

-- Every kind of text: which scroll area it flies in, and whether it's a word (the word font).
-- Colour, size, sound and on/off are each kind's own (combatText.events, Options > Events).
local EVENT_ORDER = {
	"hit", "crit", "dot", "heal", "miss", "interrupt", "kill",
	"inDamage", "inCrit", "inHeal", "avoid",
	"proc", "buffGain", "buffFade", "debuffGain", "debuffFade", "power", "combat",
	"rep", "honor", "xp", "money", "loot", "skill",
}
local EVENT_AREA = {
	hit = "hits", crit = "hits", dot = "hits", heal = "hits", miss = "hits", interrupt = "hits", kill = "hits",
	inDamage = "incoming", inCrit = "incoming", inHeal = "incoming", avoid = "incoming",
}
local WORDS = { miss = true, interrupt = true, kill = true, avoid = true, proc = true, combat = true }
C.EVENT_ORDER, C.EVENT_AREA = EVENT_ORDER, EVENT_AREA

-- The older on/off settings some kinds keep (the rest use events[kind].on).
local OWN_SWITCH = { dot = "dots", heal = "heals", miss = "misses", interrupt = "interrupts",
	inDamage = "incoming", inCrit = "incoming", inHeal = "incomingHeals", avoid = "avoids", proc = "procs" }
C.OWN_SWITCH = OWN_SWITCH

local function EventOn(kind)
	local opt = Opt()
	if OWN_SWITCH[kind] then return opt[OWN_SWITCH[kind]] and true or false end
	local ev = opt.events[kind]
	return ev == nil or ev.on ~= false
end
C.EventOn = EventOn

-- Motion styles for an area, as MikScrollingBattleText named them, plus D3's spray.
C.STYLES = {
	spray = "D3 spray", up = "Straight up", down = "Straight down", curveLeft = "Curve left",
	curveRight = "Curve right", left = "Slide left", right = "Slide right", angled = "Angled", static = "Fade in place",
}
C.STYLE_ORDER = { "spray", "up", "down", "curveLeft", "curveRight", "left", "right", "angled", "static" }
C.CRIT_STYLES = { rise = "With the hit", pow = "Pow", jiggle = "Jiggle", hold = "Hold above you" }
C.CRIT_STYLE_ORDER = { "rise", "pow", "jiggle", "hold" }

-- Spell school colours (UNIT_COMBAT's school mask is plain). Physical keeps the kind's colour.
local SCHOOL_RGB = {
	[2] = { 1, 0.9, 0.5 }, [4] = { 1, 0.5, 0.15 }, [8] = { 0.45, 1, 0.35 }, [16] = { 0.45, 0.8, 1 },
	[32] = { 0.72, 0.48, 1 }, [64] = { 1, 0.55, 1 },
}
local function SchoolColor(school)
	if not school or school <= 1 then return nil end
	for _, bit in ipairs({ 2, 4, 8, 16, 32, 64 }) do
		if school % (bit * 2) >= bit then return SCHOOL_RGB[bit] end
	end
end

local holder
local pool, active = {}, {}
local critAnchor
local anchors = {} -- area -> its spot's frame

local function EaseOut(x)
	if x <= 0 then return 0 end
	if x >= 1 then return 1 end
	return 1 - (1 - x) ^ 3
end

local function Fade(age, life, fin, fout)
	if age < 0 or age > life then return 0 end
	local a = fin > 0 and math.min(1, age / fin) or 1
	return a * math.min(1, (life - age) / (life * fout))
end

local function Pop(age, big, dur)
	if age >= dur then return 1 end
	return big + (1 - big) * EaseOut(age / dur)
end

local function NewEntry()
	local f = CreateFrame("Frame", nil, holder)
	f:SetSize(1, 1)
	f.text = f:CreateFontString(nil, "OVERLAY")
	f.text:SetShadowOffset(1, -1)
	f.text:SetShadowColor(0, 0, 0, 0.8)
	f.icon = f:CreateTexture(nil, "OVERLAY")
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.icon:Hide()
	f.sigil = holder:CreateTexture(nil, "ARTWORK")
	f.sigil:SetBlendMode("ADD")
	f.sigil:Hide()
	f:Hide()
	return f
end

local function Acquire()
	local e = table.remove(pool)
	if not e then
		if #pool + #active < POOL then
			e = NewEntry()
		else
			e = table.remove(active, 1) -- the oldest goes
			e.sigil:Hide()
		end
	end
	active[#active + 1] = e
	return e
end

local function Release(i)
	local e = table.remove(active, i)
	e:Hide()
	e.sigil:Hide()
	e.icon:Hide()
	e.plate = nil
	pool[#pool + 1] = e
end

-- Screen point (in holder units) of a frame's centre, or nil.
local function CenterOf(frame)
	if not frame or not holder then return nil end
	local ok, x, y = pcall(frame.GetCenter, frame)
	if not ok or not Plain(x) or not Plain(y) then return nil end
	local k = frame:GetEffectiveScale() / holder:GetEffectiveScale()
	return x * k, y * k
end

-- Where a unit's hits start: above its nameplate. Plain point, or the plate to anchor to.
local function PlateSpot(unit)
	local plate = unit and C_NamePlate and C_NamePlate.GetNamePlateForUnit and Ask(C_NamePlate.GetNamePlateForUnit, unit)
	if not plate then return nil end
	local x, y = CenterOf(plate)
	if x then
		local okH, h = pcall(plate.GetHeight, plate)
		local up = (okH and Plain(h)) and h * plate:GetEffectiveScale() / holder:GetEffectiveScale() / 2 or 20
		return x, y + up + 14
	end
	return nil, nil, plate
end

-- Where the target's plate last was: a corpse's plate can be gone before its kill is handled.
local targetSpot = { at = -10 }
local function NoteTargetSpot()
	local x, y = PlateSpot("target")
	if x then targetSpot.x, targetSpot.y, targetSpot.at = x, y, GetTime() end
end

local function SpotOf(area)
	local x, y = CenterOf(anchors[area])
	return x or (holder:GetWidth() / 2), y or (holder:GetHeight() * 0.62)
end

local function FreeSpot() return SpotOf("hits") end

local function GlobeSpot(globe, fallbackX)
	local x, y = CenterOf(globe)
	if not x then return holder:GetWidth() * fallbackX, holder:GetHeight() * 0.12, 60 end
	local r = globe:GetWidth() * globe:GetEffectiveScale() / holder:GetEffectiveScale() / 2
	return x, y, r
end

local function AreaOpt(area)
	return Opt().areas[area]
end

-- How far an area's text climbs, at text size 1 (for keeping it under the highest point).
local function Climb(area, crit)
	local a = AreaOpt(area)
	local style = a.style
	if crit then
		local cs = Opt().critStyle
		if cs == "hold" then return 120 end
		if cs == "pow" or cs == "jiggle" then return 90 end
		if style == "spray" then return 270 end
	end
	if style == "down" or style == "static" or style == "left" or style == "right" then return 60 end
	return a.height + 45
end

-- Keep a climb on screen: under the highest point (a share of the screen's height) and in from
-- the sides. Big mobs and mobs far off put their plates near the top edge.
local function Clamp(x, y, climb)
	local opt = Opt()
	local k = opt.scale
	local top = holder:GetHeight() * (opt.topLimit or 0.85) - climb * k
	if y > top then y = top end
	local margin = 70 * k
	local w = holder:GetWidth()
	if x < margin then x = margin elseif x > w - margin then x = w - margin end
	return x, y
end

-- Where a hit on a unit starts: over its nameplate, or the fixed spot (an option, and when the
-- unit has no plate on screen). A plate whose place the client hides is anchored to instead.
-- The second return is the stack key: texts from one origin stack in the lane styles.
local function HitOrigin(unit, crit, x, y)
	local key = "hits"
	if not x then
		if Opt().hitsAt ~= "spot" then
			local plate
			x, y, plate = PlateSpot(unit)
			if plate then return nil, nil, plate, "plate:" .. tostring(unit) end
			if x then key = "plate:" .. tostring(unit) end
		end
		if not x then x, y = FreeSpot() end
	end
	x, y = Clamp(x, y, Climb("hits", crit))
	return x, y, nil, key
end

local function SetFont(e, size, word)
	local key = (word and "w" or "n") .. size
	if e.fontKey == key then return end
	e.fontKey = key
	local choice = word and (Opt().wordFont or "exocet") or (Opt().font or "d3sans")
	ns.Fonts.Set(e.text, "body", size, word and "OUTLINE" or "THICKOUTLINE", choice)
end

local SOUND_THROTTLE = 0.25
local lastSound = {}

-- The sounds a kind can make: a few of the game's, plus every sound other addons share.
function C.Sounds()
	local values = { none = "None", raid = "Raid warning", ready = "Ready check", ping = "Map ping",
		quest = "Quest complete", coin = "Coins", lvl = "Level up" }
	local order = { "none", "raid", "ready", "ping", "quest", "coin", "lvl" }
	local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
	if LSM then
		for _, name in ipairs(LSM:List("sound")) do
			if name ~= "None" then
				values["lsm:" .. name] = name
				order[#order + 1] = "lsm:" .. name
			end
		end
	end
	return values, order
end

local KIT = { raid = "RAID_WARNING", ready = "READY_CHECK", ping = "MAP_PING", quest = "IG_QUEST_LIST_COMPLETE",
	coin = "LOOT_WINDOW_COIN_SOUND", lvl = "LEVELUP" }

local function PlayKindSound(kind)
	local ev = Opt().events[kind]
	local sound = ev and ev.sound
	if not sound or sound == "none" then return end
	local now = GetTime()
	if lastSound[kind] and now - lastSound[kind] < SOUND_THROTTLE then return end
	lastSound[kind] = now
	if sound:sub(1, 4) == "lsm:" then
		local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
		local path = LSM and LSM:Fetch("sound", sound:sub(5), true)
		if path then pcall(PlaySoundFile, path, "Master") end
	elseif KIT[sound] and SOUNDKIT and SOUNDKIT[KIT[sound]] then
		pcall(PlaySound, SOUNDKIT[KIT[sound]], "Master")
	end
end
C.PlayKindSound = PlayKindSound

-- One floating text of a kind. o: x, y (holder units) or plate; key (its stack); crit; school;
-- icon (a texture). Returns nothing; texts with nothing to say are skipped.
local function Spawn(kind, text, o)
	if not holder or text == nil or not EventOn(kind) then return end
	local opt = Opt()
	local area = EVENT_AREA[kind] or "notify"
	local a = AreaOpt(area)
	local ev = opt.events[kind] or {}
	local e = Acquire()
	e.kind, e.area, e.style = kind, area, a.style
	e.born = GetTime()
	e.x0, e.y0, e.plate = o.x or 0, o.y or 0, o.plate
	e.key = o.key or area
	e.crit = o.crit
	e.critStyle = o.crit and opt.critStyle or nil
	e.side = math.random() < 0.5 and -1 or 1
	e.spread = 0.8 + math.random() * 0.45
	e.lift = 0.58 + math.random() * 0.42
	e.jitter = (math.random() - 0.5) * 20
	e.height = a.height * opt.scale
	e.align = a.align
	local size = (ev.size or 24) * opt.scale * a.size
	if o.crit then size = size * opt.critScale end
	e.lineGap = size * 1.15
	SetFont(e, math.floor(size + 0.5), WORDS[kind])
	e.text:SetText(text)
	local color = (opt.schoolColors and SchoolColor(o.school)) or ev.color or WHITE
	e.text:SetTextColor(color[1], color[2], color[3])
	e.text:ClearAllPoints()
	local style = e.style
	local lane = style ~= "spray" and not (e.critStyle == "pow" or e.critStyle == "jiggle" or e.critStyle == "hold")
	local point = (lane and e.align == "left") and "LEFT" or (lane and e.align == "right") and "RIGHT" or "CENTER"
	e.text:SetPoint(point, e, "CENTER", 0, 0)
	if o.icon and opt.icons then
		e.icon:SetTexture(o.icon)
		e.icon:SetSize(size * 0.95, size * 0.95)
		e.icon:ClearAllPoints()
		e.icon:SetPoint("RIGHT", e.text, "LEFT", -3, 0)
		e.icon:Show()
	else
		e.icon:Hide()
	end
	e.sigil:Hide()
	if o.crit and opt.critSigil then
		local path = ns.Art.Path("alertSigilRunes")
		if path then
			e.sigil:SetTexture(path)
			e.sigil:SetVertexColor(SIGIL_RGB[1], SIGIL_RGB[2], SIGIL_RGB[3])
			e.sigil:Show()
		end
	end
	local life = a.duration
	if e.critStyle == "hold" then
		life = 2.0
	elseif e.critStyle == "pow" or e.critStyle == "jiggle" then
		life = math.max(1.4, life + 0.3)
	elseif o.crit then
		life = life * 1.25
	end
	e.life = life
	e:SetAlpha(0)
	e:Show()
	PlayKindSound(kind)
	C.Animate(e, 0)
end
C.Spawn = Spawn

local function Place(e, x, y, scale)
	e:SetScale(scale)
	e:ClearAllPoints()
	if e.plate then
		e:SetPoint("CENTER", e.plate, "TOP", (x - e.x0) / scale, (y - e.y0 + 14) / scale)
	else
		e:SetPoint("CENTER", holder, "BOTTOMLEFT", x / scale, y / scale)
	end
end

-- Held crits, newest at the bottom of the stack above you.
local function HoldSlots()
	local held = {}
	for _, e in ipairs(active) do
		if e.critStyle == "hold" then held[#held + 1] = e end
	end
	if #held == 0 then return end
	table.sort(held, function(a, b) return a.born > b.born end)
	local x, y = CenterOf(critAnchor)
	x = x or holder:GetWidth() / 2
	y = y or holder:GetHeight() * 0.45
	for i, e in ipairs(held) do
		e.slotX, e.slotY = x, y + (i - 1) * e.lineGap * 1.1
	end
end

local CRIT_RISE = 0.35 -- seconds a held crit rises at the plate before flying to you
local CRIT_FLY = 0.3
local CRIT_SHAKE = 0.25

-- Where a style carries a text after share p of its life (0..1), from its start.
local function Motion(e, age)
	local t = age / e.life
	local h = e.height
	local style = e.style
	if style == "spray" then
		local p = EaseOut(t)
		return e.jitter + e.side * h * e.spread * p, h * e.lift * p - 40 * t * t
	elseif style == "up" then
		return 0, h * t
	elseif style == "down" then
		return 0, -h * t
	elseif style == "curveLeft" or style == "curveRight" then
		local dir = style == "curveLeft" and -1 or 1
		return dir * h * 0.45 * t * t, h * t
	elseif style == "left" then
		return -h * t, 0
	elseif style == "right" then
		return h * t, 0
	elseif style == "angled" then
		local p = EaseOut(t)
		return e.side * h * 0.6 * p, h * 0.8 * p
	end
	return 0, 0 -- static
end

-- Where a Pow or Jiggle crit sits: just above the start over a plate or in D3's spray; below
-- a lane's start at a spot, so the lane rises clear of it.
local function StickyLift(e)
	if e.style == "spray" or e.key:sub(1, 6) == "plate:" then return 30 end
	return -e.lineGap
end

function C.Animate(e, age)
	local life = e.life
	local opt = Opt()
	local x, y, scale, alpha
	local cs = e.critStyle
	if cs == "hold" then
		scale = Pop(age, 2, 0.16)
		if age >= CRIT_RISE and e.plate then
			-- An anchored crit flies free of its plate: from the plate's spot when the client gives
			-- it, else from the fixed spot.
			local px, py = CenterOf(e.plate)
			if not px then px, py = FreeSpot() end
			e.x0, e.y0 = px, py + 20
			e.plate = nil
		end
		if age < CRIT_RISE then
			local p = EaseOut(age / CRIT_RISE)
			x, y = e.x0 + e.side * 18 * p, e.y0 + 30 + 40 * p
		else
			local fromX, fromY = e.x0 + e.side * 18, e.y0 + 70
			local p = EaseOut((age - CRIT_RISE) / CRIT_FLY)
			local tx, ty = e.slotX or fromX, e.slotY or fromY
			x, y = fromX + (tx - fromX) * p, fromY + (ty - fromY) * p
			local shake = age - CRIT_RISE - CRIT_FLY
			if shake > 0 and shake < CRIT_SHAKE then
				x = x + math.sin(shake * 90) * 6 * (1 - shake / CRIT_SHAKE)
			end
		end
		alpha = Fade(age, life, 0.02, 0.18)
	elseif cs == "pow" then
		-- Sticky: bursts big where it lands, stays, fades. Over a plate it sits just above the
		-- hits' start; in a lane just below it, so the lane rises clear of it.
		x, y = e.x0, e.y0 + StickyLift(e)
		scale = Pop(age, 2.4, 0.2)
		alpha = Fade(age, life, 0.02, 0.25)
	elseif cs == "jiggle" then
		x = e.x0 + math.sin(age * 55) * 4
		y = e.y0 + StickyLift(e) + math.cos(age * 47) * 3
		scale = Pop(age, 1.4, 0.12)
		alpha = Fade(age, life, 0.02, 0.25)
	else
		local dx, dy = Motion(e, age)
		if cs == "rise" and e.style == "spray" then
			-- D3's crit: higher and wider than a hit.
			local p = EaseOut(age / life)
			dx, dy = e.side * 55 * p, 80 + 150 * p
		end
		x, y = e.x0 + dx, e.y0 + dy
		local big = e.crit and 2 or (e.style == "spray" and (e.kind == "dot" and 1.3 or 1.5) or 1.2)
		scale = Pop(age, big, e.crit and 0.16 or 0.12)
		alpha = Fade(age, life, 0.06, 0.35)
	end
	if e.sigil:IsShown() then
		if age > 0.7 then
			e.sigil:Hide()
		else
			local size = 150 * opt.scale * opt.critScale * (0.7 + 0.5 * EaseOut(age / 0.7))
			e.sigil:SetSize(size, size)
			e.sigil:SetAlpha(Fade(age, 0.7, 0.03, 0.7) * 0.85)
			e.sigil:SetRotation(-age * math.pi / 2)
			e.sigil:ClearAllPoints()
			if e.plate then
				e.sigil:SetPoint("CENTER", e.plate, "TOP", 0, 59)
			else
				e.sigil:SetPoint("CENTER", holder, "BOTTOMLEFT", e.x0, e.y0 + 45)
			end
		end
	end
	e.ax, e.ay, e.ascale, e.aalpha = x, y, math.max(0.05, scale), alpha
end

-- Lane styles: texts from one origin never overlap, older ones pushed along by newer ones.
local function Stack()
	local groups = {}
	for _, e in ipairs(active) do
		local lane = e.style ~= "spray" and not (e.critStyle == "pow" or e.critStyle == "jiggle" or e.critStyle == "hold")
		if lane and not e.plate then
			local g = groups[e.key]
			if not g then
				g = {}
				groups[e.key] = g
			end
			g[#g + 1] = e
		end
	end
	for _, g in pairs(groups) do
		if #g > 1 then
			table.sort(g, function(a, b) return a.born > b.born end) -- newest first
			local down = g[1].style == "down"
			for i = 2, #g do
				local newer, e = g[i - 1], g[i]
				local gap = (newer.lineGap + e.lineGap) / 2
				if down then
					if e.ay > newer.ay - gap then e.ay = newer.ay - gap end
				else
					if e.ay < newer.ay + gap then e.ay = newer.ay + gap end
				end
			end
		end
	end
end

local function OnUpdate()
	if #active == 0 then return end
	local now = GetTime()
	HoldSlots()
	for i = #active, 1, -1 do
		local e = active[i]
		local age = now - e.born
		if age > e.life then
			Release(i)
		else
			local ok, err = pcall(C.Animate, e, age)
			if not ok then
				Release(i)
				if not C.failed then
					C.failed = true
					ns.Log("combat text animate failed: %s", tostring(err))
				end
			end
		end
	end
	Stack()
	for _, e in ipairs(active) do
		Place(e, e.ax, e.ay, e.ascale)
		e:SetAlpha(e.aalpha)
	end
end

-- --------------------------------------------------------------------------- what is shown

-- A number for SetText: secret amounts stay secret (the client draws them).
local function Num(amount, prefix)
	if amount == nil then return nil end
	local ok, text = pcall(AbbreviateLargeNumbers or tostring, amount)
	if not ok or text == nil then
		ok, text = pcall(string.format, "%s", amount)
		if not ok then return nil end
	end
	if prefix then
		local okP, withPrefix = pcall(string.format, "%s%s", prefix, text)
		if okP then return withPrefix end
	end
	return text
end

-- A secret or plain value in a format, or nil.
local function Fmt(fmt, ...)
	local ok, text = pcall(string.format, fmt, ...)
	return ok and text or nil
end

-- The school of the hit you just took (UNIT_COMBAT on you comes with Blizzard's combat text).
local lastWound = { at = -1 }

-- Your last cast, for the icon beside a hit (a guess: the spell isn't in the line).
local lastCast
local ICON_WINDOW = 1.5

-- True while you channel: a channel's ticks all come from the one cast.
local function Channeling()
	local name = Ask(UnitChannelInfo, "player")
	return Plain(name) and name ~= nil
end

-- One cast labels the hits of one instant only: a Cleave's or Whirlwind's targets all share it,
-- but a proc, or a white swing that lands just after, never wears the cast's icon too (two
-- "Bloodthirst" numbers for one Bloodthirst). A channel keeps it for every tick.
local function CastIcon()
	local now = GetTime()
	if not lastCast or now - lastCast.at > ICON_WINDOW then return nil end
	if lastCast.usedAt and now - lastCast.usedAt > 0.05 and not Channeling() then return nil end
	lastCast.usedAt = lastCast.usedAt or now
	local get = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
	return get and Ask(get, lastCast.id)
end

-- Your hit on a unit (or a mob in the preview at x, y).
-- Each fight's tally, written to the log when it ends: which link of the chain went quiet
-- (no combat log lines at all, lines of other colours, no hits on the mob, or nothing shown).
local fight = {}
local function Count(key) fight[key] = (fight[key] or 0) + 1 end

local function ShowHit(kind, unit, amount, crit, school, x, y, icon)
	Count("shown")
	Trace("show %s%s on %s", kind, crit and " crit" or "", tostring(unit))
	local ev = crit and "crit" or kind
	local px, py, plate, key = HitOrigin(unit, crit, x, y)
	Spawn(ev, Num(amount), { x = px, y = py, plate = plate, key = key, crit = crit, school = school, icon = icon })
end

local function ShowWord(kind, word, unit, x, y)
	local px, py, plate, key = HitOrigin(unit, false, x, y)
	Spawn(kind, word, { x = px, y = py, plate = plate, key = key })
end

-- Damage, heals and words on you: off the health globe, or the On you area's spot.
local function ShowIncoming(kind, text, crit, school)
	local x, y, key
	if AreaOpt("incoming").place == "spot" then
		x, y = SpotOf("incoming")
		key = "incoming"
	else
		local gx, gy, r = GlobeSpot(ns.HealthGlobe, 0.2)
		if kind == "inHeal" then
			x, y, key = gx - r * 0.1, gy + r * 1.1, "incomingHeal"
		else
			x, y, key = gx + r * 1.25, gy + r * 1.0, "incoming"
		end
	end
	Spawn(crit and kind == "inDamage" and "inCrit" or kind, text, { x = x, y = y, key = key, school = school, crit = false })
end

-- Notifications: over the resource globe, or the area's spot.
local function ShowNotice(kind, text, icon)
	local x, y
	if AreaOpt("notify").place == "spot" then
		x, y = SpotOf("notify")
	else
		local gx, gy, r = GlobeSpot(ns.ResourceGlobe, 0.8)
		x, y = gx, gy + r + 40
	end
	Spawn(kind, text, { x = x, y = y, key = "notify", icon = icon })
end

-- --------------------------------------------------------------------------- your hits

local lines, units, swings = {}, {}, {}
local early = {} -- physical hits on the target no line took yet: { w, at, miss }
local EARLY_WINDOW = 0.35
local flushQueued = false
local Flush

local function Queue()
	if flushQueued then return end
	flushQueued = true
	C_Timer.After(0, Flush)
end

local function OutgoingOn()
	local opt = Opt()
	return opt.enabled and opt.outgoing and C.setUp
end

-- The event type a line's colour stands for.
local function Decode(r, g, b)
	if not (Plain(r) and Plain(g) and Plain(b)) then return nil end
	if type(r) ~= "number" or math.abs(b - BLUE) > 0.01 then return nil end
	for event, c in pairs(COLOR) do
		if math.abs(r - c.r) < 0.01 and math.abs(g - c.g) < 0.01 then return event end
	end
end

local function OnMessage(_, r, g, b, order)
	Count("messages")
	if not OutgoingOn() then return end
	-- Applying a filter refills the tab with old lines (order Oldest): not new hits.
	if not Plain(order) or not (Enum and Enum.CombatLogMessageOrder) or order ~= Enum.CombatLogMessageOrder.Newest then return end
	local event = Decode(r, g, b)
	Count(event and "lines" or "otherColour")
	if not event and not fight.sample then fight.sample = ("%s %s %s"):format(V(r), V(g), V(b)) end
	Trace("line %s (colour %s %s %s)", tostring(event), V(r), V(g), V(b))
	if not event then return end
	if DELAYED[event] then NoteTargetSpot() end
	lines[#lines + 1] = { event = event, at = GetTime() }
	Queue()
end

-- Only tokens that are a unit of their own: the target, nameplates that aren't the target,
-- group members and the pet. (softenemy, targettarget, focus and mouseover repeat them.)
local function Canonical(unit)
	if unit == "target" or unit == "pet" then return true end
	if unit:match("^nameplate%d+$") then
		local same = Ask(UnitIsUnit, unit, "target")
		return same ~= true
	end
	return unit:match("^party%d$") or unit:match("^raid%d+$")
end

function C.ToggleTrace()
	C.tracing = not C.tracing or nil
	ns.Print(C.tracing and ("combat text trace on: your hits %s. Fight a little, then /sanctuary combattext trace again and /reload to save the log."):format(OutgoingOn() and "are read" or "are NOT read (" .. C.FilterState() .. ")")
		or "combat text trace off. /reload saves the log.")
	Trace("on: filter %s, ready %s, outgoing %s, filtered events %s", C.FilterState(), tostring(C.Ready()),
		tostring(Opt().outgoing), V(Ask(C_CombatLog and C_CombatLog.AreFilteredEventsEnabled)))
end

local function OnUnitCombat(unit, word, flag, amount, school)
	if unit == "player" and word == "WOUND" then
		-- Its school colours the number Blizzard's feed brings for the same hit.
		lastWound.at, lastWound.school = GetTime(), Plain(school) and type(school) == "number" and school or nil
	end
	if C.tracing and Plain(unit) then
		Trace("raw UNIT_COMBAT %s %s flag %s amount %s, same as target %s, dead %s", unit, V(word), V(flag),
			Plain(amount) and "plain" or V(amount), V(Ask(UnitIsUnit, unit, "target")), V(Ask(UnitIsDead, unit)))
	end
	if not OutgoingOn() then return end
	if not Plain(unit) or not Plain(word) or not Canonical(unit) then return end
	-- Not "can I attack it": a mob killed by this very hit is a corpse by now, and a corpse
	-- can't be attacked. Friends are what heals look for; everyone else is a foe.
	local friend = Ask(UnitIsFriend, "player", unit) == true
	local hostile = not friend and unit ~= "pet" and not unit:match("^party") and not unit:match("^raid")
	Trace("UNIT_COMBAT %s %s flag %s amount %s school %s, %s", unit, word, V(flag), Plain(amount) and "plain" or V(amount), V(school), hostile and "foe" or "friend")
	if not hostile and word ~= "HEAL" then return end
	if hostile and word == "WOUND" then Count("wounds") end
	if unit == "target" then NoteTargetSpot() end
	units[#units + 1] = {
		unit = unit, word = word, amount = amount, hostile = hostile,
		crit = Plain(flag) and flag == "CRITICAL",
		physical = Plain(school) and school == PHYSICAL,
		school = Plain(school) and type(school) == "number" and school or nil,
	}
	Queue()
end

-- A swing that kills never sends its hit to addons (traced 2026-12-02: the line, then nothing,
-- then combat ends): the number doesn't exist anywhere an addon can read it. So the kill itself
-- is shown, over where the mob stood. Yours for sure when the filter's PARTY_KILL line came with
-- the swing; with an older filter, only alone and with no pet out (then a dead target was you).
local lastKill = -1
local WatchForKill
local function ShowKill(sw)
	Trace("killing blow (the game sends no number for it)")
	local x, y = sw.x, sw.y
	if x then x, y = Clamp(x, y, Climb("hits")) end
	ShowWord("kill", KILLING_BLOW or "Killing Blow", "target", x, y)
end

WatchForKill = function(sw, crowded)
	NoteTargetSpot()
	if GetTime() - targetSpot.at < 3 then sw.x, sw.y = targetSpot.x, targetSpot.y end
	C_Timer.After(0.25, function()
		if sw.done or not OutgoingOn() then return end
		local ours = math.abs(lastKill - sw.at) < 0.05
		if not ours and not crowded then ours = Ask(UnitIsDead, "target") == true end
		if ours then
			sw.done = true
			ShowKill(sw)
		end
	end)
end

local function TargetFirst(a, b)
	return (a.unit == "target" and 1 or 0) > (b.unit == "target" and 1 or 0)
end

local function Take(list)
	return table.remove(list, 1)
end

Flush = function()
	flushQueued = false
	local now = GetTime()
	local L, U = lines, units
	lines, units = {}, {}
	if not OutgoingOn() then
		wipe(swings)
		wipe(early)
		return
	end
	local opt = Opt()
	for i = #swings, 1, -1 do
		if now - swings[i].at > SWING_WINDOW then
			Trace("swing from %.2fs ago never got its hit", now - swings[i].at)
			table.remove(swings, i)
		end
	end

	local wounds, avoids, heals = {}, {}, {}
	for _, u in ipairs(U) do
		if u.hostile then
			if u.word == "WOUND" then
				wounds[#wounds + 1] = u
			elseif AVOID[u.word] then
				avoids[#avoids + 1] = u
			end
		elseif u.word == "HEAL" then
			heals[#heals + 1] = u
		end
	end
	table.sort(wounds, TargetFirst)
	table.sort(avoids, TargetFirst)

	-- Lines whose hit lands in the same instant.
	local freshSwings = {}
	local spellLines = 0
	for _, l in ipairs(L) do
		if l.event == "PARTY_KILL" then lastKill = l.at end
		if SAME_DAMAGE[l.event] then spellLines = spellLines + 1 end
	end
	if C.tracing and spellLines > 0 and #wounds > spellLines then
		-- A spell's hit and a swing's late hit in one instant: which number is which is a guess.
		Trace("ambiguous: %d hits for %d spell lines, %d swings waiting", #wounds, spellLines, #swings)
	end
	for _, l in ipairs(L) do
		local e = l.event
		if DELAYED[e] or DELAYED_MISS[e] then
			freshSwings[#freshSwings + 1] = { at = l.at, miss = DELAYED_MISS[e] or false }
		elseif SAME_DAMAGE[e] then
			local w = Take(wounds)
			if w then
				local periodic = e == "SPELL_PERIODIC_DAMAGE"
				ShowHit(periodic and "dot" or "hit", w.unit, w.amount, w.crit, w.school, nil, nil, not periodic and CastIcon() or nil)
			end
		elseif SAME_MISS[e] then
			local a = Take(avoids)
			ShowWord("miss", a and AVOID[a.word] or "Miss", a and a.unit or "target")
		elseif SAME_HEAL[e] then
			local h = Take(heals)
			if h then
				local x, y, plate = PlateSpot(h.unit)
				if x then x, y = Clamp(x, y, Climb("hits")) end
				if x or plate then
					Spawn("heal", Num(h.amount, "+"), { x = x, y = y, plate = plate, key = "plate:" .. h.unit, icon = CastIcon() })
				end
			end
		elseif e == "SPELL_INTERRUPT" then
			ShowWord("interrupt", INTERRUPTED or "Interrupted", "target")
		end
	end

	-- Physical hits and misses on the target that no same-instant line took.
	local grouped = IsInGroup() and true or false
	-- Others hitting your target: a group, or your own pet (its hits come with no line of yours).
	local crowded = grouped or Ask(UnitExists, "pet") == true
	local onTarget, missesOnTarget = {}, {}
	for _, w in ipairs(wounds) do
		if w.unit == "target" and w.physical then onTarget[#onTarget + 1] = w end
	end
	for _, a in ipairs(avoids) do
		if a.unit == "target" then missesOnTarget[#missesOnTarget + 1] = a end
	end

	local function Land(s, w, clear)
		s.done = true
		if s.miss then
			ShowWord("miss", AVOID[w.word] or "Miss", "target")
			return
		end
		-- Two physical hits on the target at once in a group: can't tell which is yours.
		if not clear then
			Trace("swing skipped: two physical hits on the target at once")
		elseif opt.autos and (opt.autosInGroup or not grouped) then
			ShowHit("hit", "target", w.amount, w.crit, w.school)
		end
	end

	-- Earlier swings first: a swing's hit usually lands 0.15-0.6 s after its line.
	for _, sw in ipairs(swings) do
		if not sw.done and now - sw.at >= SWING_MIN then
			local list = sw.miss and missesOnTarget or onTarget
			local w = Take(list)
			if w then Land(sw, w, not crowded or #list == 0) end
		end
	end
	-- A swing that kills doesn't wait for its animation: its hit lands in the same instant as its
	-- line, or a moment before it (then it's waiting in `early`; only alone, with no pet out).
	for _, sw in ipairs(freshSwings) do
		local list = sw.miss and missesOnTarget or onTarget
		local w = Take(list)
		if w then
			Land(sw, w, not crowded or #list == 0)
		elseif not crowded then
			for i, h in ipairs(early) do
				if (h.miss or false) == sw.miss and now - h.at <= EARLY_WINDOW then
					table.remove(early, i)
					Trace("swing took a hit from %.2fs before its line", now - h.at)
					Land(sw, h.w, true)
					break
				end
			end
		end
	end
	-- Left over: maybe a killing swing whose line is still to come.
	for i = #early, 1, -1 do
		if now - early[i].at > EARLY_WINDOW then table.remove(early, i) end
	end
	for _, w in ipairs(onTarget) do early[#early + 1] = { w = w, at = now, miss = false } end
	for _, a in ipairs(missesOnTarget) do early[#early + 1] = { w = a, at = now, miss = true } end

	for i = #swings, 1, -1 do
		if swings[i].done then table.remove(swings, i) end
	end
	for _, sw in ipairs(freshSwings) do
		if not sw.done then
			swings[#swings + 1] = sw
			if not sw.miss then WatchForKill(sw, crowded) end
		end
	end
end

-- --------------------------------------------------------------------------- damage and heals on you

local INCOMING_DAMAGE = { DAMAGE = false, SPELL_DAMAGE = false, DAMAGE_SHIELD = false, DAMAGE_CRIT = true, SPELL_DAMAGE_CRIT = true }
local INCOMING_HEAL = { HEAL = false, PERIODIC_HEAL = false, HEAL_ABSORB = false, PERIODIC_HEAL_ABSORB = false,
	HEAL_CRIT = true, PERIODIC_HEAL_CRIT = true, HEAL_CRIT_ABSORB = true }
local INCOMING_WORD = {
	MISS = "Miss", SPELL_MISS = "Miss", DODGE = "Dodge", SPELL_DODGE = "Dodge", PARRY = "Parry", SPELL_PARRY = "Parry",
	EVADE = "Evade", SPELL_EVADE = "Evade", IMMUNE = "Immune", SPELL_IMMUNE = "Immune", DEFLECT = "Deflect",
	SPELL_DEFLECT = "Deflect", REFLECT = "Reflect", SPELL_REFLECT = "Reflect", BLOCK = "Block", SPELL_BLOCK = "Block",
	ABSORB = "Absorb", SPELL_ABSORB = "Absorb", RESIST = "Resist", SPELL_RESIST = "Resist",
}
-- Blizzard's own feed carries these as notifications: kind -> our kind and format.
local AURA_NOTICE = {
	SPELL_AURA_START = { "buffGain", "+%s" }, SPELL_AURA_END = { "buffFade", "-%s" },
	SPELL_AURA_START_HARMFUL = { "debuffGain", "+%s" }, SPELL_AURA_END_HARMFUL = { "debuffFade", "-%s" },
}


local function OnCombatText(kind)
	local opt = Opt()
	if not opt.enabled or not Plain(kind) then return end
	local getInfo = C_CombatText and C_CombatText.GetCurrentEventInfo or GetCurrentCombatTextEventInfo
	if not getInfo then return end
	local ok, data, arg3 = pcall(getInfo)
	if not ok then return end
	if INCOMING_DAMAGE[kind] ~= nil then
		if Plain(data) and data == 0 then return end
		local text, crit = Num(data, "-"), INCOMING_DAMAGE[kind]
		-- The hit's own UNIT_COMBAT may come just after: wait a frame for its school.
		C_Timer.After(0, function()
			local school = math.abs(GetTime() - lastWound.at) < 0.05 and lastWound.school or nil
			ShowIncoming("inDamage", text, crit, school)
		end)
	elseif INCOMING_HEAL[kind] ~= nil then
		ShowIncoming("inHeal", Num(arg3, "+"), INCOMING_HEAL[kind])
	elseif INCOMING_WORD[kind] then
		-- A partial block, absorb or resist carries the damage that got through.
		if (kind:find("BLOCK") or kind:find("ABSORB") or kind:find("RESIST")) and arg3 ~= nil and data ~= nil then
			ShowIncoming("inDamage", Num(data, "-"), false)
		else
			ShowIncoming("avoid", INCOMING_WORD[kind])
		end
	elseif kind == "SPELL_ACTIVE" then
		if data ~= nil then ShowNotice("proc", Fmt("%s!", data)) end
	elseif AURA_NOTICE[kind] then
		if data ~= nil then ShowNotice(AURA_NOTICE[kind][1], Fmt(AURA_NOTICE[kind][2], data)) end
	elseif kind == "ENERGIZE" or kind == "PERIODIC_ENERGIZE" then
		if data == nil or (Plain(data) and (type(data) ~= "number" or data <= 0)) then return end
		ShowNotice("power", Num(data, "+"))
	elseif kind == "FACTION" then
		if data == nil or arg3 == nil then return end
		local sign = (Plain(arg3) and type(arg3) == "number" and arg3 > 0) and "+" or ""
		ShowNotice("rep", Fmt("%s%s %s", sign, arg3, data))
	elseif kind == "HONOR_GAINED" then
		if data ~= nil then ShowNotice("honor", Fmt("+%s %s", data, HONOR or "Honor")) end
	end
end

-- Notifications from other events: experience, money, loot and skill gains, combat.
local xpWas, xpMaxWas, moneyWas

local function OnXP()
	local xp, max = Ask(UnitXP, "player"), Ask(UnitXPMax, "player")
	if not xp or not max then return end
	if xpWas then
		local gain = xp - xpWas
		if gain < 0 and xpMaxWas then gain = xpMaxWas - xpWas + xp end -- a level up
		if gain > 0 then ShowNotice("xp", ("+%s %s"):format(Num(gain), XP or "XP")) end
	end
	xpWas, xpMaxWas = xp, max
end

local function Coins(copper)
	if GetCoinTextureString then
		local ok, text = pcall(GetCoinTextureString, copper)
		if ok and text then return text end
	end
	return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function OnMoney()
	local money = Ask(GetMoney)
	if not money then return end
	if moneyWas and money > moneyWas then ShowNotice("money", "+" .. Coins(money - moneyWas)) end
	moneyWas = money
end

-- "You receive loot: %s." and its kin, as patterns that catch the item link and count.
local function SelfPatterns(...)
	local list = {}
	for i = 1, select("#", ...) do
		local fmt = select(i, ...)
		if type(fmt) == "string" then
			local pattern = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
			list[#list + 1] = "^" .. pattern
		end
	end
	return list
end
local lootPatterns

local function OnLoot(msg)
	if not Plain(msg) or type(msg) ~= "string" then return end
	lootPatterns = lootPatterns or SelfPatterns(LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_SELF, LOOT_ITEM_PUSHED_SELF_MULTIPLE,
		LOOT_ITEM_PUSHED_SELF, LOOT_ITEM_CREATED_SELF_MULTIPLE, LOOT_ITEM_CREATED_SELF)
	for _, pattern in ipairs(lootPatterns) do
		local link, count = msg:match(pattern)
		if link then
			local icon = GetItemIcon and Ask(GetItemIcon, link)
			local n = tonumber(count)
			ShowNotice("loot", (n and n > 1) and ("+%s x%d"):format(link, n) or ("+" .. link), icon)
			return
		end
	end
end

local skillPattern
local function OnSkill(msg)
	if not Plain(msg) or type(msg) ~= "string" then return end
	skillPattern = skillPattern or (SKILL_RANK_UP and SelfPatterns(SKILL_RANK_UP)[1])
	local name, rank
	if skillPattern then name, rank = msg:match(skillPattern) end
	ShowNotice("skill", name and ("%s %s"):format(name, rank) or msg)
end

-- Blizzard's own scrolling text over your character: invisible while ours shows.
local function ApplyBlizzardText()
	local frame = _G.CombatText
	if not frame then return end
	local opt = Opt()
	local hide = opt.enabled and opt.hideBlizzard
	frame:SetAlpha(hide and 0 or 1)
end

-- --------------------------------------------------------------------------- preview

local PREVIEW = { -- a 4 s loop, like mockups/sct-look-a.webp
	{ 0.10, "hit", 1, 1236 }, { 0.35, "in", nil, 612 }, { 0.55, "dot", 1, 184, 32 }, { 0.95, "heal", nil, 2350 },
	{ 1.20, "hit", 1, 1198 }, { 1.45, "avoid", nil, "Parry" }, { 1.55, "dot", 1, 184, 32 }, { 1.75, "crit", 1, 4812 },
	{ 1.80, "proc", nil, "Overpower!" }, { 2.15, "in", nil, 588 }, { 2.45, "hit", 2, 1407 }, { 2.45, "hit", 1, 1352 },
	{ 2.45, "crit", 3, 3069, 4 }, { 2.70, "in", nil, 1104, 4 }, { 2.95, "miss", 1, "Dodge" }, { 3.10, "heal", nil, 410 },
	{ 3.35, "hit", 1, 1241 }, { 3.40, "buffGain", nil, "+Battle Shout" }, { 3.60, "in", nil, 575 }, { 3.80, "heal", nil, 410 },
}
local MOBS = { { 0, 40 }, { -260, -20 }, { 260, -50 } } -- around the fixed spot
local previewTimers = {}

local function PreviewSpot(mob)
	local x, y = FreeSpot()
	local m = MOBS[mob] or MOBS[1]
	local k = Opt().scale
	return x + m[1] * k, y + m[2] * k
end

local function PreviewLoop()
	if not C.preview then return end
	for _, ev in ipairs(PREVIEW) do
		previewTimers[#previewTimers + 1] = C_Timer.NewTimer(ev[1], function()
			if not C.preview then return end
			local kind, mob, value, school = ev[2], ev[3], ev[4], ev[5]
			if kind == "hit" or kind == "dot" or kind == "crit" then
				local x, y = PreviewSpot(mob)
				if Opt().hitsAt == "spot" then x, y = FreeSpot() end
				ShowHit(kind, nil, value, kind == "crit", school, x, y)
			elseif kind == "miss" then
				local x, y = PreviewSpot(mob)
				ShowWord("miss", value, nil, x, y)
			elseif kind == "in" then
				ShowIncoming("inDamage", Num(value, "-"), false, school)
			elseif kind == "heal" then
				ShowIncoming("inHeal", Num(value, "+"), value > 1000)
			elseif kind == "avoid" then
				ShowIncoming("avoid", value)
			else
				ShowNotice(kind, value)
			end
		end)
	end
	previewTimers[#previewTimers + 1] = C_Timer.NewTimer(4, PreviewLoop)
end

function C.SetPreview(on)
	C.preview = on and true or nil
	for _, t in ipairs(previewTimers) do t:Cancel() end
	wipe(previewTimers)
	if C.preview then PreviewLoop() end
end

-- Options > Events: show one kind now, at its place.
function C.Sample(kind)
	if not holder then return end
	local area = EVENT_AREA[kind] or "notify"
	local samples = { hit = "1236", crit = "4812", dot = "184", heal = "+850", miss = "Dodge", interrupt = "Interrupted", kill = "Killing Blow",
		inDamage = "-612", inCrit = "-1530", inHeal = "+2350", avoid = "Parry", proc = "Overpower!", buffGain = "+Battle Shout",
		buffFade = "-Battle Shout", debuffGain = "+Rend", debuffFade = "-Rend", power = "+10", combat = "+Combat",
		rep = "+250 Stormwind", honor = "+12 Honor", xp = "+340 XP", money = "+" .. Coins(1234), loot = "+[Linen Cloth] x2",
		skill = "Mining 75" }
	local text = samples[kind] or kind
	if area == "hits" then
		local x, y = FreeSpot()
		if kind == "miss" or kind == "interrupt" or kind == "kill" then
			ShowWord(kind, text, nil, x, y)
		elseif kind == "heal" then
			x, y = Clamp(x, y, Climb("hits"))
			Spawn("heal", text, { x = x, y = y, key = "hits" })
		else
			ShowHit(kind == "crit" and "hit" or kind, nil, tonumber(text) or 0, kind == "crit", nil, x, y)
		end
	elseif area == "incoming" then
		ShowIncoming(kind == "inCrit" and "inDamage" or kind, text, kind == "inCrit")
	else
		ShowNotice(kind, text)
	end
end

-- --------------------------------------------------------------------------- frames and settings

local function PlaceAnchor(frame, pos, x, y)
	frame:ClearAllPoints()
	if pos.moved then
		frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", ns.MovedPoint(frame, pos))
	else
		frame:SetPoint("CENTER", UIParent, "CENTER", x, y)
	end
end

-- Each area's spot: its saved position and its default place.
local SPOTS = {
	hits = { pos = "freePos", x = 260, y = 60, label = "Your hits (fixed spot)",
		hint = "Where your hits show when the enemy has no nameplate on screen, or always with Your hits: At a fixed spot." },
	incoming = { pos = "incomingPos", x = -330, y = -120, label = "Combat text on you",
		hint = "Damage and heals on you, with On you: At a spot." },
	notify = { pos = "notifyPos", x = 330, y = -60, label = "Combat text notifications",
		hint = "Procs, buffs, loot and the rest, with Notifications: At a spot." },
}

function C.Layout()
	if not holder then return end
	local opt = Opt()
	local k = opt.scale
	critAnchor:SetSize(220 * k, 60 * k)
	PlaceAnchor(critAnchor, opt.critPos, 0, 40)
	for area, spot in pairs(SPOTS) do
		local frame = anchors[area]
		frame:SetSize(220 * k, 60 * k)
		PlaceAnchor(frame, opt[spot.pos], spot.x, spot.y)
	end
	for _, e in ipairs(active) do e.fontKey = nil end
	for _, e in ipairs(pool) do e.fontKey = nil end
	ApplyBlizzardText()
end

function C.UpdateMovers(unlocked)
	if not C.critMover then return end
	local opt = Opt()
	-- Shown while frames are unlocked, or on their own from Options > Combat text > Areas.
	local show = (unlocked or C.moving) and opt.enabled and true or false
	C.critMover:SetShown(show and opt.critStyle == "hold")
	C.movers.hits:SetShown(show)
	C.movers.incoming:SetShown(show and opt.areas.incoming.place == "spot")
	C.movers.notify:SetShown(show and opt.areas.notify.place == "spot")
end

-- Move spots: just these movers, without unlocking every frame. Right-clicking one, the
-- toggle again, or a fight ends it.
function C.SetMoving(on)
	C.moving = on and not InCombatLockdown() or nil
	C.UpdateMovers(ns.Unlocked("combatText"))
end

function C.ResetPosition(which)
	local pos = Opt()[which]
	pos.moved, pos.mx, pos.my = false, 0, 0
	ns.Refresh()
end

function C.ApplySettings()
	if holder then
		C.Layout()
	end
end

-- The name of the filter the combat log tab has picked.
function C.PickedFilterName()
	local saved = SavedFilters()
	local filter = saved and saved.filters[saved.currentFilter]
	return type(filter) == "table" and tostring(filter.name or "?") or "?"
end

-- Outgoing needs the filter current; re-checked at load and when the combat log changes filter.
local function CheckSetup()
	C.setUp = C.FilterState() == "current"
	if C.setUp then
		Opt().pausedAsked = false
		Opt().pauseTold = false
	end
end

local function KeepFiltered()
	if not OutgoingOn() or not (C_CombatLog and C_CombatLog.SetFilteredEventsEnabled) then return end
	local on = Ask(C_CombatLog.AreFilteredEventsEnabled)
	if on == false then pcall(C_CombatLog.SetFilteredEventsEnabled, true) end
end

-- Once per character: offer the setup when "Your hits" is on but not set up.
local NOT_NOW = "\n\n(Not now: you won't be asked again. Options > Combat text has a Set up button.)"

local function OfferSetup()
	local opt = Opt()
	if not (opt.enabled and opt.outgoing) or C.Ready() or C.FilterState() == "unavailable" then return end
	local rival = C.Rival()
	if rival then
		ns.Print(("combat text: %s is on and picks its own combat log filter, so your hits can't be shown. Turn one of them off."):format(rival))
		return
	end
	-- Each question is asked once. "Not now" is an answer: no reminders after it, and
	-- Options > Combat text keeps showing the state with its Set up button.
	if C.FilterState() == "current" and C.FilterOutdated() then
		if opt.updateAsked then return end
		opt.updateAsked = true
		C.AskSetup("install", "Combat text: the Sanctuary combat log filter has an update. It now also marks your killing blows, which the game sends no number for.\n\nBlizzard only takes it at a reload. Reload now?" .. NOT_NOW)
		return
	end
	if C.FilterState() == "installed" then
		-- Someone clicked another filter's button on the combat log tab (Blizzard only changes it
		-- on a click). Asked again only after Sanctuary was picked once more.
		if opt.pausedAsked then return end
		opt.pausedAsked = true
		C.AskSetup("install", ("Combat text: your own hits aren't showing because the combat log tab has \"%s\" picked instead of Sanctuary (one of its buttons was clicked).\n\nSwitch back to Sanctuary? It needs a reload."):format(C.PickedFilterName()) .. NOT_NOW)
		return
	end
	if opt.setupAsked then return end
	opt.setupAsked = true
	C.AskSetup("install", SETUP_TEXT .. NOT_NOW)
end

function C.Init()
	holder = CreateFrame("Frame", "SanctuaryUICombatText", UIParent)
	holder:SetAllPoints(UIParent)
	holder:SetFrameStrata("HIGH")
	holder:SetFrameLevel(5)
	holder:EnableMouse(false)
	holder:SetScript("OnUpdate", OnUpdate)
	critAnchor = CreateFrame("Frame", nil, UIParent)
	C.critMover = ns.MakeMover(critAnchor, "Crits above you", function() return Opt().critPos end, "With Crits: Hold above you. Reset its position in /sanctuary > Combat text.")
	C.critMover:Hide()
	local function EndOnRightClick(mover)
		mover:HookScript("OnMouseUp", function(_, button)
			if button == "RightButton" and C.moving then C.SetMoving(false) end
		end)
	end
	EndOnRightClick(C.critMover)
	C.movers = {}
	for area, spot in pairs(SPOTS) do
		anchors[area] = CreateFrame("Frame", nil, UIParent)
		C.movers[area] = ns.MakeMover(anchors[area], spot.label, function() return Opt()[spot.pos] end, spot.hint .. " Reset its position in /sanctuary > Combat text > Areas.")
		C.movers[area]:Hide()
		EndOnRightClick(C.movers[area])
	end

	local events = CreateFrame("Frame")
	for _, event in ipairs({ "COMBAT_LOG_MESSAGE", "UNIT_COMBAT", "COMBAT_TEXT_UPDATE", "ADDON_LOADED", "PLAYER_ENTERING_WORLD",
		"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "CHAT_MSG_LOOT", "CHAT_MSG_SKILL" }) do
		pcall(events.RegisterEvent, events, event)
	end
	pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
	events:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5)
		local ok, err = pcall(function()
			if event == "COMBAT_LOG_MESSAGE" then
				OnMessage(a1, a2, a3, a4, a5)
			elseif event == "UNIT_COMBAT" then
				OnUnitCombat(a1, a2, a3, a4, a5)
			elseif event == "COMBAT_TEXT_UPDATE" then
				OnCombatText(a1)
			elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
				if Plain(a3) then lastCast = { id = a3, at = GetTime() } end
				if InCombatLockdown() then Count("casts") end
			elseif event == "PLAYER_REGEN_DISABLED" then
				wipe(fight)
				if C.moving then C.SetMoving(false) end
				if Opt().enabled then ShowNotice("combat", "+" .. (COMBAT or "Combat")) end
			elseif event == "PLAYER_REGEN_ENABLED" then
				local opt = Opt()
				ns.Log("combat text fight: %d casts, %d log messages (%d yours, %d other colours%s), %d hits on foes, %d numbers shown; on %s, your hits %s, filter %s, filtered events %s, combat log tab %s",
					fight.casts or 0, fight.messages or 0, fight.lines or 0, fight.otherColour or 0,
					fight.sample and (", first " .. fight.sample) or "", fight.wounds or 0, fight.shown or 0,
					tostring(opt.enabled), tostring(opt.outgoing), C.FilterState(),
					V(Ask(C_CombatLog and C_CombatLog.AreFilteredEventsEnabled)), V(Ask(COMBATLOG and COMBATLOG.IsShown, COMBATLOG)))
				if Opt().enabled then ShowNotice("combat", "-" .. (COMBAT or "Combat")) end
				-- Your hits landed but the combat log sent none of your lines: say so once a session.
				if OutgoingOn() and not C.silentTold and (fight.lines or 0) == 0 and (fight.casts or 0) >= 2 and (fight.wounds or 0) >= 3 then
					C.silentTold = true
					ns.Print("combat text: the combat log stopped sending your hits this fight. Try clicking Sanctuary on the combat log tab's buttons (or /reload).")
				end
			elseif event == "PLAYER_XP_UPDATE" then
				if a1 == "player" and Opt().enabled then OnXP() end
			elseif event == "PLAYER_MONEY" then
				if Opt().enabled then OnMoney() end
			elseif event == "CHAT_MSG_LOOT" then
				if Opt().enabled then OnLoot(a1) end
			elseif event == "CHAT_MSG_SKILL" then
				if Opt().enabled then OnSkill(a1) end
			elseif event == "ADDON_LOADED" then
				if a1 == "Blizzard_CombatText" then ApplyBlizzardText() end
				if a1 == "Blizzard_CombatLog" then CheckSetup() end
			elseif event == "PLAYER_ENTERING_WORLD" then
				CheckSetup()
				ApplyBlizzardText()
				xpWas, xpMaxWas = Ask(UnitXP, "player"), Ask(UnitXPMax, "player")
				moneyWas = Ask(GetMoney)
				if a1 or a2 then C_Timer.After(3, function() pcall(OfferSetup) end) end
			end
		end)
		if not ok and not C.eventFailed then
			C.eventFailed = true
			ns.Log("combat text %s failed: %s", event, tostring(err))
		end
	end)

	-- Each second: filtered events back on (Blizzard turns them off with the tab hidden), and
	-- whether the combat log still uses our filter (its quick buttons can switch it).
	C_Timer.NewTicker(1, function()
		local was = C.setUp
		CheckSetup()
		if was ~= C.setUp then
			ns.Log("combat text: your hits %s (combat log filter %s)", C.setUp and "on" or "off", C.PickedFilterName())
			-- A click on another of the combat log tab's filter buttons pauses your hits: say so
			-- at once, since clicking Sanctuary there brings them straight back (no reload).
			-- Told once; again only after Sanctuary was picked once more.
			if was and Opt().enabled and Opt().outgoing and not Opt().pauseTold then
				Opt().pauseTold = true
				C.paused = true
				ns.Print(("combat text: your hits are paused, the combat log tab switched to \"%s\". Click its Sanctuary button to bring them back."):format(C.PickedFilterName()))
			elseif C.setUp and C.paused then
				C.paused = nil
				if Opt().enabled and Opt().outgoing then ns.Print("combat text: your hits are back.") end
			end
		end
		KeepFiltered()
	end)
	CheckSetup()
	C.Layout()
end

-- Slash command helpers.
function C.Setup()
	if not Opt().outgoing then
		Opt().outgoing = true
		ns.Refresh()
	end
	C.AskSetup("install")
end

function C.Undo()
	C.AskSetup("uninstall")
end

-- Options: turning "Your hits" on or off sets it up or takes it down (both reload).
function C.SetOutgoing(on)
	Opt().outgoing = on and true or false
	ns.Refresh()
	if on then
		if not C.Ready() then C.AskSetup("install") end
	else
		C.AskSetup("uninstall")
	end
end
