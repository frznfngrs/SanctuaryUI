SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearPlan = ns.GearPlan or {}
local Plan = ns.GearPlan

-- What to get first (spec 8.8-8.9): every way to get every upgrade becomes an option with an
-- effort in hours (and gold), ranked by gain per hour into Now / Soon / Later, with the reason
-- in words; the shopping list grouped by where to go; "tonight" = the places that cover most.
--
-- The effort maths (Plan.Option, Plan.Value, Plan.Tier) uses no WoW API, so it runs in plain
-- Lua; the job that ranks every candidate (Plan.Start) works a few milliseconds per frame.

local G = ns.GearStats

Plan.K = {
	minHours = 0.25, -- value divides by at least this
	vendorHours = 0.1, -- walk to a vendor
	ahHours = 0.15, -- shop the auction house
	questStepHours = 0.2, -- 12 minutes a quest step
	dungeonMinutes = 40, -- one 5-man run
	raidMinutes = 60, -- the part of a raid night that boss takes
	craftHours = 0.5, -- gather and make, when you have the skill
	crafterHours = 2, -- find someone with the skill, gather what they need
	openWorldKills = 60, -- named / elite mobs an hour
	priorStrength = 20, -- Beta prior weight (forever-db's "after 20 kills the Forever rate wins")
	guessBoss = 0.1, -- a boss drop with no rate known: 1 in 10, marked Guess
	share = { solo = { dungeon = 1, raid = 1 }, guild = { dungeon = 0.6, raid = 0.4 }, pug = { dungeon = 0.3, raid = 0.3 } },
	nowHours = 1, soonHours = 10,
	defaultGoldPerHour = 40, -- placeholder until the data carries an estimate [UNVERIFIED]
}

local function Round(x, step)
	return math.floor(x / step + 0.5) * step
end

-- The chance to get the item from one try at a source, after loot rules: p, share, confidence.
local function Chance(s, playstyle)
	local K = Plan.K
	local p, conf = s.chance, s.chance and "data" or nil
	if not p and s.kind == "drop" and s.boss then p, conf = K.guessBoss, "guess" end
	if not p then return end
	local share = 1
	if s.place then
		local row = K.share[playstyle or "guild"] or K.share.guild
		share = s.place.raid and row.raid or row.dungeon
	end
	return p, share, conf
end

-- One way to get an item: { source, hours, gold (copper), weeks, plannable, label, confidence }.
function Plan.Option(s, opts)
	opts = opts or {}
	local K = Plan.K
	local o = { source = s, hours = nil, gold = 0, plannable = true }
	if s.kind == "vendor" then
		local price = s.price or opts.buy
		if not price or price <= 0 then
			o.plannable, o.label = false, "Vendor: tokens or marks"
			return o
		end
		o.hours, o.gold, o.label = K.vendorHours, price, "Buy: " .. Plan.Money(price)
	elseif s.kind == "quest" then
		o.hours = (s.quest.steps or 1) * K.questStepHours
		o.label = ("Quest: %d step%s"):format(s.quest.steps or 1, (s.quest.steps or 1) == 1 and "" or "s")
	elseif s.kind == "craft" then
		local mine = opts.professions and s.recipe.skill and opts.professions[s.recipe.skill]
		local what = s.recipe.skillName and (s.recipe.skillName .. (s.recipe.rank and (" " .. s.recipe.rank) or "")) or "a profession"
		if mine and (mine.rank or 0) >= (s.recipe.rank or 0) then
			o.hours, o.label = K.craftHours, "Craft: " .. what
		else
			-- not your craft, or not yet: find a crafter (or skill up)
			o.hours, o.label = K.crafterHours, "Ask a crafter: " .. what
		end
	elseif s.kind == "drop" or s.kind == "object" or s.kind == "container" then
		local p, share, conf = Chance(s, opts.playstyle)
		if not p or p <= 0 then
			o.plannable, o.label = false, "Drop rate unknown"
			return o
		end
		o.confidence = conf
		local tries = 1 / (p * share)
		if s.place then
			local minutes = s.place.raid and K.raidMinutes or K.dungeonMinutes
			o.hours = tries * minutes / 60
			if s.place.raid then o.weeks = math.ceil(tries) end
			o.runs = tries
			o.label = s.place.raid and ("~%d week%s"):format(o.weeks, o.weeks == 1 and "" or "s") or ("~" .. Plan.Hours(o.hours))
		else
			o.hours = tries / K.openWorldKills
			o.label = "~" .. Plan.Hours(o.hours)
		end
	elseif s.kind == "world" then
		o.plannable, o.label = false, "Random world drop"
		return o
	else
		o.plannable = false
		return o
	end
	return o
end

-- Gain per hour (gold counted as time at goldPerHour, for ranking only). gain: a fraction.
function Plan.Value(gain, o, goldPerHour)
	if not o.plannable then return 0 end
	local hours = o.hours or 0
	if (o.gold or 0) > 0 then hours = hours + o.gold / 10000 / (goldPerHour or Plan.K.defaultGoldPerHour) end
	return (gain or 0) * 100 / math.max(hours, Plan.K.minHours)
end

function Plan.Tier(o, money)
	if not o.plannable then return "later" end
	if (o.hours or 0) <= Plan.K.nowHours and (o.gold or 0) <= (money or math.huge) then return "now" end
	if (o.hours or 0) <= Plan.K.soonHours then return "soon" end
	return "later"
end

-- "15 min", "1.5 h", "12 h"
function Plan.Hours(h)
	if h < 1 then return ("%d min"):format(math.max(5, Round(h * 60, 5))) end
	if h < 10 then return ("%.1f h"):format(h) end
	return ("%d h"):format(math.floor(h + 0.5))
end

function Plan.Money(copper)
	copper = math.floor(copper or 0)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	if g > 0 then return ("%dg%s"):format(g, s > 0 and (" " .. s .. "s") or "") end
	if s > 0 then return ("%ds"):format(s) end
	return ("%dc"):format(c)
end

-- Where a source sends you, for grouping the shopping list: key, title.
function Plan.Destination(s)
	if s.kind == "drop" and s.place then return "place:" .. s.place.id, s.place.name end
	if s.kind == "drop" then return "npc:" .. (s.npc.id or 0), s.npc.name end
	if s.kind == "vendor" then return "vendor:" .. (s.npc.id or 0), s.npc.name .. " (vendor)" end
	if s.kind == "quest" then return "quests", "Quests" end
	if s.kind == "craft" then return "craft:" .. (s.recipe.skill or 0), (s.recipe.skillName or "Crafting") .. " (craft)" end
	if s.kind == "ah" then return "ah", "Auction house" end
	return "other", "Elsewhere"
end

-- A source in one line: "Drops from Emperor Dagran Thaurissan, Blackrock Depths — about 1 in 5".
function Plan.SourceLine(s)
	if s.kind == "drop" then
		local where = s.place and (", " .. s.place.name) or ""
		local odds = s.chance and (" - about 1 in " .. math.max(1, math.floor(1 / s.chance + 0.5))) or (s.boss and " - rate unknown (guess 1 in 10)" or "")
		return ("Drops from %s%s%s"):format(s.npc.name, where, odds)
	elseif s.kind == "vendor" then
		return ("Sold by %s%s"):format(s.npc.name, s.price and (" for " .. Plan.Money(s.price)) or "")
	elseif s.kind == "quest" then
		return ("Quest: %s%s%s"):format(s.quest.title, s.quest.minLevel and s.quest.minLevel > 0 and (" (level " .. s.quest.minLevel .. ")") or "", s.choice and ", one of the rewards" or "")
	elseif s.kind == "craft" then
		return ("Crafted with %s%s"):format(s.recipe.skillName or "a profession", s.recipe.rank and (" " .. s.recipe.rank) or "")
	elseif s.kind == "object" or s.kind == "container" then
		return "Found in a chest or container" .. (s.chance and (" - about 1 in " .. math.floor(1 / s.chance + 0.5)) or "")
	elseif s.kind == "world" then
		return "A random drop anywhere from level " .. tostring(s.minLevel)
	end
	return "Elsewhere"
end

Plan.K.repHours = 20 -- a reputation you don't have yet: a long grind, marked Later [placeholder]

-- What the item itself asks of you, on top of the source: rank (can't plan), reputation (a
-- grind), level (later).
function Plan.Requirements(o, item, level)
	if not item or not o.plannable then return o end
	if item.needsRank then
		o.plannable, o.label = false, "Needs a PvP rank"
	elseif item.needsRep then
		o.hours = (o.hours or 0) + Plan.K.repHours
		o.label = ("Needs %s %s"):format(item.needsRep.standing, item.needsRep.faction)
	end
	return o
end

-- The best option for one upgrade, of all its sources. Returns option (with .value, .tier).
function Plan.Best(gain, sources, opts, item)
	local best
	for _, s in ipairs(sources) do
		if s.otherSide or (s.open == false and not (opts and opts.showFuture)) or not Plan.Reachable(s, opts and opts.maxLevel) then
			-- a raid that isn't open on Forever yet (or a quest that needs one): not a way to get it today
		else
		local o = Plan.Requirements(Plan.Option(s, opts), item)
		o.value = Plan.Value(gain, o, opts and opts.goldPerHour)
		o.tier = Plan.Tier(o, opts and opts.money)
		if not best or o.value > best.value then best = o end
		end
	end
	return best
end

-- Can any source be used today (its raid open)? Returns true, or false and the first opening date.
function Plan.Available(sources)
	local soonest
	for _, s in ipairs(sources) do
		if s.open ~= false then return true end
		local opens = (s.place and s.place.opens) or (s.gate and s.gate.opens)
		if opens and opens ~= "unannounced" and (not soonest or opens < soonest) then soonest = opens end
	end
	return #sources == 0, soonest
end

-- Why, in words, from the numbers.
function Plan.Why(entry)
	local o = entry.option
	if not o or not o.plannable then return "We can't plan for this one: " .. (o and o.label or "no known source") .. "." end
	local gain = ns.GearScore.FormatGain(entry.overallGain or entry.slotGain) or "an upgrade"
	if entry.atLevel then gain = gain .. (" from level %d"):format(entry.atLevel) end
	if o.tier == "now" then return ("Quick: %s overall for about %s."):format(gain, Plan.Hours(o.hours or 0)) end
	if o.weeks then return ("%s overall, but raid lockouts make it about %d week%s."):format(gain, o.weeks, o.weeks == 1 and "" or "s") end
	return ("%s overall for about %s."):format(gain, Plan.Hours(o.hours or 0))
end

-- The level window (Options > Gear upgrades, or the panel's "Showing" line): which items and
-- sources count. "now": what you can wear at your level from places your level can do; "ahead":
-- up to levelAhead levels above you; "range": levelMin..levelMax. Returns min, max required level.
function Plan.Window(level, opt)
	opt = opt or {}
	local mode = opt.levelWindow or "now"
	if mode == "ahead" then return 1, math.min(60, level + (opt.levelAhead or 5)) end
	if mode == "range" then
		local lo, hi = opt.levelMin or 1, opt.levelMax or 60
		if hi < lo then lo, hi = hi, lo end
		return lo, hi
	end
	return 1, level
end

function Plan.WindowLabel(level, opt)
	local lo, hi = Plan.Window(level, opt)
	local mode = (opt or {}).levelWindow or "now"
	if mode == "ahead" then return ("for levels up to %d"):format(hi) end
	if mode == "range" then return ("for levels %d-%d"):format(lo, hi) end
	return ("usable now (level %d)"):format(level)
end

function Plan.AnyReachable(sources, maxLevel)
	for _, s in ipairs(sources) do
		if s.open ~= false and Plan.Reachable(s, maxLevel) then return true end
	end
	return false
end

-- Can your level (or the window's top) reach this source? Quests by their level, drops by the
-- mob's (three over is still fair game in a group).
function Plan.Reachable(s, maxLevel)
	if not maxLevel then return true end
	if s.kind == "quest" and s.quest and (s.quest.minLevel or 0) > maxLevel then return false end
	if s.kind == "drop" and s.npc and (s.npc.minLv or 0) > maxLevel + 3 then return false end
	if s.kind == "world" and (s.minLevel or 0) > maxLevel then return false end
	return true
end

-- The ranking job --------------------------------------------------------------------------
-- Plan.results = { done, slots = { SLOT = { entries } }, top = { entries } } where an entry is
-- { id, item, result (GearScore.Compare's), sources, option, slotGain, overallGain, why }.

Plan.results = nil
local job

local function Budget()
	return debugprofilestop and debugprofilestop() or (GetTime() * 1000)
end

function Plan.Start(onDone)
	local Gear, Src, Score = ns.Gear, ns.GearSources, ns.GearScore
	local st = Gear.State()
	local d = Src.Load()
	if not (st and d) then return false end
	local level = ns.GearChar.Level()
	local opt = Gear.Opt()
	local lo, hi = Plan.Window(level, opt)
	local mySide = Src.MySide()
	local ids = {}
	for id, r in pairs(d.items) do
		local req = r[4] or 0
		-- r[16]: the item belongs to one side (race, or a side's reputation): not the other's
		if req >= lo and req <= hi and not (mySide and r[16] and r[16] ~= mySide) then ids[#ids + 1] = id end
	end
	table.sort(ids)
	local worn = {}
	for _, item in pairs(st.loadout) do worn[item.id] = true end
	job = { ids = ids, i = 0, slots = {}, all = {}, unknown = 0, rev = st.rev, level = level, onDone = onDone, window = { lo, hi } }
	-- the last ranking stays up (Plan.results) while the new one is worked out (Plan.building)
	Plan.building = { done = false, progress = 0, slots = job.slots, top = {}, rev = st.rev, window = lo .. "-" .. hi }
	if not Plan.results then Plan.results = Plan.building end
	local money = GetMoney and GetMoney() or nil
	local opts = { maxLevel = hi, professions = ns.GearChar.Professions(), showFuture = opt.showFuture, playstyle = opt.playstyle, goldPerHour = (opt.goldPerHour or 0) > 0 and opt.goldPerHour or nil, money = money and not ns.Secret(money) and money or nil }
	local frame = Plan.frame or CreateFrame("Frame")
	Plan.frame = frame
	frame:SetScript("OnUpdate", function()
		if InCombatLockdown() then return end
		local t0 = Budget()
		while job.i < #job.ids and Budget() - t0 < 2 do
			job.i = job.i + 1
			local id = job.ids[job.i]
			if not worn[id] then
				local rec, from = Src.Record(id)
				if not rec then
					Src.Want(id)
					job.unknown = job.unknown + 1
				-- the game's own required level wins over the data's (new Forever loot ships with a guess)
				elseif not rec.cantUse and (rec.reqLevel or 0) <= hi and Gear.ClassCanUse(ns.GearChar.Class(), rec) then
					local r = Score.Compare(rec, st.loadout, st.preset, st.ctx)
					if r and r.delta > Score.EPS then
						local sources = Src.Sources(id)
						local available, opens = Plan.Available(sources)
						local e = { id = id, item = rec, from = from, result = r, sources = sources, slotGain = r.slotGain, overallGain = r.overallGain,
							atLevel = (rec.reqLevel or 0) > level and rec.reqLevel or nil, opens = opens }
						local info = Src.Info(id)
						opts.buy = info and info.buy
						e.option = Plan.Best(r.overallGain or r.slotGain or 0, sources, opts, rec)
						e.why = Plan.Why(e)
						local slot = r.replaced[1]
						job.slots[slot] = job.slots[slot] or {}
						table.insert(job.slots[slot], e)
						-- in the list when some source is open and within reach of the window
						-- (Best skips sources that are shut or out of reach: no option means none is usable)
						e.future = e.option == nil or (not available and not opt.showFuture)
						if not e.future then job.all[#job.all + 1] = e end
					end
				end
			end
		end
		Plan.building.progress = #job.ids > 0 and job.i / #job.ids or 1
		if job.i >= #job.ids then
			frame:SetScript("OnUpdate", nil)
			Plan.Finish()
			Src.Pump()
			if job.onDone then pcall(job.onDone) end
		end
	end)
	return true
end

local function ByGain(a, b)
	return (a.overallGain or 0) > (b.overallGain or 0)
end

function Plan.Sort(list, mode)
	if mode == "biggest" then
		table.sort(list, ByGain)
	elseif mode == "easiest" then
		table.sort(list, function(a, b)
			local ha, hb = a.option and a.option.plannable and a.option.hours or math.huge, b.option and b.option.plannable and b.option.hours or math.huge
			if ha ~= hb then return ha < hb end
			return ByGain(a, b)
		end)
	else
		table.sort(list, function(a, b)
			local va, vb = a.option and a.option.value or 0, b.option and b.option.value or 0
			if va ~= vb then return va > vb end
			return ByGain(a, b)
		end)
	end
	return list
end

-- The data addon's compact tables seen in the bundle's shape, for GearPlanModel (the port of
-- the portal's plan.ts): items/sources/npcs/quests/places/recipes by string id, built on demand.
local function Lazy(fn)
	return setmetatable({}, { __index = function(t, k)
		local v = fn(k)
		if v ~= nil then rawset(t, k, v) end
		return v
	end })
end

function Plan.DataView(d)
	local Src = ns.GearSources
	local function N(k) return tonumber(k) end
	return {
		items = Lazy(function(k)
			local r = d.items[N(k)]
			if not r then return end
			return { name = r[1], quality = r[2], reqLevel = r[4], bind = r[8], minRep = r[13], pvpRank = r[14], buy = r[15], side = r[16] }
		end),
		sources = Lazy(function(k) return d.src[N(k)] end),
		npcs = Lazy(function(k)
			local n = d.npc[N(k)]
			if not n then return end
			return { name = n[1], minLv = n[2], maxLv = n[3], rank = n[4], place = n[5], side = n[6] }
		end),
		quests = Lazy(function(k)
			local q = d.quest[N(k)]
			if not q then return end
			return { title = q[1], level = q[2], minLevel = q[3], steps = q[4], giver = q[5] }
		end),
		places = Lazy(function(k)
			local pl = d.place[N(k)]
			if not pl then return end
			return { name = pl[1], raid = pl[2] and true or false, size = pl[3], opens = pl[4] }
		end),
		recipes = Lazy(function(k)
			local r = d.recipe[N(k)]
			if not r then return end
			return { out = r[1], skill = r[2], rank = r[3], reagents = r[4], taughtBy = r[5] }
		end),
		factions = Lazy(function(k)
			local _, name = ns.GearChar.Standing(N(k))
			local n = ns.GearSources.FactionName(N(k), name)
			return n ~= "reputation" and n or nil
		end),
		ah = type(SanctuaryUIGearInbox) == "table" and SanctuaryUIGearInbox.ah or nil,
	}
end

function Plan.CharView()
	local C = ns.GearChar
	local _, _, classId = UnitClass("player")
	local money = GetMoney and GetMoney()
	local profs = {}
	for line, pr in pairs(C.Professions()) do profs[tostring(line)] = pr.rank end
	return {
		level = C.Level(), classId = (classId and not ns.Secret(classId)) and classId or nil, faction = ns.GearSources.MySide(),
		gold = (money and not ns.Secret(money)) and money or nil, professions = profs,
		reps = Lazy(function(k) local st = C.Standing(tonumber(k)) return st end),
	}
end

function Plan.StyleView(opt)
	return {
		group = opt.playstyle or "guild", goldPerHour = (opt.goldPerHour or 0) > 0 and opt.goldPerHour * 10000 or nil, raids = true,
		showFuture = opt.showFuture, today = date("%Y-%m-%d"), levelMode = opt.levelWindow or "now", levelAhead = opt.levelAhead,
		levelMin = opt.levelMin, levelMax = opt.levelMax, maxPhase = 0,
	}
end

function Plan.Finish()
	-- rank with the shared planner (GearPlanModel, the port of the portal's plan.ts)
	local M = ns.GearPlanModel
	local d = ns.GearSources.Load()
	if M and d then
		local view = Plan.DataView(d)
		local cands, byId = {}, {}
		for _, list in pairs(job.slots) do
			for _, e in ipairs(list) do
				if not byId[e.id] and not (e.item.needsRank) then
					byId[e.id] = e
					cands[#cands + 1] = { itemId = e.id, gain = e.overallGain or 0, slotGain = e.slotGain, slot = e.result.replaced[1], unrated = e.result.unrated }
				end
			end
		end
		table.sort(cands, function(a, b) return a.itemId < b.itemId end)
		local charView, style = Plan.CharView(), Plan.StyleView(ns.Gear.Opt())
		local r = M.plan(cands, view, charView, style, Plan.mode or "value")
		Plan.model = { view = view, char = charView, style = style }
		local slots, all = {}, {}
		for _, me in ipairs(r.entries) do
			local e = byId[me.itemId]
			e.model, e.best, e.tier, e.why, e.value, e.atLevel = me, me.best, me.tier, me.why, me.value, me.atLevel
			e.option = { label = me.best.effort, line = me.best.label, filter = me.best.filter, plannable = true, hours = me.best.hours, source = nil }
			e.future = nil
			all[#all + 1] = e
			local slot = e.result.replaced[1]
			slots[slot] = slots[slot] or {}
			table.insert(slots[slot], e)
		end
		job.slots, job.all = slots, all
		Plan.building.slots = slots
		Plan.building.tonight = M.tonight(r.entries, 3, 10)
	end
	for _, list in pairs(job.slots) do Plan.Sort(list, "biggest") end
	local recheck = Plan.results and Plan.results.recheckOf
	Plan.results = Plan.building
	Plan.building = nil
	Plan.results.top = job.all -- (already in the planner's order)
	-- the top picks scored from data: ask the game for them, so red tooltip lines (reputation,
	-- rank, class) and server-added stats count on the next ranking
	-- (once per gear and weights: a recheck's own ranking doesn't ask again)
	if recheck ~= Plan.results.rev then
		Plan.results.recheckOf = Plan.results.rev
		local asked = 0
		for i, e in ipairs(Plan.results.top) do
			if i > 30 then break end
			if e.from == "data" then ns.GearSources.Want(e.id) asked = asked + 1 end
		end
		Plan.results.wantRecheck = asked > 0
	else
		Plan.results.recheckOf = recheck
	end
	Plan.results.done = true
	Plan.results.unknown = job.unknown
end

function Plan.Stale()
	local st = ns.Gear.State()
	local cur = Plan.building or Plan.results
	if not cur or not st or cur.rev ~= st.rev then return true end
	if Plan.building then
		local lo, hi = Plan.Window(ns.GearChar.Level(), ns.Gear.Opt())
		return Plan.building.window ~= lo .. "-" .. hi
	end
	local lo, hi = Plan.Window(ns.GearChar.Level(), ns.Gear.Opt())
	return Plan.results.window ~= lo .. "-" .. hi
end

-- Shopping list -----------------------------------------------------------------------------

function Plan.EntryId(charId, itemId)
	return charId .. ":" .. itemId
end

-- Add an upgrade to the shopping list (state "want").
-- shown: the way to get it the pane showed (a planner option), so the list says the same.
function Plan.Add(e, shown)
	local Gear, Sync = ns.Gear, ns.GearSync
	local sv = Gear.SV()
	local charId = ns.GearChar.Id(sv)
	if not charId then return end
	local key, _ = e.option and e.option.source and Plan.Destination(e.option.source)
	Sync.Put(sv, sv.shopping, Plan.EntryId(charId, e.id), { state = "want", addedBy = "user", itemId = e.id, charId = charId,
		gain = e.overallGain, dest = key, name = e.item and e.item.name, line = shown and shown.label or (e.option and e.option.line) })
end

function Plan.SetState(entryId, state)
	local sv = ns.Gear.SV()
	local cur = ns.GearSync.Value(sv.shopping[entryId])
	if not cur then return end
	local v = {}
	for k, x in pairs(cur) do v[k] = x end
	v.state = state
	ns.GearSync.Put(sv, sv.shopping, entryId, v)
end

-- This character's list, grouped by destination: { { key, title, entries = { { id, entry, value, sources } } } }.
function Plan.Shopping()
	local Gear, Sync, Src = ns.Gear, ns.GearSync, ns.GearSources
	local sv = Gear.SV()
	local charId = ns.GearChar.Id(sv)
	local groups, byKey = {}, {}
	for entryId, f in pairs(sv and sv.shopping or {}) do
		local v = Sync.Value(f)
		if v and v.charId == charId and v.state ~= "skipped" then
			local sources = Src.Sources(v.itemId)
			local dest, title = "other", "Elsewhere"
			if sources[1] then
				local best = Plan.Best(v.gain or 0, sources, { playstyle = Gear.Opt().playstyle })
				local fallback = sources[1]
				for _, src in ipairs(sources) do
					if not src.otherSide then fallback = src break end
				end
				dest, title = Plan.Destination(best and best.source or fallback)
			end
			local g = byKey[dest]
			if not g then
				g = { key = dest, title = title, entries = {} }
				byKey[dest] = g
				groups[#groups + 1] = g
			end
			table.insert(g.entries, { entryId = entryId, value = v, sources = sources })
		end
	end
	table.sort(groups, function(a, b) return #a.entries > #b.entries end)
	return groups
end

-- Tick what's now worn or in the bags.
function Plan.AutoTick()
	local Gear, Sync = ns.Gear, ns.GearSync
	local sv = Gear.SV()
	if not sv then return 0 end
	local charId = ns.GearChar.Id(sv)
	local have = {}
	for _, s in ipairs(G.SLOTS) do
		local link = GetInventoryItemLink("player", s.inv)
		local id = link and tonumber(link:match("item:(%d+)"))
		if id then have[id] = true end
	end
	for _, rec in ipairs(ns.GearChar.BagGear()) do have[rec.id] = true end
	local n = 0
	for entryId, f in pairs(sv.shopping) do
		local v = Sync.Value(f)
		if v and v.charId == charId and v.state == "want" and have[v.itemId] then
			Plan.SetState(entryId, "got")
			n = n + 1
		end
	end
	return n
end

-- Tonight: the places that cover most of your top upgrades, by sum over slots of the best
-- (chance x gain) there, divided by one visit's hours. Returns { { title, covers, value } }.
function Plan.Tonight(top, limit)
	local Src = ns.GearSources
	local byDest = {}
	for i, e in ipairs(top or {}) do
		if i > (limit or 10) then break end
		local slot = e.result.replaced[1]
		for _, s in ipairs(e.sources or {}) do
			if s.kind == "drop" and s.place then
				local key, title = Plan.Destination(s)
				local d = byDest[key] or { title = title, slots = {}, items = 0, hours = s.place.raid and Plan.K.raidMinutes / 60 or Plan.K.dungeonMinutes / 60 }
				byDest[key] = d
				local p = s.chance or (s.boss and Plan.K.guessBoss) or 0
				local v = p * (e.overallGain or 0)
				if v > (d.slots[slot] or 0) then
					if not d.slots[slot] then d.items = d.items + 1 end
					d.slots[slot] = v
				end
			end
		end
	end
	local out = {}
	for _, d in pairs(byDest) do
		local sum = 0
		for _, v in pairs(d.slots) do sum = sum + v end
		out[#out + 1] = { title = d.title, covers = d.items, value = sum / d.hours }
	end
	table.sort(out, function(a, b) return a.value > b.value end)
	return out
end
