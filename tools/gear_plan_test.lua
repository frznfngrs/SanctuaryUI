-- Run from the repo root: lua5.1 tools/gear_plan_test.lua
-- The planner (GearPlanModel.lua) against sanctuary-gear's packages/scoring/vectors/plan.json,
-- projected exactly as vectors/plan_project.ts projects the TypeScript planner: numbers within
-- 1e-6, strings byte for byte. Same file both sides, so game and portal rank alike.
SanctuaryUI = nil
dofile("tools/wow_format_guard.lua")
local function Load(path) assert(loadfile(path))("SanctuaryUI", {}) end
Load("SanctuaryUI/GearJSON.lua")
Load("SanctuaryUI/GearPlanModel.lua")
local ns = SanctuaryUI
local J, M = ns.GearJSON, ns.GearPlanModel

local fh = assert(io.open("tools/gear_vectors/plan.json", "rb"))
local data = assert(J.Decode(fh:read("*a")))
fh:close()

local function Opt(o)
	return {
		sourceId = o.sourceId, kind = o.kind, filter = o.filter, plannable = o.plannable, gate = o.gate, reason = o.reason,
		hours = o.plannable and o.hours or nil, timeHours = o.plannable and o.timeHours or nil, hoursLo = o.hoursLo, hoursHi = o.hoursHi,
		gold = o.gold, weeks = o.weeks, dropChance = o.dropChance, chance = o.chance, confidence = o.confidence,
		dest = o.dest.key, destName = o.dest.name, label = o.label, effort = o.effort, opens = o.opens,
	}
end

local function Map(list, fn)
	local out = J.Array({})
	for i, x in ipairs(list) do out[i] = fn(x) end
	return out
end

local function Run(c, op)
	local d, char, style = op.data or c.data, op.char or c.char, op.style or c.style
	local k = op.op
	if k == "fmt" then
		local f, x = op.fn, op.x
		local text = f == "fmt1" and M.fmt1(x) or f == "gold" and M.fmtGold(x) or f == "gain" and M.fmtGainPct(x) or f == "hours" and M.fmtHours(x)
			or f == "range" and M.hoursRangeText(x, op.y) or f == "oneIn" and M.oneIn(x) or "?"
		return { text = text }
	elseif k == "smoothedChance" then return { p = M.smoothedChance(op.p0, op.kills, op.drops) }
	elseif k == "chanceBand" then local lo, hi = M.chanceBand(op.p, op.kills) return { lo = lo, hi = hi }
	elseif k == "repNeeded" then return { points = M.repNeeded(op.from, op.to) }
	elseif k == "itemGate" then return { gate = M.itemGate(op.itemId, d, char, style) }
	elseif k == "itemOptions" then return { options = Map(M.itemOptions(op.itemId, d, char, style), Opt) }
	elseif k == "plan" then
		local r = M.plan(op.cands, d, char, style, op.mode or "value")
		return {
			entries = Map(r.entries, function(e) return { itemId = e.itemId, tier = e.tier, value = e.value, best = e.best.sourceId, hours = e.best.hours,
				atLevel = e.atLevel, why = e.why, options = Map(e.options, function(o) return o.sourceId end) } end),
			cantPlan = Map(r.cantPlan, function(u) return { itemId = u.itemId, reason = u.reason } end),
			gated = Map(r.gated, function(u) return { itemId = u.itemId, reason = u.reason } end),
		}
	elseif k == "windowLabel" then return { text = M.windowLabel(char, style) }
	elseif k == "getFirst" then
		local r = M.plan(op.cands, d, char, style, "value")
		return { all = Map(r.entries, function(e) return e.itemId end), first = Map(M.getFirst(r.entries, d), function(e) return e.itemId end) }
	elseif k == "tonight" then
		local r = M.plan(op.cands, d, char, style, "value")
		return { picks = Map(M.tonight(r.entries, op.n or 3, op.top or 10), function(p)
			return { key = p.key, score = p.score, hours = p.hours, covers = p.covers, top = p.top, items = J.Array(p.items), sentence = p.sentence } end) }
	elseif k == "shopping" then
		local v = M.shopping(op.list, d, char, style)
		return {
			groups = Map(v.groups, function(g) return { key = g.key, name = g.name, gold = g.gold, hours = g.hours, wanted = g.wanted,
				lines = Map(g.lines, function(l) return { id = l.id, state = l.state, owned = l.owned } end) } end),
			reagents = Map(v.reagents, function(r) return { itemId = r.itemId, n = r.n, have = r.have, need = r.need, price = r.price } end),
			gold = v.gold, hours = v.hours, short = v.short,
		}
	end
	error("unknown op " .. tostring(k))
end

local TOL = 1e-6
local function Same(got, want, path)
	if type(want) == "number" then
		if type(got) ~= "number" or math.abs(got - want) > TOL then return false, path end
		return true
	elseif type(want) == "table" then
		if type(got) ~= "table" then return false, path end
		for key, v in pairs(want) do
			local ok, at = Same(got[key], v, path .. "." .. tostring(key))
			if not ok then return false, at end
		end
		for key, v in pairs(got) do
			if want[key] == nil and v ~= nil and not (type(v) == "table" and next(v) == nil) then return false, path .. "." .. tostring(key) .. " (extra)" end
		end
		return true
	end
	if got ~= want then return false, path end
	return true
end

local pass, fail = 0, 0
for _, c in ipairs(data.cases) do
	for i, op in ipairs(c.ops) do
		local ok, got = pcall(Run, c, op)
		local good, at
		if ok then good, at = Same(got, op.expect, "") else at = "error " .. tostring(got) end
		if good then
			pass = pass + 1
		else
			fail = fail + 1
			if fail <= 12 then
				print(("FAIL %s #%d (%s) at %s"):format(c.name, i, op.op, tostring(at)))
				if ok then print("  got  " .. J.Encode(got):sub(1, 400)) print("  want " .. J.Encode(op.expect):sub(1, 400)) end
			end
		end
	end
end
print(("gear plan: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
