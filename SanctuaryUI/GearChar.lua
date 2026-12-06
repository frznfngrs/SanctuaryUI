SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearChar = ns.GearChar or {}
local C = ns.GearChar

-- Gear Upgrades' view of the character: its spec, what it wears, what gear sits in its bags and
-- bank, the context GearScore needs (rating per %, hit from talents, sets, dual wield), and the
-- snapshot kept in SanctuaryUIGear.chars for the Alts tab, the portal and "upgrade for your alt".
-- Reads happen out of combat only; the snapshot holds gear-relevant items only.

local G = ns.GearStats
local I = ns.GearItems

local function Plain(v)
	return v ~= nil and not ns.Secret(v)
end

function C.Class()
	local _, token = UnitClass("player")
	return Plain(token) and token or nil
end

-- The talent tree with the most points spent, by name ("Fury"). Forever's specialization API
-- names the class itself ("Warrior", probe 2026-12-05); its talent frame (Blizzard_PlayerSpells,
-- Camelot) splits the class's one trait tree into three groups and reads each group's spent
-- points, so this does the same. nil below 10 or with no points spent.
function C.TalentTree()
	local T = C_Traits
	if not (T and T.GetConfigInfo and T.GetGroupDisplayInfoByTreeID and T.GetGroupCurrencyInfo) then return end
	local configID
	local S = C_SpecializationInfo
	if S and S.GetActiveSpecGroup and S.GetCombatConfigIDForSpecGroup then
		local ok, group = pcall(S.GetActiveSpecGroup)
		if ok and Plain(group) then
			local ok2, id = pcall(S.GetCombatConfigIDForSpecGroup, group)
			if ok2 and Plain(id) then configID = id end
		end
	end
	if not configID and C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		local ok, id = pcall(C_ClassTalents.GetActiveConfigID)
		if ok and Plain(id) then configID = id end
	end
	if not configID then return end
	local okC, config = pcall(T.GetConfigInfo, configID)
	local treeID = okC and type(config) == "table" and type(config.treeIDs) == "table" and config.treeIDs[1]
	if not treeID then return end
	local okD, displays = pcall(T.GetGroupDisplayInfoByTreeID, treeID)
	if not (okD and type(displays) == "table") then return end
	local groupIDs = {}
	for i, d in ipairs(displays) do groupIDs[i] = d.groupID end
	local okG, groups = pcall(T.GetGroupCurrencyInfo, configID, groupIDs)
	if not (okG and type(groups) == "table") then return end
	local best, bestSpent = nil, 0
	for _, d in ipairs(displays) do
		for _, g in ipairs(groups) do
			if g.traitNodeGroupID == d.groupID then
				local cur = type(g.currencyInfos) == "table" and g.currencyInfos[1]
				local spent = cur and Plain(cur.spent) and cur.spent or 0
				if spent > bestSpent and Plain(d.displayName) then best, bestSpent = d.displayName, spent end
			end
		end
	end
	return best, bestSpent
end

-- "WARRIOR:FURY" from the talent tree with the most points, as the shipped presets name trees.
function C.SpecKey()
	local class = C.Class()
	if not class then return end
	local S = C_SpecializationInfo
	local name = C.TalentTree()
	if not name and S and S.GetSpecialization and S.GetSpecializationInfo then
		local ok, idx = pcall(S.GetSpecialization)
		if ok and Plain(idx) and idx and idx > 0 then
			local ok2, _, n = pcall(S.GetSpecializationInfo, idx)
			if ok2 and Plain(n) then name = n end
		end
	end
	if not name and GetNumTalentTabs and GetTalentTabInfo then
		-- old talent tabs: the one with the most points
		local best = -1
		local okN, tabs = pcall(GetNumTalentTabs)
		for tab = 1, (okN and Plain(tabs) and tabs or 0) do
			local ok, a, b, c, d, e = pcall(GetTalentTabInfo, tab)
			if ok then
				local tabName = type(a) == "string" and a or (type(b) == "string" and b) or nil
				local points
				for _, v in ipairs({ c, d, e }) do
					if type(v) == "number" and not points then points = v end
				end
				if tabName and points and points > best then best, name = points, tabName end
			end
		end
		if best <= 0 then name = nil end
	end
	if not name or name == "" then return end
	return class .. ":" .. name:upper():gsub("[^A-Z]", "")
