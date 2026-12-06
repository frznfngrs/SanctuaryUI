SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.QuestLeftovers = ns.QuestLeftovers or {}
local QL = ns.QuestLeftovers

-- Spent quest items: things in the bags that only a quest wanted, once every quest of yours
-- that wanted them is done. Which quests use which item comes from QuestItemData.lua (built
-- from QuestieDB by tools/build_quest_items.py); whether you've done them, from the client.
--
-- Careful by design, since the answer is "you can destroy this":
--   * only items the client files as quest items (class 12), never cloth or meat a quest
--     also asked for;
--   * at least one quest using it must be one you've actually done (or one shut off by a quest
--     you've done), so an item whose quests are all another faction's is never called spent;
--   * a repeatable quest, a quest in your log or one still open to you keeps it;
--   * an item the data doesn't know is never marked.
-- Marked slots go grey with an ash frame and a small tick; the tooltip says which quest is
-- done; the bag window's Destroy Spent button deletes them one at a time, each confirmed.

local QUEST_CLASS = 12
local ASH = { 0.62, 0.6, 0.56 }
local TICK = [[Interface\RaidFrame\ReadyCheck-Ready]]

local function Data()
	return ns.QuestItemData
end

local function Opt()
	return ns.DB().bags
end

local function On()
	return Data() ~= nil and Opt().spentQuest ~= false
end

---------------------------------------------------------------------------
-- Who you are, for the quests' race / class / faction limits

local me = {}

local function Bit(mask, bit)
	return math.floor(mask / bit) % 2 == 1
end

local function KnowMe()
	me.faction = UnitFactionGroup and UnitFactionGroup("player")
	local _, _, raceID = UnitRace("player")
	-- Questie's masks use ChrRaces.PlayableRaceBit: raceID - 1 for the classic eight. Forever's
	-- Skyborne races have bits past 31 we can't map from a raceID; their quests fall back to the
	-- faction test only (so a race-only quest counts as possibly yours, which keeps items).
	me.raceBit = raceID and raceID >= 1 and raceID <= 8 and 2 ^ (raceID - 1) or nil
	local _, _, classID = UnitClass("player")
	me.classBit = classID and 2 ^ (classID - 1) or nil
end

local function Done(qid)
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		return C_QuestLog.IsQuestFlaggedCompleted(qid) and true or false
	end
	return IsQuestFlaggedCompleted and IsQuestFlaggedCompleted(qid) and true or false
end

local function InLog(qid)
	if C_QuestLog and C_QuestLog.IsOnQuest then
		return C_QuestLog.IsOnQuest(qid) and true or false
	end
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		return C_QuestLog.GetLogIndexForQuestID(qid) ~= nil
	end
	return false
end

local function AnyDone(list)
	for _, qid in ipairs(list) do
		if Done(qid) then return qid end
	end
end

-- Could this character ever take the quest?
local function Mine(gate)
	if not gate then return true end
	if gate.f and me.faction and gate.f ~= me.faction then return false end
	if gate.r and me.raceBit and not Bit(gate.r, me.raceBit) then return false end
	if gate.c and me.classBit and not Bit(gate.c, me.classBit) then return false end
	return true
end

-- Finished with, for you: done, or shut off by a quest you've done (its exclusive partner, the
-- quest a breadcrumb leads to, one that closes it). Returns the quest that settles it.
local function Settled(qid, gate)
	if Done(qid) then return qid end
	if not gate then return nil end
	local by = gate.x and AnyDone(gate.x)
	if by then return by end
	if gate.b and Done(gate.b) then return gate.b end
	return gate.d and AnyDone(gate.d) or nil
end

---------------------------------------------------------------------------
-- The verdict, cached per item until the quest log or your level changes

local cache = {}
local NO = false

local function ClassOf(itemID)
	local Instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
	if not Instant then return nil end
	local _, _, _, _, _, classID = Instant(itemID)
	return classID
end

