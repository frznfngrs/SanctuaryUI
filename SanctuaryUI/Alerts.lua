SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Alerts = ns.Alerts or {}

-- Skill alerts: big sockets near your character for the moments that matter, set up by you in
-- Options > Skill alerts as a sentence ("When your target dodges, show Overpower for 5 s"),
-- from a class template or from scratch, and shared as strings (AlertData.lua has the data
-- side: templates, the alert record, the sentence, the strings).
--
-- What Forever lets an addon know in combat decides the kinds (probe results 2026-11-29):
--   usable    C_Spell.IsSpellUsable is plain in combat. It follows reactive states exactly:
--             Overpower reads usable only after your own dodge and only in Battle Stance.
--   reaction  UNIT_COMBAT outcomes (DODGE, PARRY, BLOCK) are plain words, on you and your target.
--             In a group a target's dodge is yours only when it lands up to 0.8 s after your
--             PLAYER_SWING (which comes first), with your skill's cast, or with the game's own
--             reactive combat text (COMBAT_TEXT_UPDATE SPELL_ACTIVE; which spell is secret).
--             In the skill's own stance, once its usability has been seen both ways, the game's
--             answer wins: a dodge wrongly taken for yours closes, one the events missed lights.
--   cast      your own UNIT_SPELLCAST_SUCCEEDED spell IDs are plain.
--   buff      your buffs can't be read in combat, but the client's AuraContainer can show the
--             ones you name by spell ID (allowed for helpful auras on you). Each buff alert is a
--             one-button group of one container, so the client shows, hides and lays them out
--             (centred, packed) with the real time left and stacks. No addon code runs for
--             them, so no sound, no conditions, and changes made in combat wait for it to end.
-- Cooldowns and rage are secret in combat, so nothing here waits on either.

local TICK = 0.05
local SWING_WITHIN = 0.8
local YOURS_WITHIN = 0.15
local FADE = 0.25
local GAP = 10
local BADGE = 0.44 -- the stance socket, of the alert's size
local LABEL_SPACE = 22 -- under a socket, for its name
local PREVIEW_LENGTH = 5
local PREVIEW_LOOP = PREVIEW_LENGTH + 1.5
local QUESTION_MARK = 134400
local NAME_COLOR = { 0.8, 0.93, 1 } -- ProcGlow's spark colour: one family with the bar's proc
local GLOW_COLOR = { 0.4, 0.68, 1 }
local RIM_COLOR = { 0.55, 0.82, 1 }
local SPARK_COLOR = { 0.8, 0.93, 1 }

local D -- ns.AlertData, at Init

local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id) return (GetSpellInfo(id)) end
local GetSpellTexture = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
local IsSpellUsable = (C_Spell and C_Spell.IsSpellUsable) or IsUsableSpell

local holder
local sockets = {} -- alert id -> its socket frame (alerts the addon decides)
local runtime = {} -- alert id -> { name, icon, stanceIcon, window state... }
local mine = {} -- this class's alerts, in list order
local lastSwing, lastCast, lastActive = -math.huge, -math.huge, -math.huge
local BuffIDsOf -- BuffIDs, defined with the buff containers further down
local CleanseTypes
local myClass
local previewAll, previewOne, previewUntil

local function Opt()
	return ns.DB().alerts
end

local function Secret(value)
	return ns.Secret(value)
end

local function Plain(value)
	return value ~= nil and not Secret(value)
end

local function Previewing()
	return previewAll or previewOne or (holder and holder.unlocked)
end

---------------------------------------------------------------------------
-- What the alerts are about.

local function Known(id, name)
	if id then
		for _, check in ipairs({ IsPlayerSpell, IsSpellKnown }) do
			local ok, known = pcall(check or function() end, id)
			if ok and Plain(known) and known then return true end
		end
	end
	if name and C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, name)
		if ok and type(info) == "table" then return true end
	end
	return false
end

local function Texture(spell)
	if spell == nil then return nil end
	local ok, icon = pcall(GetSpellTexture, spell)
	return ok and Plain(icon) and icon or nil
end

local function IconOf(a, name)
	local custom = a.show.icon or ""
	if custom ~= "" then
		local n = tonumber(custom)
		if n then return Texture(n) or n end
		return Texture(custom) or QUESTION_MARK
	end
	local fallback = D and D.KIND_ICON and D.KIND_ICON[a.trigger.kind]
	return Texture(a.spellID) or Texture(name) or Texture(tonumber(a.spell))
		or (fallback and (Texture(fallback) or (fallback > 100000 and fallback) or nil)) or QUESTION_MARK
end