end

function C.Level()
	local l = UnitLevel("player")
	return Plain(l) and l or 60
end

function C.CanDualWield()
	if CanDualWield then
		local ok, v = pcall(CanDualWield)
		if ok and Plain(v) then return v and true or false end
	end
	local class = C.Class()
	return class == "WARRIOR" or class == "ROGUE" or class == "HUNTER"
end

-- What's worn: { HEAD = record, ... }, and whether every slot could be read.
function C.Loadout()
	local out, complete = {}, true
	for _, s in ipairs(G.SLOTS) do
		if GetInventoryItemLink("player", s.inv) then
			local rec, notGear = I.Worn(s.inv)
			if rec then out[s.key] = rec elseif not notGear then complete = false end -- (still loading)
		end
	end
	return out, complete
end

local function BagRange()
	local last = NUM_BAG_SLOTS or 4
	return 0, last
end

-- Equippable gear in the bags (records), for "the best one-hander you own" and the Alts tab.
function C.BagGear()
	local out = {}
	if not (C_Container and C_Container.GetContainerNumSlots) then return out end
	local first, last = BagRange()
	for bag = first, last do
		local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
		for slot = 1, (okN and Plain(n) and n or 0) do
			local link = C_Container.GetContainerItemLink(bag, slot)
			if link and Plain(link) then
				local rec = I.Get(link, { bag = bag, slot = slot })
				if rec then out[#out + 1] = rec end
			end
		end
	end
	return out
end

-- Bank gear, readable only while the bank is open: list of records.
function C.BankGear()
	local out = {}
	if not (C_Container and C_Container.GetContainerNumSlots) then return out end
	local bags = { (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1 }
	local first = (NUM_BAG_SLOTS or 4) + 1
	for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do bags[#bags + 1] = b end
	for _, bag in ipairs(bags) do
		local okN, n = pcall(C_Container.GetContainerNumSlots, bag)
		for slot = 1, (okN and Plain(n) and n or 0) do
			local link = C_Container.GetContainerItemLink(bag, slot)
			if link and Plain(link) then
				local rec = I.Get(link, { bag = bag, slot = slot })
				if rec then out[#out + 1] = rec end
			end
		end
	end
	return out
end

-- Percent of hit (and friends) from talents, race and buffs, read from the live character.
-- [UNVERIFIED on Forever: probe #7 says what these return]
local function NonGear(caster)
	local out = {}
	local fn = caster and GetSpellHitModifier or GetHitModifier
	if fn then
		local ok, v = pcall(fn)
		if ok and Plain(v) and type(v) == "number" and v >= 0 and v < 40 then out.HIT_RATING = v end
	end
	return out
end

-- The context GearScore needs, for a preset.
function C.Ctx(preset, owned)
	local main = preset and preset.stats and preset.stats.SPELL_POWER and (preset.stats.SPELL_POWER >= (preset.stats.STRENGTH or 0))
		and (preset.stats.SPELL_POWER >= (preset.stats.AGILITY or 0))
	return {
		ratingPerPercent = ns.GearPresets.RatingPerPercent(C.Level()),
		nonGear = NonGear(main),
		sets = I.Sets(),
		canDualWield = C.CanDualWield(),
		owned = owned,
	}
end

-- Your standing with a faction, 0 (Hated) .. 7 (Exalted), and its name; nil if unknown.
function C.Standing(factionId)
	local R = C_Reputation
	if not (R and R.GetFactionDataByID and factionId) then return end
	local ok, data = pcall(R.GetFactionDataByID, factionId)
	if not (ok and type(data) == "table") then return end
	local reaction = data.reaction
	if not Plain(reaction) or type(reaction) ~= "number" then return nil, Plain(data.name) and data.name or nil end
	return reaction - 1, Plain(data.name) and data.name or nil
end

-- Your professions: { [skillLineID] = { name, rank, max } }.
function C.Professions()
	local out = {}
	if not (GetProfessions and GetProfessionInfo) then return out end
	local ok, a, b, c, d, e = pcall(GetProfessions)
	if not ok then return out end
	for _, idx in pairs({ a, b, c, d, e }) do
		if Plain(idx) and idx then
			local ok2, name, _, rank, max, _, _, line = pcall(GetProfessionInfo, idx)
			if ok2 and Plain(line) and line then out[line] = { name = name, rank = Plain(rank) and rank or 0, max = max } end
		end
	end
	return out
end

-- Identity ----------------------------------------------------------------------------------

local function NewId()
	-- (the game seeds math.random itself)
	local t = {}
	for i = 1, 32 do t[i] = ("%x"):format(math.random(0, 15)) end
	t[13] = "4"
	return (table.concat(t):gsub("^(........)(....)(....)(....)(............)$", "%1-%2-%3-%4-%5"))
end
C.NewId = NewId

-- This character's "Name-Realm" key (local only: the saved file is on this PC).
function C.LocalKey()
	local name, realm = UnitFullName("player")
	if not Plain(name) or not name then return end
	if not Plain(realm) or not realm or realm == "" then realm = GetRealmName and GetRealmName() or "?" end
	return name .. "-" .. tostring(realm)
end

-- This character's stable id (made once, kept in SanctuaryUIGear.charIndex).
function C.Id(sv)
	local key = C.LocalKey()
	if not key or not sv then return end
	sv.charIndex = sv.charIndex or {}
	local id = sv.charIndex[key]
	if not id then
		id = NewId()
		sv.charIndex[key] = id
	end
	return id
end

-- Snapshot ----------------------------------------------------------------------------------

local function Stack(rec)
	return { itemId = rec.id, n = 1, link = rec.link }
end

-- Facts about this character, kept for the Alts tab and the portal. Bank only when given.
function C.Snapshot(sv, bank)
	local id = C.Id(sv)
	if not id then return end
	local snap = sv.chars and sv.chars[id] or {}
	local name = UnitFullName("player")
	local _, _, classId = UnitClass("player")
	local _, _, raceId = UnitRace("player")
	local faction = UnitFactionGroup("player")
	snap.charId = id
	snap.name = Plain(name) and name or snap.name
	snap.classId = Plain(classId) and classId or snap.classId
	snap.class = C.Class() or snap.class
	snap.raceId = Plain(raceId) and raceId or snap.raceId
	snap.faction = Plain(faction) and (faction == "Alliance" and "A" or faction == "Horde" and "H") or snap.faction
	snap.level = C.Level()
	snap.specKey = C.SpecKey() or snap.specKey
	local equipped = {}
	for _, s in ipairs(G.SLOTS) do
		local link = GetInventoryItemLink("player", s.inv)
		if link and Plain(link) then
			local itemId = tonumber(link:match("item:(%d+)"))
			local enchant = tonumber(link:match("item:%d+:(%d+)")) or 0
			equipped[s.key] = { link = link, itemId = itemId, enchantId = enchant ~= 0 and enchant or nil }
		end
	end
	snap.equipped = equipped
	local bags = {}
	for _, rec in ipairs(C.BagGear()) do
		if (rec.quality or 0) >= 2 then bags[#bags + 1] = Stack(rec) end
	end
	snap.bags = bags
	if bank then
		local list = {}
		for _, rec in ipairs(bank) do
			if (rec.quality or 0) >= 2 then list[#list + 1] = Stack(rec) end
		end
		snap.bank, snap.bankAt = list, time()
	end
	local build = GetBuildInfo()
	snap.takenAt, snap.schema, snap.build = time(), 1, build
	snap.snapRev = (snap.snapRev or 0) + 1
	sv.chars = sv.chars or {}
	sv.chars[id] = snap
	return snap
end
