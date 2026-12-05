SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearQuest = ns.GearQuest or {}
local Q = ns.GearQuest

-- The quest reward helper (Options > Gear upgrades > "Mark the best quest reward"): when a quest
-- offers a choice of rewards, a ring and "Best for you +9.4%" on the biggest upgrade, or "Best
-- vendor price" when none is one. It never picks for you. Items with an effect nobody rated
-- never get the ring (their worth isn't known).
--
-- The marks are SanctuaryUI's own frames, anchored to the reward buttons; Blizzard's quest
-- frames are never changed.

local mark

local function RewardButton(i)
	local f = QuestInfoRewardsFrame
	if f and f.RewardButtons and f.RewardButtons[i] then return f.RewardButtons[i] end
	return _G["QuestInfoRewardsFrameQuestInfoItem" .. i] or _G["QuestInfoItem" .. i]
end

local function Mark()
	if mark then return mark end
	mark = CreateFrame("Frame", nil, UIParent)
	mark:SetFrameStrata("DIALOG")
	mark:SetSize(40, 40)
	local ring = mark:CreateTexture(nil, "OVERLAY")
	ring:SetAllPoints()
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("bags-glow-green") then
		ring:SetAtlas("bags-glow-green")
	else
		ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		ring:SetBlendMode("ADD")
		ring:SetVertexColor(0.56, 0.85, 0.47)
	end
	mark.ring = ring
	local text = mark:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	text:SetPoint("BOTTOMLEFT", mark, "TOPLEFT", 0, 1)
	text:SetTextColor(0.56, 0.72, 0.47)
	mark.text = text
	mark:Hide()
	mark:SetScript("OnUpdate", function(self, dt)
		self.t = (self.t or 0) + dt
		if self.t < 0.25 then return end
		self.t = 0
		if not (self.button and self.button:IsVisible()) then self:Hide() end
	end)
	return mark
end

local function SellPrice(link)
	local price = select(11, C_Item.GetItemInfo(link))
	return (price and not ns.Secret(price)) and price or 0
end

function Q.Update()
	local Gear = ns.Gear
	if not (Gear and Gear.Enabled() and Gear.Opt().questHelper) or InCombatLockdown() then
		if mark then mark:Hide() end
		return
	end
	local n = GetNumQuestChoices and GetNumQuestChoices() or 0
	if ns.Secret(n) or n < 2 then
		if mark then mark:Hide() end
		return
	end
	local best, bestGain, cheapBest, cheapPrice, waiting
	for i = 1, n do
		local link = GetQuestItemLink("choice", i)
		if link and not ns.Secret(link) then
			local result, why = Gear.Compare(link)
			if why == "loading" then waiting = true end
			local g = result and not result.unrated and result.delta > 0 and (result.overallGain or result.slotGain or 1)
			if g and (not bestGain or g > bestGain) then best, bestGain = i, g end
			local price = SellPrice(link)
			if not cheapPrice or price > cheapPrice then cheapBest, cheapPrice = i, price end
		end
	end
	if waiting then
		C_Timer.After(0.5, Q.Update)
	end
	local pick, label = best, nil
	if best then
		label = "Best for you " .. (ns.GearScore.FormatGain(bestGain) or "")
	elseif cheapBest and (cheapPrice or 0) > 0 then
		pick, label = cheapBest, "Best vendor price"
	end
	local button = pick and RewardButton(pick)
	if not button then
		if mark then mark:Hide() end
		return
	end
	local m = Mark()
	m.button = button
	m:ClearAllPoints()
	local icon = button.Icon or button.icon or _G[(button:GetName() or "") .. "IconTexture"] or button
	m:SetPoint("TOPLEFT", icon, "TOPLEFT", -6, 6)
	m:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 6, -6)
	m.text:SetText(label)
	m:Show()
end

local frame = CreateFrame("Frame")
function Q.Init()
	for _, e in ipairs({ "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_ITEM_UPDATE" }) do pcall(frame.RegisterEvent, frame, e) end
	frame:SetScript("OnEvent", function(_, event)
		if event == "QUEST_FINISHED" then
			if mark then mark:Hide() end
			return
		end
		C_Timer.After(0.15, function() pcall(Q.Update) end)
	end)
end
