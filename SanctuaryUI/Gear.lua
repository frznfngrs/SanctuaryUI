SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Gear = ns.Gear or {}
local Gear = ns.Gear
-- The web side (portal, companion app, shared database) isn't out yet: until it is, nothing in
-- game mentions it, nothing is noted for sharing, and the character export stays hidden.
Gear.ONLINE = false

-- Gear Upgrades: which items are upgrades for this character, by how much, and (with the data
-- addon) where they come from. This file holds it together: the saved state, the weights in use
-- for this character (picked by spec unless you chose some), the worn loadout and its cached
-- comparisons, alts, /sug, and the login lines. GearScore does the maths, GearItems reads items,
-- GearTooltip draws the tooltip line, GearSheet the badges and panel on the character sheet.
--
-- Zero setup: on, with weights picked from your spec and level. Nothing here runs in combat;
-- in combat the tooltip only reads what was worked out before.

local G, Score, P, I, C, Sync = ns.GearStats, ns.GearScore, ns.GearPresets, ns.GearItems, ns.GearChar, ns.GearSync

local state -- { preset, ctx, loadout, rev }
local results = {} -- compare cache: link -> result, for state.rev
local rev = 0
local dirty = true
local lastAuto -- the preset id auto-picked last, to say so when it changes

function Gear.Opt()
	return ns.DB().gear
end

function Gear.SV()
	return Gear.sv
end

function Gear.Enabled()
	return Gear.sv and Gear.Opt().enabled
end

local function Say(fmt, ...)
	ns.Print(("Gear: " .. fmt):format(...))
end
Gear.Say = Say

-- Weights ----------------------------------------------------------------------------------

function Gear.UserPresets()
	return Gear.sv and Sync.Presets(Gear.sv) or {}
end

-- The id chosen for this character: "auto" or a preset id.
function Gear.Choice()
	local id = C.Id(Gear.sv)
	return id and Sync.Value(Gear.sv.activePreset[id]) or "auto"
end

function Gear.Choose(presetId)
	local id = C.Id(Gear.sv)
	if not id then return end
	Sync.Put(Gear.sv, Gear.sv.activePreset, id, presetId or "auto")
	Gear.Invalidate()
end

-- The preset auto-picked for this character from its class, talent tree and level.
function Gear.AutoPreset()
	local class = C.Class()
	if not class then return end
	return P.Pick(class, C.SpecKey(), C.Level(), Gear.Opt().content)
end

function Gear.Preset()
	local choice = Gear.Choice()
	if choice ~= "auto" then
		local p = P.Get(choice, Gear.UserPresets())
		if p then return p, false end
	end
	return Gear.AutoPreset(), true
end

-- The preset as GearScore takes it, with this account's effect ratings and enchant option.
local function ScoringPreset(p)
	local out = P.Copy(p)
	out.options = out.options or {}
	if Gear.Opt().assumeEnchants == false then out.options.assumeEnchants = false end
	out.effectValues = out.effectValues or {}
	for k, v in pairs(Sync.Value(Gear.sv.settings.effectValues) or {}) do
		if out.effectValues[k] == nil then out.effectValues[k] = v end
	end
	return out
end

-- State ------------------------------------------------------------------------------------

function Gear.Invalidate()
	dirty = true
	if Gear.onChange then pcall(Gear.onChange) end
end

