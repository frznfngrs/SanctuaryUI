SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearPlanModel = ns.GearPlanModel or {}
local M = ns.GearPlanModel

-- "What to get first" (spec 8.8) and the shopping list / tonight (8.9): a line-for-line port of
-- sanctuary-gear's packages/scoring/src/plan.ts, so the game and the portal rank alike. Both
-- pass packages/scoring/vectors/plan.json (tools/gear_plan_test.lua here). Keep them in step:
-- change plan.ts first, rebuild the vectors, port the change, run both tests.
--
-- Data is in the bundle's shape (contracts 7): data.items["123"] = { name, quality, reqLevel,
-- bind, buy, allowClass, minRep, phase, pvpRank }, data.sources["123"] = { { "drop", npc, chance,
-- place }, ... }, data.npcs / quests / places / recipes / ah / factions / evidence / reagentPrice
-- by string id. Rows are 1-based here (row[1] is the kind; plan.ts's row[0]). GearPlan.lua hands
-- it a view over the data addon's compact tables. No WoW API.

local PLAN = {
	VENDOR_TRAVEL_H = 0.1, AH_SHOP_H = 0.15, QUEST_STEP_H = 0.2, MIN_HOURS = 0.25, PRIOR_STRENGTH = 20,
	EVIDENCE_KILLS = 20, CONFIRM_OBSERVERS = 3, MIN_WORLD_CHANCE = 0.001, BOSS_TABLE = 5, DUNGEON_RUN_MIN = 40,
	RAID_BOSS_MIN = 10, RAID_RESETS_PER_WEEK_20 = 2, RAID_RESETS_PER_WEEK_40 = 1,
	OPEN_KILL_MIN = { [0] = 1, 2, 45, 10, 45 }, WORLD_KILLS_PER_HOUR = 60, GOLD_PER_HOUR = 500000, REP_GRIND_H = 20,
	REP_STEPS = { [0] = 36000, 3000, 3000, 3000, 6000, 12000, 21000 }, CRAFT_SELF_H = 0.5, CRAFT_ASK_H = 2, LEVEL_AHEAD = 5,
	NPC_LEVEL_SLACK = 3, TIER_NOW_H = 1, TIER_SOON_H = 10, TIER_SOON_WEEKS = 4, LEVEL_CAP = 60, RANGE_FLOOR = 0.25,
	SHARE = { solo = { dungeon = 1, raid = 1 }, guild = { dungeon = 0.6, raid = 0.4 }, pug = { dungeon = 0.3, raid = 0.3 } },
}
M.PLAN = PLAN

M.SKILL_NAMES = { ["164"] = "Blacksmithing", ["165"] = "Leatherworking", ["171"] = "Alchemy", ["182"] = "Herbalism", ["185"] = "Cooking",
	["186"] = "Mining", ["197"] = "Tailoring", ["202"] = "Engineering", ["333"] = "Enchanting", ["356"] = "Fishing",
	["393"] = "Skinning", ["129"] = "First Aid" }
M.STANDING_NAMES = { [0] = "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local DASH, ENDASH = "\226\128\148", "\226\128\147" -- — and –

local floor = math.floor
local function round(x) return floor(x + 0.5) end
local function num(v, d)
	if type(v) == "number" and v == v then return v end
	return d or 0
end
local function str(v, d)
	if type(v) == "string" and v ~= "" then return v end
	return d
end
local function S(v) return tostring(v) end
local function keyOf(n) -- "123" for 123, as JS's String(n) for integers
	if type(n) == "number" and n == floor(n) then return ("%.0f"):format(n) end
	return tostring(n)
end

-- number formatting ---------------------------------------------------------------------------

function M.fmt1(x)
	local n = round(x * 10)
	return keyOf(floor(n / 10)) .. "." .. keyOf(n % 10)
end

function M.fmtGold(copper)
	local c = round(copper)
	local g = floor(c / 10000)
	local s = floor((c % 10000) / 100)
	local k = c % 100
	if g > 0 then return s > 0 and (keyOf(g) .. "g " .. keyOf(s) .. "s") or (keyOf(g) .. "g") end
	if s > 0 then return k > 0 and (keyOf(s) .. "s " .. keyOf(k) .. "c") or (keyOf(s) .. "s") end
	return keyOf(k) .. "c"
end

function M.fmtGainPct(gain)
	local n = round(gain * 1000)
	if n <= 0 then return "under +0.1%" end
	return "+" .. keyOf(floor(n / 10)) .. "." .. keyOf(n % 10) .. "%"
end

local function hoursNumber(h)
	return h < 10 and M.fmt1(h) or keyOf(round(h))
end
local function minutes(h)
	local m = round((h * 60) / 5) * 5
	return m < 5 and 5 or m
end

function M.hoursText(h)
	if h < 1 then return keyOf(minutes(h)) .. " min" end
	return hoursNumber(h) .. " h"
end

function M.hoursRangeText(lo, hi)
	if hi < 1 then
		local a, b = minutes(lo), minutes(hi)
		return a == b and (keyOf(a) .. " min") or (keyOf(a) .. ENDASH .. keyOf(b) .. " min")
	end
	local a, b = hoursNumber(lo), hoursNumber(hi)
	return a == b and (a .. " h") or (a .. ENDASH .. b .. " h")
end

function M.fmtHours(h)
	return "about " .. M.hoursText(h)
end

function M.oneIn(p)
	local n = round(1 / p)
	return "1 in " .. keyOf(n < 1 and 1 or n)
end

-- helpers -------------------------------------------------------------------------------------

local function share(style, raid)
	if style.lootMode == "personal" then return 1 end
	local s = PLAN.SHARE[style.group] or PLAN.SHARE.guild
	return raid and s.raid or s.dungeon
end

local function resetsPerWeek(size)
	return (size > 0 and size <= 20) and PLAN.RAID_RESETS_PER_WEEK_20 or PLAN.RAID_RESETS_PER_WEEK_40
end

function M.repNeeded(from, to)
	local n = 0
	for s = from, to - 1 do n = n + num(PLAN.REP_STEPS[s]) end
	return n
end

local function sideOk(side, faction)
	if not faction or not side or side == "AH" then return true end
	return side == faction
end

function M.smoothedChance(p0, kills, drops)
	local Sn = PLAN.PRIOR_STRENGTH
	local alpha = p0 * Sn
	return (drops + alpha) / (kills + Sn)
end

function M.chanceBand(p, kills)
	local sd = math.sqrt((p * (1 - p)) / (PLAN.PRIOR_STRENGTH + kills + 1))
	local lo = p - sd
	local fl = p * PLAN.RANGE_FLOOR
	if lo < fl then lo = fl end
	local hi = p + sd
	if hi > 1 then hi = 1 end
	return lo, hi
end

local function isBoss(npc)
	return num(npc and npc.rank, -1) == 3
end

local function get(t, k)
	return t and t[k]
end

local function bossGuessCount(rows, data)
	local n = 0
	for _, r in ipairs(rows) do
		if r[1] == "drop" and num(r[3]) <= 0 and isBoss(get(data.npcs, keyOf(r[2]))) then n = n + 1 end
	end
	return n < 1 and 1 or n
end

local function base(kind, filter, sourceId, dest)
	return { sourceId = sourceId, kind = kind, filter = filter, plannable = true, hours = 0, timeHours = 0, gold = 0,
		confidence = "classic", dest = dest, label = "", effort = "" }
end

local function unplannable(o, reason, effort)
	o.plannable = false
	o.reason = reason
	o.effort = effort or "Can't plan"
	return o
end

-- level window and open instances -----------------------------------------------------------

function M.levelWindow(char, style)
	local mode = style.levelMode or "now"
	if mode == "range" then
		local lo = num(style.levelMin, 1) >= 1 and num(style.levelMin, 1) or 1
		local hi = num(style.levelMax, char.level)
		return lo, (hi >= lo and hi or lo)
	end
	if mode == "ahead" then return 1, char.level + num(style.levelAhead, PLAN.LEVEL_AHEAD) end
	return 1, char.level
end

function M.windowLabel(char, style)
	local lo, hi = M.levelWindow(char, style)
	local mode = style.levelMode or "now"
	if mode == "range" then return "for levels " .. keyOf(lo) .. "-" .. keyOf(hi) end
	if mode == "ahead" then return "for levels up to " .. keyOf(hi) end
	return "usable now (level " .. keyOf(char.level) .. ")"
end

function M.shutUntil(place, style)
	local opens = place and place.opens
	if opens == nil or opens == "" then return nil end
	if type(opens) == "string" and opens:match("^%d%d%d%d%-%d%d%-%d%d$") and style.today ~= nil and style.today >= opens then return nil end
	return opens
end

local function applyOpens(o, place, style)
	local shut = M.shutUntil(place, style)
	if shut == nil then return o end
	if not style.showFuture then return nil end
	o.opens = shut
	return o
end

-- one option per source row -------------------------------------------------------------------

function M.sourceIdOf(row)
	local kind = tostring(row[1])
	if kind == "world" then return "world" end
	return kind .. ":" .. keyOf(num(row[2]))
end

local effortChip -- below

local function dropOption(row, itemId, rows, data, char, style, top)
	local npcId = num(row[2])
	local npc = get(data.npcs, keyOf(npcId))
	if npc and npc.minLv ~= nil and num(npc.minLv) > top + PLAN.NPC_LEVEL_SLACK then return nil end
	local npcName = str(npc and npc.name, "NPC #" .. keyOf(npcId))
	local mapId
	if row[4] ~= nil then mapId = num(row[4]) elseif npc and npc.place ~= nil then mapId = num(npc.place) end
	local place = mapId ~= nil and get(data.places, keyOf(mapId)) or nil
	local boss = isBoss(npc)
	local kind, dest, where
	if place and mapId ~= -1 then
		kind = place.raid and "raid" or "dungeon"
		dest = { key = "place:" .. keyOf(mapId), name = str(place.name, "Instance #" .. keyOf(mapId)), kind = kind }
		where = npcName .. ", " .. dest.name
	elseif mapId == -1 or boss then
		kind = "raid"
		dest = { key = "npc:" .. keyOf(npcId), name = npcName, kind = "raid" }
		where = npcName .. " (raid boss)"
	else
		kind = "mob"
		dest = { key = "npc:" .. keyOf(npcId), name = npcName, kind = "npc" }
		where = npcName
	end
	local o = base(kind, kind == "mob" and "world" or kind, "drop:" .. keyOf(npcId), dest)
	o.npcId = npcId
	if not applyOpens(o, place, style) then return nil end
	if npc and not sideOk(npc.side, char.faction) then o.gate = "faction" end
	if kind == "raid" and not style.raids then o.gate = "raids" end

	local ev = get(data.evidence, keyOf(npcId) .. ":" .. keyOf(itemId))
	local kills = ev and num(ev.kills) or 0
	local drops = ev and num(ev.drops) or 0
	local rate = num(row[3]) / 10000
	local p0
	if rate > 0 then
		p0 = rate
	elseif boss or mapId == -1 then
		p0 = 1 / (PLAN.BOSS_TABLE * bossGuessCount(rows, data))
		o.confidence = "guess"
	end
	local p
	if p0 ~= nil then
		p = M.smoothedChance(p0, kills, drops)
	elseif kills >= PLAN.EVIDENCE_KILLS then
		p = drops / kills
	else
		o.label = "Drops from " .. where .. " " .. DASH .. " chance unknown"
		return unplannable(o, "no drop rate known")
	end
	if ev then
		o.kills = kills
		o.observers = num(ev.observers)
		o.confidence = (kills >= PLAN.EVIDENCE_KILLS and num(ev.observers) >= PLAN.CONFIRM_OBSERVERS) and "confirmed" or "observed"
	end
	o.dropChance = p
	if o.confidence == "guess" then
		o.label = "Drops from " .. where .. " " .. DASH .. " chance unknown (guess: " .. M.oneIn(p) .. ")"
	else
		o.label = "Drops from " .. where .. " " .. DASH .. " about " .. M.oneIn(p)
	end
	if p <= 0 or (kind == "mob" and p < PLAN.MIN_WORLD_CHANCE) then return unplannable(o, "drop chance too low to plan") end

	local sh = kind == "mob" and 1 or share(style, kind == "raid")
	local chance = p * sh
	o.chance = chance
	local minutesPer
	if kind == "dungeon" then
		minutesPer = PLAN.DUNGEON_RUN_MIN
	elseif kind == "raid" then
		minutesPer = PLAN.RAID_BOSS_MIN
	else
		minutesPer = num(PLAN.OPEN_KILL_MIN[num(npc and npc.rank, 0)], PLAN.OPEN_KILL_MIN[0])
	end
	local runs = 1 / chance
	o.hours = (runs * minutesPer) / 60
	o.timeHours = o.hours
	if kills < PLAN.EVIDENCE_KILLS then
		local lo, hi = M.chanceBand(p, kills)
		o.hoursLo = ((1 / (hi * sh)) * minutesPer) / 60
		o.hoursHi = ((1 / (lo * sh)) * minutesPer) / 60
	end
	if kind == "raid" then
		o.weeks = math.ceil(runs / resetsPerWeek(num(place and place.size, 40)))
		if o.weeks < 1 then o.weeks = 1 end
	end
	o.effort = effortChip(o)
	return o
end

local function gph(style)
	local g = num(style.goldPerHour, PLAN.GOLD_PER_HOUR)
	return g > 0 and g or PLAN.GOLD_PER_HOUR
end

local function repShort(item, char)
	if not item.minRep or not item.minRep[2] then return nil end
	-- { alliance, standing, horde }: the same item from each side's quartermaster (Warsong Gulch,
	-- Alterac Valley), each asking for its own side's faction. 0: a faction the data doesn't know.
	local factionId = num(item.minRep[1])
	if item.minRep[3] and num(item.minRep[3]) ~= 0 and char.faction == "H" then factionId = num(item.minRep[3]) end
	local standing = num(item.minRep[2])
	local have = char.reps and char.reps[keyOf(factionId)]
	if have ~= nil and num(have) >= standing then return nil end
	return { factionId = factionId, standing = standing }
end

local function vendorOption(row, item, data, char, style)
	local npcId = num(row[2])
	local npc = get(data.npcs, keyOf(npcId))
	local name = str(npc and npc.name, "Vendor #" .. keyOf(npcId))
	local o = base("vendor", "vendor", "vendor:" .. keyOf(npcId), { key = "vendor:" .. keyOf(npcId), name = name, kind = "vendor" })
	-- reputation only a shut raid gives
	if row[4] ~= nil and not applyOpens(o, get(data.places, keyOf(num(row[4]))), style) then return nil end
	o.npcId = npcId
	if npc and not sideOk(npc.side, char.faction) then o.gate = "faction" end
	local price = num(row[3]) > 0 and num(row[3]) or (num(item.buy) > 0 and num(item.buy) or 0)
	if num(item.pvpRank) > 0 then
		o.label = "Sold by " .. name .. " " .. DASH .. " needs a PvP rank"
		return unplannable(o, "needs a PvP rank", "Needs a PvP rank")
	end
	if price <= 0 then
		o.label = "Sold by " .. name .. " for tokens or marks"
		return unplannable(o, "sold for tokens or marks", "Vendor: tokens or marks")
	end
	o.gold = price
	local time = PLAN.VENDOR_TRAVEL_H
	local repText = ""
	local short = repShort(item, char)
	if short then
		o.rep = { factionId = short.factionId, standing = short.standing, hours = PLAN.REP_GRIND_H }
		time = time + PLAN.REP_GRIND_H
		repText = " (Needs " .. (M.STANDING_NAMES[short.standing] or "more") .. " " .. (get(data.factions, keyOf(short.factionId)) or "reputation") .. ")"
	end
	o.timeHours = time
	o.hours = time + price / gph(style)
	o.label = "Sold by " .. name .. " for " .. M.fmtGold(price) .. repText
	o.effort = effortChip(o)
	return o
end

local function questOption(row, data, char, style, top)
	local questId = num(row[2])
	local q = get(data.quests, keyOf(questId))
	if q and num(q.minLevel) > top then return nil end
	local title = str(q and q.title, "Quest #" .. keyOf(questId))
	local o = base("quest", "quest", "quest:" .. keyOf(questId), { key = "quests", name = "Quests", kind = "quests" })
	if row[4] ~= nil and not applyOpens(o, get(data.places, keyOf(num(row[4]))), style) then return nil end
	local steps = num(q and q.steps, 1) >= 1 and num(q and q.steps, 1) or 1
	o.steps = steps
	o.choice = num(row[3]) == 1
	if q and num(q.minLevel) > char.level then o.gate = "quest-level" end
	local giver = q and q.giver
	if type(giver) == "string" and giver:sub(1, 1) == "c" then
		local npc = get(data.npcs, giver:sub(2))
		if npc and not sideOk(npc.side, char.faction) then o.gate = "faction" end
	end
	o.hours = steps * PLAN.QUEST_STEP_H
	o.timeHours = o.hours
	o.label = "Reward from " .. title .. (o.choice and " (one of the choices)" or "")
	o.effort = effortChip(o)
	return o
end

local function craftOption(row, data, char, style)
	local spellId = num(row[2])
	local r = get(data.recipes, keyOf(spellId))
	local skillId = num(r and r.skill)
	local skillName = M.SKILL_NAMES[keyOf(skillId)] or ("Skill #" .. keyOf(skillId))
	local o = base("craft", "craft", "craft:" .. keyOf(spellId), { key = "craft:" .. keyOf(skillId), name = skillName .. " (craft)", kind = "craft" })
	-- plans or reagents only a shut raid gives
	if row[3] ~= nil and not applyOpens(o, get(data.places, keyOf(num(row[3]))), style) then return nil end
	o.confidence = "client"
	if not r then
		o.label = "Crafted (recipe #" .. keyOf(spellId) .. ")"
		return unplannable(o, "recipe unknown")
	end
	local rank = num(r.rank)
	local cur = char.professions and char.professions[keyOf(skillId)]
	local self = cur ~= nil and num(cur) >= rank
	o.skill = { id = skillId, rank = rank, self = self }
	local reagents = {}
	for _, pair in ipairs(r.reagents or {}) do reagents[#reagents + 1] = { itemId = num(pair[1]), n = num(pair[2]) } end
	o.reagents = reagents
	o.hours = self and PLAN.CRAFT_SELF_H or PLAN.CRAFT_ASK_H
	o.timeHours = o.hours
	local what = rank > 0 and (skillName .. " " .. keyOf(rank)) or skillName
	o.label = self and ("Crafted with " .. what) or ("Crafted with " .. what .. " (ask a crafter)")
	o.effort = self and ("Craft: " .. what) or ("Ask a crafter: " .. what)
	return o
end

function M.reagentPriceOf(itemId, data)
	local ah = get(data.ah, keyOf(itemId))
	if ah and ah.median ~= nil then return num(ah.median) end
	local rp = get(data.reagentPrice, keyOf(itemId))
	if rp ~= nil then return num(rp) end
	local it = data.items[keyOf(itemId)]
	if it and it.buy ~= nil and num(it.buy) > 0 then return num(it.buy) end
	return nil
end

local function ahOption(itemId, item, data, style)
	local band = get(data.ah, keyOf(itemId))
	if not band then return nil end
	local bind = num(item.bind, 0)
	if bind == 1 or bind == 4 then return nil end
	local price = band.median ~= nil and num(band.median) or num(band.min)
	if price <= 0 then return nil end
	local o = base("ah", "ah", "ah", { key = "ah", name = "Auction house", kind = "ah" })
	o.gold = price
	o.timeHours = PLAN.AH_SHOP_H
	o.hours = PLAN.AH_SHOP_H + price / gph(style)
	o.confidence = "observed"
	o.label = "On the auction house for about " .. M.fmtGold(price)
	o.effort = effortChip(o)
	return o
end

local function worldOption(row, itemId, data, top)
	local minLevel = num(row[2])
	if minLevel > top then return nil end
	local o = base("world", "world", "world", { key = "world", name = "World drops", kind = "world" })
	o.label = minLevel > 0 and ("World drop from level " .. keyOf(minLevel) .. "+ creatures") or "World drop"
	local ev = get(data.evidence, "world:" .. keyOf(itemId))
	if not ev or num(ev.kills) <= 0 then return unplannable(o, "world drop chance unknown") end
	local p = num(ev.drops) / num(ev.kills)
	o.kills = num(ev.kills)
	o.observers = num(ev.observers)
	o.confidence = "observed"
	o.dropChance = p
	if p < PLAN.MIN_WORLD_CHANCE then return unplannable(o, "drop chance too low to plan") end
	o.chance = p
	o.hours = 1 / (p * PLAN.WORLD_KILLS_PER_HOUR)
	o.timeHours = o.hours
	o.effort = effortChip(o)
	return o
end

local function otherOption(row, data, style)
	local kind = tostring(row[1])
	local id = num(row[2])
	local o = base("other", "world", kind .. ":" .. keyOf(id), { key = "other", name = "Other places", kind = "other" })
	-- a chest in a shut raid
	if kind == "object" and row[4] ~= nil and not applyOpens(o, get(data.places, keyOf(num(row[4]))), style) then return nil end
	o.label = kind == "object" and "Found in a chest or other object" or (kind == "container" and ("Found inside item #" .. keyOf(id)) or ("Other source (" .. kind .. ")"))
	return unplannable(o, "source type we cannot plan")
end

effortChip = function(o)
	if not o.plannable then return "Can't plan" end
	local k = o.kind
	if k == "vendor" then
		return (o.rep and o.rep.hours > 0) and ("Buy: " .. M.fmtGold(o.gold) .. " + rep ~" .. hoursNumber(o.rep.hours) .. " h") or ("Buy: " .. M.fmtGold(o.gold))
	elseif k == "ah" then
		return "AH: " .. M.fmtGold(o.gold)
	elseif k == "quest" then
		return o.steps == 1 and "Quest: 1 step" or ("Quest: " .. keyOf(o.steps) .. " steps")
	elseif k == "craft" then
		return o.effort
	end
	if o.weeks ~= nil and o.weeks > 1 then return "~" .. keyOf(o.weeks) .. " weeks" end
	if o.hoursLo ~= nil and o.hoursHi ~= nil then return "~" .. M.hoursRangeText(o.hoursLo, o.hoursHi) end
	return "~" .. M.hoursText(o.hours)
end
M.effortChip = effortChip

function M.itemOptions(itemId, data, char, style)
	local item = data.items[keyOf(itemId)] or {}
	local rows = data.sources[keyOf(itemId)] or {}
	local _, top = M.levelWindow(char, style)
	local out = {}
	for _, row in ipairs(rows) do
		local kind = row[1]
		local o
		if kind == "drop" then o = dropOption(row, itemId, rows, data, char, style, top)
		elseif kind == "vendor" then o = vendorOption(row, item, data, char, style)
		elseif kind == "quest" then o = questOption(row, data, char, style, top)
		elseif kind == "craft" then o = craftOption(row, data, char, style)
		elseif kind == "world" then o = worldOption(row, itemId, data, top)
		else o = otherOption(row, data, style) end
		if o then out[#out + 1] = o end
	end
	local ah = ahOption(itemId, item, data, style)
	if ah then out[#out + 1] = ah end
	return out
end

function M.itemGate(itemId, data, char, style)
	local item = data.items[keyOf(itemId)]
	if not item then return "unknown item" end
	local req = num(item.reqLevel) >= 1 and num(item.reqLevel) or 1
	if not style.showFuture and (req > PLAN.LEVEL_CAP or num(item.phase) > num(style.maxPhase)) then return "future" end
	local lo, hi = M.levelWindow(char, style)
	if req < lo or req > hi then return "window" end
	if char.faction and item.side and item.side ~= char.faction then return "faction" end
	local mask = num(item.allowClass, -1)
	if char.classId and mask ~= -1 and mask ~= 0 and floor(mask / 2 ^ (char.classId - 1)) % 2 == 0 then return "class" end
	return nil
end

function M.optionValue(gain, o)
	local h = o.hours > PLAN.MIN_HOURS and o.hours or PLAN.MIN_HOURS
	return (gain * 100) / h
end

function M.tierOf(o, char, style)
	local h = o.hours
	if o.gold > 0 then
		local purse
		if char.gold ~= nil then purse = num(char.gold) elseif style.budget ~= nil then purse = num(style.budget) end
		if purse ~= nil and o.gold <= purse then h = o.timeHours end
	end
	if o.weeks ~= nil and o.weeks > 1 then
		return (o.weeks <= PLAN.TIER_SOON_WEEKS and h <= PLAN.TIER_SOON_H) and "soon" or "later"
	end
	if h <= PLAN.TIER_NOW_H then return "now" end
	if h <= PLAN.TIER_SOON_H then return "soon" end
	return "later"
end

-- a < b for table.sort, from plan.ts's optionOrder
local function optionLess(gain)
	return function(a, b)
		if a.plannable ~= b.plannable then return a.plannable end
		if (a.gate ~= nil) ~= (b.gate ~= nil) then return b.gate ~= nil end
		if a.plannable and b.plannable then
			local va, vb = M.optionValue(gain, a), M.optionValue(gain, b)
			if va ~= vb then return va > vb end
			if a.hours ~= b.hours then return a.hours < b.hours end
		end
		return a.sourceId < b.sourceId
	end
end
M.optionLess = optionLess

-- table.sort isn't stable; every comparator here ends on a unique key, so the order is total.
function M.sortEntries(entries, mode)
	local out = {}
	for i, e in ipairs(entries) do out[i] = e end
	table.sort(out, function(a, b)
		if mode == "biggest" then
			if a.gain ~= b.gain then return a.gain > b.gain end
			if a.value ~= b.value then return a.value > b.value end
		elseif mode == "easiest" then
			if a.best.hours ~= b.best.hours then return a.best.hours < b.best.hours end
			if a.gain ~= b.gain then return a.gain > b.gain end
		else
			if a.value ~= b.value then return a.value > b.value end
			if a.gain ~= b.gain then return a.gain > b.gain end
		end
		return a.itemId < b.itemId
	end)
	return out
end

function M.effortPhrase(o)
	local k = o.kind
	if k == "vendor" then
		local g = M.fmtGold(o.gold) .. " at a vendor"
		return (o.rep and o.rep.hours > 0) and (g .. ", after " .. M.fmtHours(o.rep.hours) .. " of reputation") or g
	elseif k == "ah" then
		return M.fmtGold(o.gold) .. " on the auction house"
	elseif k == "quest" then
		return o.steps == 1 and "one quest" or ("a " .. keyOf(o.steps) .. "-step quest chain")
	elseif k == "craft" then
		return (o.skill and o.skill.self) and "crafting it yourself" or "asking a crafter"
	end
	if o.weeks ~= nil and o.weeks > 1 then return "about " .. keyOf(o.weeks) .. " weeks of raids" end
	local t = "about " .. ((o.hoursLo ~= nil and o.hoursHi ~= nil) and M.hoursRangeText(o.hoursLo, o.hoursHi) or M.hoursText(o.hours))
	return (k == "dungeon" or k == "raid") and (t .. " of runs") or (t .. " of hunting")
end

function M.whyLines(entries)
	local bestValue, biggest, easiest = 0, 0, 0
	for i, e in ipairs(entries) do
		local bv = entries[bestValue]
		if bestValue < 1 or e.value > bv.value or (e.value == bv.value and e.itemId < bv.itemId) then bestValue = i end
		local bg = entries[biggest]
		if biggest < 1 or e.gain > bg.gain or (e.gain == bg.gain and e.itemId < bg.itemId) then biggest = i end
		local be = entries[easiest]
		if easiest < 1 or e.best.hours < be.best.hours or (e.best.hours == be.best.hours and e.itemId < be.itemId) then easiest = i end
	end
	local out = {}
	for i, e in ipairs(entries) do
		local g = M.fmtGainPct(e.gain)
		local ef = M.effortPhrase(e.best)
		if e.atLevel ~= nil then ef = ef .. ", from level " .. keyOf(e.atLevel) end
		local s
		if i == bestValue then s = "Best value on the list: " .. g .. " overall for " .. ef .. "."
		elseif i == biggest then s = "Biggest upgrade on the list: " .. g .. " overall, for " .. ef .. "."
		elseif i == easiest then s = "Quickest to get: " .. ef .. " for " .. g .. " overall."
		elseif e.tier == "now" then s = "Doable tonight: " .. g .. " overall for " .. ef .. "."
		elseif e.tier == "soon" then s = "Worth it this week: " .. g .. " overall for " .. ef .. "."
		else s = "A long hunt: " .. g .. " overall for " .. ef .. "." end
		if e.best.choice then s = s .. " Pick it as your quest reward." end
		if e.unrated then s = s .. " It also has an effect we can't score." end
		out[i] = s
	end
	return out
end

-- cands: { { itemId, gain (overall, fraction), slotGain, slot, unrated } }
function M.plan(cands, data, char, style, mode)
	local entries, cantPlan, gated = {}, {}, {}
	for _, c in ipairs(cands) do
		if c.gain > 0 then
			local gate = M.itemGate(c.itemId, data, char, style)
			if gate ~= "window" and gate ~= "future" and gate ~= "faction" and gate ~= "unknown item" then
				local options = M.itemOptions(c.itemId, data, char, style)
				table.sort(options, optionLess(c.gain))
				if #options > 0 then
					if gate then
						gated[#gated + 1] = { itemId = c.itemId, slot = c.slot, gain = c.gain, reason = gate, options = options }
					else
						local usable, plannable = {}, {}
						for _, o in ipairs(options) do
							if not o.gate then
								usable[#usable + 1] = o
								if o.plannable then plannable[#plannable + 1] = o end
							end
						end
						if #plannable == 0 then
							if #usable == 0 then
								gated[#gated + 1] = { itemId = c.itemId, slot = c.slot, gain = c.gain, reason = options[1].gate or "gated", options = options }
							else
								cantPlan[#cantPlan + 1] = { itemId = c.itemId, slot = c.slot, gain = c.gain, reason = usable[1].reason or "cannot plan", options = options }
							end
						else
							local best = plannable[1]
							local req = num(data.items[keyOf(c.itemId)] and data.items[keyOf(c.itemId)].reqLevel)
							local e = { itemId = c.itemId, slot = c.slot, gain = c.gain, slotGain = c.slotGain, unrated = c.unrated and true or false,
								value = M.optionValue(c.gain, best), tier = M.tierOf(best, char, style), best = best, options = options, why = "" }
							if req > char.level then e.atLevel = req end
							entries[#entries + 1] = e
						end
					end
				end
			end
		end
	end
	local sorted = M.sortEntries(entries, mode or "value")
	local why = M.whyLines(sorted)
	for i, e in ipairs(sorted) do e.why = why[i] end
	local function byGain(a, b)
		if a.gain ~= b.gain then return a.gain > b.gain end
		return a.itemId < b.itemId
	end
	table.sort(cantPlan, byGain)
	table.sort(gated, byGain)
	local lo, hi = M.levelWindow(char, style)
	return { entries = sorted, cantPlan = cantPlan, gated = gated, window = { lo, hi } }
end

function M.getFirst(entries, data, n)
	local slots, names, out = {}, {}, {}
	for _, e in ipairs(entries) do
		local slot = e.slot or ("item:" .. keyOf(e.itemId))
		local it = data.items[keyOf(e.itemId)]
		local name = str(it and it.name, "#" .. keyOf(e.itemId))
		if not slots[slot] and not names[name] then
			slots[slot], names[name] = true, true
			out[#out + 1] = e
			if n ~= nil and #out >= n then break end
		end
	end
	return out
end

local function sortedKeys(t, numeric)
	local keys = {}
	for k in pairs(t) do keys[#keys + 1] = k end
	if numeric then table.sort(keys, function(a, b) return tonumber(a) < tonumber(b) end) else table.sort(keys) end
	return keys
end

function M.tonight(entries, n, topK)
	n, topK = n or 3, topK or 10
	local dests = {}
	for _, e in ipairs(entries) do
		for _, o in ipairs(e.options) do
			if o.plannable and not o.gate and (o.kind == "dungeon" or o.kind == "raid") and o.chance ~= nil then
				local d = dests[o.dest.key]
				if not d then
					d = { name = o.dest.name, kind = o.kind, perSlot = {}, bosses = {}, items = {} }
					dests[o.dest.key] = d
				end
				local slot = e.slot or ("item:" .. keyOf(e.itemId))
				local v = o.chance * e.gain * 100
				if d.perSlot[slot] == nil or v > d.perSlot[slot] then d.perSlot[slot] = v end
				d.bosses[keyOf(o.npcId)] = true
				d.items[keyOf(e.itemId)] = true
			end
		end
	end
	local top = {}
	for i = 1, math.min(topK, #entries) do top[i] = entries[i] end
	local picks = {}
	for _, key in ipairs(sortedKeys(dests)) do
		local d = dests[key]
		local sum = 0
		for _, slot in ipairs(sortedKeys(d.perSlot)) do sum = sum + d.perSlot[slot] end
		local bosses = 0
		for _ in pairs(d.bosses) do bosses = bosses + 1 end
		local hours = d.kind == "raid" and (bosses * PLAN.RAID_BOSS_MIN) / 60 or PLAN.DUNGEON_RUN_MIN / 60
		local covers = 0
		for _, e in ipairs(top) do if d.items[keyOf(e.itemId)] then covers = covers + 1 end end
		local items = {}
		for _, k in ipairs(sortedKeys(d.items, true)) do items[#items + 1] = tonumber(k) end
		picks[#picks + 1] = { key = key, name = d.name, kind = d.kind, score = sum / hours, hours = hours, covers = covers, top = #top, items = items, sentence = "" }
	end
	table.sort(picks, function(a, b)
		if a.score ~= b.score then return a.score > b.score end
		return a.key < b.key
	end)
	local out = {}
	for i = 1, math.min(n, #picks) do
		local p = picks[i]
		p.sentence = "Tonight: run " .. p.name .. " (covers " .. keyOf(p.covers) .. " of your top " .. keyOf(p.top) .. ")"
		out[i] = p
	end
	return out
end

-- list: { { id, itemId, sourceId, state, gain } }
function M.shopping(list, data, char, style)
	local groups, order, reagentNeed = {}, {}, {}
	for _, s in ipairs(list) do
		local opts = M.itemOptions(s.itemId, data, char, style)
		local option
		for _, o in ipairs(opts) do if o.sourceId == s.sourceId then option = o break end end
		if not option and #opts > 0 then
			local copy = {}
			for i, o in ipairs(opts) do copy[i] = o end
			table.sort(copy, optionLess(num(s.gain, 0.01)))
			option = copy[1]
		end
		local dest = option and option.dest or { key = "other", name = "Other places", kind = "other" }
		local owned = num(char.owned and char.owned[keyOf(s.itemId)]) > 0
		local state = (owned and s.state == "want") and "got" or s.state
		local g = groups[dest.key]
		if not g then
			g = { key = dest.key, name = dest.name, kind = dest.kind, lines = {}, gold = 0, hours = 0, wanted = 0 }
			groups[dest.key] = g
			order[#order + 1] = g
		end
		g.lines[#g.lines + 1] = { id = s.id, itemId = s.itemId, state = state, owned = owned, gain = num(s.gain), option = option }
		if state == "want" and option then
			g.wanted = g.wanted + 1
			if option.kind ~= "craft" then g.gold = g.gold + option.gold end
			g.hours = g.hours + (option.plannable and option.timeHours or 0)
			if option.kind == "craft" then
				for _, r in ipairs(option.reagents or {}) do
					reagentNeed[keyOf(r.itemId)] = num(reagentNeed[keyOf(r.itemId)]) + r.n
				end
			end
		end
	end
	local reagents, reagentGold = {}, 0
	for _, key in ipairs(sortedKeys(reagentNeed, true)) do
		local n = reagentNeed[key]
		local have = num(char.owned and char.owned[key])
		local need = n > have and n - have or 0
		local price = M.reagentPriceOf(tonumber(key), data)
		if price ~= nil then reagentGold = reagentGold + need * price end
		reagents[#reagents + 1] = { itemId = tonumber(key), n = n, have = have, need = need, price = price }
	end
	for _, g in ipairs(order) do
		table.sort(g.lines, function(a, b)
			local sa, sb = a.state == "want" and 0 or 1, b.state == "want" and 0 or 1
			if sa ~= sb then return sa < sb end
			if a.gain ~= b.gain then return a.gain > b.gain end
			if a.itemId ~= b.itemId then return a.itemId < b.itemId end
			return tostring(a.id) < tostring(b.id)
		end)
		if g.kind == "craft" then g.gold = 0 end
	end
	table.sort(order, function(a, b)
		if a.wanted ~= b.wanted then return a.wanted > b.wanted end
		if a.name ~= b.name then return a.name < b.name end
		return a.key < b.key
	end)
	local gold, hours = reagentGold, 0
	for _, g in ipairs(order) do
		gold = gold + g.gold
		hours = hours + g.hours
	end
	local purse
	if char.gold ~= nil then purse = num(char.gold) elseif style.budget ~= nil then purse = num(style.budget) end
	return { groups = order, reagents = reagents, gold = gold, hours = hours, purse = purse,
		short = (purse ~= nil and gold > purse) and (gold - purse) or 0 }
end
