SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearItems = ns.GearItems or {}
local I = ns.GearItems

-- Gear Upgrades' item reader: an item link into the plain record GearScore.lua scores. The
-- client's own numbers are the truth (C_Item.GetItemStats includes server-added stats such as
-- a caster weapon's spell power); the tooltip adds what the stats leave out: weapon speed,
-- Equip / Use / Chance on hit / set lines, Unique, and red "can't use" lines.
--
-- Records are cached per link. An item the client hasn't loaded yet returns nil and is asked
-- for; I.OnLoaded callbacks run when it arrives. Nothing here runs in combat: in combat only
-- the cache answers. Every value read from the game is checked for secrets first.

local G = ns.GearStats

local cache = {} -- link -> record (or false: not equippable)
local setCache = {} -- setId -> { bonuses = { { pieces, stats, text } } }
local pending = {} -- itemID -> true
local listeners = {}
local count = 0
local MAX_CACHE = 3000

local function Plain(v)
	return v ~= nil and not ns.Secret(v)
end

function I.OnLoaded(fn)
	listeners[#listeners + 1] = fn
end

local function Wipe()
	cache, setCache, count = {}, {}, 0
end
I.Wipe = Wipe

-- Our stat key for a client key (ITEM_MOD_STRENGTH_SHORT -> STRENGTH; unknown ones keep their
-- middle part so they still travel through the data).
function I.StatKey(clientKey)
	return G.CLIENT[clientKey] or clientKey:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "")
end

-- Equip text the stats don't carry, English client. Value captures first; %s for a school.
-- [what the line says, our key, multiplier]; a "%%" pattern is a percent, turned into rating.
local EFFECT_PATTERNS = {
	{ "Increases damage and healing done by magical spells and effects by up to (%d+)", "SPELL_POWER" },
	{ "Increases healing done by spells and effects by up to (%d+)", "HEALING_POWER" },
	{ "Increases healing done by up to (%d+)", "HEALING_POWER" },
	{ "Increases damage done by Fire spells and effects by up to (%d+)", "FIRE_SPELL_POWER" },
	{ "Increases damage done by Frost spells and effects by up to (%d+)", "FROST_SPELL_POWER" },
	{ "Increases damage done by Nature spells and effects by up to (%d+)", "NATURE_SPELL_POWER" },
	{ "Increases damage done by Shadow spells and effects by up to (%d+)", "SHADOW_SPELL_POWER" },
	{ "Increases damage done by Arcane spells and effects by up to (%d+)", "ARCANE_SPELL_POWER" },
	{ "Increases damage done by Holy spells and effects by up to (%d+)", "HOLY_SPELL_POWER" },
	{ "^Equip: %+(%d+) Attack Power%.$", "ATTACK_POWER" },
	{ "^Equip: %+(%d+) ranged Attack Power%.$", "RANGED_ATTACK_POWER" },
	{ "Attack Power in Cat, Bear, Dire Bear, and Moonkin forms only", "FERAL_ATTACK_POWER", "^Equip: %+(%d+)" },
	{ "Restores (%d+) mana per 5 sec", "MANA_REGENERATION" },
	{ "Restores (%d+) health per 5 sec", "HEALTH_REGENERATION" },
	{ "Increased Defense %+(%d+)", "DEFENSE_SKILL_RATING" },
	{ "Improves your chance to hit by (%d+%.?%d*)%%", "HIT_RATING", pct = true },
	{ "Improves your chance to get a critical strike by (%d+%.?%d*)%%", "CRIT_RATING", pct = true },
	{ "Increases your chance to dodge an attack by (%d+%.?%d*)%%", "DODGE_RATING", pct = true },
	{ "Increases your chance to parry an attack by (%d+%.?%d*)%%", "PARRY_RATING", pct = true },
	{ "Increases your chance to block attacks with a shield by (%d+%.?%d*)%%", "BLOCK_RATING", pct = true },
	{ "Increases the block value of your shield by (%d+)", "BLOCK_VALUE" },
	{ "Decreases the magical resistances of your spell targets by (%d+)", "SPELL_PENETRATION" },
}