-- The worked-out state: { preset, ctx, loadout, rev }, rebuilt when gear, spec, level or
-- weights change (never in combat: the last one stands until combat ends).
function Gear.State()
	if not Gear.sv then return end
	if state and (not dirty or InCombatLockdown()) then return state end
	local preset, auto = Gear.Preset()
	if not preset then return end
	local loadout, complete = C.Loadout()
	local owned = C.BagGear()
	local scoring = ScoringPreset(preset)
	-- What the comparisons depend on: the weights, your level, what you wear. Bags changing
	-- (looting, selling) only refreshes what you own; it doesn't start everything over.
	local links = {}
	for _, s in ipairs(G.SLOTS) do links[#links + 1] = loadout[s.key] and loadout[s.key].link or "-" end
	local sig = table.concat({ tostring(preset.id), ns.GearJSON.Encode({ scoring.stats, scoring.caps, scoring.effectValues, scoring.options }),
		tostring(C.Level()), tostring(Gear.Opt().content), table.concat(links, ";") }, "|")
	dirty = not complete -- an unloaded worn item: try again on the next ask
	if state and state.sig == sig then
		state.ctx.owned = owned
		return state
	end
	rev = rev + 1
	state = { preset = scoring, name = preset.name, id = preset.id, auto = auto, ctx = C.Ctx(preset, owned), loadout = loadout, rev = rev, sig = sig }
	-- damage procs fire per landed attack: your swings (both hands) plus some specials
	local aps = 0
	for _, key in ipairs({ "MAINHAND", "OFFHAND" }) do
		local w = loadout[key] and loadout[key].weapon
		if w and w.speed and w.speed > 0 then aps = aps + 1 / w.speed end
	end
	if aps > 0 then state.ctx.attacksPerSecond = aps + 0.15 end
	results = {}
	if auto and preset.id ~= lastAuto then
		if lastAuto then Say("weights now %s (your talents changed).", preset.name) end
		lastAuto = preset.id
	end
	state.score = Score.LoadoutScore(loadout, state.preset, state.ctx)
	return state
end

local function WornLink(link, st)
	for _, item in pairs(st.loadout) do
		if item.link == link then return true end
	end
end

-- Compare an item link with what's worn. Returns result (GearScore.Compare's, plus .item) or
-- nil and why: "off", "combat" (not worked out yet), "loading", "notgear", "worn", "cantuse",
-- "nowhere".
function Gear.Compare(link, where)
	if not Gear.Enabled() then return nil, "off" end
	local st = Gear.State()
	if not st then return nil, "loading" end
	local hit = results[link]
	if hit then return hit.result, hit.why end
	if InCombatLockdown() then return nil, "combat" end
	local item, notGear = I.Get(link, where)
	if not item then return nil, notGear and "notgear" or "loading" end
	local result, why
	if WornLink(link, st) then
		why = "worn"
	elseif item.cantUse then
		why = "cantuse"
	else
		result = Score.Compare(item, st.loadout, st.preset, st.ctx)
		if result then result.item, result.loadoutBefore = item, st.loadout else why = "nowhere" end
	end
	results[link] = { result = result, why = why }
	return result, why
end