-- The spell name an alert watches: its ID's name, or the name typed.
local function NameOf(a)
	local text = (a.spell or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local id = tonumber(text)
	if id then
		local ok, name = pcall(GetSpellName, id)
		return ok and Plain(name) and name or nil
	end
	return text ~= "" and text or nil
end

local function Prepare()
	local _, class = UnitClass("player")
	myClass = class
	wipe(mine)
	for _, a in ipairs(Opt().list) do
		if type(a) == "table" and a.trigger and (a.class == nil or a.class == class) then
			D.Fill(a)
			mine[#mine + 1] = a
			local rt = runtime[a.id] or {}
			runtime[a.id] = rt
			rt.name = NameOf(a)
			rt.icon = IconOf(a, rt.name)
			rt.label = a.show.text ~= "" and a.show.text or rt.name or a.name
			local stance = a.trigger.kind == "reaction" and a.trigger.stance or 0
			rt.stanceIcon = stance > 0 and Texture(stance) or nil
			local kind = a.trigger.kind
			-- Only "skill lights up" and range need the skill itself; the rest watch the world.
			rt.known = (kind ~= "usable" and kind ~= "reaction" and kind ~= "range")
				or Known(a.spellID or tonumber(a.spell), rt.name)
			if kind == "missing" then
				rt.names = {}
				for token in tostring(a.spell or ""):gmatch("[^,;]+") do
					token = token:gsub("^%s+", ""):gsub("%s+$", "")
					local id = tonumber(token)
					local n = token
					if id then
						local okN, got = pcall(GetSpellName, id)
						n = okN and got or nil
					end
					if type(n) == "string" and Plain(n) and n ~= "" then rt.names[n:lower()] = true end
				end
				rt.ids, rt.missing = nil, nil
			end
		end
	end
end

---------------------------------------------------------------------------
-- Reading the fight.

local function StanceSpell()
	if not GetShapeshiftForm then return nil end
	local ok, form = pcall(GetShapeshiftForm)
	if not ok or not Plain(form) or form == 0 then return nil end
	local okInfo, _, _, _, spellID = pcall(GetShapeshiftFormInfo, form)
	return okInfo and Plain(spellID) and spellID or nil
end

local function InStance(spellID)
	if not spellID or spellID == 0 then return true end
	return StanceSpell() == spellID
end

local function ReadUsable(name)
	if not name or not IsSpellUsable then return nil end
	local ok, usable, noPower = pcall(IsSpellUsable, name)
	if not ok or Secret(usable) or Secret(noPower) then return nil end
	return usable and true or false, noPower and true or false
end

local function EnemyTarget()
	if not UnitExists("target") then return false end
	local ok, attackable = pcall(UnitCanAttack, "player", "target")
	return ok and Plain(attackable) and attackable or false
end

local function TargetGone()
	if not UnitExists("target") then return true end
	local ok, dead = pcall(UnitIsDead, "target")
	return ok and Plain(dead) and dead or false
end

-- Counts the game doesn't hide, in combat too: combo points, an item in your bags.
local function CountNow(only)
	if only.countKind == "combo" then
		local n
		if GetComboPoints then
			local ok, v = pcall(GetComboPoints, "player", "target")
			if ok and Plain(v) and type(v) == "number" then n = v end
		end
		if UnitPower and Enum and Enum.PowerType and Enum.PowerType.ComboPoints then
			local ok, v = pcall(UnitPower, "player", Enum.PowerType.ComboPoints)
			if ok and Plain(v) and type(v) == "number" then n = math.max(n or 0, v) end
		end
		return n
	elseif only.countKind == "item" then
		local item = (only.countItem or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if item == "" then return nil end
		item = tonumber(item) or tonumber(item:match("item:(%d+)")) or item
		local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
		if not fn then return nil end
		local ok, v = pcall(fn, item, false, false)
		if ok and Plain(v) and type(v) == "number" then return v end
	end
	return nil
end

-- Health or power as a percent of the unit's. With a curve the game evaluates it (the result
-- hidden in combat, but a frame's alpha can take it); without, the percent (0 to 1), plain
-- when the game allows.
local function PctRead(only, curve)
	if only.pctKind == "health" then
		if UnitHealthPercent then return pcall(UnitHealthPercent, only.pctUnit, false, curve) end
		if curve then return false end
		local okH, h = pcall(UnitHealth, only.pctUnit)
		local okM, m = pcall(UnitHealthMax, only.pctUnit)
		if okH and okM and Plain(h) and Plain(m) and m > 0 then return true, h / m end
	else
		if UnitPowerPercent then return pcall(UnitPowerPercent, only.pctUnit, nil, false, curve) end
		if curve then return false end
		local okP, p = pcall(UnitPower, only.pctUnit)
		local okM, m = pcall(UnitPowerMax, only.pctUnit)
		if okP and okM and Plain(p) and Plain(m) and m > 0 then return true, p / m end
	end
	return false
end

-- The percent condition now: "off", true or false when the game says it plainly, or "hidden"
-- (in combat): then the alert's frames fade by it instead (Gate).
local function PctState(only)
	if not only.pctKind or only.pctKind == "off" then return "off" end
	if not UnitExists(only.pctUnit) then return false end
	local ok, v = PctRead(only)
	if ok and Plain(v) and type(v) == "number" then
		if v > 1.0001 then v = v / 100 end
		local edge = (only.pct or 35) / 100
		if only.pctOp == "above" then return v >= edge end
		return v < edge
	end
	return "hidden"
end

-- Step curves: 1 on the wanted side of the edge, 0 on the other (made once each).
local curves = {}
local function StepCurve(op, pct)
	local key = op .. ":" .. pct
	if curves[key] == nil then
		local ok, c = pcall(function()
			local c = C_CurveUtil.CreateCurve()
			c:SetType(Enum.LuaCurveType and Enum.LuaCurveType.Step or 1)
			local edge = pct / 100
			if op == "above" then
				c:AddPoint(0, 0)
				c:AddPoint(edge, 1)
			else
				c:AddPoint(0, 1)
				c:AddPoint(edge, 0)
			end
			return c
		end)
		curves[key] = ok and c or false
	end
	return curves[key] or nil
end

local function Conditions(a)
	local only = a.only
	if only.combat == "combat" and not InCombatLockdown() then return false end
	if only.combat == "calm" and InCombatLockdown() then return false end
	if only.stance and only.stance > 0 and StanceSpell() ~= only.stance then return false end
	if (only.target == "enemy" or only.target == "boss") and not EnemyTarget() then return false end
	if only.target == "boss" then
		-- Classification reads plain in combat (probe 2026-11-29); a level of -1 is a skull.
		local okC, class = pcall(UnitClassification, "target")
		local okL, level = pcall(UnitLevel, "target")
		local boss = (okC and Plain(class) and (class == "worldboss" or class == "rareelite" or class == "elite") and okL and Plain(level) and level == -1)
			or (okC and Plain(class) and class == "worldboss")
		if not boss then return false end
	end
	if only.group == "group" and not IsInGroup() then return false end
	if only.group == "solo" and IsInGroup() then return false end
	if only.place ~= "any" and only.place then
		local okI, inside, kind = pcall(IsInInstance)
		local instanced = okI and Plain(kind) and (kind == "party" or kind == "raid")
		if only.place == "instance" and not instanced then return false end
		if only.place == "world" and instanced then return false end
	end
	-- Hidden ("hidden") passes here: the alert's frames fade by it (Gate).
	if PctState(only) == false then return false end
	if only.countKind and only.countKind ~= "off" then
		local n = CountNow(only)
		if n == nil then return false end
		if only.countOp == "below" then
			if n >= (only.count or 0) then return false end
		elseif n < (only.count or 0) then
			return false
		end
	end
	return true
end

-- An alert with a percent condition draws inside two gate frames (one for its socket, under
-- the alerts' holder; one for its screen effects, on UIParent). While the game hides the
-- value, each tick the game itself turns it into their alpha through a step curve: the alert
-- shows or fades by a number the addon never sees. Then it can't play a sound, and the
-- effects outside these frames (globe looks, statues, bar lights) stay off.
local function Gate(a, rt, previewing)
	local only = a.only
	local wanted = not previewing and only.pctKind and only.pctKind ~= "off" and not D.GameDrawn(a.trigger.kind)
	if wanted and not rt.gates then
		local sock = CreateFrame("Frame", nil, holder)
		sock:SetAllPoints(UIParent)
		local fx = CreateFrame("Frame", nil, UIParent)
		fx:SetAllPoints(UIParent)
		for _, g in ipairs({ sock, fx }) do pcall(g.EnableMouse, g, false) end
		rt.gates = { sock, fx }
	end
	rt.gated = nil
	local alpha = 1
	if wanted and PctState(only) == "hidden" then
		local curve = StepCurve(only.pctOp or "below", only.pct or 35)
		local ok, v = false, nil
		if curve then ok, v = PctRead(only, curve) end
		if ok and v ~= nil then
			alpha, rt.gated = v, true
		end
	end
	if rt.gates then
		for _, g in ipairs(rt.gates) do
			if not pcall(g.SetAlpha, g, alpha) then
				g:SetAlpha(1)
				rt.gated = nil
			end
		end
	end
	return wanted and rt.gates or nil
end

local function Yours(now)
	if not IsInGroup() and not UnitExists("pet") then return true end
	return now - lastSwing <= SWING_WITHIN or now - lastCast <= YOURS_WITHIN or now - lastActive <= YOURS_WITHIN
end

local function Open(a, from)
	local rt = runtime[a.id]
	if not rt or not a.on then return end
	local fresh = not (rt.openUntil and rt.openUntil > from)
	rt.openFrom, rt.openUntil = from, from + a.trigger.seconds
	rt.pending, rt.byGame = nil, nil
	if fresh then rt.sound = true end
end

local function Close(a)
	local rt = runtime[a.id]
	if rt then rt.openFrom, rt.openUntil, rt.pending, rt.byGame = nil, nil, nil, nil end
end

-- UNIT_COMBAT (unit, event, flagText, amount, schoolMask) for you or your target.
local function OnOutcome(unit, what, flag, now)
	if not Plain(unit) then return end
	local word = Plain(what) and what or nil
	-- A partial block comes as a wound with BLOCK in its flag text.
	local flagWord = Plain(flag) and flag ~= "" and flag or nil
	for _, a in ipairs(mine) do
		local t = a.trigger
		if t.kind == "reaction" and a.on then
			local hit = (word and t.outcomes[unit .. ":" .. word]) or (flagWord and t.outcomes[unit .. ":" .. flagWord])
			if hit then
				if unit ~= "target" or not t.yours or Yours(now) then
					Open(a, now)
				else
					-- Your skill's cast or the reactive text may come a moment after.
					runtime[a.id].pending = now
				end
			end
		end
	end
end

local function Claim(now)
	for _, a in ipairs(mine) do
		local rt = runtime[a.id]
		if rt and rt.pending then
			if now - rt.pending <= YOURS_WITHIN then Open(a, rt.pending) end
			rt.pending = nil
		end
	end
end

local function OnCast(spellID, now)
	lastCast = now
	Claim(now)
	if not Plain(spellID) then return end
	local ok, name = pcall(GetSpellName, spellID)
	if not ok or not Plain(name) then return end
	for _, a in ipairs(mine) do
		local rt = runtime[a.id]
		if rt and a.trigger.kind == "missing" and rt.names and rt.names[name:lower()] then
			-- You just put it up (in combat the only way to know).
			rt.missing = false
		end
		if rt and rt.name == name then
			if a.trigger.kind == "cast" then
				Open(a, now)
			elseif a.trigger.kind == "reaction" then
				rt.lastCast = now
				Close(a)
			end
		end
	end
end

-- Whether a reaction alert shows, and its window. In the skill's stance the game's own answer,
-- once it has shown it tracks this both ways, wins over the window.
local function DecideReaction(a, rt, now)
	local t = a.trigger
	if rt.openUntil and now >= rt.openUntil then Close(a) end
	if rt.pending and now - rt.pending > YOURS_WITHIN then rt.pending = nil end
	if rt.openUntil and (t.outcomes["target:DODGE"] or t.outcomes["target:PARRY"] or t.outcomes["target:BLOCK"]) and TargetGone() then
		Close(a)
	end
	if InStance(t.stance) and rt.known then
		local usable, noPower = ReadUsable(rt.name)
		if usable ~= nil and InCombatLockdown() then
			if usable then rt.seenUsable = true elseif not noPower then rt.seenUnusable = true end
		end
		if usable ~= nil and rt.seenUsable and rt.seenUnusable then
			if usable then
				if not rt.openUntil then
					rt.openFrom, rt.openUntil, rt.sound, rt.byGame = now, now + t.seconds, true, true
				end
				return true, rt.openFrom, rt.openUntil
			elseif not noPower and rt.openUntil and (rt.byGame or now - rt.openFrom > 0.25)
				and now - (rt.lastCast or -math.huge) > t.seconds + 1 then
				-- The game says no: that dodge wasn't yours, or it's gone. (A dodge gets a moment
				-- for the game to catch up; just after a cast, a no may only be the cooldown.)
				Close(a)
				return false
			end
		end
	end
	if rt.openUntil then return true, rt.openFrom, rt.openUntil end
	return false
end

-- In range of the spell: true, false, or nil when the game can't say (no target, no such spell).
local function ReadRange(name)
	if not name then return nil end
	local fn = (C_Spell and C_Spell.IsSpellInRange) or IsSpellInRange
	if not fn then return nil end
	local ok, r = pcall(fn, name, "target")
	if not ok or not Plain(r) then return nil end
	if r == true or r == 1 then return true end
	if r == false or r == 0 then return false end
	return nil
end

-- The missing-buff alerts' buffs: true if one is on you, false if none, nil if unreadable (in
-- combat the game hides them). Read out of combat, on UNIT_AURA and once a second.
local missingDirty = true
local GetAura = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
local function HasBuff(a, rt)
	if not rt.ids or not next(rt.ids) then rt.ids = BuffIDsOf and BuffIDsOf(a) or {} end
	for i = 1, 40 do
		local ok, aura
		if GetAura then
			ok, aura = pcall(GetAura, "player", i, "HELPFUL")
		elseif UnitBuff then
			local okB, name, _, _, _, _, _, _, _, id = pcall(UnitBuff, "player", i)
			ok, aura = okB, name ~= nil and { name = name, spellId = id } or nil
		end
		if not ok then return nil end
		if aura == nil then return false end
		local id, name = aura.spellId, aura.name
		if Secret(id) or Secret(name) then return nil end
		if (id and rt.ids[id]) or (type(name) == "string" and rt.names[name:lower()]) then return true end
	end
	return false
end

local function DecideMissing(a, rt, now)
	local okD, dead = pcall(UnitIsDeadOrGhost, "player")
	local okT, taxi = pcall(UnitOnTaxi, "player")
	if (okD and Plain(dead) and dead) or (okT and Plain(taxi) and taxi) then
		rt.lit = nil
		return false
	end
	if missingDirty or now >= (rt.scanAt or 0) or rt.missing == nil then
		rt.scanAt = now + 1
		local has = HasBuff(a, rt)
		if has ~= nil then rt.missing = not has end
	end
	if rt.missing then
		if not rt.lit then rt.lit, rt.sound = true, true end
		return true
	end
	rt.lit = nil
	return false
end

-- Your target's cast: whether it's casting, when it began and ends (nil when hidden), and
-- whether it can't be interrupted (nil when hidden). Checks for nil are safe on hidden values.
local castLocked -- from UNIT_SPELLCAST_(NOT_)INTERRUPTIBLE, for when the field is hidden
local castProbed
local function ReadTargetCast()
	local ok, name, _, _, startMS, endMS, _, _, locked = pcall(UnitCastingInfo, "target")
	if not (ok and name ~= nil) and UnitChannelInfo then
		ok, name, _, _, startMS, endMS, _, locked = pcall(UnitChannelInfo, "target")
	end
	if not (ok and name ~= nil) then return false end
	if not castProbed then
		castProbed = true
		ns.Log("alerts: target cast read: name %s, times %s, notInterruptible %s",
			Secret(name) and "hidden" or "plain", (Secret(startMS) or Secret(endMS)) and "hidden" or "plain",
			Secret(locked) and "hidden" or "plain")
	end
	local from, untilT
	if Plain(startMS) and Plain(endMS) and type(startMS) == "number" and type(endMS) == "number" then
		from, untilT = startMS / 1000, endMS / 1000
	end
	local cannot
	if Plain(locked) then cannot = locked and true or false else cannot = castLocked end
	return true, from, untilT, cannot
end

local function DecideTargetCast(a, rt, now)
	if not EnemyTarget() or TargetGone() then
		rt.castFrom, rt.lit = nil, nil
		return false
	end
	local casting, from, untilT, cannot = ReadTargetCast()
	if casting and a.trigger.interrupt and cannot == true then casting = false end
	if not casting then
		rt.castFrom, rt.lit = nil, nil
		return false
	end
	-- A new cast is a new window (effects start again, the sound plays).
	if from then
		if rt.castFrom ~= from then rt.castFrom, rt.sound = from, true end
	elseif not rt.castFrom then
		rt.castFrom, rt.sound = now, true
	end
	return true, rt.castFrom, untilT
end

local function Decide(a, rt, now)
	local kind = a.trigger.kind
	if kind == "missing" then return DecideMissing(a, rt, now) end
	if kind == "targetcast" then return DecideTargetCast(a, rt, now) end
	if kind == "range" then
		local r
		if EnemyTarget() and not TargetGone() then r = ReadRange(rt.name) end
		if r ~= nil and r == (a.trigger.range ~= "out") then
			if not rt.lit then rt.lit, rt.sound = true, true end
			return true
		end
		rt.lit = nil
		return false
	end
	if kind == "reaction" then return DecideReaction(a, rt, now) end
	if kind == "cast" then
		if rt.openUntil and now >= rt.openUntil then Close(a) end
		if rt.openUntil then return true, rt.openFrom, rt.openUntil end
		return false
	end
	if kind == "usable" then
		local usable, noPower = ReadUsable(rt.name)
		if usable or (a.trigger.power and noPower) then
			if not rt.lit then rt.lit, rt.sound = true, true end
			return true
		end
		rt.lit = nil
		return false
	end
	return false
end

---------------------------------------------------------------------------
-- A socket's look, per alert (AlertData.lua D.SocketLook): its size, how its time shows (a
-- sweep, the seconds, both, a thin bar under it, or nothing) and where a buff's stacks sit.

local BAR_GAP = 3
local function BarHeight(size) return math.max(4, math.floor(size * 0.11 + 0.5)) end
local COUNT_INSET = {
	BOTTOMRIGHT = { -2, 3 }, BOTTOMLEFT = { 2, 3 }, TOPRIGHT = { -2, -2 }, TOPLEFT = { 2, -2 }, CENTER = { 0, 0 },
}

-- A name's box under its socket: wider than the socket, two lines at most; sockets sit far
-- enough apart (NameGap) that neighbours' names never run into each other.
local NAME_WIDE = 1.7
local function NameFont(size, nameScale)
	return math.max(8, math.floor(math.max(10, size * 0.22) * math.max(nameScale, 0.5) + 0.5))
end
local function NameWidth(size, nameScale)
	return math.floor(size * NAME_WIDE * math.max(1, nameScale) + 0.5)
end

-- A thin D3 bar: the cast bar's fill, tinted, on a dark bed with a bronze edge.
local function MakeTimeBar(parent)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(1)
	bar:SetStatusBarTexture(ns.Art.Path("castFillWhite") or ns.Art.Path("castFill") or "Interface\\Buttons\\WHITE8X8")
	local bed = bar:CreateTexture(nil, "BACKGROUND", nil, -1)
	bed:SetPoint("TOPLEFT", -1, 1)
	bed:SetPoint("BOTTOMRIGHT", 1, -1)
	bed:SetColorTexture(0.42, 0.31, 0.15, 1)
	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.02, 0.015, 0.01, 0.95)
	bar:Hide()
	return bar
end
ns.Alerts.MakeTimeBar = MakeTimeBar

-- Places a socket's parts for an alert's look on the square f, `size` wide. parts: bar, time
-- (the seconds), count (stacks), label; any can be missing. Returns how far its parts hang under
-- the square, the name included when it shows.
local function LookParts(f, parts, a, size, showLabel)
	local _, time, spot, scale, cx, cy, nameScale = D.SocketLook(a, size)
	showLabel = showLabel and nameScale > 0
	local below = 0
	if parts.bar then
		local bh = BarHeight(size)
		parts.bar:ClearAllPoints()
		parts.bar:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 1, -BAR_GAP)
		parts.bar:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -1, -BAR_GAP)
		parts.bar:SetHeight(bh)
		parts.bar:SetShown(time == "bar")
		if time == "bar" then below = BAR_GAP + bh end
	end
	if parts.time then
		parts.time:ClearAllPoints()
		if time == "number" or time == "both" then
			ns.Fonts.Set(parts.time, "body", math.max(10, math.floor(size * 0.38)), "OUTLINE")
			parts.time:SetPoint("CENTER", f, "CENTER", 0, 0)
		else
			ns.Fonts.Set(parts.time, "body", math.max(10, math.floor(size * 0.26)), "OUTLINE")
			parts.time:SetPoint("BOTTOM", f, "BOTTOM", 0, 3)
		end
	end
	if parts.count then
		local fs = math.max(8, math.floor(size * 0.3 * scale + 0.5))
		ns.Fonts.Set(parts.count, "body", fs, "OUTLINE")
		parts.count:ClearAllPoints()
		if spot == "ABOVE" then
			parts.count:SetPoint("BOTTOM", f, "TOP", cx, 2 + cy)
		elseif spot == "BELOW" then
			parts.count:SetPoint("TOP", f, "BOTTOM", cx, -(below + 2) + cy)
			below = below + 2 + fs
		else
			local inset = COUNT_INSET[spot] or COUNT_INSET.BOTTOMRIGHT
			parts.count:SetPoint(spot, f, spot, inset[1] + cx, inset[2] + cy)
		end
	end
	if parts.label then
		local fs = NameFont(size, nameScale)
		ns.Fonts.Set(parts.label, "title", fs, "OUTLINE")
		parts.label:ClearAllPoints()
		parts.label:SetPoint("TOP", f, "BOTTOM", 0, -(below + 6))
		parts.label:SetWidth(NameWidth(size, nameScale))
		parts.label:SetJustifyH("CENTER")
		parts.label:SetJustifyV("TOP")
		if parts.label.SetWordWrap then parts.label:SetWordWrap(true) end
		if parts.label.SetMaxLines then parts.label:SetMaxLines(2) end
		parts.label:SetShown(showLabel and true or false)
		if showLabel then below = below + 8 + fs * 2 end
	end
	return below
