SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearSources = ns.GearSources or {}
local S = ns.GearSources

-- Where gear comes from, read from the SanctuaryUI Gear Data addons (SanctuaryUI_GearData: the
-- always-loaded core with Meta.lua and the companion's Inbox.lua; SanctuaryUI_GearData_<CLASS>:
-- this class's gear and sources, loaded on demand out of combat). Built by sanctuary-gear's
-- apps/pipeline from forever-db (GPL-3.0) and the client tables.
--
-- An item's stats: the game's own when it has the item loaded (GearItems), else the data's
-- (worked out from the client tables, missing for items the server patches in), else unknown
-- until the game loads it (asked for in batches).

local G, I = ns.GearStats, ns.GearItems

local loaded -- this class's data table, once loaded
local why -- why it isn't: "missing", "combat", "disabled"

local function Plain(v)
	return v ~= nil and not ns.Secret(v)
end

function S.Meta()
	local d = SanctuaryUIGearData
	return type(d) == "table" and d.meta or nil
end

-- This class's data (or nil, reason).
function S.Load()
	if loaded then return loaded end
	local class = ns.GearChar.Class()
	local d = SanctuaryUIGearData
	if not class then return nil, "loading" end
	if type(d) == "table" and d.class and d.class[class] then
		loaded = d.class[class]
		return loaded
	end
	if not (C_AddOns and C_AddOns.LoadAddOn) then return nil, "missing" end
	if InCombatLockdown() then return nil, "combat" end
	local name = "SanctuaryUI_GearData_" .. class
	local ok, done, reason = pcall(C_AddOns.LoadAddOn, name)
	d = SanctuaryUIGearData
	if ok and done and type(d) == "table" and d.class and d.class[class] then
		loaded = d.class[class]
		ns.Log("gear: loaded %s", name)
		return loaded
	end
	why = (ok and reason) and tostring(reason):lower() or "missing"
	ns.Log("gear: %s not loaded (%s)", name, why)
	return nil, why
end

local INV = { [1] = "INVTYPE_HEAD", [2] = "INVTYPE_NECK", [3] = "INVTYPE_SHOULDER", [5] = "INVTYPE_CHEST", [6] = "INVTYPE_WAIST",
	[7] = "INVTYPE_LEGS", [8] = "INVTYPE_FEET", [9] = "INVTYPE_WRIST", [10] = "INVTYPE_HAND", [11] = "INVTYPE_FINGER",
	[12] = "INVTYPE_TRINKET", [13] = "INVTYPE_WEAPON", [14] = "INVTYPE_SHIELD", [15] = "INVTYPE_RANGED", [16] = "INVTYPE_CLOAK",
	[17] = "INVTYPE_2HWEAPON", [20] = "INVTYPE_ROBE", [21] = "INVTYPE_WEAPONMAINHAND", [22] = "INVTYPE_WEAPONOFFHAND",
	[23] = "INVTYPE_HOLDABLE", [25] = "INVTYPE_THROWN", [26] = "INVTYPE_RANGEDRIGHT", [28] = "INVTYPE_RELIC" }
S.INV = INV

-- The data's row for an item: { id, name, quality, ilvl, reqLevel, equipLoc, classID,
-- subclassID, bind, setId, unique, stats, speed, minRep } or nil.
function S.Info(id)
	local d = S.Load()
	local r = d and d.items[id]
	if not r then return end
	return { id = id, name = r[1], quality = r[2], ilvl = r[3], reqLevel = r[4] or 0, equipLoc = INV[r[5]], classID = r[6],
		subclassID = r[7], bind = r[8], setId = r[9], unique = r[10], stats = r[11], speed = r[12], minRep = r[13], pvpRank = r[14], buy = r[15], side = r[16] }
end

-- A record GearScore can score: the game's own if loaded, else one built from the data's stats.
-- Returns record, "game" | "data", or nil, "unknown" (asked for; try again later).
local link = {}
local function Link(id)
	link[id] = link[id] or ("item:" .. id .. ":0:0:0:0:0:0:0")
	return link[id]
end

