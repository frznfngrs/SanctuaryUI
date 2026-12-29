-- Healer mark probe (/sanctuary plates heals). Learns whether an enemy healer could be marked
-- on their nameplate. The client hides which spell an enemy casts, but C_Spell.IsSpellHelpful is
-- documented to take a hidden spell ID, and a texture's alpha can be set from the hidden answer:
-- a mark that lights on heals without this code ever knowing. While the probe runs, every
-- hostile plate shows:
--   HEAL (green)  the cast now running is a helpful spell
--   HARM (red)    it is a harmful one: the control, one of the two should light on most casts
--   a holy icon   stays 60 seconds after a helpful spell with a cast time, also when the
--                 plate goes away and comes back (players only, by name)
-- The log says what was readable. Player names are never written.
-- Runs until the command is typed again or the UI reloads; /reload saves the log.
SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI

ns.HealProbe = {}
local H = ns.HealProbe

local REMEMBER = 60 -- seconds a mark stays, H.H.T.D.'s window
local SLOTS = 8     -- casts remembered per enemy: a newer attack must not put out an older heal
local LINES = 2     -- log lines written for each different outcome
local ICON = "Interface\\Icons\\Spell_Holy_FlashHeal"

local frame = CreateFrame("Frame")
local armed = false
local overlays = {} -- plate -> overlay
local byUnit = {}   -- nameplate unit -> overlay
local memory = {}   -- player name -> { { value = helpful (may be secret), expires = time }, ... }
local written = {}  -- outcome -> times seen
local seen = {}
local lastScore = 0

local function Out(fmt, ...)
	local was = ns.forceLog
	ns.forceLog = true
	ns.Log("heals: " .. fmt, ...)
	ns.forceLog = was
end

-- What a value is, never the value of a name or GUID.
local function R(value)
	if value == nil then return "nil" end
	if ns.Secret(value) then return "SECRET" end
	return "readable"
end

local function V(value)
	if value == nil or ns.Secret(value) then return R(value) end
	return tostring(value)
end

local function Plain(value)
	return value ~= nil and not ns.Secret(value)
end

local function Count(key) seen[key] = (seen[key] or 0) + 1 end

-- Each different outcome is written LINES times and counted after that.
local function Note(fmt, ...)
	local text = fmt:format(...)
	written[text] = (written[text] or 0) + 1
	if written[text] <= LINES then Out("%s", text) end
end

local function Zone()
	local _, kind = IsInInstance()
	return V(kind)
end

---------------------------------------------------------------------------
-- The marks

local function NewOverlay(plate)
	local o = CreateFrame("Frame", nil, plate)
	o:SetSize(80, 44)
	o:SetPoint("BOTTOM", plate, "TOP", 0, 16)
	o:SetFrameStrata("HIGH")
	o.heal = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.heal:SetPoint("BOTTOMRIGHT", o, "BOTTOM", -4, 0)
	o.heal:SetText("HEAL")
	o.heal:SetTextColor(0.3, 1, 0.3)
	o.harm = o:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	o.harm:SetPoint("BOTTOMLEFT", o, "BOTTOM", 4, 0)
	o.harm:SetText("HARM")
	o.harm:SetTextColor(1, 0.3, 0.25)
	-- One icon per remembered cast, all in the same place: any lit one shows.
	o.marks = {}
	for i = 1, SLOTS do
		local mark = o:CreateTexture(nil, "ARTWORK")
		mark:SetSize(26, 26)
		mark:SetPoint("TOP", o, "TOP", 0, 0)
		mark:SetTexture(ICON)
		mark:Hide()
		o.marks[i] = mark
	end
	o.heal:Hide()
	o.harm:Hide()
	return o
end

-- Lights a region from a boolean that may be secret. Returns whether the client took it.
local function Light(region, value)
	if value == nil then
		region:Hide()
		return false, "no value"
	end
	local ok, err = pcall(region.SetAlphaFromBoolean, region, value, 1, 0)
	if ok then region:Show() else region:Hide() end
	return ok, err
end

local function ShowMemory(o)
	local now = GetTime()
	for i = 1, SLOTS do
		local entry = o.memory and o.memory[i]
		if entry and entry.expires > now then
			Light(o.marks[i], entry.value)
		else
			o.marks[i]:Hide()
		end
	end
end

local function Remember(o, value)
	local list, now = o.memory, GetTime()
	for i = #list, 1, -1 do
		if list[i].expires <= now then table.remove(list, i) end
	end
	table.insert(list, 1, { value = value, expires = now + REMEMBER })
	list[SLOTS + 1] = nil
	ShowMemory(o)