end
ns.Alerts.LookParts = function(...) return LookParts(...) end

-- What LookParts would return, without frames: an alert's socket size and how far it hangs below.
local function Extent(a, names)
	local size, time, spot, scale, _, _, nameScale = D.SocketLook(a, Opt().size)
	local below = time == "bar" and (BAR_GAP + BarHeight(size)) or 0
	if spot == "BELOW" and D.GameDrawn(a.trigger.kind) then
		below = below + 2 + math.max(8, math.floor(size * 0.3 * scale + 0.5))
	end
	if names and nameScale > 0 then
		below = below + 8 + NameFont(size, nameScale) * 2
	end
	return size, below
end

---------------------------------------------------------------------------
-- The sockets for alerts the addon decides.

local function MakeSocket()
	local f = CreateFrame("Frame", nil, holder)
	f:EnableMouse(false)
	f:SetSize(64, 64)
	f.sanctuarySocket = true

	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	-- The window's time drains as a sweep, the way a cooldown fills in.
	f.cooldown = CreateFrame("Cooldown", nil, f, "CooldownFrameTemplate")
	f.cooldown:SetAllPoints()
	f.cooldown:SetReverse(true)
	f.cooldown:SetDrawEdge(false)
	if f.cooldown.SetDrawBling then f.cooldown:SetDrawBling(false) end
	if f.cooldown.SetHideCountdownNumbers then f.cooldown:SetHideCountdownNumbers(true) end
	f.cooldown:SetSwipeColor(0, 0, 0, 0.55)

	local ring = ns.Art.AttachRing(f)
	f.time = ring:CreateFontString(nil, "OVERLAY")
	f.time:SetPoint("BOTTOM", f, "BOTTOM", 0, 3)
	f.time:SetTextColor(1, 1, 1)
	f.label = ring:CreateFontString(nil, "OVERLAY")
	f.label:SetPoint("TOP", f, "BOTTOM", 0, -6)
	f.label:SetTextColor(NAME_COLOR[1], NAME_COLOR[2], NAME_COLOR[3])
	f.bar = MakeTimeBar(f)

	-- The stance to switch to, in its own small socket on the corner.
	local badge = CreateFrame("Frame", nil, ring)
	badge:EnableMouse(false)
	badge.sanctuarySocket = true
	badge.icon = badge:CreateTexture(nil, "ARTWORK")
	badge.icon:SetAllPoints()
	badge.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ns.Art.AttachRing(badge)
	badge:Hide()
	f.badge = badge

	f:Hide()
	return f