function S.Record(id)
	local rec = I.Get(Link(id))
	if rec then return rec, "game" end
	local info = S.Info(id)
	if info and info.stats then
		local r = { id = id, name = info.name, quality = info.quality, ilvl = info.ilvl, reqLevel = info.reqLevel, equipLoc = info.equipLoc,
			classID = info.classID, subclassID = info.subclassID, bind = info.bind, setId = info.setId, unique = info.unique, stats = {}, effects = {} }
		for k, v in pairs(info.stats) do r.stats[k] = v end
		if info.speed then r.weapon = { speed = info.speed } end
		if info.pvpRank then r.needsRank = "PvP rank " .. info.pvpRank end
		local factionId, need = S.RepNeed(info.minRep)
		if need then
			local have, name = ns.GearChar.Standing(factionId)
			if not have or have < need then
				r.needsRep = { factionId = factionId, faction = S.FactionName(factionId, name), standing = S.STANDING[need] or "Exalted", level = need }
			end
		end
		return r, "data"
	end
	return nil, "unknown"
end

-- The faction and standing an item needs, for your side: { faction, standing }, or
-- { alliance, standing, horde } for battleground quartermaster goods (each side's quartermaster
-- sells it for its own faction); faction 0 when the data doesn't know which.
function S.RepNeed(minRep)
	if type(minRep) ~= "table" or not minRep[2] then return nil end
	local factionId = minRep[1]
	if minRep[3] and minRep[3] ~= 0 and S.MySide() == "H" then factionId = minRep[3] end
	return factionId, minRep[2]
end

-- A faction's name: the game's, else the data's, else "reputation" (as in "Needs Honored reputation").
function S.FactionName(factionId, gameName)
	if gameName and gameName ~= "" then return gameName end
	local d = S.Load()
	local n = d and d.faction and d.faction[factionId]
	if n and n ~= "" then return n end
	return "reputation"
end