-- A stat line in Equip / set / enchant text: key, value (rating for percent lines), or nil.
function I.ParseEffect(text)
	if type(text) ~= "string" then return end
	for _, p in ipairs(EFFECT_PATTERNS) do
		local v
		if p[3] then
			if text:find(p[1]) then v = text:match(p[3]) end
		else
			v = text:match(p[1])
		end
		v = tonumber(v)
		if v then
			if p.pct then
				local rpp = ns.GearPresets and ns.GearPresets.RatingPerPercent(UnitLevel and UnitLevel("player") or 60)[p[2]]
				v = v * (rpp or 1)
			end
			return p[2], v
		end
	end
	-- "+8 Strength", "+15 Fire Resistance", "+3 All Stats" (enchants, set bonuses), and
	-- Forever's enchant order "Strength +15"
	local n, what = text:match("^%+(%d+) (.+)$")
	if not n then
		what, n = text:match("^(.-) %+(%d+)%.?$")
	end
	if n then
		what = what:gsub("%.$", ""):lower()
		local map = { strength = "STRENGTH", agility = "AGILITY", stamina = "STAMINA", intellect = "INTELLECT", spirit = "SPIRIT",
			armor = "ARMOR", ["attack power"] = "ATTACK_POWER", ["fire resistance"] = "RESIST_FIRE", ["frost resistance"] = "RESIST_FROST",
			["nature resistance"] = "RESIST_NATURE", ["shadow resistance"] = "RESIST_SHADOW", ["arcane resistance"] = "RESIST_ARCANE",
			defense = "DEFENSE_SKILL_RATING", ["healing spells"] = "HEALING_POWER", ["spell damage"] = "SPELL_POWER" }
		if what == "all stats" then return "ALL_STATS", tonumber(n) end
		if map[what] then return map[what], tonumber(n) end
	end
end

-- A damage proc in Equip / Chance on hit text, English client: { min, max, chance } (chance per
-- landed attack, from "Has a 15% chance when landing a harmful spell or attack to Smite the target
-- for 101 to 123 Holy damage") or { min, max, ppm = 1 } (a weapon's "Chance on hit:", which says
-- no rate). Only for procs that land on melee hits and deal damage; nil otherwise.
function I.ParseProc(text)
	if type(text) ~= "string" then return end
	local lo, hi = text:match("(%d+) to (%d+) [%a ]-[Dd]amage")
	if not lo then lo = text:match("for (%d+) [%a ]-[Dd]amage") hi = lo end
	lo, hi = tonumber(lo), tonumber(hi)
	if not lo then return end
	local pct = text:match("(%d+)%% chance when landing a harmful spell or attack")
		or text:match("(%d+)%% chance on melee hit") or text:match("(%d+)%% chance when you hit")
	if pct then return { min = lo, max = hi, chance = tonumber(pct) / 100 } end
	if text:find("^Chance on hit:") then return { min = lo, max = hi, ppm = 1 } end
end

local function AddParsed(stats, text)
	local key, v = I.ParseEffect(text)
	if not key then return false end
	if key == "ALL_STATS" then
		for _, k in ipairs({ "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" }) do stats[k] = (stats[k] or 0) + v end
	else
		stats[key] = (stats[key] or 0) + v
	end
	return true
end
I.AddParsed = AddParsed

-- Armor and weapon kinds, as Pawn's Is* stats.
local ARMOR_KIND = { [1] = "IS_CLOTH", [2] = "IS_LEATHER", [3] = "IS_MAIL", [4] = "IS_PLATE", [6] = "IS_SHIELD", [7] = "IS_RELIC",
	[8] = "IS_RELIC", [9] = "IS_RELIC", [10] = "IS_RELIC", [11] = "IS_RELIC" }
