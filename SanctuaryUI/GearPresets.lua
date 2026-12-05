SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearPresets = ns.GearPresets or {}
local P = ns.GearPresets

-- Gear Upgrades' weight presets: the shipped ones (GearPresetData.lua, or newer ones from the
-- SanctuaryUI_GearData addon), picking one for a character, the priority list that turns an
-- order of stats into weights, Pawn scale tags in and out, and the three-way merge offered when
-- a preset you forked gets updated. No WoW API in this file (tests run it in plain Lua); the
-- user's own presets are handed in by GearSync.

local G = ns.GearStats

local function Copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = Copy(x) end
	return out
end
P.Copy = Copy

-- The built-in presets: the data addon's when it is newer, else the shipped ones.
function P.Builtins()
	local data = SanctuaryUIGearData
	local shipped = ns.GearPresetData and ns.GearPresetData.LIST or {}
	if type(data) == "table" and type(data.presets) == "table" and type(data.meta) == "table"
		and ns.GearPresetData and tostring(data.meta.presetsBuilt or "") > tostring(ns.GearPresetData.BUILT or "") then
		return data.presets
	end
	return shipped
end

-- Look a preset up by id among the built-ins and the user's (a table id -> preset).
function P.Get(id, user)
	if user and user[id] then return user[id] end
	for _, p in ipairs(P.Builtins()) do
		if p.id == id then return p end
	end
end