end

-- Its size and look; only when one changed (a, the alert, may be missing: the old look stays).
local function Size(f, size, a)
	local sig
	if a then
		local sh = a.show
		sig = ("%s:%s:%s:%s"):format(tostring(sh.time), tostring(sh.timer), tostring(Opt().names), tostring(sh.nameSize))
	end
	if f.size == size and f.lookSig == (sig or f.lookSig) then return end
	f.size = size
	f:SetSize(size, size)
	local b = math.floor(size * BADGE + 0.5)
	f.badge:SetSize(b, b)
	f.badge:ClearAllPoints()
	f.badge:SetPoint("CENTER", f, "BOTTOMRIGHT", -b * 0.12, b * 0.12)
	if a then
		f.lookSig = sig
		f.below = LookParts(f, { bar = f.bar, time = f.time, label = f.label }, a, size, Opt().names)
	else
		ns.Fonts.Set(f.time, "body", math.max(10, math.floor(size * 0.26)), "OUTLINE")
		ns.Fonts.Set(f.label, "title", math.max(10, math.floor(size * 0.22)), "OUTLINE")
	end
end

local function SocketFor(id, a)
	local f = sockets[id]
	if not f then
		f = MakeSocket()
		sockets[id] = f
	end
	if a then Size(f, (D.SocketLook(a, Opt().size)), a) end
	return f
end

local function Show(f, rt, a, from, untilT)
	f.icon:SetTexture(rt.icon)
	f.label:SetText(rt.label or "")
	f.label:SetShown(Opt().names and (a.show.nameSize or 1) > 0)
	local _, time = D.SocketLook(a, f.size)
	f.timeStyle = time
	f.timed = time ~= "none" and untilT ~= nil
	if f.from ~= from or f.untilT ~= untilT or f.sweepOn ~= (time == "sweep" or time == "both") then
		f.from, f.untilT = from, untilT
		f.sweepOn = time == "sweep" or time == "both"
		if untilT and f.sweepOn then
			f.cooldown:SetCooldown(from, untilT - from)
			f.cooldown:Show()
		elseif f.cooldown.Clear then
			f.cooldown:Clear()
		else
			f.cooldown:SetCooldown(0, 0)
		end
	end
	if f.fading or not f:IsShown() then
		f.fading = nil
		f:SetAlpha(1)
		f:Show()
		f.color = nil
	end
	-- The alert's colour: its glow, and its name under it.
	local c = ns.AlertFX.Color(a)
	if f.color ~= a.show.color then
		f.color = a.show.color
		if ns.ProcGlow.Light then ns.ProcGlow.Light(f, c) end
		f.label:SetTextColor(0.55 + c[1] * 0.45, 0.55 + c[2] * 0.45, 0.55 + c[3] * 0.45)
		f.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
	end
	if time == "bar" then
		f.bar:SetShown(untilT ~= nil)
	end
end

local function Hide(f, now, instant)
	if not f:IsShown() then return end
	if instant then
		f:Hide()
		f.fading, f.from, f.untilT = nil, nil, nil
		if ns.ProcGlow.Douse then ns.ProcGlow.Douse(f) end
	elseif not f.fading then
		f.fading = now
		if ns.ProcGlow.Fade then ns.ProcGlow.Fade(f) end
	end
end

local function PlaySoundFor(a)
	local sound = D.SOUNDS[a.show.sound or "none"]
	if not sound or not PlaySound then return end
	local kit = SOUNDKIT and SOUNDKIT[sound[2]] or sound[1]
	if not pcall(PlaySound, kit, "SFX") then pcall(PlaySound, sound[1], "SFX") end
end

local function QuietForBar(rt, a)
	if a and a.trigger.kind ~= "usable" and a.trigger.kind ~= "reaction" then return false end
	return Opt().quietOnBar and rt.name and ns.ProcGlow.LitOnBar and ns.ProcGlow.LitOnBar(rt.name)
end

---------------------------------------------------------------------------
-- Buff alerts: one container, a one-button group per alert, run by the client.

local box -- the container
local groups = {} -- alert id -> sizes table for ns.ResizeAuraButtons, or false if refused
local buffPending -- a change that waits for combat to end
local HAS_CONTAINERS

local function HasTemplate(name)
	if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return false end
	local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
	return ok and info ~= nil
end

local function SizeButton(button, size)
	button:SetSize(size, size)
	local socket = button.sanctuarySocketTex
	if socket then
		local inset = ns.Art.SOCKET_INSET
		local fw = size / (1 - inset.left - inset.right)
		local fh = size / (1 - inset.top - inset.bottom)
		socket:ClearAllPoints()
		socket:SetPoint("TOPLEFT", button, "TOPLEFT", -fw * inset.left, fh * inset.top)
		socket:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", fw * inset.right, -fh * inset.bottom)
	end
	local parts, a = button.sanctuaryParts, button.sanctuaryAlert
	if parts and a then
		LookParts(button, { bar = parts.bar, time = parts.time, count = parts.count, label = parts.label }, a, size, Opt().names)
	elseif button.sanctuaryLabel then
		ns.Fonts.Set(button.sanctuaryLabel, "title", math.max(10, math.floor(size * 0.22)), "OUTLINE")
	end
end

-- Which of the client's time displays the button has: the sweep, the seconds, the bar. Set or
-- cleared out of combat on buttons the client hasn't used yet (later ones wait for a reload).
local TIMER_DIRECTION = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
local function BuffTimeDisplays(button, parts, time)
	local sweep = time == "sweep" or time == "both"
	if sweep ~= parts.hasSweep then
		parts.hasSweep = sweep
		if sweep then button:SetDurationCooldown(parts.cooldown) else button:ClearDurationCooldown() end
	end
	local numbers = time == "number" or time == "both"
	if numbers ~= parts.hasNumbers then
		parts.hasNumbers = numbers
		if numbers then button:SetDurationText(parts.time) else button:ClearDurationText() end
	end
	local bar = time == "bar"
	if bar ~= parts.hasBar then
		parts.hasBar = bar
		if bar then
			button:SetDurationBar(parts.bar, TIMER_DIRECTION and { direction = TIMER_DIRECTION } or nil)
		else
			button:ClearDurationBar()
		end
	end
end

local function Tinted(tex, slot, color)
	if not ns.Art.Apply(tex, slot) then return false end
	tex:SetBlendMode("ADD")
	tex:SetDesaturated(true)
	tex:SetVertexColor(color[1], color[2], color[3])
	return true
end

