SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Alts = ns.Alts or {}
local A = ns.Alts

-- Your other characters' things (#64): what each character on this realm carries in its bags
-- and left in its bank, and how much gold it has, remembered at its last login. Item tooltips
-- list who else has the item (bags and bank apart); hovering the gold in the bag or bank
-- window lists every character's gold with the realm's total.
--
-- Kept account-wide in SanctuaryUIDB.global.alts[realm][name] =
--   { class, faction, money, t, bags = { [itemID] = count }, bank = { [itemID] = count }, bankT }
-- The bank is only readable while it's open, so its counts are from the last visit.

local function Opt() return ns.DB().bags end

local function Realm()
	return GetRealmName and GetRealmName() or "?"
end

local function Me()
	return UnitName("player")
end

local function RealmTable()
	local all = ns.db.global.alts
	if type(all) ~= "table" then
		all = {}
		ns.db.global.alts = all
	end
	local realm = Realm()
	all[realm] = all[realm] or {}
	return all[realm]
end
A.RealmTable = RealmTable

local function MyEntry()
	local realm = RealmTable()
	local name = Me()
	if not name then return nil end
	local entry = realm[name]
	if type(entry) ~= "table" then
		entry = {}
		realm[name] = entry
	end
	local _, class = UnitClass("player")
	entry.class = class
	entry.faction = UnitFactionGroup and UnitFactionGroup("player") or entry.faction
	entry.t = time()
	return entry
end

---------------------------------------------------------------------------
-- Reading the bags, the bank and the purse