end

local function EndCast(o)
	o.live = nil
	o.heal:Hide()
	o.harm:Hide()
end

---------------------------------------------------------------------------
-- Plates

local function Hostile(unit)
	local ok, can = pcall(UnitCanAttack, "player", unit)
	if not ok then return false end
	if ns.Secret(can) then
		Note("UnitCanAttack is SECRET on a plate (%s)", Zone())
		return true -- better a stray mark than a missed test
	end
	return can and true or false
end

local function Added(unit)
	if byUnit[unit] or not Hostile(unit) then return end
	local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
	if not ok or not plate then
		Note("no plate to draw on for a hostile unit (%s)", Zone())
		return
	end
	local o = overlays[plate]
	if not o then
		o = NewOverlay(plate)
		overlays[plate] = o
	end
	byUnit[unit] = o
	local isPlayer = UnitIsPlayer(unit)
	o.isPlayer = Plain(isPlayer) and isPlayer or false
	o.who = ns.Secret(isPlayer) and "hidden kind" or o.isPlayer and "player" or "NPC"
	local name, realm = UnitName(unit)
	local _, class = UnitClass(unit)
	o.name, o.class = nil, class
	if o.isPlayer and Plain(name) then
		o.name = name
		if Plain(realm) and realm ~= "" then o.name = name .. "-" .. realm end
	end
	-- Mobs share names, so theirs last only as long as the plate.
	if o.name then
		memory[o.name] = memory[o.name] or {}
		o.memory = memory[o.name]
		if #o.memory > 0 then Count("came back") end
	else
		o.memory = {}
	end
	Note("%s plate (%s): name %s, realm %s, class %s, GUID %s", o.who, Zone(), R(name), R(realm), R(class), R(UnitGUID(unit)))
	EndCast(o)
	ShowMemory(o)
	o:Show()
end

local function Removed(unit)
	local o = byUnit[unit]
	if not o then return end
	byUnit[unit] = nil
	EndCast(o)
	o.memory = nil
	o:Hide()
end

---------------------------------------------------------------------------
-- Casts

-- A spell check's answer, and how it went for the log.
local function Check(fn, spellID)
	if not fn then return nil, "missing" end
	local ok, value = pcall(fn, spellID)
	if not ok then return nil, "error " .. (tostring(value):match("[^\n]*")) end
	return value, V(value)
end

local function OnCast(o, how, spellID)
	Count(o.who .. " " .. how)
	local spell = C_Spell or {}
	local helpful, helpfulText = Check(spell.IsSpellHelpful, spellID)
	local harmful, harmfulText = Check(spell.IsSpellHarmful, spellID)
	local token = {}
	o.live = token
	local healOK, healErr = Light(o.heal, helpful)
	Light(o.harm, harmful)
	if how == "instant" then
		C_Timer.After(1.5, function()
			if o.live == token then EndCast(o) end
		end)
	end
	-- Buffs are helpful too, and nearly all instant: only spells with a cast time are kept.
	if how ~= "instant" and helpful ~= nil and healOK then
		Remember(o, helpful)
		Count("remembered")
	end
	local alpha = healOK and R(o.heal:GetAlpha()) or "-"
	Note("%s %s (%s, %s): spell ID %s, helpful %s, harmful %s, light %s, its alpha now %s", o.who, how, Zone(),
		InCombatLockdown() and "combat" or "calm", R(spellID), helpfulText, harmfulText,
		healOK and "taken" or "refused: " .. (tostring(healErr):match("[^\n]*")), alpha)
end

---------------------------------------------------------------------------
-- The scoreboard: classes should be readable during a match, healing should not.

local function ReadScore()
	local _, kind = IsInInstance()
	if ns.Secret(kind) or kind ~= "pvp" or not (C_PvP and C_PvP.GetScoreInfo) then return end
	local n = GetNumBattlefieldScores and GetNumBattlefieldScores()
	if not Plain(n) or n == 0 then
		Note("scoreboard: row count %s", V(n))
		return
	end
	local classes = {}
	for i = 1, n do
		local ok, info = pcall(C_PvP.GetScoreInfo, i)
		if not ok then
			Note("scoreboard error: %s", (tostring(info):match("[^\n]*")))
			return
		end
		if ns.Secret(info) then
			Note("scoreboard: whole row SECRET")
			return
		end
		if info then
			Note("scoreboard row: name %s, class %s, healing %s, spec %s, role %s", R(info.name), R(info.classToken),
				R(info.healingDone), R(info.talentSpec), R(info.roleAssigned))
			if Plain(info.name) and Plain(info.classToken) then classes[info.name] = info.classToken end
		end
	end
	for _, o in pairs(byUnit) do
		if o.name then Note("enemy plate's name on the scoreboard with a class: %s", classes[o.name] and "yes" or "no") end
	end
