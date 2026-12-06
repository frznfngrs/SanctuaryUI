SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearCapture = ns.GearCapture or {}
local Cap = ns.GearCapture

-- Anonymous gear data (spec 10.3, sanctuary-gear docs/contracts.md section 5): what this client
-- sees that the open data lacks or gets wrong on Forever: an item's real stats, what a corpse
-- held, what a vendor sells for, what a quest offers. Written to SanctuaryUIGear.obs for the
-- companion app to send; nothing leaves the PC without it. Only while "Share anonymous gear data"
-- is on (Options > Gear upgrades > Sync & data; on after a one-time notice).
--
-- Never: names, guilds, chat, gold, or any free text but an item's own tooltip effect lines.
-- Nothing in combat, nothing secret. Capped at MAX entries, oldest dropped.

local MAX = 3000
local seenItem = {} -- id..hash -> true, this session
local seenCorpse = {} -- GUID -> true, this session (looting the same corpse twice)

local function Plain(v)
	return v ~= nil and not ns.Secret(v)
end

local function On()
	local Gear = ns.Gear
	return Gear and Gear.ONLINE and Gear.sv and Gear.Opt().enabled and Gear.Opt().contribute and not InCombatLockdown()
end

local build
local function Build()
	if not build then
		local v, b = GetBuildInfo()
		build = tostring(v) .. "." .. tostring(b)
	end
	return build
end