local BAGS = {}
for bag = 0, NUM_BAG_SLOTS or 4 do
	BAGS[#BAGS + 1] = bag
end
if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then
	BAGS[#BAGS + 1] = Enum.BagIndex.ReagentBag
end

local function NumSlots(bag)
	if C_Container and C_Container.GetContainerNumSlots then
		return C_Container.GetContainerNumSlots(bag) or 0
	end
	return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

local function Count(list)
	local out = {}
	local get = C_Container and C_Container.GetContainerItemInfo
	if not get then return out end
	for _, bag in ipairs(list) do
		for slot = 1, NumSlots(bag) do
			local info = get(bag, slot)
			local id = info and info.itemID
			if type(id) == "number" and not ns.Secret(id) then
				local n = info.stackCount
				if type(n) ~= "number" or ns.Secret(n) then n = 1 end
				out[id] = (out[id] or 0) + n
			end
		end
	end
	return out
end

local function BankContainers()
	if ns.Bank and ns.Bank.Containers then
		local ok, list = pcall(ns.Bank.Containers)
		if ok and type(list) == "table" then return list end
	end
	local list = { BANK_CONTAINER or -1 }
	for bag = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7) do
		list[#list + 1] = bag
	end
	return list
end

function A.ScanBags()
	local entry = MyEntry()
	if entry then entry.bags = Count(BAGS) end
end

function A.ScanBank()
	if not A.bankOpen then return end
	local list = BankContainers()
	-- No slots means the bank isn't readable (closing): keep the last visit's counts.
	local slots = 0
	for _, bag in ipairs(list) do slots = slots + NumSlots(bag) end
	if slots == 0 then return end
	local entry = MyEntry()
	if entry then
		entry.bank = Count(list)
		entry.bankT = time()
	end
end

function A.ScanMoney()
	local entry = MyEntry()
	local money = GetMoney and GetMoney()
	if entry and type(money) == "number" and not ns.Secret(money) then entry.money = money end
end

---------------------------------------------------------------------------
-- Names and money

local function ClassName(name, class)
	local color = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
	if color and color.colorStr then
		return "|c" .. color.colorStr .. name .. "|r"
	end
	return name
end

local function Money(copper)
	copper = copper or 0
	if GetMoneyString then return GetMoneyString(copper, true) end
	return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end
A.Money = Money

-- Characters on this realm, most first by the given key.
local function Sorted(score)
	local list = {}
	for name, entry in pairs(RealmTable()) do
		if type(entry) == "table" then
			local n = score(entry)
			if n and n > 0 then list[#list + 1] = { name = name, entry = entry, n = n } end
		end
	end
	table.sort(list, function(a, b)
		if a.n ~= b.n then return a.n > b.n end
		return a.name < b.name
	end)
	return list
end

---------------------------------------------------------------------------
-- Item tooltips

local LABEL = { 0.85, 0.72, 0.42 }
local MAX_LINES = 10

-- Who holds an item: { { name, class, bags, bank } }, plus the total. Pure, for the tests.
function A.Holders(itemID)
	local me = Me()
	local out, total, others, myBank = {}, 0, false, false
	for _, row in ipairs(Sorted(function(e)
		return ((e.bags and e.bags[itemID]) or 0) + ((e.bank and e.bank[itemID]) or 0)
	end)) do
		local bags = (row.entry.bags and row.entry.bags[itemID]) or 0
		local bank = (row.entry.bank and row.entry.bank[itemID]) or 0
		out[#out + 1] = { name = row.name, class = row.entry.class, bags = bags, bank = bank }
		total = total + bags + bank
		if row.name ~= me then others = true elseif bank > 0 then myBank = true end
	end
	-- Only worth saying when someone else has it, or it waits in your own bank.
	if not (others or myBank) then return nil end
	return out, total
end

local function Where(bags, bank)
	if bags > 0 and bank > 0 then
		return ("%d  |cff9a948a(bags %d, bank %d)|r"):format(bags + bank, bags, bank)
	elseif bank > 0 then
		return ("%d  |cff9a948a(bank)|r"):format(bank)
	end
	return ("%d  |cff9a948a(bags)|r"):format(bags)
end

local function OnTooltip(tooltip, data)
	if Opt().altItems == false or not data then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	local itemID = data.id
	if type(itemID) ~= "number" or ns.Secret(itemID) then return end
	local rows, total = A.Holders(itemID)
	if not rows then return end
	tooltip:AddLine(" ")
	for i, row in ipairs(rows) do
		if i > MAX_LINES then
			tooltip:AddLine(("|cff9a948a+%d more|r"):format(#rows - MAX_LINES))
			break
		end
		tooltip:AddDoubleLine(ClassName(row.name, row.class), Where(row.bags, row.bank), 1, 1, 1, 1, 1, 1)
	end
	if #rows > 1 then
		tooltip:AddDoubleLine("Total", tostring(total), LABEL[1], LABEL[2], LABEL[3], LABEL[1], LABEL[2], LABEL[3])
	end
end

---------------------------------------------------------------------------
-- Gold: hover the gold in the bag or bank window

function A.MoneyTooltip(owner)
	if Opt().altGold == false then return end
	A.ScanMoney()
	local rows = Sorted(function(e) return e.money end)
	if #rows == 0 then return end
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:SetText("Gold on " .. Realm(), 1, 1, 1)
	local total = 0
	for _, row in ipairs(rows) do
		GameTooltip:AddDoubleLine(ClassName(row.name, row.entry.class), Money(row.n), 1, 1, 1, 1, 1, 1)
		total = total + row.n
	end
	if #rows > 1 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Total", Money(total), LABEL[1], LABEL[2], LABEL[3], 1, 1, 1)
	end
	GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Forgetting a character (deleted or moved)

-- Other characters on this realm, for the Options list: { [name] = coloured name }.
function A.Others()
	local out, me = {}, Me()
	for name, entry in pairs(RealmTable()) do
		if name ~= me and type(entry) == "table" then out[name] = ClassName(name, entry.class) end
	end
	return out
end

function A.Forget(name)
	if not name or name == Me() then return end
	RealmTable()[name] = nil
end

---------------------------------------------------------------------------

function A.Init()
	if A.ready then return end
	A.ready = true
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			local ok, err = pcall(OnTooltip, tooltip, data)
			if not ok then ns.Log("alts tooltip: %s", tostring(err)) end
		end)
	end
	A.ScanMoney()
	A.ScanBags()
	local dirty, bankDirty
	local events = CreateFrame("Frame")
	local function Flush()
		if InCombatLockdown() then return end
		if dirty then dirty = nil A.ScanBags() end
		if bankDirty then bankDirty = nil A.ScanBank() end
	end
	for _, event in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_MONEY", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
		"PLAYERBANKSLOTS_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do
		pcall(events.RegisterEvent, events, event)
	end
	events:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_MONEY" then
			A.ScanMoney()
			return
		elseif event == "BANKFRAME_OPENED" then
			A.bankOpen = true
			bankDirty = true
		elseif event == "BANKFRAME_CLOSED" then
			A.bankOpen = nil
			bankDirty = nil
			return
		elseif event == "PLAYERBANKSLOTS_CHANGED" then
			bankDirty = true
		elseif event == "BAG_UPDATE_DELAYED" then
			dirty = true
			if A.bankOpen then bankDirty = true end
		elseif event == "PLAYER_LOGOUT" then
			A.ScanMoney()
			return
		end
		Flush()
	end)
end
