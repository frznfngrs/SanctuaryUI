SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearScore = ns.GearScore or {}
local S = ns.GearScore

-- Gear Upgrades' scoring engine: how much an item is worth under a set of stat weights, and how
-- much better a whole set of worn gear gets when an item goes in. The same maths runs on the
-- portal (packages/scoring in sanctuary-gear); both must pass the same golden vectors
-- (tools/gear_vectors, run by tools/gear_score_test.lua), so a player sees the same % in game
-- and on the web.
--
-- No WoW API in this file: it runs in plain Lua 5.1 for the tests. Items, presets and the
-- character context come in as plain tables:
--
--   item   = { id, equipLoc = "INVTYPE_HEAD", stats = { STRENGTH = 15, DAMAGE_PER_SECOND = 41.5,
--              IS_PLATE = 1, ... }, weapon = { speed = 2.6 }, effects = { { kind = "use",
--              spellId = 123, text = "...", scoreable = false, proc = { min = 101, max = 123,
--              chance = 0.15 } (or ppm = 1) } }, setId = 209,
--              unique = true, enchant = { stats = { STRENGTH = 8 } } }
--   preset = { stats = { STRENGTH = 1.0, ... }, caps = { { stat = "HIT_RATING",
--              targetPercent = 9, over = 0, nonGearPercent = 0 } }, effectValues = { ["123"] = 20,
--              i456 = 30 }, setBonusValues = { ["209:4"] = 12 }, options = { assumeEnchants,
--              dualWieldOk, twoHandedOk } }
--   ctx    = { ratingPerPercent = { HIT_RATING = 10 }, nonGear = { HIT_RATING = 1 (percent) },
--              sets = { [209] = { bonuses = { { pieces = 2, stats = {...}, text = "..." } } } },
--              canDualWield = true, attacksPerSecond = 0.55 (damage procs), owned = { item, ... } (bag items that may fill the other hand),
--              enchantFor = { HEAD = { stats = {...} } } (best enchant assumed on a candidate) }
--   loadout = { HEAD = item, FINGER1 = item, ... } (slot keys from GearStats)
--
-- Weights are per point, as Pawn's are. Below a cap a rating point is worth its weight; above
-- it, weight x over. Caps only make sense on whole loadouts, so the gain of an item is always
-- worked out by swapping it into the worn loadout and scoring both.

local G = ns.GearStats

local EPS = 1e-6
S.EPS = EPS

local function Num(v)
	return type(v) == "number" and v == v and v or 0 -- (v == v: not NaN)
end

local function Weight(preset, key)
	return Num(preset.stats and preset.stats[key])
end

-- Where an item can go: { slots = { ... }, hand = ... } or nil.
function S.Equip(equipLoc)
	return equipLoc and G.EQUIP[equipLoc]
end

local MELEE_SLOT = { MAINHAND = true, OFFHAND = true }

-- The DPS and speed weights that apply to a weapon worn in slot, Pawn style: Dps for any
-- weapon, plus Melee/Ranged, plus MainHand/OffHand, plus OneHand/TwoHand.
local function WeaponWeights(preset, item, slot)
	local equip = S.Equip(item.equipLoc)
	local hand = equip and equip.hand
	local dps, speed = Weight(preset, "DAMAGE_PER_SECOND"), Weight(preset, "SPEED")
	if slot == "RANGED" then
		dps, speed = dps + Weight(preset, "RANGED_DPS"), speed + Weight(preset, "RANGED_SPEED")
	elseif MELEE_SLOT[slot] then
		dps, speed = dps + Weight(preset, "MELEE_DPS"), speed + Weight(preset, "MELEE_SPEED")
		if slot == "MAINHAND" then
			dps, speed = dps + Weight(preset, "MAINHAND_DPS"), speed + Weight(preset, "MAINHAND_SPEED")
		else
			dps, speed = dps + Weight(preset, "OFFHAND_DPS"), speed + Weight(preset, "OFFHAND_SPEED")
		end
		if hand == "2H" then
			dps = dps + Weight(preset, "TWOHAND_DPS")
		elseif hand == "1H" or hand == "MH" or hand == "OH" then
			dps = dps + Weight(preset, "ONEHAND_DPS")
		end
	end
	return dps, speed
