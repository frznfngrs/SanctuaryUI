-- Combat log probe (/sanctuary combatlog probe). Writes down whether this client lets an addon tell
-- its own hits apart through Blizzard's combat log chat tab, so scrolling combat text is built on facts.
--
-- On Forever an addon can't read the combat log (COMBAT_LOG_EVENT_UNFILTERED is forbidden), but the
-- client still formats lines for the combat log chat tab and fires COMBAT_LOG_MESSAGE (text, r, g, b,
-- order) for them. The text is "protected by a |K string wrapper" (Blizzard's API docs). The colour
-- comes from the active filter's settings, and with lineColorPriority 3 it's the colour of the line's
-- event type. So a filter of our own that only passes your own events, with one colour per event
-- type, would turn each line into a plain signal: "you did a SPELL_DAMAGE just now". Paired with the
-- UNIT_COMBAT the mob took in the same instant (secret amount, plain CRITICAL flag), that's your hit.
--
-- An addon can't apply a filter itself: C_CombatLog.ApplyFilterSettings from addon code makes
-- Blizzard's secure processor call ClearEventFilters/AddEventFilter tainted, and both are blocked
-- (ADDON_ACTION_FORBIDDEN, found 2026-12-01). Blizzard applies its saved filter itself when
-- Blizzard_CombatLog loads, from its saved variables, untainted. So the probe adds its filter to
-- Blizzard_CombatLog_Filters, makes it the current one and reloads straight away; stopping puts the
-- old current filter back the same way. Both writes happen in the popup's accept, right before the
-- reload, so no Blizzard code reads the tainted values in between.
--
-- The probe checks every link of that chain:
--   * whether filtered events can be switched on while the combat log tab is hidden
--   * whether the text and the colours of COMBAT_LOG_MESSAGE are secret, in and out of combat
--   * how close each of your lines comes to a UNIT_COMBAT on a mob or a friend, and how often more
--     than one mob event is close enough to be confused with it
--   * which units UNIT_COMBAT reports (nameplates?) and what COMBAT_TEXT_UPDATE carries
-- Records until the command is typed again or the UI reloads; /reload saves the log. Names and the
-- line text are never written.
SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI

ns.CombatLogProbe = {}

-- Your own events the filter passes, each with its own colour. Colours sit on a 0.25 grid with a
-- fixed blue so they can't be mistaken for Blizzard's default line colours.
local EVENTS = {
	"SWING_DAMAGE", "RANGE_DAMAGE", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "DAMAGE_SHIELD",
	"SPELL_HEAL", "SPELL_PERIODIC_HEAL",
	"SWING_MISSED", "RANGE_MISSED", "SPELL_MISSED", "SPELL_PERIODIC_MISSED",
	"SPELL_INTERRUPT", "SPELL_DISPEL", "SPELL_ENERGIZE", "PARTY_KILL",
}
local BLUE = 0.37
local COLOR = {}
for i, event in ipairs(EVENTS) do
	COLOR[event] = { r = ((i - 1) % 4) * 0.25 + 0.1, g = math.floor((i - 1) / 4) * 0.25 + 0.1, b = BLUE, a = 1 }
end

-- What each event pairs with on the unit side (UNIT_COMBAT's event word), and on whom.
local DAMAGE = { SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true, SPELL_PERIODIC_DAMAGE = true, DAMAGE_SHIELD = true }
local HEAL = { SPELL_HEAL = true, SPELL_PERIODIC_HEAL = true }
local MISSED = { SWING_MISSED = true, RANGE_MISSED = true, SPELL_MISSED = true, SPELL_PERIODIC_MISSED = true }
local AVOID_WORDS = { DODGE = true, PARRY = true, MISS = true, BLOCK = true, IMMUNE = true, EVADE = true,
	RESIST = true, ABSORB = true, DEFLECT = true, REFLECT = true }

local WINDOW = 0.3 -- seconds either side of a line that a unit event is looked for
local CLOSE = 0.05 -- a unit event this close counts as a pair
local MAX_LINE_LOGS = 40 -- your lines written one by one; the rest only count
local MAX_UNIT_LOGS = 6 -- UNIT_COMBAT lines per unit kind + word + combat state
local MAX_TEXT_KINDS = 2 -- COMBAT_TEXT_UPDATE lines per kind

local frame = CreateFrame("Frame")
local armed = false
local seen, counts
local unitHits = {} -- recent UNIT_COMBAT: { at, seq, kind = "hostile|friendly|you", word, flag, unit }
local seq = 0
local lastSwing, lastCast = -math.huge, -math.huge
local lastFiltered
local nextCheck = 0
local Summary

local function Out(fmt, ...)
	local was = ns.forceLog
	ns.forceLog = true
	ns.Log("combatlog: " .. fmt, ...)
	ns.forceLog = was
end

local function Plain(value)
	return value ~= nil and not ns.Secret(value)
end

local function V(value)
	if value == nil then return "nil" end
	if ns.Secret(value) then return "SECRET" end
	if type(value) == "number" and value ~= math.floor(value) then return ("%.3f"):format(value) end
	return tostring(value)
end

local function Combat()
	return InCombatLockdown() and "combat" or "calm"
end

local function Bump(key)
	counts[key] = (counts[key] or 0) + 1
	return counts[key]
end

local function Ask(fn, ...)
	if not fn then return "missing" end
	local ok, a, b, c, d, e = pcall(fn, ...)
	if not ok then return "error: " .. tostring(a):match("[^\n]*") end
	return a, b, c, d, e
end

local function Restrictions()
	local parts = {}
	if C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState and Enum.AddOnRestrictionType then
		for name, value in pairs(Enum.AddOnRestrictionType) do
			local ok, state = pcall(C_RestrictedActions.GetAddOnRestrictionState, value)
			if ok and Plain(state) and state ~= 0 then parts[#parts + 1] = name .. "=" .. tostring(state) end
		end
		table.sort(parts)
	end
	return #parts > 0 and table.concat(parts, " ") or "none"
end

local function Since(t, now)
	if t == -math.huge then return "never" end
	return ("%.2fs"):format(now - t)
end

local function FilteredOn()
	if not (C_CombatLog and C_CombatLog.AreFilteredEventsEnabled) then return "missing" end
	return V(Ask(C_CombatLog.AreFilteredEventsEnabled))
end

-- The event type a line's colour stands for, or nil.
local function Decode(r, g, b)
	if not (Plain(r) and Plain(g) and Plain(b)) then return nil, "secret" end
	if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil, "not numbers" end
	if math.abs(b - BLUE) > 0.01 then return nil, ("foreign colour %.2f %.2f %.2f"):format(r, g, b) end
	for event, c in pairs(COLOR) do
		if math.abs(r - c.r) < 0.01 and math.abs(g - c.g) < 0.01 then return event end
	end
	return nil, ("unknown colour %.2f %.2f %.2f"):format(r, g, b)
end

-- ---------------------------------------------------------------------------- the filter
local NAME = "SanctuaryUI probe"

local function CopyOf(t)
	return type(t) == "table" and CopyTable(t) or {}
end

local function BuildFilter()
	local filter = CopyOf(DEFAULT_COMBATLOG_FILTER_TEMPLATE)
	filter.settings = CopyOf(filter.settings or COMBATLOG_DEFAULT_SETTINGS)
	filter.colors = CopyOf(filter.colors or COMBATLOG_DEFAULT_COLORS)
	filter.name, filter.quickButtonName = NAME, "Probe"
	filter.tooltip = "SanctuaryUI's combat log probe: only your own actions, one colour per kind."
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

-- Our entry in Blizzard's saved filter list, and whether it's the current one.
local function FindOurs()
	local saved = Blizzard_CombatLog_Filters
	if type(saved) ~= "table" or type(saved.filters) ~= "table" then return nil end
	for i, filter in ipairs(saved.filters) do
		if type(filter) == "table" and filter.name == NAME then return i, saved.currentFilter == i end
	end
end

local function DescribeBlizzardFilter()
	local saved = Blizzard_CombatLog_Filters
	local current = Blizzard_CombatLog_CurrentSettings
	local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_CombatLog")
	if not current then
		Out("Blizzard's combat log: loaded %s, no current filter", V(loaded))
		return
	end
	local n = 0
	for _, on in pairs(current.filters and current.filters[1] and current.filters[1].eventList or {}) do
		if on == true then n = n + 1 end
	end
	Out("Blizzard's combat log: loaded %s, filter %s of %s named %s, %d events on, line colouring %s (priority %s), combat log tab shown %s",
		V(loaded), V(saved and saved.currentFilter), V(saved and saved.filters and #saved.filters), V(current.name),
		n, V(current.settings and current.settings.lineColoring), V(current.settings and current.settings.lineColorPriority),
		V(COMBATLOG and COMBATLOG.IsShown and COMBATLOG:IsShown()))
end

-- What the popup does on accept, right before the reload: "install" or "restore".
local pendingChange

local function Install()
	local saved = Blizzard_CombatLog_Filters
	local index = FindOurs()
	local previous = saved.currentFilter
	if index then
		previous = saved.filters[index].sanctuaryPrevious or previous
	else
		index = #saved.filters + 1
	end
	local filter = BuildFilter()
	filter.sanctuaryPrevious = previous -- the filter to go back to when the probe is done
	saved.filters[index] = filter
	saved.currentFilter = index
	Out("installed the probe filter as %d (was %s), reloading", index, tostring(previous))
end

local function Restore()
	local saved = Blizzard_CombatLog_Filters
	local index = FindOurs()
	if not index then return end
	local previous = saved.filters[index].sanctuaryPrevious or 1
	table.remove(saved.filters, index)
	if previous > index then previous = previous - 1 end
	if previous < 1 or previous > #saved.filters then previous = 1 end
	saved.currentFilter = previous
	Out("removed the probe filter, back to filter %d, reloading", previous)
end

-- (Only a new key in StaticPopupDialogs: reassigning the global itself would taint it.)
StaticPopupDialogs.SANCTUARYUI_COMBATLOG_RELOAD = {
	text = "%s",
	button1 = "Reload",
	button2 = "Not now",
	OnAccept = function()
		local change = pendingChange
		pendingChange = nil
		if not change or InCombatLockdown() or type(Blizzard_CombatLog_Filters) ~= "table" then return end
		local ok, err = pcall(change == "install" and Install or Restore)
		if not ok then
			ns.Print("combat log probe: " .. tostring(err))
			return
		end
		ReloadUI()
	end,
	OnCancel = function() pendingChange = nil end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

local function AskReload(change, text)
	pendingChange = change
	StaticPopup_Show("SANCTUARYUI_COMBATLOG_RELOAD", text)
end

-- SetFilteredEventsEnabled has no restriction: Blizzard turns it off while the tab is hidden.
local function EnsureFiltered(why)
	if not (C_CombatLog and C_CombatLog.SetFilteredEventsEnabled) then return end
	local on = Ask(C_CombatLog.AreFilteredEventsEnabled)
	if Plain(on) and on == true then return end
	local ok, err = pcall(C_CombatLog.SetFilteredEventsEnabled, true)
	Out("switched filtered events on (%s), %s: %s, now %s", why, Combat(),
		ok and "ok" or ("error: " .. tostring(err):match("[^\n]*")), FilteredOn())
end

-- ---------------------------------------------------------------------------- unit side
local function UnitKind(unit)
	if unit == "player" then return "you" end
	local attackable = Ask(UnitCanAttack, "player", unit)
	if not Plain(attackable) then return "unknown" end
	if attackable == true then return "hostile" end
	return "friendly"
end

local function UnitClass_(unit) -- which kind of token it is, for the tallies
	if unit:match("^nameplate%d+$") then return "nameplate" end
	if unit:match("^party%d$") then return "party" end
	if unit:match("^raid%d+$") then return "raid" end
	if unit:match("^partypet%d$") or unit:match("^raidpet%d+$") then return "grouppet" end
	return unit
end

local function OnUnitCombat(unit, word, flag, amount)
	local now = GetTime()
	seen.unitCombat = seen.unitCombat + 1
	if not Plain(unit) then seen.secretUnit = seen.secretUnit + 1 return end
	if not Plain(word) then seen.secretWord = seen.secretWord + 1 end
	local token = UnitClass_(unit)
	Bump("unit|" .. token)
	-- The target and its nameplate report the same hit twice: keep the target's.
	if token == "nameplate" then
		local same = Ask(UnitIsUnit, unit, "target")
		if not Plain(same) then
			seen.secretSame = seen.secretSame + 1
		elseif same == true then
			return
		end
	end
	seq = seq + 1
	local hit = { at = now, seq = seq, kind = UnitKind(unit), word = Plain(word) and word or "SECRET",
		flag = Plain(flag) and flag or (flag == nil and "" or "SECRET"), unit = token,
		amount = Plain(amount) and "plain" or V(amount) }
	unitHits[#unitHits + 1] = hit
	while #unitHits > 0 and now - unitHits[1].at > WINDOW * 4 do table.remove(unitHits, 1) end
	local key = token .. "|" .. hit.word .. "|" .. Combat()
	if Bump(key) <= MAX_UNIT_LOGS then
		Out("UNIT_COMBAT %s (%s) %s, %s: flag %s, amount %s, time since your swing %s, since your last cast %s",
			token, hit.kind, hit.word, Combat(), V(flag), hit.amount, Since(lastSwing, now), Since(lastCast, now))
	end
end

-- Which unit events could be this line's: right word, right side, within the window.
local function Candidates(line)
	local list = {}
	for _, hit in ipairs(unitHits) do
		local gap = hit.at - line.at
		if math.abs(gap) <= WINDOW then
			local fits
			if DAMAGE[line.event] then
				fits = hit.kind == "hostile" and (hit.word == "WOUND")
			elseif HEAL[line.event] then
				fits = (hit.kind == "friendly" or hit.kind == "you") and hit.word == "HEAL"
			elseif MISSED[line.event] then
				fits = hit.kind == "hostile" and AVOID_WORDS[hit.word]
			end
			if fits then list[#list + 1] = { hit = hit, gap = gap } end
		end
	end
	table.sort(list, function(a, b) return math.abs(a.gap) < math.abs(b.gap) end)
	return list
end

local function Bucket(gap)
	gap = math.abs(gap)
	if gap == 0 then return "same instant" end
	if gap <= 0.02 then return "<=0.02s" end
	if gap <= CLOSE then return "<=0.05s" end
	if gap <= 0.1 then return "<=0.1s" end
	return "<=0.3s"
end

-- A line is judged once the window after it has passed.
local function Judge(line)
	local list = Candidates(line)
	local tally = seen.byEvent[line.event]
	local result
	if not DAMAGE[line.event] and not HEAL[line.event] and not MISSED[line.event] then
		result = "no pairing for this kind"
	elseif #list == 0 then
		tally.none = tally.none + 1
		result = "nothing on a unit within 0.3s"
	else
		local best = list[1]
		local close = 0
		for _, c in ipairs(list) do if math.abs(c.gap) <= CLOSE then close = close + 1 end end
		local bucket = Bucket(best.gap)
		Bump("gap|" .. bucket)
		if close == 1 then
			tally.paired = tally.paired + 1
			if best.hit.flag == "CRITICAL" then tally.crits = tally.crits + 1 end
		elseif close > 1 then
			tally.ambiguous = tally.ambiguous + 1
		else
			tally.far = tally.far + 1
		end
		local order = best.hit.seq <= line.seqBefore and "unit event first" or "line first"
		Bump("order|" .. order)
		result = ("closest %s %s on %s %+.3fs (%s, %s), flag %s, amount %s, %d close, %d in the window"):format(
			best.hit.kind, best.hit.word, best.hit.unit, best.gap, bucket, order, best.hit.flag, best.hit.amount, close, #list)
	end
	if seen.lineLogs < MAX_LINE_LOGS then
		seen.lineLogs = seen.lineLogs + 1
		Out("your %s, %s: %s; text %s; time since your swing %s, since your last cast %s", line.event, line.combat, result,
			line.textNote, Since(lastSwing, line.at), Since(lastCast, line.at))
	end
end

-- ---------------------------------------------------------------------------- the lines
local function TextNote(text)
	if text == nil then return "nil" end
	if ns.Secret(text) then return "secret" end
	if type(text) ~= "string" then return type(text) end
	local okFind, found = pcall(string.find, text, "%d")
	return ("plain string, %d bytes, starts %s, digit search %s"):format(#text,
		text:sub(1, 2) == "|K" and "|K" or "other", okFind and (found and "finds one" or "finds none") or "throws")
end

local function OnMessage(text, r, g, b, order)
	local now = GetTime()
	seen.messages = seen.messages + 1
	local newest = Enum and Enum.CombatLogMessageOrder and order == Enum.CombatLogMessageOrder.Newest
	if not Plain(order) then seen.secretOrder = seen.secretOrder + 1 end
	if Plain(order) and not newest then seen.backfill = seen.backfill + 1 return end
	if ns.Secret(text) then seen.secretText = seen.secretText + 1 end
	if not (Plain(r) and Plain(g) and Plain(b)) then seen.secretColor = seen.secretColor + 1 end
	local event, why = Decode(r, g, b)
	if not event then
		seen.undecoded = seen.undecoded + 1
		if Bump("undecoded|" .. tostring(why)) <= 3 then
			Out("a line we can't read, %s: colour %s; text %s", Combat(), tostring(why), TextNote(text))
		end
		return
	end
	local tally = seen.byEvent[event]
	tally.lines = tally.lines + 1
	if InCombatLockdown() then tally.inCombat = tally.inCombat + 1 end
	local line = { at = now, event = event, seqBefore = seq, combat = Combat(), textNote = TextNote(text) }
	C_Timer.After(WINDOW + 0.02, function()
		if armed then
			local ok, err = pcall(Judge, line)
			if not ok then Out("error judging a line: %s", tostring(err):match("[^\n]*")) end
		end
	end)
end

local function OnCombatText(kind)
	seen.combatTexts = seen.combatTexts + 1
	local word = Plain(kind) and kind or "SECRET"
	if Bump("text|" .. word) > MAX_TEXT_KINDS then return end
	local getInfo = C_CombatText and C_CombatText.GetCurrentEventInfo or GetCurrentCombatTextEventInfo
	local a1, a2, a3 = Ask(getInfo)
	Out("COMBAT_TEXT_UPDATE %s, %s: info %s, %s, %s", word, Combat(), V(a1), V(a2), V(a3))
end

-- ---------------------------------------------------------------------------- events
local WATCH = {
	"COMBAT_LOG_MESSAGE", "COMBAT_LOG_ENTRIES_CLEARED", "UNIT_COMBAT", "COMBAT_TEXT_UPDATE", "PLAYER_SWING",
	"PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
}

frame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5)
	local ok, err = pcall(function()
		if event == "COMBAT_LOG_MESSAGE" then
			OnMessage(a1, a2, a3, a4, a5)
		elseif event == "UNIT_COMBAT" then
			OnUnitCombat(a1, a2, a3, a4)
		elseif event == "PLAYER_SWING" then
			lastSwing = GetTime()
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			if a1 == "player" then lastCast = GetTime() end
		elseif event == "COMBAT_TEXT_UPDATE" then
			OnCombatText(a1)
		elseif event == "COMBAT_LOG_ENTRIES_CLEARED" then
			Out("the combat log was cleared, %s", Combat())
		elseif event == "PLAYER_REGEN_DISABLED" then
			Out("-- combat starts: filtered events %s, restrictions %s", FilteredOn(), Restrictions())
			EnsureFiltered("at the pull")
		elseif event == "PLAYER_REGEN_ENABLED" then
			Out("-- combat ends: filtered events %s", FilteredOn())
		elseif event == "PLAYER_LOGOUT" then
			Out("logout: %s", Summary())
		end
	end)
	if not ok then Out("error on %s: %s", event, tostring(err):match("[^\n]*")) end
end)

frame:SetScript("OnUpdate", function()
	if not armed then return end
	local now = GetTime()
	if now < nextCheck then return end
	nextCheck = now + 1
	local on = FilteredOn()
	if on ~= lastFiltered then
		Out("filtered events now %s (were %s), %s, combat log tab shown %s", on, tostring(lastFiltered), Combat(),
			V(COMBATLOG and COMBATLOG:IsShown()))
		lastFiltered = on
	end
end)

Summary = function()
	local parts = {}
	for _, event in ipairs(EVENTS) do
		local t = seen.byEvent[event]
		if t.lines > 0 then
			parts[#parts + 1] = ("%s %d (%d in combat; paired %d, crits %d, ambiguous %d, near but not close %d, nothing %d)"):format(
				event, t.lines, t.inCombat, t.paired, t.crits, t.ambiguous, t.far, t.none)
		end
	end
	local gaps = {}
	for _, b in ipairs({ "same instant", "<=0.02s", "<=0.05s", "<=0.1s", "<=0.3s" }) do
		if counts["gap|" .. b] then gaps[#gaps + 1] = b .. " " .. counts["gap|" .. b] end
	end
	local units = {}
	for key, n in pairs(counts) do
		local token = key:match("^unit|(.+)$")
		if token then units[#units + 1] = token .. " " .. n end
	end
	table.sort(units)
	return ("%d lines (%d secret text, %d secret colour, %d backfill, %d unreadable); your lines: %s; closest gaps: %s; "
		.. "order: unit first %d, line first %d; UNIT_COMBAT %d (%d secret unit, %d secret word, %d nameplate-is-target secret) by unit: %s; "
		.. "%d combat texts"):format(
		seen.messages, seen.secretText, seen.secretColor, seen.backfill, seen.undecoded,
		#parts > 0 and table.concat(parts, "; ") or "none", #gaps > 0 and table.concat(gaps, ", ") or "none",
		counts["order|unit event first"] or 0, counts["order|line first"] or 0,
		seen.unitCombat, seen.secretUnit, seen.secretWord, seen.secretSame,
		#units > 0 and table.concat(units, ", ") or "none", seen.combatTexts)
end

function ns.CombatLogProbe.Run()
	if armed then
		armed = false
		frame:UnregisterAllEvents()
		Out("stopped: %s", Summary())
		ns.Print("combat log probe off: " .. Summary() .. ".")
		if InCombatLockdown() then
			ns.Print("/sanctuary combatlog restore after the fight puts your combat log filter back.")
		else
			AskReload("restore", "The combat log probe is done.\n\nReload to put your own combat log filter back and save the probe's log?")
		end
		return
	end
	if InCombatLockdown() then
		ns.Print("start the combat log probe out of combat.")
		return
	end
	if type(Blizzard_CombatLog_Filters) ~= "table" or type(Blizzard_CombatLog_Filters.filters) ~= "table"
		or not COMBATLOG_FILTER_MINE then
		ns.Print("combat log probe: Blizzard's combat log isn't loaded, so there's no filter to change.")
		return
	end
	if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("ForeverCombatText") then
		ns.Print("combat log probe: ForeverCombatText is loaded. It sets its own combat log filter at every load, "
			.. "so turn it off in the AddOns list and reload first.")
		return
	end
	local _, current = FindOurs()
	if not current then
		AskReload("install", "The combat log probe needs its own combat log filter: only your own actions, "
			.. "one colour per kind. Blizzard only takes a filter from an addon at load.\n\nReload now? "
			.. "Then type /sanctuary combatlog probe again.")
		return
	end

	armed = true
	counts = {}
	seen = { messages = 0, secretText = 0, secretColor = 0, secretOrder = 0, backfill = 0, undecoded = 0,
		unitCombat = 0, secretUnit = 0, secretWord = 0, secretSame = 0, combatTexts = 0, lineLogs = 0,
		byEvent = {} }
	for _, event in ipairs(EVENTS) do
		seen.byEvent[event] = { lines = 0, inCombat = 0, paired = 0, crits = 0, ambiguous = 0, far = 0, none = 0 }
	end
	wipe(unitHits)
	seq = 0
	lastSwing, lastCast = -math.huge, -math.huge

	local _, class = UnitClass("player")
	local _, instanceType = IsInInstance()
	Out("started: class %s, level %s, in group %s, instance %s, %s, restrictions %s",
		V(class), V(UnitLevel("player")), V(IsInGroup()), V(instanceType), Combat(), Restrictions())
	Out("C_CombatLog: restricted %s, filtered events %s, message limit %s, retention %s",
		V(Ask(C_CombatLog and C_CombatLog.IsCombatLogRestricted)), FilteredOn(),
		V(Ask(C_CombatLog and C_CombatLog.GetMessageLimit)), V(Ask(C_CombatLog and C_CombatLog.GetEntryRetentionTime)))
	local get = C_CVar and C_CVar.GetCVar or GetCVar
	Out("combat text CVars: enableFloatingCombatText %s, floatingCombatTextCombatDamage %s, floatingCombatTextCombatHealing %s",
		V(Ask(get, "enableFloatingCombatText")), V(Ask(get, "floatingCombatTextCombatDamage")),
		V(Ask(get, "floatingCombatTextCombatHealing")))
	DescribeBlizzardFilter()
	lastFiltered = FilteredOn()

	for _, event in ipairs(WATCH) do
		local ok, result = pcall(frame.RegisterEvent, frame, event)
		if not ok or result == false then Out("could not register %s: %s", event, tostring(result):match("[^\n]*")) end
	end
	pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")
	EnsureFiltered("at start")
	ns.Print("combat log probe on. Fight a few packs: a solo fight first, then some in a group or dungeon if you can. "
		.. "Your combat log tab shows only your own actions in odd colours meanwhile. "
		.. "/sanctuary combatlog probe again to stop.")
end

-- Put the old combat log filter back without running the probe (after a fight, or if it was left on).
function ns.CombatLogProbe.Restore()
	if not FindOurs() then
		ns.Print("the combat log probe's filter isn't installed.")
		return
	end
	if InCombatLockdown() then
		ns.Print("put the combat log filter back after the fight.")
		return
	end
	AskReload("restore", "Reload to put your own combat log filter back?")
end