S.STANDING = { [0] = "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

-- Your side: "A", "H", or nil while the client won't say.
function S.MySide()
	local f = UnitFactionGroup and UnitFactionGroup("player")
	if not f or ns.Secret(f) then return end
	return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

-- Is an NPC's side ("A", "H", "AH" or nil) open to you? Hostile mobs drop for anyone; this is
-- for vendors and quest givers.
function S.SideOk(side, mine)
	mine = mine or S.MySide()
	if not mine or not side or side == "AH" then return true end
	return side == mine
end

-- Sources, readable: { { kind, chance (0-1 or nil), npc = { name, minLv, maxLv, rank, place }, place = { name, raid, size },
-- price, quest = { title, level, minLevel, steps }, recipe = { out, skill, rank, reagents, taughtBy }, minLevel } }.
local SKILL_NAME = { [164] = "Blacksmithing", [165] = "Leatherworking", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting",
	[171] = "Alchemy", [755] = "Jewelcrafting", [185] = "Cooking", [129] = "First Aid" }
S.SKILL_NAME = SKILL_NAME

local function Npc(d, id)
	local n = d.npc[id]
	if not n then return { name = "creature " .. tostring(id) } end
	return { id = id, name = n[1], minLv = n[2], maxLv = n[3], rank = n[4], place = n[5], side = n[6] }
end

-- Is an instance (or a later phase, place -2) open today? The data says nil (open), a date it
-- opens, or "unannounced".
function S.IsOpen(opens, today)
	if opens == nil then return true end
	if opens == "unannounced" then return false end
	today = today or date("%Y-%m-%d")
	return today >= opens
end

local function Place(d, id)
	local p = id and d.place[id]
	if not p then return end
	return { id = id, name = p[1], raid = p[2] and true or false, size = p[3], opens = p[4], open = S.IsOpen(p[4]) }
end

function S.Sources(id)
	local d = S.Load()
	local rows = d and d.src[id]
	local out = {}
	for _, r in ipairs(rows or {}) do
		local kind = r[1]
		local s = { kind = kind }
		if kind == "drop" then
			s.npc = Npc(d, r[2])
			s.chance = (r[3] and r[3] > 0) and r[3] / 10000 or nil
			s.place = Place(d, r[4] or s.npc.place)
			s.boss = s.npc.rank == 3 or (s.place ~= nil and (s.npc.rank or 0) >= 1)
			s.open = not s.place or s.place.open
		elseif kind == "object" or kind == "container" then
			s.from = r[2]
			s.chance = (r[3] and r[3] > 0) and r[3] / 10000 or nil
			-- a chest in a shut raid (the Four Horsemen's) waits for it
			s.place = kind == "object" and Place(d, r[4]) or nil
			s.open = not s.place or s.place.open
		elseif kind == "vendor" then
			s.npc = Npc(d, r[2])
			s.price = r[3]
			-- a reputation only a shut raid gives (Zandalar Tribe, Brood of Nozdormu...)
			s.gate = Place(d, r[4])
			s.open = not s.gate or s.gate.open
			-- a vendor of the other side isn't yours to buy from
			if not S.SideOk(s.npc.side) then s.open, s.otherSide = false, true end
		elseif kind == "quest" then
			local q = d.quest[r[2]]
			s.quest = q and { id = r[2], title = q[1], level = q[2], minLevel = q[3], steps = q[4] or 1, giver = q[5] } or { id = r[2], title = "quest " .. r[2], steps = 1 }
			s.choice = r[3] == 1
			-- a quest whose chain needs items that only drop in a raid opens with that raid
			s.gate = Place(d, r[4])
			s.open = not s.gate or s.gate.open
			local giver = s.quest.giver
			local gnpc = type(giver) == "string" and giver:sub(1, 1) == "c" and d.npc[tonumber(giver:sub(2))]
			if gnpc and not S.SideOk(gnpc[6]) then s.open, s.otherSide = false, true end
		elseif kind == "craft" then
			local rc = d.recipe[r[2]]
			s.recipe = rc and { spell = r[2], out = rc[1], skill = rc[2], skillName = SKILL_NAME[rc[2]], rank = rc[3], reagents = rc[4] or {}, taughtBy = rc[5] or {} } or { spell = r[2] }
			-- plans or reagents that only a shut raid gives
			s.gate = Place(d, r[3])
			s.open = not s.gate or s.gate.open
		elseif kind == "world" then
			s.minLevel = r[2]
		end
		if s.open == nil then s.open = true end
		out[#out + 1] = s
	end
	return out
end

-- Items of the data that go in a slot, for a level: ids sorted by item level, best first.
-- maxLevel: the highest required level to include (your level for "now").
local bySlot -- slot key -> { id, ... }
function S.ForSlot(slotKey, maxLevel)
	local d = S.Load()
	if not d then return {} end
	if not bySlot then
		bySlot = {}
		for id, r in pairs(d.items) do
			local equip = G.EQUIP[INV[r[5]] or ""]
			for _, slot in ipairs(equip and equip.slots or {}) do
				bySlot[slot] = bySlot[slot] or {}
				table.insert(bySlot[slot], id)
			end
		end
		for _, list in pairs(bySlot) do
			table.sort(list, function(a, b) return (d.items[a][3] or 0) > (d.items[b][3] or 0) end)
		end
	end
	local out = {}
	for _, id in ipairs(bySlot[slotKey] or {}) do
		if (d.items[id][4] or 0) <= (maxLevel or 60) then out[#out + 1] = id end
	end
	return out
end

-- Ask the game for items the data has no stats for, a few at a time (they then score as the
-- game's own). Returns how many are still waiting.
local queue, queued = {}, {}
function S.Want(id)
	if queued[id] then return end
	queued[id] = true
	queue[#queue + 1] = id
end

local pumping
local function Pump()
	if InCombatLockdown() then pumping = nil return end
	if #queue == 0 then
		pumping = nil
		-- everything asked for has had its chance to load: rank again with the game's own numbers
		C_Timer.After(1.5, function()
			local r = ns.GearPlan.results
			if #queue == 0 and r and r.done and r.wantRecheck and not ns.GearPlan.building then
				r.wantRecheck = nil
				-- rank once more with the game's own numbers for the top picks
				local keep = r.rev
				ns.GearPlan.Start(function() if ns.Gear.onChange then pcall(ns.Gear.onChange) end end)
				if ns.GearPlan.building then ns.GearPlan.building.recheckOf = keep end
			end
		end)
		return
	end
	for _ = 1, 20 do
		local id = table.remove(queue, 1)
		if not id then break end
		I.Get(Link(id)) -- asks the client when it isn't loaded
	end
	C_Timer.After(0.25, Pump)
end

function S.Pump()
	if pumping or #queue == 0 then return #queue end
	pumping = true
	Pump()
	return #queue
end

function S.Waiting()
	return #queue
end

-- Can the data's item be worn by this character at all (class, faction-free)? Armor kind and
-- weapon kind by class; the data already holds only this class's gear, so this is a guard.
function S.Usable(info)
	return info and ns.Gear.ClassCanUse(ns.GearChar.Class(), info) or false
end