end

-- Is this stat handled by a cap in the preset? Returns the cap.
local function CapOf(preset, key)
	for _, cap in ipairs(preset.caps or {}) do
		if cap.stat == key then return cap end
	end
end

-- The plain (uncapped) stats of an item in a slot, with its enchant when the preset counts
-- enchants. Weapon DPS stays as DAMAGE_PER_SECOND; WeaponWeights turns it into a value.
local function AddStats(into, stats, factor)
	for key, v in pairs(stats or {}) do
		if type(v) == "number" then into[key] = (into[key] or 0) + v * (factor or 1) end
	end
end

local function ItemStats(item, preset, slot, ctx)
	local out = {}
	AddStats(out, item.stats)
	local opts = preset.options or {}
	if opts.assumeEnchants ~= false then
		if item.enchant then
			AddStats(out, item.enchant.stats)
		elseif item.candidate and ctx and ctx.enchantFor and ctx.enchantFor[slot] then
			AddStats(out, ctx.enchantFor[slot].stats)
		end
	end
	return out
end

-- A damage proc (e.proc = { min, max, chance = 0.15 } per landed attack, or ppm = procs a
-- minute) is anyone's damage, whatever their talents: worth the attack power that adds the same
-- DPS (14 AP = 1 DPS), at ctx.attacksPerSecond (default 0.5: a swing plus some specials).
-- Returns that attack power, or nil when it can't say.
S.AP_PER_DPS = 14
S.ATTACKS_PER_SECOND = 0.5
function S.ProcAttackPower(e, ctx)
	local p = e and e.proc
	if type(p) ~= "table" then return end
	local avg = (Num(p.min) + Num(p.max ~= nil and p.max or p.min)) / 2
	local perSecond
	if p.chance then
		local aps = ctx and ctx.attacksPerSecond
		perSecond = Num(p.chance) * (type(aps) == "number" and aps > 0 and aps or S.ATTACKS_PER_SECOND)
	elseif p.ppm then
		perSecond = Num(p.ppm) / 60
	end
	if not perSecond or avg <= 0 then return end
	return avg * perSecond * S.AP_PER_DPS
end

