-- Alerts probe (/sanctuary alerts probe). Writes down what this client lets an addon read for
-- WeakAuras-style alerts, in and out of combat, so Alerts.lua is built on facts:
--   * whether reactive skills (Overpower, Revenge, Riposte...) read as usable, in every stance
--   * the melee outcome events (UNIT_COMBAT on you and your target: DODGE, PARRY, BLOCK...),
--     and how close a target's dodge comes to your own swing or skill (is it yours?)
--   * whether cooldowns, power, combo points and the target's identity read as plain values
--   * whether the client sends any proc signal of its own (overlay glows, reactive combat text)
-- Records until the command is typed again or the UI reloads; /reload saves the log and writes
-- a summary line. Player names are never written.
SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI

ns.AlertProbe = {}

local POLL = 0.1
-- Second run (2026-11-29): the first spent its lines on rage flips and overlay-hide spam
-- before the dodges came. Now only "usable" flips are written, plus a full reading right
-- after each dodge, parry or block and each reactive combat text.
local MAX_USABLE_LINES = 300 -- usability lines written in all
local MAX_PER_SKILL = 40 -- "usable" flips written per skill
local MAX_PER_KIND = 12 -- UNIT_COMBAT lines per unit + event, in and out of combat each
local MAX_COOLDOWN_LINES = 12
local MAX_TEXT_LINES = 80 -- reactive combat texts; every other kind is written once
local MAX_OVERLAY_LINES = 3 -- per overlay event (the hide fires on every bar update)
local NEAR = 0.6 -- seconds: an outcome this close to your swing or skill is written with the gap

-- Rank 1 IDs, read back as names so every rank matches. stance: the form the skill needs.
local SKILLS = {
	{ name = "Overpower", id = 7384, class = "WARRIOR", stance = 2457 },
	{ name = "Revenge", id = 6572, class = "WARRIOR", stance = 71 },
	{ name = "Execute", id = 5308, class = "WARRIOR" },
	{ name = "Victory Rush", id = 34428, class = "WARRIOR" },
	{ name = "Riposte", id = 14251, class = "ROGUE" },
	{ name = "Counterattack", id = 19306, class = "HUNTER" },
	{ name = "Mongoose Bite", id = 1495, class = "HUNTER" },
	{ name = "Hammer of Wrath", id = 24275, class = "PALADIN" },
}

local frame = CreateFrame("Frame")
local armed = false
local skills = {} -- the skills of your class you know: { name, id, last = "usable|noPower" }
local counts = {}
local seen
local lastSwing, lastCast, lastCastName = -math.huge, -math.huge, nil
local lastTargetDodge, lastPlayerAvoid = -math.huge, -math.huge
local pendingCooldown = {} -- spellID -> time to read its cooldown
local nextPoll = 0
local Summary -- below

local function Out(fmt, ...)
	local was = ns.forceLog
	ns.forceLog = true
	ns.Log("alerts: " .. fmt, ...)
	ns.forceLog = was
end

local function Plain(value)
	return value ~= nil and not ns.Secret(value)
end

local function V(value)
	if value == nil then return "nil" end
	if ns.Secret(value) then return "SECRET" end
	if type(value) == "number" and value ~= math.floor(value) then return ("%.2f"):format(value) end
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

local function SpellName(id)
	local name = Ask(C_Spell and C_Spell.GetSpellName or GetSpellInfo, id)
	return Plain(name) and type(name) == "string" and name or nil
end

-- The stance you're in, by its spell's name (or "none").
local function Stance()
	local form = Ask(GetShapeshiftForm)
	if not Plain(form) then return "SECRET" end
	if type(form) ~= "number" or form == 0 then return "none" end
	-- icon, active, castable, spellID
	local _, active, _, id = Ask(GetShapeshiftFormInfo, form)
	id = Plain(id) and type(id) == "number" and id or nil
	return (id and SpellName(id) or ("form " .. form)) .. (Plain(active) and "" or " (active SECRET)")
end

local function Since(t, now)
	if t == -math.huge then return "never" end
	return ("%.2fs"):format(now - t)
end

local function Usable(skill)
	local fn = C_Spell and C_Spell.IsSpellUsable or IsUsableSpell
	local ok, usable, noPower = pcall(fn, skill.name)
	if not ok then return "error", "error" end
	local okID, usableID = pcall(fn, skill.id)
	return V(usable), V(noPower), okID and V(usableID) or "error"
end