end

local function AskScore()
	if GetTime() - lastScore < 15 then return end
	lastScore = GetTime()
	if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
end

---------------------------------------------------------------------------

local function Summary()
	local keys, parts = {}, {}
	for key in pairs(seen) do keys[#keys + 1] = key end
	table.sort(keys)
	for _, key in ipairs(keys) do parts[#parts + 1] = key .. " " .. seen[key] end
	return #parts > 0 and table.concat(parts, ", ") or "no enemy casts seen"
end

local HOW = { UNIT_SPELLCAST_START = "cast", UNIT_SPELLCAST_CHANNEL_START = "channel", UNIT_SPELLCAST_SUCCEEDED = "instant" }
local ENDS = { UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_CHANNEL_STOP = true }

local function Handle(event, unit, _, spellID)
	if event == "NAME_PLATE_UNIT_ADDED" then
		Added(unit)
		AskScore()
	elseif event == "NAME_PLATE_UNIT_REMOVED" then
		Removed(unit)
	elseif event == "UPDATE_BATTLEFIELD_SCORE" then
		ReadScore()
	elseif event == "PLAYER_LOGOUT" then
		Out("logout: %s", Summary())
	elseif not Plain(unit) then
		Count("hidden unit")
	elseif byUnit[unit] then
		local o = byUnit[unit]
		if ENDS[event] then
			o.ended = GetTime()
			EndCast(o)
			ShowMemory(o)
		elseif HOW[event] then
			-- A cast's own success comes while it runs or just as it stops: not an instant.
			if event == "UNIT_SPELLCAST_SUCCEEDED" then
				if o.casting or (o.ended and GetTime() - o.ended < 0.3) then
					o.casting = nil
					return
				end
			end
			o.casting = event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" or nil
			OnCast(o, HOW[event], spellID)
		end
		if ENDS[event] then o.casting = nil end
	end
end

frame:SetScript("OnEvent", function(_, event, ...)
	local ok, err = pcall(Handle, event, ...)
	if not ok then Note("error in %s: %s", event, (tostring(err):match("[^\n]*"))) end
end)

-- Marks run out on their own clock, which is ours and never secret.
local wait = 0
local function Tick(_, elapsed)
	wait = wait + elapsed
	if wait < 1 then return end
	wait = 0
	for _, o in pairs(byUnit) do ShowMemory(o) end
end

function H.Run()
	if armed then
		armed = false
		frame:UnregisterAllEvents()
		frame:SetScript("OnUpdate", nil)
		local units = {}
		for unit in pairs(byUnit) do units[#units + 1] = unit end
		for _, unit in ipairs(units) do Removed(unit) end
		Out("stopped: %s", Summary())
		ns.Print("healer mark probe off: " .. Summary() .. ". /reload saves the log.")
		return
	end
	armed = true
	wipe(memory)
	wipe(written)
	wipe(seen)
	lastScore = 0
	for _, event in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP",
		"UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_SUCCEEDED",
		"UPDATE_BATTLEFIELD_SCORE", "PLAYER_LOGOUT" }) do
		local ok, result = pcall(frame.RegisterEvent, frame, event)
		if not ok or result == false then Out("could not register %s: %s", event, tostring(result)) end
	end
	frame:SetScript("OnUpdate", Tick)
	Out("started: instance %s, IsSpellHelpful %s, SetAlphaFromBoolean %s", Zone(),
		C_Spell and C_Spell.IsSpellHelpful and "present" or "MISSING", frame.SetAlphaFromBoolean and "present" or "MISSING")
	for i = 1, 40 do
		local unit = "nameplate" .. i
		if UnitExists(unit) then
			local ok, err = pcall(Added, unit)
			if not ok then Note("error adding a plate: %s", (tostring(err):match("[^\n]*"))) end
		end
	end
	ns.Print("healer mark probe on. Over enemy nameplates: green HEAL while they cast a helpful spell, red HARM for an attack, "
		.. "and a holy icon that stays a minute after a heal. Type /sanctuary plates heals again to stop, then /reload to save the log.")
end
