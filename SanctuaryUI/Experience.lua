SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Experience = ns.Experience or {}

-- The rail is the channel above the skill sockets. Its fill draws under the console art,
-- so the frame's own dividers cut it into D3's ten segments.

local function Secret(...)
	if not issecretvalue then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then
			return true
		end
	end
	return false
end

local function AtMaxLevel()
	local level = UnitLevel("player")
	if level == nil or Secret(level) then
		return false
	end
	local cap = GetMaxLevelForPlayerExpansion and GetMaxLevelForPlayerExpansion() or (GetMaxPlayerLevel and GetMaxPlayerLevel())
	if not cap then return false end
	return level >= cap
end

-- name, standing label, value into the current standing, size of the standing, standing (1-8)
local function WatchedFaction()
	if C_Reputation and C_Reputation.GetWatchedFactionData then
		local data = C_Reputation.GetWatchedFactionData()
		if data and data.name then
			local low = data.currentReactionThreshold or 0
			local high = data.nextReactionThreshold or low
			local value = data.currentStanding or low
			local label = _G["FACTION_STANDING_LABEL" .. (data.reaction or 0)]
			-- Exalted has no next threshold: a full bar, as Blizzard's own draws it.
			if high <= low then return data.name, label, 1, 1, data.reaction end
			return data.name, label, value - low, math.max(1, high - low), data.reaction
		end
	end
	if GetWatchedFactionInfo then
		local name, standing, low, high, value = GetWatchedFactionInfo()
		if name then
			local label = _G["FACTION_STANDING_LABEL" .. (standing or 0)]
			if high and low and high <= low then return name, label, 1, 1, standing end
			return name, label, (value or 0) - (low or 0), math.max(1, (high or 1) - (low or 0)), standing
		end
	end
end

local function Mode()
	local mode = ns.DB().railMode or "auto"
	if mode == "auto" then
		return AtMaxLevel() and "rep" or "xp"
	end
	return mode
end

-- The reputation rail over the XP rail (Options > XP & Reputation > Reputation bar while
-- levelling): while the rail shows experience, below max level, with a faction watched.
local function WantStrip()
	if not ns.DB().repBar or Mode() ~= "xp" or AtMaxLevel() then return false end
	if not (ns.Art.Path("consoleBase") and ns.Art.Path("frame")) then return false end
	return WatchedFaction() ~= nil
end

-- The strip changes the console's art and lifts everything over it, which moves secure
-- buttons: never in combat, so a change then waits for it to end.
local pending
local function ApplyStrip()
	local want = WantStrip()
	if want == (ns.Experience.strip or false) then return end
	if not ns.Experience.laidOut then
		ns.Experience.strip = want
		return
	end
	if InCombatLockdown() then
		if not pending then
			pending = CreateFrame("Frame")
			pending:SetScript("OnEvent", function(self)
				self:UnregisterEvent("PLAYER_REGEN_ENABLED")
				ns.Experience.Update()
			end)
		end
		pending:RegisterEvent("PLAYER_REGEN_ENABLED")
		return
	end
	ns.Experience.strip = want
	ns.Layout()
end

local function SetFill(bar, slot)
	local path = ns.Art.Path(slot)
	if path then
		bar:SetStatusBarTexture(path)
	else
		bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	end
end

-- Your level in D3's iron prestige ring around a red stone disc, resting on the centre skull (Options > XP & Reputation > Your level on
-- the console). PLAYER_LEVEL_UP hands the new level before UnitLevel catches up.
local function UpdateLevel(newLevel)
	local badge = ns.LevelPlaque
	if not badge then return end
	if ns.DB().levelPlaque == false then
		badge:Hide()
		return
	end
	local level = newLevel or UnitLevel("player")
	if Secret(level) or not level or level <= 0 then
		badge:Hide()
		return
	end
	badge.text:SetText(level)
	badge:Show()
end