local function PollSkills(now, why)
	for _, skill in ipairs(skills) do
		local usable, noPower, byID = Usable(skill)
		-- Rage coming and going flips "short of power" all fight: only usable itself counts.
		if usable ~= skill.last or why then
			local first = skill.last == nil
			local flip = usable ~= skill.last
			skill.last = usable
			if flip then skill.flips = (skill.flips or 0) + 1 end
			if usable == "SECRET" then seen.usableSecret = seen.usableSecret + 1 end
			if (why or skill.flips <= MAX_PER_SKILL) and seen.usableLines < MAX_USABLE_LINES then
				seen.usableLines = seen.usableLines + 1
				Out("%s %s: usable %s (rank 1 ID: %s), short of power %s, stance %s, %s, target dodged %s ago, you avoided %s ago%s",
					skill.name, why or (first and "at start" or "changed"), usable, byID, noPower, Stance(), Combat(),
					Since(lastTargetDodge, now), Since(lastPlayerAvoid, now),
					skill.stance and (" (needs " .. (SpellName(skill.stance) or skill.stance) .. ")") or "")
			end
		end
	end
end

-- UNIT_COMBAT (unit, event, flagText, amount, schoolMask): one line per unit + outcome, a few
-- times each, with how close it came to your own swing and skill.
local function OnUnitCombat(unit, what, flag, amount, school)
	local now = GetTime()
	seen.unitCombat = seen.unitCombat + 1
	if not Plain(unit) then
		seen.secretUnit = seen.secretUnit + 1
		return
	end
	if unit ~= "player" and unit ~= "target" and unit ~= "pet" then return end
	local readable = Plain(what)
	if not readable then seen.secretEvent = seen.secretEvent + 1 end
	local word = readable and what or "SECRET"
	local isAvoid = readable and (what == "DODGE" or what == "PARRY" or what == "BLOCK")
	if unit == "target" and readable and what == "DODGE" then
		seen.targetDodges = seen.targetDodges + 1
		lastTargetDodge = now
		local gap = math.min(now - lastSwing, now - lastCast)
		if gap <= NEAR then seen.dodgesNearYou = seen.dodgesNearYou + 1 end
	elseif unit == "player" and (isAvoid or (Plain(flag) and (flag == "BLOCK" or flag == "PARRY" or flag == "DODGE"))) then
		seen.playerAvoids = seen.playerAvoids + 1
		lastPlayerAvoid = now
	end
	-- Wounds are many: a few of each kind are enough to see what's readable.
	local key = unit .. "|" .. word .. "|" .. Combat()
	local n = Bump(key)
	if n > MAX_PER_KIND then return end
	Out("UNIT_COMBAT %s %s, %s: flagText %s, amount %s, schoolMask %s, your swing %s ago, your last skill %s (%s ago), group %s, pet %s",
		unit, word, Combat(), V(flag), Plain(amount) and "readable" or V(amount), V(school),
		Since(lastSwing, now), lastCastName or "-", Since(lastCast, now), V(IsInGroup()), V(UnitExists("pet")))
	if isAvoid then
		-- Usability right after a dodge, parry or block: does the skill light from it?
		C_Timer.After(0.05, function()
			if armed then PollSkills(GetTime(), "just after " .. unit .. " " .. word) end
		end)
	end
end

local function ReadCooldown(spellID, label)
	if seen.cooldownLines >= MAX_COOLDOWN_LINES then return end
	seen.cooldownLines = seen.cooldownLines + 1
	local info = Ask(C_Spell and C_Spell.GetSpellCooldown, spellID)
	local parts
	if type(info) == "table" then
		parts = ("start %s, duration %s, enabled %s, modRate %s"):format(V(info.startTime), V(info.duration), V(info.isEnabled), V(info.modRate))
	else
		local s, d, e = Ask(GetSpellCooldown, spellID)
		parts = ("old API: start %s, duration %s, enabled %s"):format(V(s), V(d), V(e))
	end
	local durType = "missing"
	if C_Spell and C_Spell.GetSpellCooldownDuration then
		local ok, obj = pcall(C_Spell.GetSpellCooldownDuration, spellID)
		durType = ok and (obj == nil and "nil" or type(obj)) or ("error: " .. tostring(obj):match("[^\n]*"))
	end
	local charges = Ask(C_Spell and C_Spell.GetSpellCharges, spellID)
	local chargeText = type(charges) == "table" and ("charges %s/%s"):format(V(charges.currentCharges), V(charges.maxCharges)) or ("charges " .. V(charges))
	Out("cooldown of %s (%s) %s, %s: %s; duration object %s; %s; restrictions %s",
		SpellName(spellID) or tostring(spellID), V(spellID), label, Combat(), parts, durType, chargeText, Restrictions())
end

