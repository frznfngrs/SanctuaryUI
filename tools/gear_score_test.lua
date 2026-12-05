-- Run from the repo root: lua5.1 tools/gear_score_test.lua
-- Gear Upgrades' scoring engine (GearScore.lua) and preset tools (GearPresets.lua) against the
-- golden vectors in tools/gear_vectors/score.json and presets.json. The vectors come from the sanctuary-gear repo
-- (packages/scoring/vectors, copied here by its `npm run gen`); the portal's TypeScript engine
-- passes the same file, so game and web show the same numbers. Within 1e-6, as the spec asks.
SanctuaryUI = nil
dofile("tools/wow_format_guard.lua")

local function Load(path)
	local chunk = assert(loadfile(path))
	chunk("SanctuaryUI", {})
end
Load("SanctuaryUI/GearStats.lua")
Load("SanctuaryUI/GearJSON.lua")
Load("SanctuaryUI/GearScore.lua")
Load("SanctuaryUI/GearPresets.lua")
local ns = SanctuaryUI
local S, J, P = ns.GearScore, ns.GearJSON, ns.GearPresets

local f = assert(io.open("tools/gear_vectors/score.json", "rb"))
local text = f:read("*a")
f:close()
local data = assert(J.Decode(text))

local TOL = 1e-6
local pass, fail = 0, 0

local function Same(got, want)
	if type(want) == "number" then
		return type(got) == "number" and math.abs(got - want) <= TOL
	elseif type(want) == "table" then
		if type(got) ~= "table" then return false end
		for k, v in pairs(want) do
			if not Same(got[k], v) then return false end
		end
		for k in pairs(got) do
			if want[k] == nil then return false end
		end
		return true
	end
	return got == want
end

local function Show(v)
	if type(v) == "table" then return J.Encode(v) end
	return tostring(v)
end

-- JSON null comes back as nil, so the vectors' nulls are simply missing keys.
local function Run(c, op)
	local preset, ctx, worn = c.preset, c.ctx, c.loadout or {}
	if op.op == "itemValue" then
		local value, unrated, unknown = S.ItemValue(op.item, preset, op.slot, ctx)
		return { value = value, unrated = unrated, unknown = unknown }
	elseif op.op == "loadoutScore" then
		return { score = (S.LoadoutScore(worn, preset, ctx)) }
	elseif op.op == "capGaps" then
		return { gaps = S.CapGaps(worn, preset, ctx) }
	elseif op.op == "compare" then
		local r = S.Compare(op.candidate, worn, preset, ctx)
		if not r then return { none = true } end
		return {
			delta = r.delta, slotGain = r.slotGain, overallGain = r.overallGain, replaced = r.replaced,
			newSlot = r.newSlot, unrated = r.unrated, unknown = r.unknown, label = r.label,
		}
	elseif op.op == "format" then
		return { text = S.FormatGain(op.value) }
	end
	error("unknown op " .. tostring(op.op))
end

for _, c in ipairs(data.cases) do
	for i, op in ipairs(c.ops) do
		local ok, got = pcall(Run, c, op)
		local bad
		if not ok then
			bad = "error: " .. tostring(got)
		else
			for k, want in pairs(op.expect) do
				if not Same(got[k], want) then
					bad = ("%s = %s, expected %s"):format(k, Show(got[k]), Show(want))
					break
				end
			end
			if not bad then
				for k, v in pairs(got) do
					if op.expect[k] == nil and v ~= nil then
						bad = ("%s = %s, expected nothing"):format(k, Show(v))
						break
					end
				end
			end
		end
		if bad then
			fail = fail + 1
			print(("FAIL %s #%d (%s): %s"):format(c.name, i, op.op, bad))
		else
			pass = pass + 1
		end
	end
end

-- Presets: Pawn tags, priority lists, merges.
local function ReadJSON(path)
	local fh = assert(io.open(path, "rb"))
	local t = fh:read("*a")
	fh:close()
	return assert(J.Decode(t))
end
local function RunPreset(op)
	if op.op == "pawnParse" then
		local r, err = P.ParsePawn(op.text)
		if not r then return { error = err } end
		return r
	elseif op.op == "toPawn" then
		local tag, note = P.ToPawn(op.preset, op.name, op.className)
		return { tag = tag, note = note }
	elseif op.op == "priority" then
		return { list = P.Priority(op.stats) }
	elseif op.op == "weightsFromPriority" then
		local ties
		if op.ties then
			ties = {}
			for k, v in pairs(op.ties) do ties[tonumber(k)] = v end
		end
		return { weights = P.WeightsFromPriority(op.list, ties, op.top) }
	elseif op.op == "merge3" then
		local merged, conflicts = P.Merge3(op.old, op.new, op.mine)
		return { merged = merged, conflicts = conflicts }
	elseif op.op == "diff" then
		return { list = P.Diff(op.a, op.b) }
	elseif op.op == "uniqueName" then
		return { name = P.UniqueName(op.name, op.taken) }
	elseif op.op == "ratingPerPercent" then
		return { rpp = P.RatingPerPercent(op.level, op.base) }
	end
	error("unknown op " .. tostring(op.op))
end
for i, op in ipairs(ReadJSON("tools/gear_vectors/presets.json").ops) do
	local ok, got = pcall(RunPreset, op)
	local bad
	if not ok then
		bad = "error: " .. tostring(got)
	elseif not Same(got, op.expect) then
		bad = ("got %s, expected %s"):format(Show(got), Show(op.expect))
	end
	if bad then
		fail = fail + 1
		print(("FAIL presets #%d (%s): %s"):format(i, op.op, bad))
	else
		pass = pass + 1
	end
end

-- The JSON codec round-trips what share strings carry.
local sample = { v = 1, kind = "preset", stats = { STRENGTH = 1.25, HIT_RATING = 0.8 }, caps = J.Array({}), name = "Fury \"raid\"\n\226\137\136", list = { 1, 2, 3 } }
local back = J.Decode(J.Encode(sample))
if back and back.name == sample.name and back.stats.HIT_RATING == 0.8 and #back.list == 3 and J.Encode(back) == J.Encode(sample) then
	pass = pass + 1
else
	fail = fail + 1
	print("FAIL json round trip: " .. tostring(back and J.Encode(back)))
end
for _, bad in ipairs({ "{", "[1,2", '{"a":}', '"\\x"', ("["):rep(40) .. ("]"):rep(40), "1 2" }) do
	local v, err = J.Decode(bad)
	if v == nil and err then pass = pass + 1 else fail = fail + 1 print("FAIL json accepted " .. bad) end
end

print(("gear score: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