-- The words over the rail (Options > XP & Reputation > Text on the rail): the share of the level
-- (or standing) filled, and optionally the numbers beside it.
local function SetRailText(bar, value, size)
	local fs = bar.Text
	if not fs then return end
	local mode = ns.DB().railText or "none"
	if mode == "none" or not value or not size or size <= 0 then
		fs:SetText("")
		return
	end
	local pct = math.floor(value / size * 1000 + 0.5) / 10
	if mode == "both" then
		local function Big(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end
		fs:SetFormattedText("%s / %s  |  %.1f%%", Big(value), Big(size), pct)
	else
		fs:SetFormattedText("%.1f%%", pct)
	end
end

-- Blizzard's colour for a standing: red when hostile, yellow neutral, green from friendly.
local function StandingColor(standing)
	local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[standing or 4]
	if not c then return 0.75, 0.6, 0, 1 end
	return c.r, c.g, c.b, 1
end

local function UpdateRepBar()
	local bar = ns.RepBar
	if not bar then return end
	local name, value, size, standing
	if ns.Experience.strip and WantStrip() then
		local _
		name, _, value, size, standing = WatchedFaction()
	end
	if not name or Secret(value, size) then
		bar:Hide()
		return
	end
	bar:Show()
	bar:SetStatusBarColor(StandingColor(standing))
	bar:SetMinMaxValues(0, size)
	bar:SetValue(value)
	SetRailText(bar, value, size)
end

function ns.Experience.Update(_, event, arg)
	UpdateLevel(event == "PLAYER_LEVEL_UP" and tonumber(arg) or nil)
	if event == "PLAYER_LEVEL_UP" then
		-- UnitLevel lags this event, and the rail's mode depends on it at the level cap.
		C_Timer.After(0.5, function() ns.Experience.Update() end)
	end
	ApplyStrip()
	local bar = ns.ExperienceBar
	if not bar then return end
	UpdateRepBar()
	local rested = bar.Rested
	local mode = Mode()
	bar.mode = mode

	if mode == "rep" then
		local name, _, value, size, standing = WatchedFaction()
		if not name or Secret(value, size) then
			bar:Hide()
			return
		end
		bar:Show()
		rested:Hide()
		SetFill(bar, "xpWhitePlain")
		bar:SetStatusBarColor(StandingColor(standing))
		bar:SetMinMaxValues(0, size)
		bar:SetValue(value)
		SetRailText(bar, value, size)
		return
	end

	if AtMaxLevel() then
		bar:Hide()
		return
	end
	local xp, maxXP = UnitXP("player"), UnitXPMax("player")
	if Secret(xp, maxXP) or not xp or not maxXP then
		bar:Hide()
		return
	end
	bar:Show()
	SetFill(bar, "xpOrangePlain")
	bar:SetStatusBarColor(1, 1, 1, 1)
	bar:SetMinMaxValues(0, maxXP)
	bar:SetValue(xp)
	SetRailText(bar, xp, maxXP)
	local bonus = GetXPExhaustion and GetXPExhaustion()
	if Secret(bonus) then bonus = nil end
	if bonus and bonus > 0 and ns.DB().railRested then
		rested:SetMinMaxValues(0, maxXP)
		rested:SetValue(math.min(maxXP, xp + bonus))
		rested:Show()
	else
		rested:Hide()
	end
	bar.rested = bonus and bonus > 0 and bonus or nil
end

function ns.Experience.Layout()
	local cluster = ns.Cluster
	local bar = ns.ExperienceBar
	local metrics = ns.Metrics and ns.Metrics()
	if not cluster or not bar or not metrics then return end
	local rail = metrics.rail
	bar:SetSize(rail.w, rail.h)
	bar:ClearAllPoints()
	bar:SetPoint("CENTER", cluster, "BOTTOM", rail.x, metrics.baseY + rail.y)
	-- Above the liquid, below the glass and console art.
	bar.Rested:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.railRested)
	bar:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.rail)
	-- The words sit over the console art (the rail's own level is under it), and still fade with
	-- the rail while a cast runs on it, as children of the bar.
	if bar.TextHolder then
		bar.TextHolder:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.console + 1)
		local db = ns.DB()
		ns.Fonts.Set(bar.Text, "body", db.railTextSize or 11, "OUTLINE")
		bar.Text:ClearAllPoints()
		bar.Text:SetPoint("CENTER", bar.TextHolder, "CENTER", db.railTextX or 0, db.railTextY or 0)
	end
	local rep = ns.RepBar
	if rep then
		ns.Experience.laidOut = true
		local spot = metrics.repRail
		rep:SetSize(spot.w, spot.h)
		rep:ClearAllPoints()
		rep:SetPoint("CENTER", cluster, "BOTTOM", spot.x, metrics.baseY + spot.y)
		rep:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.rail)
		rep.TextHolder:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.console + 1)
		local db = ns.DB()
		ns.Fonts.Set(rep.Text, "body", db.railTextSize or 11, "OUTLINE")
		rep.Text:ClearAllPoints()
		rep.Text:SetPoint("CENTER", rep.TextHolder, "CENTER", db.railTextX or 0, 0)
		if not metrics.strip or metrics.strip == 0 then rep:Hide() end
	end
	local badge, spot = ns.LevelPlaque, metrics.levelPlaque
	if badge and spot then
		badge:SetSize(spot.w, spot.h)
		badge:ClearAllPoints()
		badge:SetPoint("CENTER", cluster, "BOTTOM", spot.x, metrics.baseY + spot.y)
		ns.Fonts.Set(badge.text, "body", math.max(8, math.floor(spot.h * 0.4 + 0.5)), "OUTLINE")
		-- The digits' ink sits left of the string's centre (measured 4% of the ring in game).
		badge.text:ClearAllPoints()
		badge.text:SetPoint("CENTER", badge, "CENTER", spot.w * 0.037, 0)
		-- Over the console art, under the buttons.
		badge:SetFrameLevel(cluster:GetFrameLevel() + ns.LEVEL.console + 1)
	end
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	if self.mode == "rep" then
		local name, label, value, size = WatchedFaction()
		if not name or Secret(value, size) then return end
		GameTooltip:SetText(name)
		GameTooltip:AddLine(("%s  %d / %d"):format(label or "", value, size), 1, 1, 1)
	else
		local xp, maxXP = UnitXP("player"), UnitXPMax("player")
		if Secret(xp, maxXP) or not xp or not maxXP then return end
		GameTooltip:SetText(("Experience  %d / %d"):format(xp, maxXP))
		if self.rested then
			GameTooltip:AddLine(("Rested  %d"):format(self.rested), 0.45, 0.65, 0.95)
		end
	end
	GameTooltip:Show()