local function Snapshot(label)
	local power = Ask(UnitPower, "player")
	local powerMax = Ask(UnitPowerMax, "player")
	local combo = Ask(GetComboPoints, "player", "target")
	local comboPower = Ask(UnitPower, "player", Enum and Enum.PowerType and Enum.PowerType.ComboPoints or 4)
	local health = Ask(UnitHealth, "player")
	local targetHealth = Ask(UnitHealth, "target")
	local guid = Ask(UnitGUID, "target")
	local canAttack = Ask(UnitCanAttack, "player", "target")
	local dead = Ask(UnitIsDead, "target")
	local classification = Ask(UnitClassification, "target")
	local creature = Ask(UnitCreatureType, "target")
	local casting = Ask(UnitCastingInfo, "target")
	local inRange = "-"
	if skills[1] and C_Spell and C_Spell.IsSpellInRange then inRange = V(Ask(C_Spell.IsSpellInRange, skills[1].name, "target")) end
	Out("snapshot %s, %s: power %s / %s, combo points %s (UnitPower %s), health %s, stance %s; target exists %s, GUID %s, attackable %s, dead %s, classification %s, creature %s, health %s, casting %s, %s in range %s; curves %s; restrictions %s",
		label, Combat(), V(power), V(powerMax), V(combo), V(comboPower), Plain(health) and "readable" or V(health), Stance(),
		V(UnitExists("target")), Plain(guid) and "readable" or V(guid), V(canAttack), V(dead), V(classification), V(creature),
		Plain(targetHealth) and "readable" or V(targetHealth), Plain(casting) and "readable" or V(casting),
		skills[1] and skills[1].name or "skill", inRange, C_CurveUtil and "C_CurveUtil present" or "no C_CurveUtil", Restrictions())
end

local EVENTS = {
	"UNIT_COMBAT", "PLAYER_SWING", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
	"UPDATE_SHAPESHIFT_FORM", "PLAYER_TARGET_CHANGED", "COMBAT_TEXT_UPDATE",
	"SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE",
	"SPELL_ACTIVATION_OVERLAY_SHOW", "SPELL_ACTIVATION_OVERLAY_HIDE", "SPELL_UPDATE_USABLE",
}

frame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5)
	local now = GetTime()
	local ok, err = pcall(function()
		if event == "UNIT_COMBAT" then
			OnUnitCombat(a1, a2, a3, a4, a5)
		elseif event == "PLAYER_SWING" then
			lastSwing = now
			seen.swings = seen.swings + 1
			if seen.swings <= 3 then Out("PLAYER_SWING: duration %s, type %s", V(a1), V(a2)) end
			-- A dodge that came a moment before this swing's event.
			if now - lastTargetDodge <= NEAR and now - lastTargetDodge > 0 then
				Out("a swing event %.2fs after a target dodge", now - lastTargetDodge)
			end
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			if a1 ~= "player" then return end
			lastCast = now
			local name = Plain(a3) and SpellName(a3) or nil
			lastCastName = name or V(a3)
			for _, skill in ipairs(skills) do
				if name == skill.name then
					seen.reactiveCasts = seen.reactiveCasts + 1
					Out("you cast %s (%s): target dodged %s ago, you avoided %s ago, stance %s",
						name, V(a3), Since(lastTargetDodge, now), Since(lastPlayerAvoid, now), Stance())
				end
			end
			if Plain(a3) then pendingCooldown[a3] = now + 0.3 end
		elseif event == "UPDATE_SHAPESHIFT_FORM" then
			C_Timer.After(0.05, function()
				if armed then PollSkills(GetTime(), "on stance change to " .. Stance()) end
			end)
		elseif event == "PLAYER_REGEN_DISABLED" then
			Out("-- combat starts")
			Snapshot("at the pull")
			C_Timer.After(2, function()
				if armed and InCombatLockdown() then Snapshot("2s into the fight") end
			end)
		elseif event == "PLAYER_REGEN_ENABLED" then
			Out("-- combat ends")
			C_Timer.After(1, function()
				if armed then Snapshot("after the fight") end
			end)
		elseif event == "PLAYER_TARGET_CHANGED" then
			-- The last dodge is kept: the usability lines show whether a new target keeps it.
			Out("target changed, %s: last target dodge %s ago", Combat(), Since(lastTargetDodge, now))
		elseif event == "COMBAT_TEXT_UPDATE" then
			local kind = V(a1)
			if kind == "SPELL_ACTIVE" then
				seen.reactiveTexts = seen.reactiveTexts + 1
				if seen.reactiveTexts <= MAX_TEXT_LINES then
					local d1 = Ask(GetCurrentCombatTextEventInfo)
					Out("COMBAT_TEXT_UPDATE SPELL_ACTIVE (info %s), %s: target dodged %s ago, you avoided %s ago, your swing %s ago, your last skill %s (%s ago), stance %s",
						V(d1), Combat(), Since(lastTargetDodge, now), Since(lastPlayerAvoid, now), Since(lastSwing, now),
						lastCastName or "-", Since(lastCast, now), Stance())
					PollSkills(now, "at the reactive text")
				end
			elseif Bump("text|" .. kind) <= 1 then
				local d1, d2 = Ask(GetCurrentCombatTextEventInfo)
				Out("COMBAT_TEXT_UPDATE %s: info %s, %s (%s)", kind, V(d1), V(d2), Combat())
			end
		elseif event == "SPELL_UPDATE_USABLE" then
			seen.usableEvents = seen.usableEvents + 1
		elseif event == "PLAYER_LOGOUT" then
			Out("logout: %s", Summary())
		else
			-- Overlay glows: the client's own proc signal, if it sends one.
			seen.overlays = seen.overlays + 1
			if Bump("overlay|" .. event) > MAX_OVERLAY_LINES then return end
			local name = Plain(a1) and type(a1) == "number" and SpellName(a1)
			Out("%s: %s%s, %s", event, V(a1), name and (" (" .. name .. ")") or "", Combat())
		end
	end)
	if not ok then Out("error on %s: %s", event, tostring(err):match("[^\n]*")) end