local function Add(obs)
	local sv = ns.Gear.sv
	sv.obsSeq = (sv.obsSeq or 0) + 1
	obs.seq = sv.obsSeq
	obs.day = date("!%Y-%m-%d")
	obs.build = Build()
	local list = sv.obs
	list[#list + 1] = obs
	while #list > MAX do table.remove(list, 1) end
	sv.outbox.pending = true
end
Cap.Add = Add

local function ItemId(link)
	return link and Plain(link) and tonumber(link:match("item:(%d+)")) or nil
end

-- "Creature-0-<server>-<instance>-<zone>-<npcId>-<spawn>": the NPC id, or nil.
local function NpcId(guid)
	if not Plain(guid) or type(guid) ~= "string" then return end
	local kind, npc = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
	if kind == "Creature" or kind == "Vehicle" then return tonumber(npc) end
end
Cap.NpcId = NpcId

local function Instance()
	if not GetInstanceInfo then return end
	local _, kind, diff, _, _, _, _, mapId = GetInstanceInfo()
	if kind == "none" or not Plain(mapId) then return end
	return mapId, Plain(diff) and diff or nil
end

local function Zone()
	local m = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	return Plain(m) and m or nil
end

-- An item the client has read: its stats as the game says (the data's are computed, and miss
-- server-patched items). Once per item and stats per session.
function Cap.Item(rec)
	if not (rec and rec.id and On()) then return end
	local keys = {}
	for k in pairs(rec.stats) do keys[#keys + 1] = k end
	table.sort(keys)
	local parts = {}
	for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(rec.stats[k]) end
	local hash = rec.id .. ":" .. table.concat(parts, ",")
	if seenItem[hash] then return end
	seenItem[hash] = true
	-- skip items the data already has with the same stats
	local info = ns.GearSources and SanctuaryUIGearData and ns.GearSources.Info(rec.id)
	if info and info.stats then
		local same = true
		for k, v in pairs(rec.stats) do
			if not k:find("^IS_") and info.stats[k] ~= v and not (k == "DAMAGE_PER_SECOND" and math.abs((info.stats[k] or 0) - v) < 0.05) then same = false end
		end
		for k in pairs(info.stats) do if rec.stats[k] == nil then same = false end end
		if same then return end
	end
	local stats = {}
	for k, v in pairs(rec.stats) do
		if not k:find("^IS_") then stats[k] = v end
	end
	local lines = {}
	for _, e in ipairs(rec.effects or {}) do
		if #lines < 6 then lines[#lines + 1] = e.text:sub(1, 200) end
	end
	Add({ t = "item", id = rec.id, stats = stats, info = { q = rec.quality, il = rec.ilvl, rl = rec.reqLevel, bind = rec.bind, cls = rec.classID, sub = rec.subclassID,
		loc = rec.equipLoc, set = rec.setId, speed = rec.weapon and rec.weapon.speed }, lines = #lines > 0 and lines or nil })
end

-- A loot window: what one corpse (or chest) held. An empty corpse counts too (the odds need
-- the corpses that dropped nothing).
local function OnLoot()
	if not (On() and GetNumLootItems) then return end
	local n = GetNumLootItems()
	if not Plain(n) then return end
	local byNpc = {}
	local any = false
	for slot = 1, n do
		local link = GetLootSlotLink and GetLootSlotLink(slot)
		local id = ItemId(link)
		local sources = { GetLootSourceInfo and GetLootSourceInfo(slot) }
		for i = 1, #sources, 2 do
			local guid, count = sources[i], sources[i + 1]
			local npc = NpcId(guid)
			if npc and not seenCorpse[guid] then
				any = true
				local o = byNpc[guid] or { npc = npc, items = {} }
				byNpc[guid] = o
				if id then
					local _, _, quality = C_Item.GetItemInfo(link)
					table.insert(o.items, { id = id, n = Plain(count) and count or 1, q = Plain(quality) and quality or nil })
				end
			end
		end
	end
	if not any then
		-- a corpse with nothing on it: the target is the corpse
		local guid = UnitGUID and UnitGUID("target")
		local npc = NpcId(guid)
		if npc and UnitIsDead and UnitIsDead("target") and not seenCorpse[guid] then byNpc[guid] = { npc = npc, items = {} } end
	end
	local inst, diff = Instance()
	local mode = C_PartyInfo and C_PartyInfo.GetLootMethod and select(1, C_PartyInfo.GetLootMethod()) or nil
	for guid, o in pairs(byNpc) do
		seenCorpse[guid] = true
		Add({ t = "loot", npc = o.npc, inst = inst, diff = diff, zone = Zone(), mode = Plain(mode) and mode or nil, items = o.items, opened = 1 })
	end
end

-- A vendor's equippable goods and their gold prices.
local function OnMerchant()
	if not (On() and GetMerchantNumItems) then return end
	local npc = NpcId(UnitGUID and UnitGUID("npc"))
	if not npc then return end
	local n = GetMerchantNumItems()
	if not Plain(n) then return end
	local items = {}
	for i = 1, math.min(n, 200) do
		local link = GetMerchantItemLink(i)
		local id = ItemId(link)
		if id then
			local loc = select(9, C_Item.GetItemInfo(link))
			if loc and loc ~= "" and ns.GearStats.EQUIP[loc] then
				local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
				local price = type(info) == "table" and Plain(info.price) and info.price or nil
				local stock = type(info) == "table" and Plain(info.numAvailable) and info.numAvailable >= 0 and info.numAvailable or nil
				local ext = nil
				if type(info) == "table" and info.hasExtendedCost and GetMerchantItemCostInfo then
					local costs = GetMerchantItemCostInfo(i)
					ext = {}
					for c = 1, (Plain(costs) and costs or 0) do
						local _, value, costLink, currency = GetMerchantItemCostItem(i, c)
						ext[#ext + 1] = { costLink and "item" or "currency", ItemId(costLink) or (Plain(currency) and currency or nil), Plain(value) and value or nil }
					end
				end
				items[#items + 1] = { id = id, cost = price, stock = stock, ext = ext }
			end
		end
	end
	if #items > 0 then Add({ t = "vendor", npc = npc, zone = Zone(), items = items }) end
end

-- A quest's rewards: the choices and the fixed ones.
local seenQuest = {}
local function OnQuest()
	if not (On() and GetQuestID) then return end
	local q = GetQuestID()
	if not Plain(q) or not q or q == 0 or seenQuest[q] then return end
	local choices, fixed = {}, {}
	for i = 1, (GetNumQuestChoices and GetNumQuestChoices() or 0) do
		local id = ItemId(GetQuestItemLink("choice", i))
		if id then choices[#choices + 1] = id end
	end
	for i = 1, (GetNumQuestRewards and GetNumQuestRewards() or 0) do
		local id = ItemId(GetQuestItemLink("reward", i))
		if id then fixed[#fixed + 1] = id end
	end
	if #choices + #fixed == 0 then return end
	seenQuest[q] = true
	Add({ t = "quest", q = q, npc = NpcId(UnitGUID and UnitGUID("npc")), choices = choices, fixed = fixed })
end

-- A crafting window: recipes that make gear, with their reagents.
local function OnTradeSkill()
	local T = C_TradeSkillUI
	if not (On() and T and T.GetAllRecipeIDs and T.GetRecipeSchematic) then return end
	local ok, ids = pcall(T.GetAllRecipeIDs)
	if not (ok and type(ids) == "table") then return end
	local done = 0
	for _, r in ipairs(ids) do
		if done >= 60 then break end
		local okS, sch = pcall(T.GetRecipeSchematic, r, false)
		local out = okS and type(sch) == "table" and sch.outputItemID
		local loc = out and select(9, C_Item.GetItemInfo(out))
		if loc and loc ~= "" and ns.GearStats.EQUIP[loc] and not seenQuest["r" .. r] then
			seenQuest["r" .. r] = true
			local reagents = {}
			for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
				local first = slot.reagents and slot.reagents[1]
				if first and first.itemID then reagents[#reagents + 1] = { first.itemID, slot.quantityRequired or 1 } end
			end
			Add({ t = "recipe", r = r, out = out, reagents = reagents })
			done = done + 1
		end
	end
end

local frame = CreateFrame("Frame")
function Cap.Init()
	for _, e in ipairs({ "LOOT_OPENED", "MERCHANT_SHOW", "QUEST_DETAIL", "QUEST_COMPLETE", "TRADE_SKILL_SHOW" }) do pcall(frame.RegisterEvent, frame, e) end
	frame:SetScript("OnEvent", function(_, event)
		local fn = (event == "LOOT_OPENED" and OnLoot) or (event == "MERCHANT_SHOW" and OnMerchant) or (event == "TRADE_SKILL_SHOW" and OnTradeSkill) or OnQuest
		-- vendors and crafting windows fill in a moment after they open
		C_Timer.After(event == "LOOT_OPENED" and 0 or 0.6, function()
			local ok, err = pcall(fn)
			if not ok then ns.Log("gear capture %s: %s", event, tostring(err)) end
		end)
	end)
	if ns.GearItems then ns.GearItems.onRecord = Cap.Item end
end