end

-- A rail's fill, with the words over it on their own frame above the console art.
local function TextOver(bar)
	local holder = CreateFrame("Frame", nil, bar)
	holder:SetAllPoints(bar)
	bar.TextHolder = holder
	bar.Text = holder:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(bar.Text, "body", 11, "OUTLINE")
	bar.Text:SetPoint("CENTER", holder, "CENTER", 0, 0)
	bar.Text:SetTextColor(0.98, 0.9, 0.75)
end

function ns.Experience.Init()
	local rep = CreateFrame("StatusBar", "SanctuaryUIReputation", ns.Cluster)
	rep:SetMinMaxValues(0, 1)
	rep:SetValue(0)
	SetFill(rep, "xpWhitePlain")
	TextOver(rep)
	rep.mode = "rep"
	rep:EnableMouse(true)
	rep:SetScript("OnEnter", ShowTooltip)
	rep:SetScript("OnLeave", GameTooltip_Hide)
	rep:Hide()
	ns.RepBar = rep

	local bar = CreateFrame("StatusBar", "SanctuaryUIExperience", ns.Cluster)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(0)
	SetFill(bar, "xpOrangePlain")

	local rested = CreateFrame("StatusBar", nil, bar)
	rested:SetAllPoints(bar)
	rested:SetMinMaxValues(0, 1)
	rested:SetValue(0)
	SetFill(rested, "xpBluePlain")
	rested:SetStatusBarColor(1, 1, 1, 0.55)
	rested:Hide()
	bar.Rested = rested

	TextOver(bar)

	bar:EnableMouse(true)
	bar:SetScript("OnEnter", ShowTooltip)
	bar:SetScript("OnLeave", GameTooltip_Hide)
	ns.ExperienceBar = bar
	local badge = CreateFrame("Frame", nil, ns.Cluster)
	badge:SetSize(32, 32)
	badge.art = badge:CreateTexture(nil, "ARTWORK")
	badge.art:SetAllPoints()
	if ns.Art.Apply(badge.art, "levelMedallion") then
		-- The ring sits a pixel right of the file's centre (x 8-122, y 6-122): crop to centre it.
		badge.art:SetTexCoord(5 / 128, 125 / 128, 4 / 128, 124 / 128)
	else
		badge.art:SetColorTexture(0.25, 0.03, 0.03, 0.9)
	end
	badge.text = badge:CreateFontString(nil, "OVERLAY")
	ns.Fonts.Set(badge.text, "body", 11, "OUTLINE")
	badge.text:SetPoint("CENTER", 0, 0)
	badge.text:SetTextColor(0.98, 0.86, 0.59) -- D3 gold
	badge.text:SetShadowOffset(0, 0) -- the outline is enough; a shadow drags it down and right
	badge:Hide()
	ns.LevelPlaque = badge

	local events = CreateFrame("Frame", nil, bar)
	events:RegisterEvent("PLAYER_XP_UPDATE")
	events:RegisterEvent("PLAYER_LEVEL_UP")
	events:RegisterEvent("UPDATE_EXHAUSTION")
	events:RegisterEvent("UPDATE_FACTION")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:SetScript("OnEvent", ns.Experience.Update)
	ns.Experience.Update()
end