-- itemID -> the quest that settled it (number) when spent, else nil.
function QL.Spent(itemID)
	if not itemID or not On() then return nil end
	local hit = cache[itemID]
	if hit ~= nil then return hit or nil end
	local D = Data()
	local quests = D.items[itemID]
	local verdict = NO
	if quests and ClassOf(itemID) == QUEST_CLASS then
		local by
		for _, qid in ipairs(quests) do
			local gate = D.quests[qid]
			if Mine(gate) then
				if (gate and gate.rep) or InLog(qid) then
					by = nil
					break
				end
				local settled = Settled(qid, gate)
				if not settled then
					by = nil
					break
				end
				by = by or settled
			end
		end
		verdict = by or NO
	end
	cache[itemID] = verdict
	return verdict or nil
end

-- A quest's title, when the client has it (asked for otherwise, for next time).
function QL.QuestName(qid)
	local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(qid)
	if title and title ~= "" then return title end
	if C_QuestLog and C_QuestLog.RequestLoadQuestByID then
		pcall(C_QuestLog.RequestLoadQuestByID, qid)
	end
	return nil
end

function QL.Forget()
	wipe(cache)
end

---------------------------------------------------------------------------
-- Bag slot marks (InventoryWindow's slot hook)

local function Marks(button)
	local m = button.sanctuarySpent
	if m then return m end
	m = {}
	local r, g, b = ASH[1], ASH[2], ASH[3]
	m.frame = button:CreateTexture(nil, "OVERLAY", nil, 5)
	m.frame:SetPoint("TOPLEFT", -2, 2)
	m.frame:SetPoint("BOTTOMRIGHT", 2, -2)
	if ns.Art.Apply(m.frame, "bagCells") then
		m.frame:SetTexCoord(6 * 64 / 512, 7 * 64 / 512, 0, 1) -- the new-item frame cell
		m.frame:SetBlendMode("ADD")
		m.frame:SetVertexColor(r, g, b, 0.45)
	else
		m.frame:SetColorTexture(r, g, b, 0.15)
	end
	m.wash = button:CreateTexture(nil, "OVERLAY", nil, 4)
	m.wash:SetAllPoints()
	m.wash:SetColorTexture(0, 0, 0, 0.35)
	m.tick = button:CreateTexture(nil, "OVERLAY", nil, 7)
	m.tick:SetSize(13, 13)
	m.tick:SetPoint("TOPRIGHT", -1, -1)
	m.tick:SetTexture(TICK)
	m.tick:SetDesaturated(true)
	m.tick:SetVertexColor(0.9, 0.85, 0.7, 0.95)
	button.sanctuarySpent = m
	return m
end

local function ShowMarks(button, shown)
	local m = (shown or button.sanctuarySpent) and Marks(button)
	if not m then return end
	m.frame:SetShown(shown)
	m.wash:SetShown(shown)
	m.tick:SetShown(shown)
end

local function OnSlot(button, info)
	local spent = info and info.itemID and QL.Spent(info.itemID)
	ShowMarks(button, spent and true or false)
	if spent then
		-- The amber quest glow gives way to the ash frame, and the icon goes grey.
		local glow = button.sanctuaryQuest
		if glow then
			glow:Hide()
			if glow.fill then glow.fill:Hide() end
		end
		SetItemButtonDesaturated(button, true)
	end
end

---------------------------------------------------------------------------
-- Tooltip line

local function OnTooltip(tooltip, data)
	if not On() or not data then return end
	if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
	local itemID = data.id
	if type(itemID) ~= "number" or ns.Secret(itemID) then return end
	local by = QL.Spent(itemID)
	if not by then return end
	local name = QL.QuestName(by)
	tooltip:AddLine(name and ("Quest done: " .. name .. ". Probably safe to destroy.") or "Its quests look done. Probably safe to destroy.", ASH[1], ASH[2], ASH[3], true)
end

---------------------------------------------------------------------------
-- Destroy Spent: one item at a time, each confirmed

local function Bags()
	local list = {}
	for bag = 0, NUM_BAG_SLOTS or 4 do
		list[#list + 1] = bag
	end
	return list
end

-- Every spent stack in the bags, in bag order: { bag, slot, itemID, link, count, quest }.
function QL.List()
	local out = {}
	if not On() then return out end
	local W = ns.InvWindow
	for _, bag in ipairs(Bags()) do
		for slot = 1, W.NumSlots(bag) do
			local info = W.Info(bag, slot)
			local by = info and info.itemID and not info.isLocked and QL.Spent(info.itemID)
			if by then
				out[#out + 1] = { bag = bag, slot = slot, itemID = info.itemID, link = info.hyperlink, icon = info.iconFileID, count = info.stackCount or 1, quest = by }
			end
		end
	end
	return out
end

local skipped = {} -- itemIDs passed over with Cancel this session; they keep their marks

local function NextUp()
	for _, entry in ipairs(QL.List()) do
		if not skipped[entry.itemID] then return entry end
	end
end

local function Pickup(bag, slot)
	if C_Container and C_Container.PickupContainerItem then
		C_Container.PickupContainerItem(bag, slot)
	elseif PickupContainerItem then
		PickupContainerItem(bag, slot)
	end
end

-- Pick it up and delete it in the same click, only if what landed on the cursor is that item.
local function Destroy(entry)
	if InCombatLockdown() or GetCursorInfo() then return false end
	local info = ns.InvWindow.Info(entry.bag, entry.slot)
	if not info or info.itemID ~= entry.itemID or info.isLocked then return false end
	Pickup(entry.bag, entry.slot)
	local kind, id = GetCursorInfo()
	if kind == "item" and id == entry.itemID then
		DeleteCursorItem()
		return true
	end
	ClearCursor()
	return false
end

local ShowNext

StaticPopupDialogs.SANCTUARYUI_DESTROY_SPENT = {
	text = "%s",
	button1 = "Destroy",
	button2 = CANCEL or "Cancel",
	OnAccept = function(_, entry)
		if entry and Destroy(entry) then
			-- The next one once the bags have settled.
			C_Timer.After(0.35, ShowNext)
		end
	end,
	OnCancel = function(_, entry)
		if entry then skipped[entry.itemID] = true end
	end,
	timeout = 0,
	whileDead = false,
	hideOnEscape = true,
	showAlert = true,
	preferredIndex = 3,
}

ShowNext = function()
	if InCombatLockdown() then return end
	local entry = NextUp()
	if not entry then return end
	local left = #QL.List() - 1
	local item = (entry.icon and ("|T" .. entry.icon .. ":16|t ") or "") .. (entry.link or ("item " .. entry.itemID))
	if entry.count > 1 then item = item .. " x" .. entry.count end
	local quest = QL.QuestName(entry.quest)
	local text = "Destroy " .. item .. "?\n\n" .. (quest and ("Quest done: " .. quest .. ".") or "Its quests are done.")
	if left > 0 then
		text = text .. ("\n|cff9a948a%d more after this.|r"):format(left)
	end
	StaticPopup_Show("SANCTUARYUI_DESTROY_SPENT", text, nil, entry)
end

-- The bag window's button.
function QL.DestroySpent()
	if InCombatLockdown() then
		UIErrorsFrame:AddMessage("Not in combat.", 1, 0.3, 0.2)
		return
	end
	wipe(skipped)
	if not NextUp() then return end
	ShowNext()
end

function QL.Count()
	return #QL.List()
end

---------------------------------------------------------------------------

local function Redraw()
	QL.Forget()
	if ns.Bags and ns.Bags.Update then pcall(ns.Bags.Update) end
	if ns.Bank and ns.Bank.win and ns.Bank.win.Update then pcall(ns.Bank.win.Update, ns.Bank.win) end
end
QL.Redraw = Redraw

function QL.Init()
	if QL.ready or not Data() then return end
	QL.ready = true
	KnowMe()
	local W = ns.InvWindow
	if W then
		W.marks = W.marks or {}
		W.marks[#W.marks + 1] = OnSlot
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			local ok, err = pcall(OnTooltip, tooltip, data)
			if not ok then ns.Log("spent quest tooltip: %s", tostring(err)) end
		end)
	end
	local events = CreateFrame("Frame")
	for _, event in ipairs({ "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "PLAYER_LEVEL_UP", "QUEST_LOG_UPDATE" }) do
		pcall(events.RegisterEvent, events, event)
	end
	local pending
	events:SetScript("OnEvent", function(_, event)
		if event == "QUEST_LOG_UPDATE" and not pending then return end
		if event == "QUEST_TURNED_IN" then
			-- The completed flag can trail the event; QUEST_LOG_UPDATE follows it.
			pending = true
		elseif event == "QUEST_LOG_UPDATE" then
			pending = nil
		end
		Redraw()
	end)
end