-- The bar proc's look, as animations the client runs: a reveal (a ring of light that bursts
-- off), then a breathing rim and halo with two sparks chasing round the edge.
local function DressGlow(button, size, textures)
	local shown = {}
	textures = textures or {}
	local halo = button:CreateTexture(nil, "BORDER")
	if Tinted(halo, "buttonGlow", GLOW_COLOR) then
		local out = size * 0.6
		halo:SetPoint("TOPLEFT", -out, out)
		halo:SetPoint("BOTTOMRIGHT", out, -out)
	else
		halo:Hide()
	end
	textures[#textures + 1] = halo
	local rim = button:CreateTexture(nil, "OVERLAY")
	if Tinted(rim, "socketHover", RIM_COLOR) then
		local out = size * 16 / 96
		rim:SetPoint("TOPLEFT", -out, out)
		rim:SetPoint("BOTTOMRIGHT", out, -out)
	else
		rim:Hide()
	end
	textures[#textures + 1] = rim
	local breathe = button:CreateAnimationGroup()
	breathe:SetLooping("BOUNCE")
	for _, tex in ipairs({ halo, rim }) do
		local a = breathe:CreateAnimation("Alpha")
		a:SetTarget(tex)
		a:SetFromAlpha(tex == halo and 0.35 or 0.6)
		a:SetToAlpha(tex == halo and 0.8 or 1)
		a:SetDuration(0.35)
	end
	shown[#shown + 1] = breathe

	local wave = button:CreateTexture(nil, "OVERLAY", nil, 1)
	if Tinted(wave, "buttonGlow", GLOW_COLOR) then
		local out = size * 0.6
		wave:SetPoint("TOPLEFT", -out, out)
		wave:SetPoint("BOTTOMRIGHT", out, -out)
		wave:SetAlpha(0)
		local reveal = button:CreateAnimationGroup()
		local fade = reveal:CreateAnimation("Alpha")
		fade:SetTarget(wave)
		fade:SetFromAlpha(1)
		fade:SetToAlpha(0)
		fade:SetDuration(0.55)
		local grow = reveal:CreateAnimation("Scale")
		grow:SetTarget(wave)
		grow:SetScaleFrom(0.95, 0.95)
		grow:SetScaleTo(1.32, 1.32)
		grow:SetDuration(0.55)
		shown[#shown + 1] = reveal
	else
		wave:Hide()
	end
	textures[#textures + 1] = wave

	-- Two sparks a half lap apart, each going round the edge in four straight runs.
	local lap = 1.15
	for spark = 0, 1 do
		local mote = button:CreateTexture(nil, "OVERLAY", nil, 2)
		if ns.Art.Apply(mote, "mote") then
			mote:SetVertexColor(SPARK_COLOR[1], SPARK_COLOR[2], SPARK_COLOR[3])
		else
			mote:SetColorTexture(SPARK_COLOR[1], SPARK_COLOR[2], SPARK_COLOR[3])
		end
		mote:SetBlendMode("ADD")
		textures[#textures + 1] = mote
		local m = size * 0.44
		mote:SetSize(m, m)
		local runs = { { size, 0 }, { 0, -size }, { -size, 0 }, { 0, size } }
		if spark == 1 then
			mote:SetPoint("CENTER", button, "BOTTOMRIGHT")
			runs = { runs[3], runs[4], runs[1], runs[2] }
		else
			mote:SetPoint("CENTER", button, "TOPLEFT")
		end
		local loop = button:CreateAnimationGroup()
		loop:SetLooping("REPEAT")
		for i, run in ipairs(runs) do
			local move = loop:CreateAnimation("Translation")
			move:SetTarget(mote)
			move:SetOffset(run[1], run[2])
			move:SetDuration(lap / 4)
			move:SetOrder(i)
		end
		shown[#shown + 1] = loop
	end
	return shown
end

local function HasEffect(a, kind)
	for _, e in ipairs(a.show.effects or {}) do
		if e.kind == kind then return true end
	end
	return false
end

-- The space between sockets in a row (gameDrawn: the buff row, else the addon's), wide enough
-- that the names under two neighbours can't meet.
local function NameGap(gameDrawn)
	local opt = Opt()
	local over = 0
	if opt.names then
		for _, a in ipairs(mine) do
			if HasEffect(a, "socket") and (D.GameDrawn(a.trigger.kind) and true or false) == gameDrawn then
				local size, _, _, _, _, _, nameScale = D.SocketLook(a, opt.size)
				if nameScale > 0 then over = math.max(over, NameWidth(size, nameScale) - size) end
			end
		end
	end
	return math.max(GAP, over + 4)
end

-- A buff alert's look, set once when the client makes its button and again out of combat
-- whenever its settings change (the parts are all built; settings show and colour them).
local function StyleBuffButton(button, a)
	local parts = button.sanctuaryParts
	if not parts then return end
	local c = ns.AlertFX.Color(a)
	local socket = HasEffect(a, "socket")
	parts.icon:SetAlpha(socket and 1 or 0)
	for i, tex in ipairs(parts.glow) do
		-- halo, rim and ring in the colour; the sparks (the rest) a paler one.
		local k = i > 3 and 0.4 or 0
		tex:SetVertexColor(k + c[1] * (1 - k), k + c[2] * (1 - k), k + c[3] * (1 - k))
	end
	parts.label:SetTextColor(0.55 + c[1] * 0.45, 0.55 + c[2] * 0.45, 0.55 + c[3] * 0.45)
	parts.socket:SetShown(socket)
	local _, time = D.SocketLook(a, Opt().size)
	if not socket then time = "none" end
	pcall(BuffTimeDisplays, button, parts, time)
	parts.cooldown:SetShown(time == "sweep" or time == "both")
	parts.time:SetShown(time == "number" or time == "both")
	parts.bar:SetShown(time == "bar")
	parts.bar:SetStatusBarColor(c[1], c[2], c[3], 1)
	parts.count:SetShown(socket)
	parts.label:SetShown(socket and Opt().names and (a.show.nameSize or 1) > 0)
	for _, tex in ipairs(parts.glow) do
		tex:SetShown(socket)
	end
	local edge = HasEffect(a, "edge")
	for _, tex in ipairs(parts.edges) do
		tex:SetShown(edge)
		tex:SetVertexColor(c[1], c[2], c[3])
	end
	local shout = HasEffect(a, "shout")
	parts.shout:SetShown(shout)
	parts.shout:SetText(runtime[a.id] and runtime[a.id].label or a.name)
	parts.shout:SetTextColor(0.75 + c[1] * 0.25, 0.75 + c[2] * 0.25, 0.75 + c[3] * 0.25)
	local rt = runtime[a.id]
	parts.label:SetText(rt and rt.label or a.name)
end

local function DressBuffButton(button, a, size)
	pcall(button.EnableMouse, button, false)
	local parts = { glow = {}, edges = {} }
	local socket = button:CreateTexture(nil, "BACKGROUND", nil, -7)
	if ns.Art.Apply(socket, "socket") then
		socket:SetTexCoord(unpack(ns.Art.SOCKET_TEXCOORD))
	else
		socket:SetColorTexture(0.05, 0.05, 0.05, 0.9)
	end
	button.sanctuarySocketTex = socket
	parts.socket = socket

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button:SetIcon(icon)
	parts.icon = icon

	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetAllPoints()
	cooldown:SetReverse(true)
	cooldown:EnableMouse(false)
	if cooldown.SetDrawEdge then cooldown:SetDrawEdge(false) end
	if cooldown.SetDrawBling then cooldown:SetDrawBling(false) end
	if cooldown.SetHideCountdownNumbers then cooldown:SetHideCountdownNumbers(true) end
	cooldown:SetSwipeColor(0, 0, 0, 0.55)
	parts.cooldown = cooldown
	-- The bar under it (StyleBuffButton hands the client whichever the look asks for).
	parts.bar = MakeTimeBar(button)

	local over = CreateFrame("Frame", nil, button)
	over:SetAllPoints()
	over:EnableMouse(false)
	over:SetFrameLevel(cooldown:GetFrameLevel() + 2)
	local count = over:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(count, "body", math.max(11, math.floor(size * 0.3)), "OUTLINE")
	count:SetPoint("BOTTOMRIGHT", -2, 3)
	button:SetApplicationCount(count)
	parts.count = count

	-- The seconds left, written by the client.
	local time = over:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(time, "body", math.max(10, math.floor(size * 0.38)), "OUTLINE")
	time:SetPoint("CENTER")
	time:SetTextColor(1, 1, 1)
	parts.time = time

	local label = over:CreateFontString(nil, "OVERLAY")
	-- A font before any text: SetText on a string without one throws.
	ns.Fonts.Set(label, "title", math.max(10, math.floor(size * 0.22)), "OUTLINE")
	label:SetPoint("TOP", button, "BOTTOM", 0, -6)
	label:SetTextColor(NAME_COLOR[1], NAME_COLOR[2], NAME_COLOR[3])
	button.sanctuaryLabel = label
	parts.label = label

	-- The socket's glow: the bar proc's look, run by the client.
	for _, group in ipairs(DressGlow(button, size, parts.glow)) do button:AddAuraShownAnimation(group) end

	-- The edge glow: four fades on the screen's edges, breathing. They belong to the button, so
	-- the client shows and hides them with it.
	local H = UIParent:GetHeight() or 768
	local depth = H * 0.13
	local u0, v0, u1, v1 = 784 / 1024, 0, 912 / 1024, 128 / 1024
	local breathe = button:CreateAnimationGroup()
	breathe:SetLooping("BOUNCE")
	for _, side in ipairs({ "top", "bottom", "left", "right" }) do
		local t = over:CreateTexture(nil, "OVERLAY")
		if ns.Art.Require("forge") and ns.Art.Apply(t, "forge") then
			if side == "bottom" then t:SetTexCoord(u0, u1, v1, v0)
			elseif side == "left" then t:SetTexCoord(u0, v0, u1, v0, u0, v1, u1, v1)
			elseif side == "right" then t:SetTexCoord(u0, v1, u1, v1, u0, v0, u1, v0)
			else t:SetTexCoord(u0, u1, v0, v1) end
		else
			t:SetColorTexture(1, 1, 1, 0.2)
		end
		t:SetBlendMode("ADD")
		if side == "top" then t:SetPoint("TOPLEFT", UIParent) t:SetPoint("TOPRIGHT", UIParent) t:SetHeight(depth)
		elseif side == "bottom" then t:SetPoint("BOTTOMLEFT", UIParent) t:SetPoint("BOTTOMRIGHT", UIParent) t:SetHeight(depth)
		elseif side == "left" then t:SetPoint("TOPLEFT", UIParent) t:SetPoint("BOTTOMLEFT", UIParent) t:SetWidth(depth)
		else t:SetPoint("TOPRIGHT", UIParent) t:SetPoint("BOTTOMRIGHT", UIParent) t:SetWidth(depth) end
		local pulse = breathe:CreateAnimation("Alpha")
		pulse:SetTarget(t)
		pulse:SetFromAlpha(0.35)
		pulse:SetToAlpha(1)
		pulse:SetDuration(0.9)
		parts.edges[#parts.edges + 1] = t
	end
	button:AddAuraShownAnimation(breathe)

	-- The shout: the name over the screen, in, held, out.
	local shout = over:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(shout, "title", math.max(12, math.floor(H * 0.052)), "OUTLINE")
	shout:SetPoint("CENTER", UIParent, "CENTER", 0, H * 0.30)
	shout:SetAlpha(0)
	local say = button:CreateAnimationGroup()
	say:SetToFinalAlpha(true)
	local come = say:CreateAnimation("Alpha")
	come:SetTarget(shout)
	come:SetFromAlpha(0)
	come:SetToAlpha(1)
	come:SetDuration(0.12)
	come:SetOrder(1)
	local go = say:CreateAnimation("Alpha")
	go:SetTarget(shout)
	go:SetFromAlpha(1)
	go:SetToAlpha(0)
	go:SetStartDelay(2)
	go:SetDuration(0.6)
	go:SetOrder(2)
	button:AddAuraShownAnimation(say)
	parts.shout = shout

	button.sanctuaryParts = parts
	button.sanctuaryAlert = a
	StyleBuffButton(button, a)
	SizeButton(button, size)
end

local function BuffIDs(a)
	local ids = {}
	if a.trigger.kind == "cleanse" then return ids, 0, 0 end
	-- A class spell's ranks come straight from the lists (AlertSpells.lua); anything else is
	-- looked up by name (StatueEyes.lua's walk over the client's spell IDs, a few seconds once).
	local rest = {}
	for token in tostring(a.spell or ""):gmatch("[^,;]+") do
		token = token:gsub("^%s+", ""):gsub("%s+$", "")
		local known = not tonumber(token) and D.RankIDs(myClass, token)
		if known then
			for _, id in ipairs(known) do ids[id] = true end
		elseif token ~= "" then
			rest[#rest + 1] = token
		end
	end
	local looking, unknown = 0, 0
	if #rest > 0 and ns.SpellIDs then
		local found
		found, looking, unknown = ns.SpellIDs.Resolve(table.concat(rest, ","))
		for id in pairs(found) do ids[id] = true end
	end
	if a.spellID then ids[a.spellID] = true end
	return ids, looking, unknown
end

BuffIDsOf = BuffIDs

-- The debuff kinds a cleanse alert watches: what you can remove (Party.lua reads your spells),
-- or the ones picked.
function CleanseTypes(a)
	local t = a.trigger
	local types = {}
	if t.cleanse == "pick" then
		for dt in pairs(t.types or {}) do types[dt] = true end
	elseif ns.Party and ns.Party.MyDispelTypes then
		local ok, mine = pcall(ns.Party.MyDispelTypes)
		if ok and type(mine) == "table" then
			for dt in pairs(mine) do types[dt] = true end
		end
	end
	return types
end

-- How far over the holder's top the row of alerts the addon decides reaches, and how far the
-- buff sockets hang under themselves (their name, bar, stacks): the buffs go above both.
local function RowClearance()
	local opt = Opt()
	local over, hang = 0, 0
	for _, a in ipairs(mine) do
		if HasEffect(a, "socket") then
			local size, below = Extent(a, opt.names)
			if D.GameDrawn(a.trigger.kind) then
				hang = math.max(hang, below)
			else
				over = math.max(over, (size - opt.size) / 2)
			end
		end
	end
	return over + hang
end

local function LayoutBox()
	if not box then return end
	box:ClearAllPoints()
	-- Above the row of alerts the addon decides; the client grows it out from the middle.
	box:SetPoint("BOTTOM", holder, "TOP", 0, GAP + RowClearance())
end

local function ApplyBuffs()
	if not HAS_CONTAINERS then return end
	if InCombatLockdown() then
		buffPending = true
		return
	end
	buffPending = nil
	local opt = Opt()
	if not box then
		local ok = pcall(function()
			box = CreateFrame("AuraContainer", "SanctuaryUIAlertBuffs", holder, "CustomAuraContainerTemplate")
			box:SetSize(1, 1)
			box:SetUnit("player")
			box:SetEnabled(true)
		end)
		if not ok then
			box, HAS_CONTAINERS = nil, false
			return
		end
	end
	LayoutBox()
	local wanted = {}
	for i, a in ipairs(mine) do
		if D.GameDrawn(a.trigger.kind) then
			local on = opt.enabled and a.on and not Previewing()
			local cleanse = a.trigger.kind == "cleanse"
			local ids = BuffIDs(a)
			local filters = { includeSpellIDs = ids }
			if cleanse then
				ids = CleanseTypes(a)
				filters = { includeDispelTypes = ids }
			end
			-- A group's filter can't change kind once made: a buff alert turned into a cleanse
			-- one (or back) gets a fresh group under a new key.
			local key = a.id .. (cleanse and ":cleanse" or "")
			wanted[key] = true
			local size = (D.SocketLook(a, opt.size))
			local layout = { elementSpacing = 0, groupSpacing = NameGap(true), elementWidth = size, elementHeight = size, layoutIndex = i }
			if groups[key] == nil then
				local alert = a
				local ok = pcall(box.AddAuraGroup, box, key, cleanse and "HARMFUL" or "HELPFUL", {
					maxFrameCount = 1,
					candidateFilters = filters,
					initializeFrame = function(button)
						local dressed, why = pcall(DressBuffButton, button, alert, (D.SocketLook(alert, Opt().size)))
						if not dressed then ns.Log("alerts: dressing a buff alert failed: %s", tostring(why)) end
					end,
					layout = layout,
				})
				groups[key] = ok and {} or false
			elseif groups[key] then
				pcall(box.SetAuraGroupCandidateFilters, box, key, filters)
				pcall(box.SetAuraGroupLayout, box, key, layout)
			end
			if groups[key] then
				pcall(box.SetAuraGroupEnabled, box, key, on and next(ids) ~= nil)
				-- Buttons already made: their size and name (allowed out of combat).
				local sh = a.show
				local sig = ("%d:%s:%s:%s:%s:%s:%s"):format(size, tostring(sh.time), tostring(sh.count),
					tostring(sh.countSize), tostring(sh.countX), tostring(sh.countY), tostring(opt.names) .. tostring(sh.nameSize))
				pcall(ns.ResizeAuraButtons, box, key, sig, function(button)
					SizeButton(button, size)
					StyleBuffButton(button, a)
				end, groups[key])
			end
		end
	end
	-- Deleted alerts, or another class's: their groups stay made, switched off.
	for id, made in pairs(groups) do
		if made and not wanted[id] then pcall(box.SetAuraGroupEnabled, box, id, false) end
	end
end

---------------------------------------------------------------------------
-- An alert's effects: on the screen (AlertFX.lua), on the globes, the statues, the bars.

local screen -- AlertFX screen on UIParent

-- The globe look an alert's effect asks for, made once per alert, effect and setting.
local function GlobeEffect(a, rt, i, e)
	local look = D.LOOK_BY_KEY[e.look]
	if not look then return nil end
	local color = D.COLORS[a.show.color] or D.COLORS.ice
	local sig = ("%s:%s:%s"):format(e.look, e.globe or "", a.show.color or "")
	rt.globes = rt.globes or {}
	local made = rt.globes[i]
	if made and made.sig == sig then return made end
	if made and ns.GlobeAura and ns.GlobeAura.DropExternal then ns.GlobeAura.DropExternal(made) end
	made = {
		key = "alert:" .. a.id .. ":" .. i, sig = sig,
		look = "radiate", choice = look.choice, storm = look.storm,
		globe = e.globe or look.globe or "power", tint = color.tint, strength = 1,
	}
	rt.globes[i] = made
	return made
end

local function EffectsOn(a, rt, from, untilT)
	local now = GetTime()
	local info = { color = ns.AlertFX.Color(a), label = rt.label or a.name, from = from, untilT = untilT,
		gate = rt.gateOn and rt.gates and rt.gates[2] or nil }
	for i, e in ipairs(a.show.effects) do
		if ns.AlertFX.KINDS[e.kind] then
			info.style = e.style
			screen:Start(a.id, e.kind, info)
		elseif rt.gated then
			-- Faded by a hidden value: these live outside the gate, so they wait.
		elseif e.kind == "globe" and ns.GlobeAura and ns.GlobeAura.SetExternal then
			local g = GlobeEffect(a, rt, i, e)
			if g then ns.GlobeAura.SetExternal(g, true, untilT and math.max(0.5, untilT - now) or nil) end
		elseif e.kind == "statue" and ns.StatueEyes and ns.StatueEyes.Hold then
			ns.StatueEyes.Hold(e.statue, a.id, true)
			rt.statues = rt.statues or {}
			rt.statues[e.statue] = true
		elseif e.kind == "barglow" and ns.ProcGlow.Force and rt.name then
			ns.ProcGlow.Force(rt.name, a.id, true)
			rt.forced = rt.name
		end
	end
end

local function EffectsOff(a, rt)
	screen:StopAll(a.id)
	for _, g in pairs(rt.globes or {}) do
		if g.st and g.st.up then ns.GlobeAura.SetExternal(g, false) end
	end
	for statue in pairs(rt.statues or {}) do
		if ns.StatueEyes and ns.StatueEyes.Hold then ns.StatueEyes.Hold(statue, a.id, false) end
	end
	rt.statues = nil
	if rt.forced then
		ns.ProcGlow.Force(rt.forced, a.id, false)
		rt.forced = nil
	end
end

-- A changed or deleted alert lets go of everything it had on.
local function Release(id)
	local rt = runtime[id]
	if not rt then return end
	if rt.fxOn then
		EffectsOff({ id = id }, rt)
		rt.fxOn = nil
	end
	for _, g in pairs(rt.globes or {}) do
		if ns.GlobeAura and ns.GlobeAura.DropExternal then ns.GlobeAura.DropExternal(g) end
	end
	rt.globes = nil
end

---------------------------------------------------------------------------
-- Every tick.

local shownRow, shownBuffs = {}, {}

-- A row centred on the holder, each socket at its own size, their middles level.
local function Arrange(list, y, gap)
	local total = 0
	for i, f in ipairs(list) do total = total + (f.size or Opt().size) + (i > 1 and gap or 0) end
	local x = -total / 2
	for _, f in ipairs(list) do
		local size = f.size or Opt().size
		f:ClearAllPoints()
		f:SetPoint("CENTER", holder, "CENTER", x + size / 2, y)
		x = x + size + gap
	end
end

local function PreviewWanted(a)
	if previewOne then return a.id == previewOne end
	return a.on
end

-- Whether an alert shows now, and its window: live, or on the preview's loop.
local function State(a, rt, i, now, previewing)
	if previewing then
		if not PreviewWanted(a) then return false end
		local start = now - ((now + i * 0.8) % PREVIEW_LOOP)
		if previewOne then start = previewUntil - PREVIEW_LENGTH - 0.5 end
		if now < start or now - start >= PREVIEW_LENGTH then return false end
		local timed = a.trigger.kind == "reaction" or a.trigger.kind == "cast"
		return true, start, timed and start + PREVIEW_LENGTH or nil
	end
	if D.GameDrawn(a.trigger.kind) then return false end
	local opt = Opt()
	if opt.enabled and a.on and rt.known and Conditions(a) then
		local on, from, untilT = Decide(a, rt, now)
		if on and QuietForBar(rt, a) then on = false end
		return on, from, untilT
	elseif a.trigger.kind == "reaction" or a.trigger.kind == "cast" then
		-- Windows still run out of sight (a condition may come back within them).
		Decide(a, rt, now)
	end
	return false
end

local function Update(now)
	wipe(shownRow)
	wipe(shownBuffs)
	local opt = Opt()
	if previewUntil and now >= previewUntil then
		previewOne, previewUntil = nil, nil
		ApplyBuffs()
	end
	local previewing = Previewing()
	local seenIDs = {}
	for i, a in ipairs(mine) do
		local rt = runtime[a.id]
		seenIDs[a.id] = true
		local isBuff = a.trigger.kind == "buff"
		local gates = Gate(a, rt, previewing)
		rt.gateOn = gates ~= nil
		local on, from, untilT = State(a, rt, i, now, previewing)
		local socket = on and HasEffect(a, "socket")
		local f = (socket or sockets[a.id]) and SocketFor(a.id, a) or nil
		if f then
			local parent = gates and gates[1] or holder
			if f:GetParent() ~= parent then f:SetParent(parent) end
		end
		if socket then
			Show(f, rt, a, from, untilT)
			local badge = opt.stanceHint and rt.stanceIcon and not InStance(a.trigger.stance)
			f.badge:SetShown(badge and true or false)
			if badge then f.badge.icon:SetTexture(rt.stanceIcon) end
			if not f.fading then
				if isBuff then shownBuffs[#shownBuffs + 1] = f else shownRow[#shownRow + 1] = f end
			end
		elseif f then
			Hide(f, now)
		end
		-- Every other effect turns on and off with it, and starts again with a new window.
		local key = on and (tostring(from) .. ":" .. tostring(untilT)) or nil
		if on and (not rt.fxOn or rt.fxKey ~= key) then
			rt.fxOn, rt.fxKey = true, key
			EffectsOn(a, rt, from, untilT)
			if rt.sound and not previewing and not rt.gated then PlaySoundFor(a) end
		elseif not on and rt.fxOn then
			rt.fxOn, rt.fxKey = nil, nil
			EffectsOff(a, rt)
		end
		rt.sound = nil
	end
	-- Sockets and effects of alerts deleted, or of another class.
	for id, f in pairs(sockets) do
		if not seenIDs[id] then Hide(f, now, true) end
	end
	for id in pairs(runtime) do
		if not seenIDs[id] then Release(id) end
	end

	for _, f in pairs(sockets) do
		if f.fading then
			local left = 1 - (now - f.fading) / FADE
			if left <= 0 then
				Hide(f, now, true)
			else
				f:SetAlpha(left)
			end
		end
		if f:IsShown() then
			local style = f.timeStyle
			local numbers = style == "number" or style == "both" or (style == "sweep" and opt.time)
			local left = f.timed and f.untilT and math.max(0, f.untilT - now)
			if left and numbers then
				f.time:SetText(left < 1 and ("%.1f"):format(left) or ("%d"):format(math.ceil(left)))
			else
				f.time:SetText("")
			end
			if left and style == "bar" and f.from then
				f.bar:SetValue(left / math.max(0.01, f.untilT - f.from))
			end
			if f.badge:IsShown() then
				f.badge:SetAlpha(0.7 + 0.3 * math.sin(now * 2 * math.pi / 0.9))
			end
		end
	end
	missingDirty = false
	Arrange(shownRow, 0, NameGap(false))
	-- (Buffs drawn by the addon: only in the preview.)
	local buffY = 0
	for _, f in ipairs(shownBuffs) do buffY = math.max(buffY, (f.size or opt.size) / 2) end
	Arrange(shownBuffs, opt.size / 2 + GAP + RowClearance() + buffY, NameGap(true))
	screen:Update(now)
end

---------------------------------------------------------------------------

-- A character's first visit: its class's seed templates, unless they were turned off in the
-- first version (which had a fixed on/off per skill).
local function Seed()
	local opt = Opt()
	if not myClass or opt.seeded[myClass] then return end
	opt.seeded[myClass] = true
	local old = opt.skills
	for _, t in ipairs(D.TEMPLATES) do
		if t.class == myClass and t.seed and not (type(old) == "table" and old[t.key] == false) then
			local a = D.New(t.key, myClass, opt.list)
			if a then opt.list[#opt.list + 1] = a end
		end
	end
end

function ns.Alerts.Layout()
	if not holder then return end
	local opt = Opt()
	holder:SetSize(opt.size, opt.size)
	for _, f in pairs(sockets) do Size(f, opt.size) end
	holder:ClearAllPoints()
	if opt.moved then
		holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", ns.MovedPoint(holder, opt))
	else
		-- Over your character's head: where the eye already is in a fight.
		holder:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
	end
	LayoutBox()
end

function ns.Alerts.ApplySettings()
	if not holder then return end
	-- Whatever is showing lets go; what should still show comes back on the next tick, as now set.
	for id in pairs(runtime) do Release(id) end
	Prepare()
	ns.Alerts.Layout()
	if not Opt().enabled then
		for _, a in ipairs(mine) do Close(a) end
	end
	ApplyBuffs()
end

function ns.Alerts.UpdateMovers(unlocked)
	if not holder then return end
	holder.globalUnlocked = unlocked
	local show = (unlocked or holder.placing) and Opt().enabled and true or false
	if (holder.unlocked or false) ~= show then
		holder.unlocked = show
		ApplyBuffs()
	end
	ns.Alerts.mover:SetShown(show)
end

-- The Forge's "Move it": only this box's mover (not every frame's), the alerts previewing in
-- it, until it is right-clicked; then the Forge opens again.
function ns.Alerts.PlaceStart()
	if not holder then return end
	if InCombatLockdown() then
		ns.Print("frames can't be moved in combat")
		return false
	end
	holder.placing, holder.reopen = true, true
	ns.Alerts.UpdateMovers(holder.globalUnlocked)
	holder.done:Show()
	ns.Print("drag the Skill alerts box where you want the sockets, then click Done (or press Escape)")
	return true
end

-- Ends placing, however it's asked for: Done, Escape, right-click, combat, the Forge opening.
-- quiet: don't open the Forge again (it is opening already, or combat started).
function ns.Alerts.PlaceDone(quiet)
	if not holder or not holder.placing then return end
	holder.placing = nil
	holder.done:Hide()
	ns.Alerts.UpdateMovers(holder.globalUnlocked)
	local reopen = holder.reopen
	holder.reopen = nil
	if reopen and not quiet and ns.Forge and ns.Forge.Open then ns.Forge.Open() end
end

function ns.Alerts.Placing()
	return holder ~= nil and holder.placing == true
end

-- A dark red plate with a gilt edge and a title-font label: Done and the fit screen's buttons.
local function PlateButton(name, parent, w, label)
	local b = CreateFrame("Button", name, parent)
	b:SetFrameStrata("DIALOG")
	b:SetSize(w, 30)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.32, 0.07, 0.05, 0.95)
	local edge = b:CreateTexture(nil, "BORDER")
	edge:SetPoint("TOPLEFT", -1, 1)
	edge:SetPoint("BOTTOMRIGHT", 1, -1)
	edge:SetColorTexture(0.6, 0.46, 0.22, 1)
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 0.7, 0.35, 0.18)
	hl:SetBlendMode("ADD")
	b.text = b:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(b.text, "title", 14, "")
	b.text:SetPoint("CENTER")
	b.text:SetTextColor(0.94, 0.84, 0.6)
	b.text:SetText(label)
	return b
end

-- The Forge's "Fit to me": a sigil where ground effects believe your feet are. Drag it onto
-- your feet, wheel over it to size it, then Done. Only the ring takes the mouse: the wheel
-- elsewhere still zooms, so you can watch it follow. Saved as Settings alerts.ground, measured
-- at this distance (AlertFX.lua Ground turns it into any distance).
local FIT_ID = "fit"
local GROUND_DEFAULT = { feet = 1.95, scale = 1 }
local fit

local function Ground()
	local opt = Opt()
	if type(opt.ground) ~= "table" then opt.ground = {} end
	local g = opt.ground
	g.feet = tonumber(g.feet) or GROUND_DEFAULT.feet
	g.scale = tonumber(g.scale) or GROUND_DEFAULT.scale
	return g
end

local function Distance()
	return ns.AlertFX.CameraDistance() or ns.AlertFX.REF_DISTANCE
end

local function FitSize(by)
	local g = Ground()
	g.scale = math.max(0.3, math.min(3, g.scale * by))
end

local function BuildFit()
	fit = CreateFrame("Frame", "SanctuaryUIAlertsFit", UIParent)
	fit:SetFrameStrata("DIALOG")
	fit:SetSize(560, 96)
	fit:SetPoint("TOP", UIParent, "TOP", 0, -120)
	local bg = fit:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.05, 0.035, 0.025, 0.86)
	local edge = fit:CreateTexture(nil, "BORDER")
	edge:SetPoint("TOPLEFT", -1, 1)
	edge:SetPoint("BOTTOMRIGHT", 1, -1)
	edge:SetColorTexture(0.45, 0.33, 0.16, 0.9)
	bg:SetDrawLayer("BACKGROUND", 1)
	fit.text = fit:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(fit.text, "body", 14, "")
	fit.text:SetPoint("TOP", 0, -12)
	fit.text:SetWidth(530)
	fit.text:SetTextColor(0.9, 0.82, 0.66)
	local buttons = {
		{ "SMALLER", function() FitSize(1 / 1.08) end },
		{ "BIGGER", function() FitSize(1.08) end },
		{ "RESET", function()
			local g = Ground()
			g.feet, g.scale = GROUND_DEFAULT.feet, GROUND_DEFAULT.scale
		end },
		{ "DONE", function() ns.Alerts.FitDone() end },
	}
	for i, b in ipairs(buttons) do
		local button = PlateButton(nil, fit, 116, b[1])
		button:SetPoint("BOTTOMLEFT", 14 + (i - 1) * 134, 12)
		button:SetScript("OnClick", b[2])
	end
	-- Over the ring: drag it, wheel it. Follows the sigil wherever the camera puts it.
	local grip = CreateFrame("Frame", nil, fit)
	grip:SetFrameStrata("DIALOG")
	grip:EnableMouse(true)
	grip:EnableMouseWheel(true)
	grip:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		local _, y = GetCursorPosition()
		local feet = ns.AlertFX.Ground(screen)
		if not feet then return end
		self.drag = { y = y / UIParent:GetEffectiveScale(), feet = feet }
	end)
	grip:SetScript("OnMouseUp", function(self) self.drag = nil end)
	grip:SetScript("OnMouseWheel", function(_, delta) FitSize(delta > 0 and 1.08 or 1 / 1.08) end)
	fit.grip = grip
	fit:SetScript("OnUpdate", function()
		local item = screen.items[FIT_ID .. ":sigil"]
		local feet = ns.AlertFX.Ground(screen)
		if grip.drag and feet then
			local _, y = GetCursorPosition()
			local to = grip.drag.feet + y / UIParent:GetEffectiveScale() - grip.drag.y
			Ground().feet = math.max(0.05, -to * Distance() / screen:H())
		end
		if item and item.frame and feet then
			grip:ClearAllPoints()
			grip:SetAllPoints(item.frame)
			grip:Show()
			fit.text:SetText("Drag the ring onto your feet and wheel over it to size it. Zoom in and out to check it follows you, then Done.")
		else
			grip:Hide()
			fit.text:SetText("First person: zoom out a little to see the ring.")
		end
	end)
	fit:SetScript("OnHide", function() ns.Alerts.FitDone() end)
	fit:Hide()
	tinsert(UISpecialFrames, "SanctuaryUIAlertsFit")
end

function ns.Alerts.FitStart()
	if not holder or not screen then return false end
	if InCombatLockdown() then
		ns.Print("fitting waits until combat ends")
		return false
	end
	if not fit then BuildFit() end
	Ground()
	fit.fitting, fit.reopen = true, true
	fit:Show()
	screen:Start(FIT_ID, "sigil", { color = { 1, 0.78, 0.42 }, style = "runes" })
	return true
end

-- quiet: don't open the Forge again (combat started, or it is opening already).
function ns.Alerts.FitDone(quiet)
	if not fit or not fit.fitting then return end
	fit.fitting = nil
	fit.grip.drag = nil
	fit:Hide()
	screen:StopAll(FIT_ID, true)
	local reopen = fit.reopen
	fit.reopen = nil
	if reopen and not quiet and ns.Forge and ns.Forge.Open then ns.Forge.Open() end
end

function ns.Alerts.Fitting()
	return fit ~= nil and fit.fitting == true
end

function ns.Alerts.ResetPosition()
	local opt = Opt()
	opt.moved, opt.mx, opt.my = false, 0, 0
	ns.Refresh()
end

-- Session-only: every alert of yours comes and goes on a loop.
function ns.Alerts.SetPreview(on)
	ns.Alerts.preview = on and true or nil
	previewAll = ns.Alerts.preview
	ApplyBuffs()
	ns.Print(on and "skill alert preview on (/sanctuary alerts test again to turn off)" or "skill alert preview off")
end

-- One alert, once, for a few seconds (the editor's Preview button).
function ns.Alerts.PreviewAlert(id)
	previewOne, previewUntil = id, GetTime() + PREVIEW_LENGTH + 0.5
	ApplyBuffs()
end

-- For the options: this class's alerts, in list order.
function ns.Alerts.Mine()
	if not holder then
		local list = {}
		local _, class = UnitClass("player")
		for _, a in ipairs(Opt().list) do
			if type(a) == "table" and (a.class == nil or a.class == class) then list[#list + 1] = a end
		end
		return list
	end
	return mine
end

function ns.Alerts.IconOf(a)
	return IconOf(a, NameOf(a))
end

function ns.Alerts.BuffsSupported()
	return HAS_CONTAINERS and true or false
end

-- How a buff alert's names are getting on: IDs found, names still being looked up, names
-- that matched nothing.
function ns.Alerts.BuffLookup(a)
	if not D then return 0, 0, 0 end
	local ids, looking, unknown = BuffIDs(a)
	local n = 0
	for _ in pairs(ids) do n = n + 1 end
	return n, looking, unknown
end

-- /sanctuary alerts state: what each of your alerts believes right now.
function ns.Alerts.Report()
	local now = GetTime()
	for _, a in ipairs(mine) do
		local rt = runtime[a.id]
		local usable, noPower = ReadUsable(rt.name)
		ns.Print(("%s (%s): on %s, known %s, window %s, usable %s%s, trusted %s"):format(
			a.name, a.trigger.kind, tostring(a.on), tostring(rt.known),
			rt.openUntil and ("%.1fs left"):format(rt.openUntil - now) or "closed",
			usable == nil and "unreadable" or tostring(usable), noPower and " (short of power)" or "",
			tostring(rt.seenUsable and rt.seenUnusable or false)))
	end
end

function ns.Alerts.Init()
	D = ns.AlertData
	-- A /reload after an update doesn't load new files; the game needs a restart first.
	if not D then return end
	HAS_CONTAINERS = HasTemplate("CustomAuraContainerTemplate")
	holder = CreateFrame("Frame", "SanctuaryUIAlerts", UIParent)
	holder:SetFrameStrata("HIGH")
	holder:EnableMouse(false)
	holder:SetSize(64, 64)
	ns.Alerts.holder = holder
	ns.Alerts.mover = ns.MakeMover(holder, "Skill alerts", Opt, "Right-click when it's where you want it.")
	ns.Alerts.mover:HookScript("OnMouseUp", function(_, button)
		if button == "RightButton" then ns.Alerts.PlaceDone() end
	end)
	-- Done, under the box while it's being placed. Escape hides it too (UISpecialFrames).
	local done = PlateButton("SanctuaryUIAlertsDone", UIParent, 120, "DONE")
	done:SetPoint("TOP", holder, "BOTTOM", 0, -34)
	done:SetScript("OnClick", function() ns.Alerts.PlaceDone() end)
	done:SetScript("OnHide", function() ns.Alerts.PlaceDone() end)
	done:Hide()
	holder.done = done
	tinsert(UISpecialFrames, "SanctuaryUIAlertsDone")
	screen = ns.AlertFX.NewScreen(UIParent, holder)
	screen.barGap = LABEL_SPACE + 8
	local opt = Opt()
	opt.list = D.CleanList(opt.list)
	Prepare()
	Seed()
	Prepare()
	ns.Alerts.Layout()
	ApplyBuffs()

	local nextTick = 0
	holder:SetScript("OnUpdate", function()
		local now = GetTime()
		if now < nextTick then return end
		nextTick = now + TICK
		Update(now)
	end)

	local events = CreateFrame("Frame")
	for _, event in ipairs({ "PLAYER_SWING", "COMBAT_TEXT_UPDATE", "PLAYER_TARGET_CHANGED", "PLAYER_DEAD",
		"SPELLS_CHANGED", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
		pcall(events.RegisterEvent, events, event)
	end
	pcall(events.RegisterUnitEvent, events, "UNIT_COMBAT", "player", "target")
	pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
	pcall(events.RegisterUnitEvent, events, "UNIT_AURA", "player")
	-- Your target's casts: only whether it can be interrupted needs them (the rest is read).
	local casts = CreateFrame("Frame")
	for _, event in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_INTERRUPTIBLE",
		"UNIT_SPELLCAST_NOT_INTERRUPTIBLE" }) do
		pcall(casts.RegisterUnitEvent, casts, event, "target")
	end
	casts:SetScript("OnEvent", function(_, event)
		if event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then castLocked = true
		elseif event == "UNIT_SPELLCAST_INTERRUPTIBLE" then castLocked = false
		else castLocked = nil end
	end)
	events:SetScript("OnEvent", function(_, event, a1, a2, a3)
		local now = GetTime()
		if event == "UNIT_COMBAT" then
			if Opt().enabled then OnOutcome(a1, a2, a3, now) end
		elseif event == "PLAYER_SWING" then
			lastSwing = now
		elseif event == "UNIT_AURA" then
			missingDirty = true
		elseif event == "COMBAT_TEXT_UPDATE" then
			-- A reactive skill of yours just lit (which one is secret).
			if a1 == "SPELL_ACTIVE" then
				lastActive = now
				Claim(now)
			end
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			OnCast(a3, now)
		elseif event == "PLAYER_TARGET_CHANGED" then
			castLocked = nil
			for _, a in ipairs(mine) do
				local t = a.trigger
				if (t.kind == "reaction" and (t.outcomes["target:DODGE"] or t.outcomes["target:PARRY"] or t.outcomes["target:BLOCK"]))
					or (t.kind == "cast" and t.targetBound) then
					Close(a)
				end
			end
		elseif event == "PLAYER_DEAD" then
			for _, a in ipairs(mine) do Close(a) end
		elseif event == "PLAYER_REGEN_DISABLED" then
			-- Frames can't move in combat: placing ends, the previews with it.
			ns.Alerts.PlaceDone(true)
			ns.Alerts.FitDone(true)
		elseif event == "PLAYER_REGEN_ENABLED" then
			missingDirty = true
			if buffPending then ApplyBuffs() end
		else
			Prepare()
			if event == "PLAYER_ENTERING_WORLD" then
				Seed()
				Prepare()
				ApplyBuffs()
			end
		end
	end)
end
