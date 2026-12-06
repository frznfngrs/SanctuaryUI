SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearProbe = ns.GearProbe or {}
local Probe = ns.GearProbe

-- /sug probe: what this client lets Gear Upgrades read, written to the log (/sanctuary log) so a
-- bug report or a paste-back shows it (spec section 19). Every check runs under pcall and says
-- PASS, FAIL or what it saw. Player names, realm names, GUIDs and gold are never written: a
-- GUID is written by its shape only.

local lines

local function Out(fmt, ...)
	local ok, text = pcall(string.format, fmt, ...)
	if not ok then text = tostring(fmt) end
	lines[#lines + 1] = text
	local was = ns.forceLog
	ns.forceLog = true
	ns.Log("gear probe: %s", text)
	ns.forceLog = was
end

local function V(v)
	if v == nil then return "nil" end
	if ns.Secret(v) then return "SECRET" end
	if type(v) == "number" and v ~= math.floor(v) then return ("%.3f"):format(v) end
	if type(v) == "string" and #v > 60 then return v:sub(1, 57) .. "..." end
	return tostring(v)
end

local function Has(path)
	local t = _G
	for part in path:gmatch("[^.]+") do
		if type(t) ~= "table" then return false end
		t = t[part]
	end
	return t ~= nil
end

local function Exists(list)
	local yes, no = {}, {}
	for _, path in ipairs(list) do
		if Has(path) then yes[#yes + 1] = path else no[#no + 1] = path end
	end
	return table.concat(yes, " "), table.concat(no, " ")
end

local function Check(n, label, fn)
	local ok, err = pcall(fn)
	if not ok then Out("#%d %s: FAIL error %s", n, label, tostring(err):match("[^\n]*")) end
end

local SLOT_NAMES = { [1] = "head", [2] = "neck", [3] = "shoulder", [5] = "chest", [6] = "waist", [7] = "legs", [8] = "feet",
	[9] = "wrist", [10] = "hands", [11] = "finger1", [12] = "finger2", [13] = "trinket1", [14] = "trinket2", [15] = "back",
	[16] = "mainhand", [17] = "offhand", [18] = "ranged" }

function Probe.Run()
	lines = {}
	local build, _, _, iface = GetBuildInfo()
	Out("start: build %s interface %s, level %s, class %s, in combat %s", V(build), V(iface), V(UnitLevel("player")),
		V(select(2, UnitClass("player"))), V(InCombatLockdown()))
	if InCombatLockdown() then Out("note: run it again out of combat; item reads are skipped in combat") end

	-- 1 + 2 + 3 + 22: worn items
	local keys, sample = {}, nil
	Check(1, "C_Item.GetItemStats", function()
		if not (C_Item and C_Item.GetItemStats) then Out("#1 C_Item.GetItemStats: FAIL missing") return end
		for inv = 1, 18 do
			local link = GetInventoryItemLink("player", inv)
			if link and not ns.Secret(link) then
				sample = sample or link
				local stats = C_Item.GetItemStats(link)
				local parts = {}
				for k, v in pairs(stats or {}) do
					keys[k] = true
					parts[#parts + 1] = k:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", "") .. "=" .. V(v)
				end
				table.sort(parts)
				local id = link:match("item:(%d+)")
				local enchant = link:match("item:%d+:(%d*)")
				Out("#1 %s item %s enchant %s: %s", SLOT_NAMES[inv] or inv, V(id), enchant ~= "" and enchant or "0", table.concat(parts, " "))
			end
		end
		local all = {}
		for k in pairs(keys) do all[#all + 1] = k end
		table.sort(all)
		Out("#1 stat keys seen: %s", table.concat(all, " "))
		local unknown = {}
		for _, k in ipairs(all) do
			if not ns.GearStats.CLIENT[k] then unknown[#unknown + 1] = k end
		end
		Out("#1 keys GearStats doesn't map: %s", #unknown > 0 and table.concat(unknown, " ") or "none")
		for _, k in ipairs({ "ITEM_MOD_HIT_SPELL_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT" }) do
			if keys[k] then Out("#1 spell rating key still on items: %s", k) end
		end
	end)

	Check(2, "C_Item.GetItemInfo", function()
		if not sample then Out("#2 C_Item.GetItemInfo: skipped (nothing worn)") return end
		local r = { C_Item.GetItemInfo(sample) }
		local parts = {}
		for i = 1, 18 do parts[#parts + 1] = i .. "=" .. (i == 2 and "link" or V(r[i])) end
		Out("#2 C_Item.GetItemInfo returns %d values: %s", select("#", C_Item.GetItemInfo(sample)), table.concat(parts, " "))
		if C_Item.GetItemInfoInstant then
			local ri = { C_Item.GetItemInfoInstant(sample) }
			local p2 = {}
			for i = 1, 8 do p2[#p2 + 1] = i .. "=" .. V(ri[i]) end
			Out("#2 GetItemInfoInstant: %s", table.concat(p2, " "))
		end
	end)

	Check(3, "C_TooltipInfo lines", function()
		if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then Out("#3 C_TooltipInfo.GetInventoryItem: FAIL missing") return end
		for _, inv in ipairs({ 16, 1, 13, 11 }) do
			local data = C_TooltipInfo.GetInventoryItem("player", inv)
			if type(data) == "table" and type(data.lines) == "table" then
				Out("#3 %s: %d lines, data.type %s", SLOT_NAMES[inv], #data.lines, V(data.type))
				for i, line in ipairs(data.lines) do
					local c = line.leftColor
					local col = c and c.r and ("%.1f,%.1f,%.1f"):format(c.r, c.g, c.b) or "-"
					Out("#3   %d type %s [%s] %s | %s", i, V(line.type), col, V(line.leftText), V(line.rightText))
					if i >= 30 then break end
				end
			end
		end
	end)

	Check(4, "C_TooltipComparison", function()
		local yes, no = Exists({ "C_TooltipComparison.GetItemComparisonInfo", "C_TooltipComparison.GetItemComparisonDelta" })
		Out("#4 present: %s | missing: %s", yes, no)
		if not (C_TooltipComparison and C_TooltipComparison.GetItemComparisonInfo) then return end
		local tried = 0
		for bag = 0, 4 do
			local n = C_Container and C_Container.GetContainerNumSlots(bag) or 0
			for slot = 1, n do
				local link = C_Container.GetContainerItemLink(bag, slot)
				if link and tried < 4 then
					local loc = select(9, C_Item.GetItemInfo(link))
					if loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and loc ~= "INVTYPE_BAG" then
						tried = tried + 1
						local info = C_TooltipComparison.GetItemComparisonInfo({ hyperlink = link })
						local fields = {}
						for k, v in pairs(type(info) == "table" and info or {}) do
							fields[#fields + 1] = k .. "=" .. (type(v) == "table" and ("table(" .. #v .. ")") or V(v))
						end
						table.sort(fields)
						Out("#4 %s: %s", loc, #fields > 0 and table.concat(fields, " ") or V(info))
					end
				end
			end
		end
		if tried == 0 then Out("#4 no equippable item in your bags to compare") end
	end)

	Check(5, "tooltip hook", function()
		local ok = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
		Out("#5 TooltipDataProcessor.AddTooltipPostCall + Enum.TooltipDataType.Item: %s", ok and "PASS" or "FAIL")
		Out("#5 Gear Upgrades tooltip lines drawn so far this session: %s", V(ns.GearTooltip and ns.GearTooltip.count or 0))
	end)

	Check(6, "containers", function()
		local yes, no = Exists({ "C_Container.GetContainerNumSlots", "C_Container.GetContainerItemLink", "C_Container.GetContainerItemInfo",
			"Enum.BagIndex.Bank", "Enum.BagIndex.Reagentbag", "BANK_CONTAINER", "NUM_BAG_SLOTS", "NUM_BANKBAGSLOTS" })
		Out("#6 present: %s | missing: %s", yes, no)
		local bank = (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1
		local ok, n = pcall(C_Container.GetContainerNumSlots, bank)
		Out("#6 bank slots readable now (bank %s): %s", BankFrame and BankFrame:IsShown() and "open" or "closed", ok and V(n) or "error")
	end)

	Check(7, "ratings", function()
		local yes, no = Exists({ "GetCombatRating", "GetCombatRatingBonus", "GetCombatRatingBonusForCombatRatingValue", "GetHitModifier",
			"GetSpellHitModifier", "GetCritChance", "GetExpertise", "CR_HIT_MELEE", "CR_HIT_SPELL", "CR_CRIT_MELEE", "CR_HASTE_MELEE",
			"CR_EXPERTISE", "CR_DODGE", "CR_PARRY", "CR_BLOCK", "CR_DEFENSE_SKILL", "CanDualWield" })
		Out("#7 present: %s | missing: %s", yes, no)
		for _, cr in ipairs({ "CR_HIT_MELEE", "CR_HIT_RANGED", "CR_HIT_SPELL", "CR_CRIT_MELEE", "CR_HASTE_MELEE", "CR_EXPERTISE", "CR_DODGE", "CR_PARRY", "CR_BLOCK", "CR_DEFENSE_SKILL" }) do
			local id = _G[cr]
			if id and GetCombatRating then
				local rating = GetCombatRating(id)
				local bonus = GetCombatRatingBonus and GetCombatRatingBonus(id)
				local per
				if type(rating) == "number" and type(bonus) == "number" and bonus > 0 and not ns.Secret(rating) and not ns.Secret(bonus) then per = rating / bonus end
				local for10 = GetCombatRatingBonusForCombatRatingValue and select(2, pcall(GetCombatRatingBonusForCombatRatingValue, id, 10))
				Out("#7 %s: rating %s = %s%% (%s per 1%%); 10 rating = %s%%", cr, V(rating), V(bonus), V(per), V(for10))
			end
		end
		Out("#7 hit modifiers: melee %s spell %s; CanDualWield %s", V(GetHitModifier and GetHitModifier()), V(GetSpellHitModifier and GetSpellHitModifier()),
			V(CanDualWield and CanDualWield()))
	end)

	Check(8, "spec", function()
		local yes, no = Exists({ "C_SpecializationInfo.GetSpecialization", "C_SpecializationInfo.GetSpecializationInfo", "GetSpecialization",
			"GetTalentTabInfo", "GetNumTalentTabs", "C_ClassTalents.GetActiveConfigID", "C_Traits.GetConfigInfo" })
		Out("#8 present: %s | missing: %s", yes, no)
		local S = C_SpecializationInfo
		if S and S.GetSpecialization then
			local idx = S.GetSpecialization()
			local id, name, _, _, role = nil, nil, nil, nil, nil
			if idx and S.GetSpecializationInfo then id, name, _, _, role = S.GetSpecializationInfo(idx) end
			Out("#8 C_SpecializationInfo: index %s id %s name %s role %s", V(idx), V(id), V(name), V(role))
		end
		if GetNumTalentTabs and GetTalentTabInfo then
			for tab = 1, GetNumTalentTabs() do
				local r = { GetTalentTabInfo(tab) }
				Out("#8 talent tab %d: %s %s %s %s %s", tab, V(r[1]), V(r[2]), V(r[3]), V(r[4]), V(r[5]))
			end
		end
		Out("#8 Gear Upgrades thinks: %s", V(ns.GearChar and ns.GearChar.SpecKey and ns.GearChar.SpecKey()))
	end)

	Check(9, "loot", function()
		local yes, no = Exists({ "GetLootSourceInfo", "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo", "GetLootRollItemLink",
			"C_Loot", "C_LootHistory", "GetInstanceInfo", "GetLootMethod", "C_PartyInfo.GetLootMethod" })
		Out("#9 present: %s | missing: %s", yes, no)
		local guid = UnitGUID("target")
		if guid then
			if ns.Secret(guid) then Out("#9 target GUID: SECRET") else Out("#9 target GUID shape: %s", (guid:gsub("%x", "x"))) end
		else
			Out("#9 no target (target a mob out of combat to check its GUID)")
		end
	end)

	Check(10, "merchant", function()
		local yes, no = Exists({ "C_MerchantFrame.GetItemInfo", "C_MerchantFrame.GetNumJunkItems", "GetMerchantNumItems", "GetMerchantItemInfo",
			"GetMerchantItemLink", "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "GetMerchantItemMaxStack" })
		Out("#10 present: %s | missing: %s", yes, no)
	end)

	Check(11, "quest rewards", function()
		local yes, no = Exists({ "GetNumQuestChoices", "GetNumQuestRewards", "GetQuestItemLink", "GetQuestID", "GetQuestReward",
			"QuestInfoRewardsFrame", "QuestInfoItem1", "C_QuestLog.GetQuestRewardItemInfo" })
		Out("#11 present: %s | missing: %s", yes, no)
	end)

	Check(12, "professions", function()
		local yes, no = Exists({ "C_TradeSkillUI.GetRecipeSchematic", "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo",
			"C_TradeSkillUI.GetBaseProfessionInfo", "GetNumTradeSkills", "GetTradeSkillInfo", "GetCraftInfo", "GetProfessions", "GetProfessionInfo",
			"GetNumSkillLines", "GetSkillLineInfo" })
		Out("#12 present: %s | missing: %s", yes, no)
	end)

	Check(13, "reputation", function()
		local yes, no = Exists({ "C_Reputation.GetNumFactions", "C_Reputation.GetFactionDataByIndex", "C_Reputation.GetFactionDataByID",
			"GetNumFactions", "GetFactionInfo", "GetFactionInfoByID" })
		Out("#13 present: %s | missing: %s", yes, no)
	end)

	Check(14, "auction house", function()
		local yes, no = Exists({ "C_AuctionHouse.ReplicateItems", "C_AuctionHouse.GetNumReplicateItems", "C_AuctionHouse.GetReplicateItemInfo",
			"C_AuctionHouse.SendBrowseQuery", "C_AuctionHouse.GetCommoditySearchResultInfo" })
		Out("#14 present: %s | missing: %s", yes, no)
	end)

	Check(15, "saved variables + data addon", function()
		local yes, no = Exists({ "C_AddOns.LoadAddOn", "C_AddOns.GetAddOnInfo", "C_AddOns.IsAddOnLoaded" })
		Out("#15 present: %s | missing: %s", yes, no)
		if C_AddOns and C_AddOns.GetAddOnInfo then
			local name, title, _, loadable, reason = C_AddOns.GetAddOnInfo("SanctuaryUI_GearData")
			Out("#15 SanctuaryUI_GearData: %s loadable %s reason %s loaded %s", V(name), V(loadable), V(reason),
				V(C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("SanctuaryUI_GearData")))
		end
		local inbox = SanctuaryUIGearInbox
		Out("#15 inbox: %s", type(inbox) == "table" and ("rev " .. V(inbox.rev) .. " generated " .. V(inbox.generatedAt)) or "none")
		local sv = SanctuaryUIGear
		Out("#15 SanctuaryUIGear: %s", type(sv) == "table" and ("schema " .. V(sv.schema) .. ", applied rev " .. V(sv.sync and sv.sync.appliedRev)) or "not loaded")
	end)

	Check(16, "reload", function()
		Out("#16 ReloadUI %s, C_UI.Reload %s", Has("ReloadUI") and "present" or "missing", Has("C_UI.Reload") and "present" or "missing")
	end)

	Check(17, "names", function()
		local name, realm = UnitFullName("player")
		Out("#17 name has a hyphen: %s, realm given: %s, GUID shape: %s", V(name and not ns.Secret(name) and name:find("-", 1, true) ~= nil),
			V(realm ~= nil and realm ~= ""), V(UnitGUID("player") and (UnitGUID("player"):gsub("%x", "x"))))
	end)

	Check(21, "events", function()
		local f = CreateFrame("Frame")
		local yes, no = {}, {}
		for _, e in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED",
			"PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED", "CHARACTER_POINTS_CHANGED",
			"BANKFRAME_OPENED", "MERCHANT_SHOW", "LOOT_OPENED", "START_LOOT_ROLL", "QUEST_COMPLETE", "TRADE_SKILL_SHOW", "AUCTION_HOUSE_SHOW",
			"PLAYER_MONEY", "UPDATE_FACTION" }) do
			if pcall(f.RegisterEvent, f, e) then yes[#yes + 1] = e else no[#no + 1] = e end
		end
		f:UnregisterAllEvents()
		Out("#21 registers: %s | refused: %s", table.concat(yes, " "), #no > 0 and table.concat(no, " ") or "none")
	end)

	Out("done: %d lines. /reload writes them to the saved log; paste /sanctuary log or send SanctuaryUI.lua from WTF.", #lines + 1)
	return lines
end