-- Every preset for a class, built-ins first in their shipped order, then the user's by name.
function P.ForClass(class, user)
	local out = {}
	for _, p in ipairs(P.Builtins()) do
		if p.class == class then out[#out + 1] = p end
	end
	local mine = {}
	for _, p in pairs(user or {}) do
		if not p.deleted and (p.class == class or not p.class) then mine[#mine + 1] = p end
	end
	table.sort(mine, function(a, b) return tostring(a.name) < tostring(b.name) end)
	for _, p in ipairs(mine) do out[#out + 1] = p end
	return out
end

-- The built-in preset for a character: class, its talent tree ("WARRIOR:FURY"), level, and the
-- content wanted at 60 ("raid" or "dungeon"). Prefers the tree's first variant (the shipped
-- order lists the usual build first), falls back to the class's first, then anything.
-- hint: an optional variant ("fury2h", "bear") the caller worked out from gear or form.
function P.Pick(class, specKey, level, content, hint)
	local band = (level or 60) < 60 and "leveling" or (content == "dungeon" and "dungeon" or "raid")
	local first, classFirst
	for _, p in ipairs(P.Builtins()) do
		if p.class == class and p.content == band then
			if p.specKey == specKey then
				if hint and p.variant == hint then return p end
				first = first or p
			end
			classFirst = classFirst or p
		end
	end
	return first or classFirst
end

-- The stats in a preset by weight, biggest first: what the priority view shows.
function P.Priority(stats)
	local list = {}
	for key, w in pairs(stats or {}) do
		if type(w) == "number" and w > 0 then list[#list + 1] = key end
	end
	table.sort(list, function(a, b)
		if stats[a] ~= stats[b] then return stats[a] > stats[b] end
		local oa, ob = G.BY_KEY[a], G.BY_KEY[b]
		return (oa and oa.order or 999) < (ob and ob.order or 999)
	end)
	return list
end

-- An order of stats into weights (spec 8.5): the first gets `top` (default 1.0), each next one
-- r = 0.85 of the one before, unless tied with it (ties[i] = true: stat i is "about equal" to
-- stat i - 1). Weights are rounded to 4 places so both engines agree on the string forms.
P.RATIO = 0.85
function P.WeightsFromPriority(list, ties, top, ratio)
	local out = {}
	local w = top or 1
	ratio = ratio or P.RATIO
	for i, key in ipairs(list) do
		if i > 1 and not (ties and ties[i]) then w = w * ratio end
		out[key] = math.floor(w * 10000 + 0.5) / 10000
	end
	return out
end

-- Pawn scale tags --------------------------------------------------------------------------
-- ( Pawn: v1: "Name": Class=Warrior, Spec=2, Strength=1, HitRating=2.1, Dps=3.2 )
-- Pawn's own names map to our keys (GearStats PAWN); unknown names are reported, not kept.

local PAWN_META = { class = true, spec = true, caption = true }

-- Returns { name, class, spec, stats, ignored = { name, ... } } or nil, error.
function P.ParsePawn(text)
	if type(text) ~= "string" then return nil, "not text" end
	if #text > 20000 then return nil, "too long" end
	local name, body = text:match('^%s*%(%s*Pawn%s*:%s*v1%s*:%s*"([^"]*)"%s*:%s*(.-)%s*%)%s*$')
	if not name then return nil, "not a Pawn scale tag" end
	local out = { name = name, stats = {}, ignored = {} }
	for part in (body .. ","):gmatch("([^,]*),") do
		local k, v = part:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
		if k then
			local lower = k:lower()
			if PAWN_META[lower] then
				out[lower] = v
			else
				-- plain decimals only (tonumber would also take hex, "inf" and "nan")
				local plain = v:match("^[-+]?%d+%.?%d*[eE]?[-+]?%d*$") or v:match("^[-+]?%.%d+[eE]?[-+]?%d*$")
				local n = plain and tonumber(v)
				local key = G.PAWN[lower]
				if key and n and n == n and math.abs(n) < 1e6 then
					out.stats[key] = n
				else
					out.ignored[#out.ignored + 1] = k
				end
			end
		elseif part:match("%S") then
			out.ignored[#out.ignored + 1] = (part:gsub("^%s+", ""):gsub("%s+$", ""))
		end
	end
	table.sort(out.ignored)
	return out
end

local function Num4(n)
	local s = ("%.4f"):format(n):gsub("0+$", ""):gsub("%.$", "")
	if s == "-0" then s = "0" end
	return s
end
P.Num4 = Num4

-- A preset as a Pawn tag. Caps can't be written in Pawn's format, so a note says so.
-- Returns the tag and a note (or nil).
function P.ToPawn(preset, name, className)
	local parts = {}
	for _, s in ipairs(G.LIST) do
		local w = preset.stats and preset.stats[s.key]
		if type(w) == "number" and w ~= 0 and s.pawn[1] then
			parts[#parts + 1] = s.pawn[1] .. "=" .. Num4(w)
		end
	end
	local head = ('( Pawn: v1: "%s": '):format(((name or preset.name or "SanctuaryUI"):gsub('"', "'")))
	if className then head = head .. "Class=" .. className .. ", " end
	local note
	if preset.caps and #preset.caps > 0 then
		note = "Pawn has no caps: the hit cap is left out, so Pawn will keep valuing hit past it."
	end
	return head .. table.concat(parts, ", ") .. " )", note
end

-- A Pawn name that doesn't clash with names already used: "Fury", "Fury (2)", "Fury (3)".
function P.UniqueName(name, taken)
	if not taken[name] then return name end
	local n = 2
	while taken[("%s (%d)"):format(name, n)] do n = n + 1 end
	return ("%s (%d)"):format(name, n)
end

-- Forks and updates ------------------------------------------------------------------------

-- A user copy of a preset, remembering what it came from.
function P.Fork(preset, newId, name)
	local p = Copy(preset)
	p.id = newId
	p.name = name or ((preset.name or "Preset") .. " (mine)")
	p.builtIn = false
	p.visibility = "private"
	p.base = { id = preset.id, rev = preset.rev or 1, stats = Copy(preset.stats or {}) }
	p.rev = 1
	p.source = { kind = "user", name = "Your copy of " .. (preset.name or "a preset") }
	return p
end

-- Three-way merge of stat weights when the preset a fork came from moved on (spec 8.5):
-- old = the base the fork was made from, new = the base now, mine = the fork.
-- Returns merged (upstream taken wherever mine still equals old), and conflicts =
-- { { stat, old, new, mine }, ... } where both sides changed it differently.
function P.Merge3(old, new, mine)
	local keys, seen = {}, {}
	for _, t in ipairs({ old or {}, new or {}, mine or {} }) do
		for k in pairs(t) do
			if not seen[k] then seen[k] = true keys[#keys + 1] = k end
		end
	end
	table.sort(keys)
	local merged, conflicts = {}, {}
	local function Eq(a, b) return (a or 0) == (b or 0) end
	for _, k in ipairs(keys) do
		local o, n, m = old and old[k], new and new[k], mine and mine[k]
		if Eq(m, o) then
			merged[k] = n
		elseif Eq(o, n) or Eq(m, n) then
			merged[k] = m
		else
			merged[k] = m
			conflicts[#conflicts + 1] = { stat = k, old = o or 0, new = n or 0, mine = m or 0 }
		end
		if merged[k] == 0 then merged[k] = nil end
	end
	return merged, conflicts
end

-- How a fork differs from its base now: { { stat, base, mine } } (for "Review changes").
function P.Diff(a, b)
	local out, seen = {}, {}
	for _, t in ipairs({ a or {}, b or {} }) do
		for k in pairs(t) do
			if not seen[k] then
				seen[k] = true
				if (a and a[k] or 0) ~= (b and b[k] or 0) then
					out[#out + 1] = { stat = k, base = a and a[k] or 0, mine = b and b[k] or 0 }
				end
			end
		end
	end
	table.sort(out, function(x, y) return x.stat < y.stat end)
	return out
end

-- Rating points per 1% at a level. Level 60 comes from the data; below it, ratings scale the
-- way they did in the rating era: (level - 8) / 52 of the level-60 value, flat below 10.
-- [UNVERIFIED on Forever]
function P.RatingPerPercent(level, base)
	base = base or (ns.GearPresetData and ns.GearPresetData.RATING_PER_PERCENT) or {}
	level = level or 60
	local f = 1
	if level < 60 then f = (math.max(level, 10) - 8) / 52 end
	local out = {}
	for k, v in pairs(base) do out[k] = v * f end
	return out
end