-- The biggest stat swings of a comparison, in words: "+12 Strength, -8 Stamina".
function Gear.Swing(result, max)
	if not result then return end
	local delta = {}
	local function Add(stats, sign)
		for k, v in pairs(stats or {}) do
			if G.BY_KEY[k] and G.BY_KEY[k].group ~= "type" then delta[k] = (delta[k] or 0) + sign * v end
		end
	end
	Add(result.item.stats, 1)
	for _, w in ipairs(result.wornItems or {}) do Add(w.stats, -1) end
	local list = {}
	for k, v in pairs(delta) do
		if math.abs(v) >= 0.5 then list[#list + 1] = { k = k, v = v, w = math.abs(v * ((state and state.preset.stats[k]) or 0.01)) } end
	end
	table.sort(list, function(a, b) return a.w > b.w end)
	local parts = {}
	for i = 1, math.min(max or 3, #list) do
		local s = list[i]
		local label = G.BY_KEY[s.k].label
		local n = s.k == "DAMAGE_PER_SECOND" and ("%.1f"):format(math.abs(s.v)) or tostring(math.floor(math.abs(s.v) + 0.5))
		parts[#parts + 1] = (s.v > 0 and "+" or "-") .. n .. " " .. label
	end
	return #parts > 0 and table.concat(parts, ", ") or nil
end

-- Does this swap reach a cap it didn't before? Returns the cap's label or nil.
function Gear.ReachesCap(result)
	local st = state
	if not (st and result) then return end
	for _, cap in ipairs(st.preset.caps or {}) do
		local before = Score.CapGaps(st.loadout, st.preset, st.ctx)[cap.stat]
		local opts = Score.Options(result.item, st.loadout, st.preset, st.ctx)
		for _, o in ipairs(opts) do
			if table.concat(o.replaced, ",") == table.concat(result.replaced, ",") then
				local after = Score.CapGaps(o.loadout, st.preset, st.ctx)[cap.stat]
				if before and after and before > 0 and after <= 0 then return cap.label or "cap" end
			end
		end
	end
end

-- Alts -------------------------------------------------------------------------------------

-- What a class can wear and wield (armor subclass, weapon subclass). [Forever changed some:
-- Rogues use one-handed axes.] Used only for alts; the current character uses red tooltip lines.
local ARMOR = { WARRIOR = 4, PALADIN = 4, HUNTER = 3, SHAMAN = 3, ROGUE = 2, DRUID = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1 }
local WEAPONS = {
	WARRIOR = { [0] = 1, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 },
	PALADIN = { [0] = 1, 1, 4, 5, 6, 7, 8 },
	HUNTER = { [0] = 1, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 },
	ROGUE = { [0] = 1, 2, 3, 4, 7, 13, 15, 16, 18 },
	PRIEST = { 4, 10, 15, 19 },
	SHAMAN = { [0] = 1, 1, 4, 5, 10, 13, 15 },
	MAGE = { 7, 10, 15, 19 },
	WARLOCK = { 7, 10, 15, 19 },
	DRUID = { 4, 5, 6, 10, 13, 15 },
}
local weaponSet = {}
for class, list in pairs(WEAPONS) do
	weaponSet[class] = {}
	for k, v in pairs(list) do
		if k == 0 then weaponSet[class][0] = true end
		weaponSet[class][v] = true
	end
end
local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }

function Gear.ClassCanUse(class, item)
	if not class or not item then return false end
	if item.classID == 4 then
		local sub = item.subclassID or 0
		if sub == 6 then return SHIELD[class] or false end
		if sub >= 1 and sub <= 4 then return sub <= (ARMOR[class] or 1) end
		return true
	elseif item.classID == 2 then
		return weaponSet[class] and weaponSet[class][item.subclassID] or false
	end
	return true
end

-- Other characters this BoE/unbound item would be an upgrade for: { { name, gain }, ... }.
function Gear.AltUpgrades(link, item)
	local sv = Gear.sv
	if not (sv and Gear.Opt().alts) then return {} end
	item = item or I.Get(link)
	if not item or item.bind == 1 or item.bind == 4 then return {} end
	local me = C.Id(sv)
	local out = {}
	for id, snap in pairs(sv.chars) do
		if id ~= me and snap.class and Gear.ClassCanUse(snap.class, item) and (item.reqLevel or 0) <= (snap.level or 0) + 5 then
			local preset = P.Get(Sync.Value(sv.activePreset[id]) or "auto", Gear.UserPresets())
				or P.Pick(snap.class, snap.specKey, snap.level, Gear.Opt().content)
			if preset then
				local loadout, ok = {}, true
				for slot, e in pairs(snap.equipped or {}) do
					local rec = I.Get(e.link)
					if rec then loadout[slot] = rec else ok = false end
				end
				if ok then
					local ctx = { ratingPerPercent = P.RatingPerPercent(snap.level), sets = I.Sets(), canDualWield = snap.class == "WARRIOR" or snap.class == "ROGUE" or snap.class == "HUNTER" }
					local r = Score.Compare(item, loadout, ScoringPreset(preset), ctx)
					local g = r and (r.slotGain or (r.newSlot and r.delta > 0 and 1))
					if g and g >= (Gear.Opt().arrowMin or 3) / 100 then out[#out + 1] = { name = snap.name or "?", gain = r.slotGain, newSlot = r.newSlot } end
				end
			end
		end
	end
	table.sort(out, function(a, b) return (a.gain or 9) > (b.gain or 9) end)
	return out
end

-- Settings and lifecycle -------------------------------------------------------------------

local events = CreateFrame("Frame")
local pendingRefresh

local function Soon()
	if pendingRefresh then return end
	pendingRefresh = true
	C_Timer.After(0.5, function()
		pendingRefresh = nil
		Gear.Invalidate()
	end)
end

local function Snapshot(bank)
	if not Gear.sv or InCombatLockdown() then return end
	pcall(C.Snapshot, Gear.sv, bank)
end

events:SetScript("OnEvent", function(_, event)
	if not Gear.sv then return end
	if event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" or event == "PLAYER_LEVEL_UP" then
		if event == "PLAYER_LEVEL_UP" then I.Wipe() end
		Soon()
	elseif event == "BANKFRAME_OPENED" then
		C_Timer.After(1, function() Snapshot(C.BankGear()) end)
	elseif event == "PLAYER_REGEN_ENABLED" then
		if dirty then Gear.Invalidate() end
	elseif event == "PLAYER_LOGOUT" then
		Snapshot()
	else -- talents
		Soon()
	end
end)

function Gear.ApplySettings()
	if not Gear.sv then return end
	Gear.Invalidate()
	if ns.GearBags and ns.GearBags.ApplySettings then ns.GearBags.ApplySettings() end
	if ns.GearSheet and ns.GearSheet.ApplySettings then ns.GearSheet.ApplySettings() end
end

local function ApplyInbox()
	local inbox = SanctuaryUIGearInbox
	if type(inbox) ~= "table" then return end
	if inbox.needsUpdate then
		Say("the companion has newer settings than this version understands: update SanctuaryUI.")
		return
	end
	local report = Sync.ApplyInbox(Gear.sv, inbox)
	if #report.applied > 0 then
		local names, seen = {}, {}
		for _, path in ipairs(report.applied) do
			local label = Sync.PathLabel(path)
			if not seen[label] and #names < 3 then seen[label] = true names[#names + 1] = label end
		end
		Say("applied %d change%s from the web (%s%s).%s", #report.applied, #report.applied == 1 and "" or "s", table.concat(names, ", "),
			#report.applied > #names and ", ..." or "", #report.conflicts > 0 and " A conflict is listed under Sync & data, with Undo." or "")
	end
end

function Gear.Init()
	SanctuaryUIGear = Sync.Init(SanctuaryUIGear)
	Gear.sv = SanctuaryUIGear
	pcall(ApplyInbox)
	for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED", "PLAYER_REGEN_ENABLED",
		"PLAYER_LOGOUT", "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "TRAIT_CONFIG_UPDATED", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE" }) do
		pcall(events.RegisterEvent, events, e)
	end
	I.OnLoaded(function() results = {} if Gear.onChange then pcall(Gear.onChange) end end)
	if ns.GearTooltip and ns.GearTooltip.Init then ns.GearTooltip.Init() end
	if ns.GearSheet and ns.GearSheet.Start then ns.GearSheet.Start() end
	if ns.GearBags and ns.GearBags.Init then ns.GearBags.Init() end
	if ns.GearQuest and ns.GearQuest.Init then ns.GearQuest.Init() end
	if ns.GearCapture and ns.GearCapture.Init then ns.GearCapture.Init() end
	C_Timer.After(8, function()
		if InCombatLockdown() then return end
		Snapshot()
		local opt = Gear.Opt()
		if opt.enabled and not opt.welcomed then
			opt.welcomed = true
			local p = Gear.Preset()
			Say("on. Hover any item to see how it compares with yours%s. Your character sheet (C) shows what to get next.", p and (", weighed for " .. p.name) or "")
		end
		if Gear.ONLINE and opt.enabled and opt.contribute and not opt.shareNoticed then
			opt.shareNoticed = true
			Say("it notes anonymous gear data (what drops where, vendor prices, item stats; never names, chat or gold) for the shared database. Only the companion app sends it. Turn it off in /sug > Sync & data or Options > Gear upgrades.")
		end
	end)
end

-- /sug ---------------------------------------------------------------------------------------

local function Help()
	if Gear.ONLINE then
		ns.Print("/sug shows or hides the Upgrades panel beside your character sheet. /sug weights | now | ahead [levels] | range <min> <max> | import | export (this character, for the portal) | export weights | pawn | score <item link> | sync | probe | rate <item link> <value>")
	else
		ns.Print("/sug shows or hides the Upgrades panel beside your character sheet. /sug weights | now | ahead [levels] | range <min> <max> | import | export (your weights) | pawn | score <item link> | rate <item link> <value>")
	end
end

local function ShowString(title, text)
	if ns.GearSheet and ns.GearSheet.ShowText then
		ns.GearSheet.ShowText(title, text)
	else
		ns.Print(title .. ": " .. text)
	end
end

function Gear.Slash(msg)
	msg = msg or ""
	local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	if not Gear.sv then
		ns.Print("Gear Upgrades is new: exit the game and start it again to load it (a /reload can't see new files).")
		return
	end
	if cmd == "" or cmd == "panel" then
		if ns.GearSheet then ns.GearSheet.Toggle() else Help() end
	elseif cmd == "weights" then
		if ns.Options and ns.Options.Open then ns.Options.Open("gear") end
	elseif cmd == "now" or cmd == "ahead" or cmd == "range" then
		local o = Gear.Opt()
		o.levelWindow = cmd
		local a, b = rest:match("^(%d+)%s*%-?%s*(%d*)$")
		if cmd == "ahead" and a then o.levelAhead = math.max(1, math.min(30, tonumber(a))) end
		if cmd == "range" and a and b ~= "" then o.levelMin, o.levelMax = tonumber(a), tonumber(b) end
		Say("showing upgrades %s.", ns.GearPlan.WindowLabel(ns.GearChar.Level(), o))
		if ns.GearSheet then ns.GearSheet.Refresh() end
	elseif cmd == "probe" then
		ns.GearProbe.Run()
		ns.Print("Gear probe written to the log: type /reload, then /sanctuary log (or send WTF's SanctuaryUI.lua).")
	elseif cmd == "score" then
		local st = Gear.State()
		local result, why = Gear.Compare(rest)
		if not st then ns.Print("Gear: no weights yet.") return end
		ns.Print(("Gear: weights %s (%s)%s"):format(st.name or "?", st.id or "?", st.auto and ", picked for your spec" or ""))
		if not result then ns.Print("Gear: no comparison (" .. tostring(why) .. ").") return end
		local item = result.item
		local value, unrated, unknown = Score.ItemValue(item, st.preset, result.replaced[1], st.ctx)
		ns.Print(("Gear: %s scores %.2f%s vs %s; change %+.2f, slot %s, overall %s"):format(item.name, value, unrated and " (+?)" or "",
			#result.wornItems > 0 and result.wornItems[1].name or "empty", result.delta, Score.FormatGain(result.slotGain) or "new slot",
			Score.FormatGain(result.overallGain) or "-"))
		local parts = {}
		for k, v in pairs(item.stats) do
			local w = st.preset.stats[k] or 0
			parts[#parts + 1] = ("%s %s x %s"):format(k, tostring(v), tostring(w))
		end
		table.sort(parts)
		ns.Print("Gear: " .. table.concat(parts, ", "))
		if unknown then ns.Print("Gear: stats with no weight we know: " .. table.concat(unknown, ", ")) end
		ns.Log("gear score: %s %s delta %.3f", item.name, tostring(item.id), result.delta)
	elseif cmd == "export" then
		if rest:lower():find("^weight") or not Gear.ONLINE then
			local p = Gear.Preset()
			if not p then return end
			local s, err = Sync.ExportPreset(p)
			ShowString("Your weights as a string", s or err)
		else
			local s, err = Gear.ExportCharacter()
			ShowString("This character, for sanctuary.umacorp.org (paste it on the front page)", s or err)
		end
	elseif cmd == "pawn" then
		local p = Gear.Preset()
		if p then ShowString("Your weights as a Pawn scale", (P.ToPawn(p, p.name, C.Class() and C.Class():sub(1, 1) .. C.Class():sub(2):lower()))) end
	elseif cmd == "import" then
		if rest ~= "" then
			local ok, text = Gear.Import(rest)
			ns.Print("Gear: " .. text)
		elseif ns.Options and ns.Options.Open then
			ns.Options.Open("gear")
		end
	elseif cmd == "rate" then
		local link, value = rest:match("^(.-)%s+(%-?[%d%.]+)$")
		local id = link and tonumber(link:match("item:(%d+)"))
		if not id then ns.Print("Gear: /sug rate <item link> <how many points of your main stat it is worth>") return end
		Gear.RateEffect(id, tonumber(value))
		ns.Print(("Gear: that item's effect now counts as %s."):format(value))
	elseif cmd == "sync" then
		local sv = Gear.sv
		local inbox = SanctuaryUIGearInbox
		ns.Print(("Gear: applied web rev %d%s. Companion: %s. Waiting to send: %s. Conflicts: %d."):format(sv.sync.appliedRev or 0,
			sv.sync.lastInboxAt and (" (" .. date("%d %b %H:%M", sv.sync.lastInboxAt) .. ")") or "",
			type(inbox) == "table" and inbox.generatedAt and ("last wrote " .. date("%d %b %H:%M", inbox.generatedAt)) or "not seen",
			sv.outbox.pending and "yes (saved on /reload or logout)" or "no", #sv.sync.conflicts))
	else
		Help()
	end
end

-- This character as a string for the portal (sanctuary-gear docs/contracts.md section 2):
-- { v = 1, kind = "character", character = snapshot, items = { [id] = { stats, speed, inv } } }.
-- items carries the game's own stats for what you wear and carry, so the portal can score items
-- its data has no stats for. No gold, no realm, no account; only what's needed to plan.
local INV_ID = {}
for id, loc in pairs(ns.GearSources.INV) do INV_ID[loc] = id end

function Gear.ExportCharacter()
	local sv = Gear.sv
	if InCombatLockdown() then return nil, "not in combat" end
	local snap = C.Snapshot(sv)
	if not snap then return nil, "your character hasn't loaded yet" end
	local ch = {}
	for k, v in pairs(snap) do ch[k] = v end
	ch.name = ch.name and ch.name:match("^[^-]+") or ch.name
	local profs = {}
	for line, pr in pairs(C.Professions()) do profs[tostring(line)] = pr.rank end
	ch.professions = profs
	local ctx = C.Ctx(Gear.Preset())
	ch.ratings = { nonGear = ctx.nonGear }
	ch.presetId = Gear.Choice()
	local items = {}
	local function Add(link)
		local rec = link and I.Get(link)
		if rec and not items[tostring(rec.id)] then
			local stats = {}
			for k, v in pairs(rec.stats) do if not k:find("^IS_") then stats[k] = v end end
			items[tostring(rec.id)] = { stats = stats, speed = rec.weapon and rec.weapon.speed or nil, inv = INV_ID[rec.equipLoc] }
		end
	end
	for _, e in pairs(snap.equipped or {}) do Add(e.link) end
	for _, list in ipairs({ snap.bags or {}, snap.bank or {} }) do
		for _, st in ipairs(list) do Add(st.link) end
	end
	-- links stay home: the portal only needs ids
	local function Strip(list)
		local out = ns.GearJSON.Array({})
		for i, st in ipairs(list or {}) do out[i] = { itemId = st.itemId, n = st.n } end
		return out
	end
	ch.bags, ch.bank = Strip(snap.bags), snap.bank and Strip(snap.bank) or nil
	return Sync.Encode({ v = 1, kind = "character", character = ch, items = items })
end

-- Rate an item's unscored effect, in points of the preset's scale (main stat = 1).
function Gear.RateEffect(itemId, value)
	local sv = Gear.sv
	local all = P.Copy(Sync.Value(sv.settings.effectValues) or {})
	all["i" .. itemId] = value
	Sync.SetSetting(sv, "effectValues", all)
	Gear.Invalidate()
end

-- Import a !SUG1! string or a Pawn tag as one of your presets. Returns ok, message.
function Gear.Import(text)
	local sv = Gear.sv
	local taken = {}
	for _, p in pairs(Gear.UserPresets()) do taken[p.name] = true end
	local preset
	if type(text) == "string" and text:find("^%s*%(%s*Pawn") then
		local scale, err = P.ParsePawn(text)
		if not scale then return false, err end
		preset = { name = scale.name, stats = scale.stats, class = C.Class(), caps = {}, source = { kind = "user", name = "Imported Pawn scale" } }
		if #scale.ignored > 0 then Say("ignored Pawn stats we don't use: %s", table.concat(scale.ignored, ", ")) end
	else
		local payload, err = Sync.Decode(text)
		if not payload then return false, err end
		if payload.kind ~= "preset" then return false, "that string holds " .. tostring(payload.kind) .. ", not weights" end
		preset = Sync.CleanPreset(payload.preset)
		if not preset then return false, "the string has no weights in it" end
		preset.source = { kind = "user", name = "Imported" }
	end
	preset.name = P.UniqueName(preset.name, taken)
	preset.id = "user:" .. C.NewId()
	preset.class = preset.class or C.Class()
	Sync.SavePreset(sv, preset)
	Gear.Choose(preset.id)
	return true, ("imported \"%s\" and switched to it."):format(preset.name)
end

SLASH_SANCTUARYGEAR1 = "/sug"
SLASH_SANCTUARYGEAR2 = "/upgrades"
SlashCmdList.SANCTUARYGEAR = function(msg) Gear.Slash(msg) end