end)

frame:SetScript("OnUpdate", function()
	if not armed then return end
	local now = GetTime()
	if now < nextPoll then return end
	nextPoll = now + POLL
	local ok, err = pcall(PollSkills, now)
	if not ok then Out("error polling: %s", tostring(err):match("[^\n]*")) end
	for id, at in pairs(pendingCooldown) do
		if now >= at then
			pendingCooldown[id] = nil
			pcall(ReadCooldown, id, "just after you cast it")
		end
	end
end)

Summary = function()
	return ("%d melee outcome events (%d with a hidden unit, %d with a hidden outcome); target dodged %d times, %d of them within %.1fs of your swing or skill; you avoided %d hits; %d swing events; %d reactive casts; %d usability lines (%d secret); %d overlay glow events; %d SPELL_UPDATE_USABLE; %d reactive combat texts"):format(
		seen.unitCombat, seen.secretUnit, seen.secretEvent, seen.targetDodges, seen.dodgesNearYou, NEAR, seen.playerAvoids,
		seen.swings, seen.reactiveCasts, seen.usableLines, seen.usableSecret, seen.overlays, seen.usableEvents, seen.reactiveTexts)
end

function ns.AlertProbe.Run()
	if armed then
		armed = false
		frame:UnregisterAllEvents()
		Out("stopped: %s", Summary())
		ns.Print("alerts probe off: " .. Summary() .. ". /reload saves the log.")
		return
	end
	armed = true
	wipe(counts)
	wipe(pendingCooldown)
	seen = { unitCombat = 0, secretUnit = 0, secretEvent = 0, targetDodges = 0, dodgesNearYou = 0, playerAvoids = 0,
		swings = 0, reactiveCasts = 0, usableLines = 0, usableSecret = 0, overlays = 0, usableEvents = 0,
		cooldownLines = 0, reactiveTexts = 0 }
	lastSwing, lastCast, lastCastName = -math.huge, -math.huge, nil
	lastTargetDodge, lastPlayerAvoid = -math.huge, -math.huge

	local _, class = UnitClass("player")
	wipe(skills)
	for _, info in ipairs(SKILLS) do
		if info.class == class then
			local name = SpellName(info.id) or info.name
			local known = Ask(C_Spell and C_Spell.GetSpellInfo, name)
			local knownText = type(known) == "table" and "known" or V(known)
			Out("skill %s (%s): name lookup says %s", name, info.id, knownText)
			skills[#skills + 1] = { name = name, id = info.id, stance = info.stance }
		end
	end

	for _, event in ipairs(EVENTS) do
		local ok, result = pcall(frame.RegisterEvent, frame, event)
		if not ok or result == false then Out("could not register %s: %s", event, tostring(result):match("[^\n]*")) end
	end
	pcall(frame.RegisterUnitEvent, frame, "UNIT_SPELLCAST_SUCCEEDED", "player")
	local _, instanceType = IsInInstance()
	Out("started: class %s, level %s, stance %s, in group %s, instance %s, %s, restrictions %s", V(class), V(UnitLevel("player")),
		Stance(), V(IsInGroup()), V(instanceType), Combat(), Restrictions())
	if CombatText_UpdateDisplayedMessages or GetCVar then
		Out("combat text CVars: enableFloatingCombatText %s, floatingCombatTextReactives %s",
			V(Ask(GetCVar, "enableFloatingCombatText")), V(Ask(GetCVar, "floatingCombatTextReactives")))
	end
	Snapshot("at the start")
	PollSkills(GetTime(), "at start")
	ns.Print("alerts probe on. Best solo: a fight in Battle Stance pressing Overpower each time it lights, then a fight in "
		.. "Berserker Stance where you switch to Battle Stance after a dodge and press Overpower. "
		.. "/sanctuary alerts probe again to stop, then /reload to save the log.")
end