local WEAPON_KIND = { [0] = "IS_AXE", [1] = "IS_2H_AXE", [2] = "IS_BOW", [3] = "IS_GUN", [4] = "IS_MACE", [5] = "IS_2H_MACE",
	[6] = "IS_POLEARM", [7] = "IS_SWORD", [8] = "IS_2H_SWORD", [10] = "IS_STAFF", [13] = "IS_FIST", [15] = "IS_DAGGER",
	[16] = "IS_THROWN", [18] = "IS_CROSSBOW", [19] = "IS_WAND" }

local function IsRed(c)
	return type(c) == "table" and Plain(c.r) and c.r > 0.9 and c.g < 0.2 and c.b < 0.2
end

-- Tooltip lines of an item: returns { left, right, red } list, or nil.
local function TooltipLines(link, bag, slot, inv)
	if not C_TooltipInfo then return end
	local ok, data
	if inv and C_TooltipInfo.GetInventoryItem then
		ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", inv)
	elseif bag and C_TooltipInfo.GetBagItem then
		ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
	elseif C_TooltipInfo.GetHyperlink then
		ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
	end
	if not (ok and type(data) == "table" and type(data.lines) == "table") then return end
	local out = {}
	for _, line in ipairs(data.lines) do
		local l, r = line.leftText, line.rightText
		out[#out + 1] = { left = Plain(l) and l or nil, right = Plain(r) and r or nil, red = IsRed(line.leftColor) or IsRed(line.rightColor) }
	end
	return out
end

local function ReadSet(setId, lines)
	if setCache[setId] then return end
	local set = { bonuses = {} }
	for _, line in ipairs(lines) do
		local pieces, text = (line.left or ""):match("^%((%d+)%) Set: (.+)$")
		if pieces then
			local b = { pieces = tonumber(pieces) }
			local stats = {}
			if AddParsed(stats, "Equip: " .. text) or AddParsed(stats, text) then b.stats = stats else b.text = text end
			set.bonuses[#set.bonuses + 1] = b
		end
	end
	if #set.bonuses > 0 then setCache[setId] = set end
end

-- The set bonuses read so far, for GearScore's ctx.sets.
function I.Sets()
	return setCache
end

-- A record for a link (or nil while it loads; false when it can't be worn).
-- where: optional { bag, slot } or { inv } so the tooltip reads that exact copy.
function I.Get(link, where)
	if type(link) ~= "string" or ns.Secret(link) then return end
	local hit = cache[link]
	if hit ~= nil then return hit or nil, hit == false end
	if InCombatLockdown() then return end
	if not (C_Item and C_Item.GetItemInfo) then return end
	local id = tonumber(link:match("item:(%d+)"))
	if not id then return end
	local name, _, quality, ilvl, reqLevel, _, _, _, equipLoc, icon, sellPrice, classID, subclassID, bindType, _, setID = C_Item.GetItemInfo(link)
	if not name or not Plain(name) then
		if not pending[id] and C_Item.RequestLoadItemDataByID then
			pending[id] = true
			pcall(C_Item.RequestLoadItemDataByID, id)
		end
		return
	end
	if not (Plain(equipLoc) and G.EQUIP[equipLoc]) then
		cache[link] = false
		return nil, true
	end
	local rec = {
		id = id, link = link, name = name, quality = Plain(quality) and quality or 1, ilvl = Plain(ilvl) and ilvl or 0,
		reqLevel = Plain(reqLevel) and reqLevel or 0, equipLoc = equipLoc, icon = icon, sell = Plain(sellPrice) and sellPrice or 0,
		classID = classID, subclassID = subclassID, bind = bindType, setId = Plain(setID) and setID ~= 0 and setID or nil,
		stats = {}, effects = {},
	}
	local raw = C_Item.GetItemStats and C_Item.GetItemStats(link)
	for k, v in pairs(type(raw) == "table" and raw or {}) do
		if Plain(k) and Plain(v) and type(v) == "number" and not k:find("^EMPTY_SOCKET") then
			-- two client keys can carry the same stat (RESISTANCE3_NAME and
			-- ITEM_MOD_NATURE_RESISTANCE_SHORT both said 10 on one item): the same value, not twice
			local key = I.StatKey(k)
			rec.stats[key] = math.max(rec.stats[key] or 0, v)
		end
	end
	if classID == 4 and ARMOR_KIND[subclassID] then rec.stats[ARMOR_KIND[subclassID]] = 1 end
	if classID == 2 and WEAPON_KIND[subclassID] then rec.stats[WEAPON_KIND[subclassID]] = 1 end
	if equipLoc == "INVTYPE_HOLDABLE" then rec.stats.IS_OFFHAND = 1 end

	local lines = TooltipLines(link, where and where.bag, where and where.slot, where and where.inv)
	if lines then
		for i, line in ipairs(lines) do
			local left = line.left or ""
			if i > 1 and line.red then
				-- a red line is a requirement you don't meet; some you can still earn
				local lvl = left:match("^Requires Level (%d+)$")
				local faction, standing = left:match("^Requires (.+) %- (%a[%a ]*)$")
				local skill, rank = left:match("^Requires (.-) %((%d+)%)$")
				if lvl then
					rec.needsLevel = tonumber(lvl)
				elseif left:find("[Rr]ank") and not skill then
					rec.needsRank = left
				elseif faction then
					rec.needsRep = { faction = faction, standing = standing }
				elseif skill then
					rec.needsSkill = { name = skill, rank = tonumber(rank) }
				else
					rec.cantUse = rec.cantUse or left -- class, race, armor or weapon you can't use
				end
			end
			if line.right and line.red then rec.cantUse = rec.cantUse or line.right end
			if left == "Unique" or left:find("^Unique%-Equipped") or left:find("^Unique %(") then rec.unique = true end
			local speed = line.right and line.right:match("Speed (%d+%.%d+)")
			if speed then rec.weapon = { speed = tonumber(speed) } end
			local kind = left:match("^(Equip): ") or left:match("^(Use): ") or left:match("^(Chance on hit): ")
			if kind then
				local e = { kind = kind == "Chance on hit" and "chance" or kind:lower(), text = left }
				if kind ~= "Use" then e.proc = I.ParseProc(left) end
				if kind == "Equip" then
					local key, v = I.ParseEffect(left)
					if key then
						e.scoreable = true
						-- the client's stats usually carry Equip stat lines already; only add what they lack
						if key ~= "ALL_STATS" and not rec.stats[key] then rec.stats[key] = v end
					end
				end
				rec.effects[#rec.effects + 1] = e
			end
			local enchanted = left:match("^Enchanted: (.+)$")
			if enchanted then
				local stats = {}
				if AddParsed(stats, enchanted) then rec.enchant = { stats = stats, text = enchanted } end
			end
		end
		if rec.setId then ReadSet(rec.setId, lines) end
	end
	if C_Item.GetItemSpell then
		local _, spellID = C_Item.GetItemSpell(link)
		if Plain(spellID) and spellID then
			for _, e in ipairs(rec.effects) do
				if e.kind == "use" then e.spellId = spellID end
			end
		end
	end
	count = count + 1
	if count > MAX_CACHE then Wipe() end
	cache[link] = rec
	if I.onRecord then pcall(I.onRecord, rec) end -- GearCapture: the game's own stats, for the shared data
	return rec
end

-- The item in an inventory slot (1-18), read from that exact copy (enchant, red lines).
function I.Worn(inv)
	local link = GetInventoryItemLink("player", inv)
	if not link then return end
	return I.Get(link, { inv = inv }) -- (record, or nil + true when it isn't gear)
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
pcall(frame.RegisterEvent, frame, "ITEM_DATA_LOAD_RESULT")
local flush
frame:SetScript("OnEvent", function(_, event, id, ok)
	if not id or not pending[id] then return end
	pending[id] = nil
	if flush then return end
	flush = true
	C_Timer.After(0.2, function()
		flush = nil
		for _, fn in ipairs(listeners) do pcall(fn) end
	end)
end)