-- Effects (on-use, chance on hit, equip text we can't turn into stats) are worth what the preset
-- or the player rated them; a damage proc is worth its attack power to weights that value attack
-- power; anything else adds nothing and marks the result "+?".
local function EffectValue(item, preset, ctx)
	local values = preset.effectValues or {}
	if item.id and values["i" .. item.id] then
		return Num(values["i" .. item.id]), false
	end
	local value, unrated = 0, false
	local apW = Weight(preset, "ATTACK_POWER")
	for _, e in ipairs(item.effects or {}) do
		if not e.scoreable then
			local v = e.spellId and values[tostring(e.spellId)]
			local ap = not v and apW > 0 and S.ProcAttackPower(e, ctx)
			if v then
				value = value + Num(v)
			elseif ap then
				value = value + ap * apW
			else
				unrated = true
			end
		end
	end
	return value, unrated
end

-- An item's value in a slot, linear (no caps): what the tooltip's "slot gain" divides by.
-- Returns value, unrated, unknown (a list of stat keys the stat list doesn't know).
function S.ItemValue(item, preset, slot, ctx)
	local stats = ItemStats(item, preset, slot, ctx)
	local value, unknown = 0, nil
	for key, v in pairs(stats) do
		if key == "DAMAGE_PER_SECOND" then
			-- weighed below, by where it's worn
		elseif not G.BY_KEY[key] then
			unknown = unknown or {}
			unknown[#unknown + 1] = key
			value = value + Weight(preset, key) * v -- a preset may still weigh it
		else
			value = value + Weight(preset, key) * v
		end
	end
	local dpsW, speedW = WeaponWeights(preset, item, slot)
	value = value + dpsW * Num(stats.DAMAGE_PER_SECOND)
	if item.weapon and item.weapon.speed then
		value = value + speedW * Num(item.weapon.speed)
	end
	local eff, unrated = EffectValue(item, preset, ctx)
	value = value + eff
	if unknown then table.sort(unknown) end
	return value, unrated, unknown
end

-- Sets: pieces worn per set, and the bonuses that loadout reaches.
local function SetBonuses(loadout, ctx)
	local count, seen = {}, {}
	for _, item in pairs(loadout) do
		if item and item.setId and not seen[item] then
			seen[item] = true
			count[item.setId] = (count[item.setId] or 0) + 1
		end
	end
	local reached = {}
	for setId, n in pairs(count) do
		local set = ctx and ctx.sets and (ctx.sets[setId] or ctx.sets[tostring(setId)])
		for _, bonus in ipairs(set and set.bonuses or {}) do
			if n >= Num(bonus.pieces) then
				reached[#reached + 1] = { setId = setId, bonus = bonus }
			end
		end
	end
	table.sort(reached, function(a, b)
		if a.setId ~= b.setId then return a.setId < b.setId end
		return Num(a.bonus.pieces) < Num(b.bonus.pieces)
	end)
	return reached, count
end
S.SetBonuses = SetBonuses

-- The cap on a stat in rating points, and the non-gear part (talents, race, buffs) in rating.
local function CapRating(cap, ctx)
	local rpp = ctx and ctx.ratingPerPercent and Num(ctx.ratingPerPercent[cap.stat])
	local limit
	if cap.targetRating then
		limit = Num(cap.targetRating)
	elseif cap.targetPercent and rpp and rpp > 0 then
		limit = Num(cap.targetPercent) * rpp
	end
	if not limit then return end
	local nonGear = cap.nonGearPercent
	if nonGear == nil or nonGear == "auto" then
		nonGear = ctx and ctx.nonGear and ctx.nonGear[cap.stat]
	end
	local base = 0
	if type(nonGear) == "number" then
		base = (rpp and rpp > 0) and nonGear * rpp or 0
	end
	return limit, base
end

-- f(T) = w * min(T, C) + w * over * max(0, T - C)
local function Capped(w, over, limit, total)
	return w * math.min(total, limit) + w * over * math.max(0, total - limit)
end

-- A whole loadout's score. Returns score, detail = { totals = { capped stat = gear rating },
-- unrated, unratedBonuses (set bonuses reached with no rating), unknown = { key = true },
-- bonuses = { reached set bonuses } }.
function S.LoadoutScore(loadout, preset, ctx)
	local score, unrated, unknown = 0, false, {}
	local unratedBonuses = 0
	local capTotals = {}
	local caps = {}
	for _, cap in ipairs(preset.caps or {}) do
		local limit, base = CapRating(cap, ctx)
		if limit then caps[cap.stat] = { cap = cap, limit = limit, base = base } capTotals[cap.stat] = 0 end
	end
	for _, slot in ipairs(G.SLOTS) do
		local item = loadout[slot.key]
		if item then
			local stats = ItemStats(item, preset, slot.key, ctx)
			for key, v in pairs(stats) do
				if caps[key] then
					capTotals[key] = capTotals[key] + v
				elseif key ~= "DAMAGE_PER_SECOND" then
					if not G.BY_KEY[key] then unknown[key] = true end
					score = score + Weight(preset, key) * v
				end
			end
			local dpsW, speedW = WeaponWeights(preset, item, slot.key)
			score = score + dpsW * Num(stats.DAMAGE_PER_SECOND)
			if item.weapon and item.weapon.speed then score = score + speedW * Num(item.weapon.speed) end
			local eff, u = EffectValue(item, preset, ctx)
			score = score + eff
			unrated = unrated or u
		end
	end
	local reached = SetBonuses(loadout, ctx)
	local bonusValues = preset.setBonusValues or {}
	for _, r in ipairs(reached) do
		local b = r.bonus
		for key, v in pairs(b.stats or {}) do
			if caps[key] then
				capTotals[key] = capTotals[key] + Num(v)
			else
				score = score + Weight(preset, key) * Num(v)
			end
		end
		local rated = bonusValues[r.setId .. ":" .. Num(b.pieces)]
		if rated then
			score = score + Num(rated)
		elseif b.text and not b.stats then
			unrated = true
			unratedBonuses = unratedBonuses + 1
		end
	end
	for key, c in pairs(caps) do
		local w = Weight(preset, key)
		local over = Num(c.cap.over)
		score = score + Capped(w, over, c.limit, c.base + capTotals[key]) - Capped(w, over, c.limit, c.base)
	end
	return score, { totals = capTotals, unrated = unrated, unratedBonuses = unratedBonuses, unknown = unknown, bonuses = reached }
end

-- How far a loadout is from each cap: { stat = rating short (negative: over) }.
function S.CapGaps(loadout, preset, ctx)
	local _, detail = S.LoadoutScore(loadout, preset, ctx)
	local gaps = {}
	for _, cap in ipairs(preset.caps or {}) do
		local limit, base = CapRating(cap, ctx)
		if limit then gaps[cap.stat] = limit - base - (detail.totals[cap.stat] or 0) end
	end
	return gaps
end

local function Copy(t)
	local out = {}
	for k, v in pairs(t) do out[k] = v end
	return out
end

local function IsOneHander(item, dualWield)
	local e = item and S.Equip(item.equipLoc)
	if not e then return false end
	return e.hand == "1H" or e.hand == "MH" or (dualWield and e.hand == "OH")
end

-- The best item you own (not worn) for a hand slot, by its linear value there.
local function BestOwned(ctx, preset, slot, accept, exclude)
	local best, bestValue
	for _, item in ipairs(ctx and ctx.owned or {}) do
		if item ~= exclude and accept(item) then
			local v = S.ItemValue(item, preset, slot, ctx)
			if not bestValue or v > bestValue then best, bestValue = item, v end
		end
	end
	return best
end

local function OffhandOK(item, dualWield)
	local e = item and S.Equip(item.equipLoc)
	if not e then return false end
	return e.hand == "OH" or e.hand == "SHIELD" or e.hand == "HELD" or (dualWield and e.hand == "1H")
end

local function MainhandOK(item)
	local e = item and S.Equip(item.equipLoc)
	return e and (e.hand == "1H" or e.hand == "MH") or false
end

local function IsTwoHander(item)
	local e = item and S.Equip(item.equipLoc)
	return e and e.hand == "2H" or false
end

local function SameItem(a, b)
	return a and b and a.id and b.id and a.id == b.id
end

-- The loadouts a candidate could make: { { loadout, replaced = { slot, ... }, label } }.
function S.Options(candidate, worn, preset, ctx)
	local equip = S.Equip(candidate.equipLoc)
	if not equip then return {} end
	local opts = preset.options or {}
	local dualWield = (ctx and ctx.canDualWield) and opts.dualWieldOk ~= false
	local out = {}
	local function Add(changes, label)
		local l = Copy(worn)
		local replaced = {}
		for slot, item in pairs(changes) do
			if item == false then item = nil end
			if worn[slot] or item then replaced[#replaced + 1] = slot end
			l[slot] = item
		end
		table.sort(replaced, function(a, b) return G.SLOT[a].order < G.SLOT[b].order end)
		out[#out + 1] = { loadout = l, replaced = replaced, label = label }
	end
	local hand = equip.hand
	if not hand or hand == "RANGED" then
		if #equip.slots == 1 then
			Add({ [equip.slots[1]] = candidate })
		else
			-- rings and trinkets: either slot; a unique item can only replace its own copy
			local a, b = equip.slots[1], equip.slots[2]
			if candidate.unique and SameItem(worn[a], candidate) then
				Add({ [a] = candidate })
			elseif candidate.unique and SameItem(worn[b], candidate) then
				Add({ [b] = candidate })
			else
				Add({ [a] = candidate })
				Add({ [b] = candidate })
			end
		end
		return out
	end
	local mh, oh = worn.MAINHAND, worn.OFFHAND
	if hand == "2H" then
		if opts.twoHandedOk == false then return out end
		Add({ MAINHAND = candidate, OFFHAND = false }, "2H")
		return out
	end
	if hand == "1H" or hand == "MH" then
		local changes = { MAINHAND = candidate }
		if IsTwoHander(mh) then
			changes.OFFHAND = BestOwned(ctx, preset, "OFFHAND", function(i) return OffhandOK(i, dualWield) end, candidate) or false
		end
		Add(changes, "MH")
	end
	if hand == "OH" or hand == "SHIELD" or hand == "HELD" or (hand == "1H" and dualWield) then
		local changes = { OFFHAND = candidate }
		if IsTwoHander(mh) then
			changes.MAINHAND = BestOwned(ctx, preset, "MAINHAND", MainhandOK, candidate) or false
		elseif SameItem(mh, candidate) and candidate.unique then
			changes = nil -- a unique one-hander can't be in both hands
		end
		if changes then Add(changes, "OH") end
	end
	return out
end

-- Compare a candidate with what's worn. Returns nil when it can't go anywhere, else
-- { delta, slotGain, overallGain, replaced = { slot, ... }, wornItems = { item, ... },
--   newSlot, unrated, unknown, score, newScore, label }.
--   slotGain    = delta / (linear value of what it replaces)   -- the tooltip number
--   overallGain = delta / (score of the whole worn loadout)    -- comparable across slots
-- slotGain is nil when nothing is replaced (newSlot) or what's replaced is worth nothing.
function S.Compare(candidate, worn, preset, ctx)
	candidate = Copy(candidate)
	candidate.candidate = true -- (gets the slot's best enchant when the preset assumes enchants)
	local options = S.Options(candidate, worn, preset, ctx)
	if #options == 0 then return end
	local base, baseDetail = S.LoadoutScore(worn, preset, ctx)
	local best
	for _, o in ipairs(options) do
		local score, detail = S.LoadoutScore(o.loadout, preset, ctx)
		local delta = score - base
		if not best or delta > best.delta + EPS then
			best = { delta = delta, option = o, score = score, detail = detail }
		end
	end
	local o = best.option
	local wornValue, wornItems = 0, {}
	for _, slot in ipairs(o.replaced) do
		local item = worn[slot]
		if item then
			wornItems[#wornItems + 1] = item
			wornValue = wornValue + S.ItemValue(item, preset, slot, ctx)
		end
	end
	local _, unrated, unknown = S.ItemValue(candidate, preset, o.replaced[1] or "", ctx)
	local result = {
		delta = best.delta, score = base, newScore = best.score, replaced = o.replaced, wornItems = wornItems,
		label = o.label, unknown = unknown, newSlot = #wornItems == 0,
		-- +?: the item has an unrated effect, or it reaches a set bonus nobody rated
		unrated = unrated or best.detail.unratedBonuses > baseDetail.unratedBonuses,
	}
	if #wornItems > 0 and wornValue > EPS then
		result.slotGain = best.delta / wornValue
	end
	if base > EPS then
		result.overallGain = best.delta / base
	end
	return result
end

-- "+4.2%", "-1.3%", or "≈ equal" inside half a percent. g is a fraction (0.042).
function S.FormatGain(g)
	if type(g) ~= "number" then return nil end
	if math.abs(g) < 0.005 then return "\226\137\136 equal" end -- U+2248
	local pct = math.floor(g * 1000 + 0.5) / 10
	if pct > 0 then return ("+%.1f%%"):format(pct) end
	return ("%.1f%%"):format(pct)
end

-- Upgrade, downgrade or about equal, for colours: "up", "down", "equal".
function S.Direction(g)
	if type(g) ~= "number" or math.abs(g) < 0.005 then return "equal" end
	return g > 0 and "up" or "down"
end
