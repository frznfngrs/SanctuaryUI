SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Menu = ns.Menu or {}

-- Item the portal socket uses; Options can point it at another hearth item.
local function Hearth()
	return tonumber(ns.DB().hearthItem) or 6948
end

-- The spellbook and talents (one Blizzard window, PlayerSpellsFrame) can't be opened from
-- addon code in combat. Its OnShow lights every action bar's empty slots
-- (MultiActionBar_ShowAllGrids); run from our click it runs tainted, and in combat each
-- button's SetShown is blocked and blamed on us, a hundred at once (#44). So in combat the
-- click is refused with a word in chat and at the top of the screen, at most once every 5
-- seconds per panel. Blizzard's own key opens it as always, and so does the Talents button
-- (a secure click on Blizzard's button). Out of combat it opens as before.
--
-- Out of combat isn't safe either (#61): opened from addon code, that OnShow writes each
-- kept Blizzard bar's showAllButtons tainted, and every later grid change reads it back, so
-- closing the book in combat (even with Blizzard's key) is blocked a hundred times. The
-- flyout's Spellbook and Professions plates therefore click Blizzard's own micro buttons
-- securely, like Character and Talents; the refusal above is only the fallback for a client
-- without those buttons.
--
-- Binding names that open each panel on this client: the first one that has a key bound is
-- used. Forever's Player Spells window may use TOGGLEPLAYERSPELLS for either tab.
local SPELL_BINDINGS = { "TOGGLESPELLBOOK", "TOGGLEPLAYERSPELLS" }
local TALENT_BINDINGS = { "TOGGLETALENTS", "TOGGLEPLAYERSPELLS" }

local function IsPadKey(key)
	return type(key) == "string" and key:sub(1, 3) == "PAD"
end

-- True when the last input was from a gamepad, so "Press P" would not help.
local function UsingGamepad()
	return IsGamePadInUse and IsGamePadInUse()
end

-- The key that actually opens this panel, written the way the game names it ("Shift-P").
-- From a gamepad, only a gamepad binding is used; with no pad binding we show no key.
-- If two keys are bound, only the first of that kind is shown.
local function PanelKey(bindings, preferGamepad)
	if not bindings or not GetBindingKey then return end
	local kb, pad
	for _, name in ipairs(type(bindings) == "table" and bindings or { bindings }) do
		for i = 1, select("#", GetBindingKey(name)) do
			local key = select(i, GetBindingKey(name))
			if key and key ~= "" then
				if IsPadKey(key) then
					pad = pad or key
				else
					kb = kb or key
				end
			end
		end
	end
	local key = preferGamepad and pad or (kb or pad)
	if not key then return end
	return GetBindingText and GetBindingText(key) or key
end

local lastCombatMsg = {} -- per panel, so a Talents click after Spellbook still gets its own line

local function RefusedInCombat(label, bindings)
	if not InCombatLockdown() then return false end
	local now = GetTime()
	if now - (lastCombatMsg[label] or 0) < 5 then return true end
	lastCombatMsg[label] = now
	local key = PanelKey(bindings, UsingGamepad())
	local msg = key
		and ("Can't open %s in combat. Press %s instead."):format(label, key)
		or ("Can't open %s in combat. Try again after the fight."):format(label)
	ns.Print(msg)
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		-- Same shape as ns.TellWorldMapCombat: Print prefixes the chat line, and the
		-- top-of-screen line starts with SanctuaryUI: as well.
		UIErrorsFrame:AddMessage("SanctuaryUI: " .. msg, 1, 0.78, 0.38)
	end
	return true
end

-- Opening any Blizzard panel from addon code is unsafe while another panel is open. The
-- panel manager puts the new panel in a slot (left, center, doublewide...), and the panel
-- already there is hidden by our call, so its OnHide runs tainted. The spellbook and the
-- professions book share the left slot with Friends, Guild, Collections, the group finder and
-- PvP. Their OnHide hides the empty slots on every action bar (MultiActionBar_HideAllGrids):
-- in combat that's a hundred blocked SetShown calls blamed on us. Out of combat it writes
-- each kept bar's showAllButtons tainted, and the next spellbook close in combat is blocked
-- the same way. So every menu entry with a Blizzard button behind it clicks that button
-- securely (secureClick). The few without one (PvP, the calendar socket) open from addon code
-- only when no Blizzard panel is open and we're out of combat; otherwise they say which key
-- to press.
local SLOTS = { "left", "center", "right", "doublewide", "fullscreen" }

local function BlizzardPanelOpen()
	if not GetUIPanel then return false end
	for _, slot in ipairs(SLOTS) do
		local ok, frame = pcall(GetUIPanel, slot)
		if ok and frame and frame.IsShown and frame:IsShown() then return true end
	end
	return false
end

local function RefusedUnsafe(label, bindings)
	if RefusedInCombat(label, bindings) then return true end
	if not BlizzardPanelOpen() then return false end
	local now = GetTime()
	if now - (lastCombatMsg[label] or 0) < 5 then return true end
	lastCombatMsg[label] = now
	local key = PanelKey(bindings, UsingGamepad())
	local msg = key
		and ("Close the open window first to open %s from here, or press %s."):format(label, key)
		or ("Close the open window first to open %s from here."):format(label)
	ns.Print(msg)
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage("SanctuaryUI: " .. msg, 1, 0.78, 0.38)
	end
	return true
end
ns.Menu.RefusedUnsafe = RefusedUnsafe

-- Addon-owned, non-protected buttons whose click is refused in combat (the flyout's
-- Spellbook plate and the Talents button when they have no Blizzard micro button to click
-- securely). Their plate is dimmed and our tooltip gets an amber line. The secure buttons
-- are left alone: they still open in combat, and we don't change a protected frame mid-fight.
local combatHintButtons = {}

local function CombatTipLine(bindings)
	if not InCombatLockdown() then return end
	local key = PanelKey(bindings, UsingGamepad())
	if key then
		GameTooltip:AddLine("In combat: press " .. key, 1, 0.78, 0.38)
	else
		GameTooltip:AddLine("Opens after combat", 1, 0.78, 0.38)
	end
end

local function SetCombatLook(button, inCombat)
	if button.IsProtected and button:IsProtected() then return end
	if button.Art then
		button.Art:SetAlpha(inCombat and 0.5 or 1)
	else
		button:SetAlpha(inCombat and 0.5 or 1)
	end
end

local function RefreshCombatHints()
	local inCombat = InCombatLockdown()
	for _, button in ipairs(combatHintButtons) do
		SetCombatLook(button, inCombat)
	end
	local tip = GameTooltip
	local owner = tip and tip.GetOwner and tip:GetOwner()
	if owner and owner.sanctuaryCombatBindings and tip:IsShown() then
		-- GetScript does not run HookScript handlers, so add the combat line ourselves.
		local onEnter = owner:GetScript("OnEnter")
		if onEnter then onEnter(owner) end
		CombatTipLine(owner.sanctuaryCombatBindings)
		if GameTooltip:GetOwner() == owner then GameTooltip:Show() end
	end
end

local function MarkCombatHint(button, bindings)
	if not button or button.sanctuaryCombatBindings then return end
	if button.IsProtected and button:IsProtected() then return end
	button.sanctuaryCombatBindings = bindings
	combatHintButtons[#combatHintButtons + 1] = button
	button:HookScript("OnEnter", function(self)
		CombatTipLine(self.sanctuaryCombatBindings)
		if GameTooltip:GetOwner() == self then GameTooltip:Show() end
	end)
	SetCombatLook(button, InCombatLockdown())
end

-- The five D3 menu buttons, left to right. On Forever (a modern client) several micro
-- buttons open their panel from mouse-down handlers, so clicking them does nothing; these
-- call the same toggle functions ElvUI uses on this client instead.
local function ToggleSpells()
	if RefusedUnsafe(SPELLBOOK or "Spellbook", SPELL_BINDINGS) then return end
	if PlayerSpellsUtil and PlayerSpellsUtil.ToggleSpellBookFrame then
		PlayerSpellsUtil.ToggleSpellBookFrame()
	elseif ToggleSpellBook then
		ToggleSpellBook(BOOKTYPE_SPELL or "spell")
	elseif SpellBookFrame then
		ToggleFrame(SpellBookFrame)
	end
end

local function ToggleTalents()
	if RefusedUnsafe(TALENTS_BUTTON or "Talents", TALENT_BINDINGS) then return end
	if PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentFrame then
		PlayerSpellsUtil.ToggleClassTalentFrame()
	elseif ToggleTalentFrame then
		ToggleTalentFrame()
	end
end

local function ToggleProfessions()
	if RefusedUnsafe(PROFESSIONS_BUTTON or "Professions", "TOGGLEPROFESSIONBOOK") then return end
	if ToggleProfessionsBook then
		ToggleProfessionsBook()
	elseif PlayerSpellsUtil and PlayerSpellsUtil.ToggleProfessionsBook then
		PlayerSpellsUtil.ToggleProfessionsBook()
	elseif ToggleSpellBook and BOOKTYPE_PROFESSION then
		ToggleSpellBook(BOOKTYPE_PROFESSION)
	end
end

-- Press one of Blizzard's (hidden) micro buttons the way the mouse does. On Forever several
-- act from their mouse-down handler, so a plain :Click() does nothing.
local function PressMicro(name)
	local button = _G[name]
	if not button then return end
	local down, up = button:GetScript("OnMouseDown"), button:GetScript("OnMouseUp")
	if down or up then
		if down then down(button, "LeftButton") end
		if up then up(button, "LeftButton") end
	else
		button:Click()
	end
end

local function TogglePvP()
	if RefusedUnsafe(PLAYER_V_PLAYER or "Player vs. Player", "TOGGLECHARACTER4") then return end
	if TogglePVPUI then
		TogglePVPUI()
	elseif TogglePVPFrame then
		TogglePVPFrame()
	elseif PVPFrame then
		ToggleFrame(PVPFrame)
	else
		PressMicro("PVPMicroButton")
	end
end

-- Forever's group finder has its own toggle (ElvUI uses it here).
local function ToggleGroupFinder()
	if RefusedUnsafe(LFG_TITLE or "Group Finder", "TOGGLEGROUPFINDER") then return end
	if ToggleGroupFinderFrame then
		ToggleGroupFinderFrame()
	elseif PVEFrame_ToggleFrame then
		PVEFrame_ToggleFrame()
	elseif ToggleLFDParentFrame then
		ToggleLFDParentFrame()
	elseif ToggleLFGParentFrame then
		ToggleLFGParentFrame()
	else
		PressMicro("LFDMicroButton")
	end
end

-- The panels behind the flyout button (D3 tab plates, menu-tabs.png), left to right. Panels
-- this client lacks are left out.
local FLYOUT = {
	{
		key = "spellbook",
		label = SPELLBOOK or "Spellbook", -- Professions has its own button
		binding = "TOGGLESPELLBOOK",
		-- Blizzard's button opens it, so the window's OnShow runs untainted (#61).
		secureClick = "SpellbookMicroButton",
		toggle = ToggleSpells,
		available = function() return PlayerSpellsUtil or ToggleSpellBook or SpellBookFrame end,
	},
	{
		key = "professions",
		label = PROFESSIONS_BUTTON or TRADE_SKILLS or "Professions",
		binding = "TOGGLEPROFESSIONBOOK",
		-- The professions book lights the bars' empty slots the same way.
		secureClick = "ProfessionMicroButton",
		toggle = ToggleProfessions,
		available = function()
			return ToggleProfessionsBook or (PlayerSpellsUtil and PlayerSpellsUtil.ToggleProfessionsBook) or (ToggleSpellBook and BOOKTYPE_PROFESSION)
		end,
	},
	{
		key = "collections",
		label = COLLECTIONS or "Collections",
		binding = "TOGGLECOLLECTIONS",
		secureClick = "CollectionsMicroButton",
		toggle = function()
			if RefusedUnsafe(COLLECTIONS or "Collections", "TOGGLECOLLECTIONS") then return end
			ToggleCollectionsJournal()
		end,
		available = function() return ToggleCollectionsJournal end,
	},
	{
		-- Forever's Legacy system takes the achievements button's place.
		key = "legacy",
		label = LEGACY_BUTTON or "Legacy",
		binding = "TOGGLELEGACYSYSTEM",
		secureClick = "LegacyMicroButton",
		toggle = function()
			if RefusedUnsafe(LEGACY_BUTTON or "Legacy", "TOGGLELEGACYSYSTEM") then return end
			ToggleLegacySystemUI()
		end,
		available = function() return ToggleLegacySystemUI end,
	},
	{
		key = "achievements",
		label = ACHIEVEMENTS or "Achievements",
		binding = "TOGGLEACHIEVEMENT",
		secureClick = "AchievementMicroButton",
		toggle = function()
			if RefusedUnsafe(ACHIEVEMENTS or "Achievements", "TOGGLEACHIEVEMENT") then return end
			ToggleAchievementFrame()
		end,
		available = function() return ToggleAchievementFrame and not ToggleLegacySystemUI end,
	},
	{
		key = "groupfinder",
		label = LFG_TITLE or DUNGEONS_BUTTON or "Group Finder",
		binding = "TOGGLEGROUPFINDER",
		secureClick = "LFDMicroButton",
		toggle = ToggleGroupFinder,
		available = function()
			return ToggleGroupFinderFrame or PVEFrame_ToggleFrame or ToggleLFDParentFrame or ToggleLFGParentFrame or _G.LFDMicroButton
		end,
	},
	{
		key = "pvp",
		label = PLAYER_V_PLAYER or PVP or "Player vs. Player",
		binding = "TOGGLECHARACTER4",
		-- No Blizzard button opens it on this client, so it opens from our code, only when
		-- no other Blizzard panel is open (see RefusedUnsafe).
		toggle = TogglePvP,
		available = function() return TogglePVPUI or TogglePVPFrame or PVPFrame or _G.PVPMicroButton end,
	},
	{
		-- The angler's journal (FishingJournal.lua).
		key = "fishing",
		label = "Angler's Journal",
		binding = "SANCTUARYUIFISHING",
		toggle = function() ns.Journal.Toggle() end,
		available = function() return ns.Journal and ns.Journal.Toggle and ns.DB().journal.flyout end,
	},
	{
		-- The Cookbook (Cookbook.lua).
		key = "cooking",
		label = "The Cookbook",
		binding = "SANCTUARYUICOOKBOOK",
		toggle = function() ns.Cookbook.Toggle() end,
		available = function() return ns.Cookbook and ns.Cookbook.Toggle and ns.DB().cookbook.flyout end,
	},
	{
		-- Rock Bottom, the miner's memoir (Mining.lua).
		key = "mining",
		label = "Rock Bottom",
		binding = "SANCTUARYUIMINING",
		toggle = function() ns.Mining.Toggle() end,
		available = function() return ns.Mining and ns.Mining.Toggle and ns.DB().mining.flyout end,
	},
	{
		-- The Forge, where skill alerts are made (Forge.lua).
		key = "forge",
		label = "The Forge: skill alerts",
		binding = "SANCTUARYUIFORGE",
		toggle = function() ns.Forge.Toggle() end,
		available = function() return ns.Forge and ns.Forge.Toggle and ns.DB().alerts.flyout ~= false end,
	},
	-- No Currency or Reputation: they are tabs of the character sheet, and opening that from
	-- addon code taints it (see the Character button).
}

-- The menu buttons. cell picks the plate art when it differs from the key: Character wears the
-- figure (the "spellbook" plate); the flyout button has its own tome plate.
local ENTRIES = {
	{
		key = "character",
		cell = "spellbook",
		label = CHARACTER_BUTTON or "Character",
		binding = "TOGGLECHARACTER0",
		-- Blizzard's own button opens the sheet. Called from addon code, the character frame's
		-- OnShow runs tainted, errors comparing your hidden health in combat, and leaves the
		-- player bars' text fields tainted for later; a secure click on it taints nothing.
		secureClick = "CharacterMicroButton",
		toggle = function() ToggleCharacter("PaperDollFrame") end,
	},
	{
		key = "flyout",
		label = "Spellbook & Panels",
		flyout = true,
	},
	{
		key = "talents",
		label = TALENTS_BUTTON or "Talents",
		binding = "TOGGLETALENTS",
		-- Like Character: Blizzard's button opens it, so the panel's OnShow runs untainted.
		secureClick = { "TalentMicroButton", "PlayerSpellsMicroButton" },
		toggle = ToggleTalents,
	},
	{
		-- D3's shield is the clan button: left opens friends, right opens the guild.
		key = "social",
		label = SOCIAL_BUTTON or "Social",
		binding = "TOGGLESOCIAL",
		-- Blizzard's friends button (by the chat frame) and guild micro button open them, so
		-- whatever panel they push aside closes untainted (see RefusedUnsafe).
		secureClick = "QuickJoinToastButton",
		rightSecureClick = "GuildMicroButton",
		toggle = function()
			if RefusedUnsafe(SOCIAL_BUTTON or "Social", "TOGGLESOCIAL") then return end
			ToggleFriendsFrame()
		end,
		right = function()
			if RefusedUnsafe(GUILD or "Guild", "TOGGLEGUILDTAB") then return end
			if ToggleGuildFrame then ToggleGuildFrame() end
		end,
		rightLabel = GUILD or "Guild",
	},
	{
		key = "quests",
		label = QUESTLOG_BUTTON or "Quest Log",
		binding = "TOGGLEQUESTLOG",
		secureClick = "QuestLogMicroButton",
		toggle = function() ToggleQuestLog() end,
	},
	{
		key = "bags",
		label = BAGSLOT or "Bags",
		binding = "OPENALLBAGS",
		toggle = function() ToggleAllBags() end,
	},
}

-- Sheet positions (BottomBar_GameRes): five cells across the black panel, then the lock slot.
-- Six plates across the widened black panel (x 1056-1244).
local PANEL_X, PANEL_Y, PITCH = 1056, 111, 188 / 6
local CELL_W, CELL_H = 40, 66
-- The portal sprite drawn at native size, centred in the old lock slot (x 1010-1051). Its plate
-- spans the same cell rows as the menu plates (3-65), so it sits on the menu row (PANEL_Y);
-- it is wider than they are, as in D3.
local HEARTH_CELL = { 1030.5 - CELL_W / 2, PANEL_Y, CELL_W, CELL_H }

local function AddBindingLine(binding)
	local key = binding and GetBindingKey(binding)
	if key then
		GameTooltip:AddLine(GetBindingText and GetBindingText(key) or key, 0.86, 0.72, 0.42)
	end
end


-- D3 buttons switch plates by state: muted at rest, bright on hover, smaller when pressed.
-- A disabled button (the portal without a hearthstone) shows the grey plate.
local function ShowState(button)
	local state = "normal"
	if button.sanctuaryDisabled then
		state = "disabled"
	elseif button.sanctuaryDown then
		state = "pressed"
	elseif button.sanctuaryOver then
		state = "hover"
	end
	if button.Art and ns.Art.Path("menu") then
		button.Art:SetTexCoord(ns.Art.MenuTexCoord(button.sanctuaryCell, state))
	end
end

local function Art(button, cell)
	local art = button:CreateTexture(nil, "ARTWORK")
	art:SetAllPoints()
	if not ns.Art.Apply(art, "menu") then
		art:SetColorTexture(0.35, 0.18, 0.05, 1)
	end
	button.Art = art
	button.sanctuaryCell = cell
	ShowState(button)
	button:HookScript("OnEnter", function(self) self.sanctuaryOver = true; ShowState(self) end)
	button:HookScript("OnLeave", function(self) self.sanctuaryOver = false; self.sanctuaryDown = false; ShowState(self) end)
	button:HookScript("OnMouseDown", function(self) self.sanctuaryDown = true; ShowState(self) end)
	button:HookScript("OnMouseUp", function(self) self.sanctuaryDown = false; ShowState(self) end)
end

local function Run(entry, fn)
	local ok, err = ns.Try("menu " .. entry.label, fn)
	if not ok and not entry.warned then
		entry.warned = true
		ns.Print(("%s button failed: %s"):format(entry.label, tostring(err)))
	end
end

local ToggleFlyout

-- The first of an entry's secureClick buttons this client has.
local function SecureDelegate(entry)
	local delegate
	for _, name in ipairs(type(entry.secureClick) == "table" and entry.secureClick or { entry.secureClick }) do
		delegate = delegate or _G[name]
	end
	return delegate
end

-- The flyout holds secure plates, so it is a protected frame: addon code can't show or hide
-- it in combat. The menu button toggles it in restricted code instead (the flyout is handed
-- over as a frame ref in Init).
local TOGGLE_FLYOUT = [[
	local flyout = self:GetFrameRef("flyout")
	if not flyout then return end
	if flyout:IsShown() then flyout:Hide() else flyout:Show() end
]]

local function MakeMenuButton(parent, entry)
	local delegate = SecureDelegate(entry)
	local button
	if entry.flyout then
		button = CreateFrame("Button", "SanctuaryUIMenu_" .. entry.key, parent, "SecureHandlerClickTemplate")
		button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		button:SetAttribute("_onclick", TOGGLE_FLYOUT)
		button:HookScript("OnClick", function() ToggleFlyout() end)
	elseif delegate then
		-- The secure template clicks Blizzard's (hidden) button for us, out of the addon's taint.
		button = CreateFrame("Button", "SanctuaryUIMenu_" .. entry.key, parent, "SecureActionButtonTemplate")
		button:RegisterForClicks("AnyUp", "AnyDown")
		button:SetAttribute("type", "click")
		button:SetAttribute("clickbutton", delegate)
		-- A right-click opens its own Blizzard button (Social: the guild), or nothing.
		if entry.right then
			local rightDelegate = entry.rightSecureClick and _G[entry.rightSecureClick]
			if rightDelegate then
				button:SetAttribute("clickbutton2", rightDelegate)
			else
				button:SetAttribute("type2", "")
			end
		end
	else
		button = CreateFrame("Button", "SanctuaryUIMenu_" .. entry.key, parent)
		button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		button:SetScript("OnClick", function(_, mouseButton)
			if mouseButton == "RightButton" and entry.right then
				Run(entry, entry.right)
			else
				Run(entry, entry.toggle)
			end
		end)
	end
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(entry.label)
		AddBindingLine(entry.binding)
		if entry.flyout then
			local names = {}
			for _, item in ipairs(ns.Menu.flyoutItems or {}) do
				names[#names + 1] = item.entry.label
			end
			GameTooltip:AddLine(table.concat(names, ", "), 0.7, 0.7, 0.7, true)
		end
		if entry.right then
			GameTooltip:AddLine("Right-click: " .. entry.rightLabel, 0.7, 0.7, 0.7)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", GameTooltip_Hide)
	-- After SetScript: it replaces handlers, including hooks added before it.
	Art(button, entry.cell or entry.key)
	-- Only the insecure fallback: the secure Talents button still opens in combat.
	if not delegate and entry.key == "talents" then
		MarkCombatHint(button, TALENT_BINDINGS)
	end
	return button
end

---------------------------------------------------------------------------
-- Flyout: a row of the same D3 menu plates (menu-flyout.png, gold icons) on a dark panel above
-- the flyout button, on the menu's own pitch. Plates switch by state like the menu buttons:
-- muted at rest, bright on hover, smaller pressed. Click areas meet edge to edge.

local function FlyoutState(button)
	local state = "normal"
	if button.sanctuaryDown then
		state = "pressed"
	elseif button.sanctuaryOver then
		state = "hover"
	end
	if ns.Art.Path("menuFlyout") then
		button.Art:SetTexCoord(ns.Art.FlyoutTexCoord(button.entry.key, state))
	end
end

local CLOSE_FLYOUT = [[
	if not down then self:GetParent():Hide() end
]]

local function MakeFlyoutButton(flyout, entry)
	-- Every plate is protected (the flyout is): one with a Blizzard button behind it clicks
	-- that button securely, the rest run their toggle from addon code as before.
	local delegate = SecureDelegate(entry)
	local button
	if delegate then
		button = CreateFrame("Button", "SanctuaryUIMenuFlyout_" .. entry.key, flyout, "SecureActionButtonTemplate")
		button:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
		button:SetAttribute("type", "click")
		button:SetAttribute("clickbutton", delegate)
	else
		button = CreateFrame("Button", "SanctuaryUIMenuFlyout_" .. entry.key, flyout, "SecureFrameTemplate")
		button:RegisterForClicks("LeftButtonUp")
	end
	button.entry = entry
	button.Art = button:CreateTexture(nil, "ARTWORK")
	button.Art:SetAllPoints()
	if not ns.Art.Apply(button.Art, "menuFlyout") then
		button.Art:SetColorTexture(0.35, 0.18, 0.05, 1)
	end
	button:SetScript("OnEnter", function(self)
		self.sanctuaryOver = true
		FlyoutState(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(entry.label)
		AddBindingLine(entry.binding)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function(self)
		self.sanctuaryOver, self.sanctuaryDown = false, false
		FlyoutState(self)
		GameTooltip_Hide()
	end)
	button:SetScript("OnMouseDown", function(self) self.sanctuaryDown = true; FlyoutState(self) end)
	button:SetScript("OnMouseUp", function(self) self.sanctuaryDown = false; FlyoutState(self) end)
	if not delegate then
		button:SetScript("OnClick", function() Run(entry, entry.toggle) end)
	end
	-- Closing the protected flyout has to happen in restricted code (it also works in combat).
	-- A secure plate acts on the down or the up click, by the key-down setting; the flyout
	-- closes on the up one either way.
	flyout:WrapScript(button, "OnClick", CLOSE_FLYOUT)
	FlyoutState(button)
	if entry.key == "spellbook" and not delegate then
		MarkCombatHint(button, SPELL_BINDINGS)
	end
	return button
end

local function MakeFlyout(parent)
	-- A secure header: it holds secure plates, and its plates close it from restricted code.
	local flyout = CreateFrame("Frame", "SanctuaryUIMenuFlyout", parent, "SecureHandlerBaseTemplate")
	flyout:SetFrameStrata("DIALOG")
	flyout:SetClampedToScreen(true)
	flyout:EnableMouse(true) -- the panel itself takes clicks, so none fall through between plates
	flyout:Hide()
	-- The dark panel behind the plates, edged like the console's.
	local edge = flyout:CreateTexture(nil, "BACKGROUND", nil, -1)
	edge:SetAllPoints()
	edge:SetColorTexture(0.42, 0.32, 0.17, 0.95)
	local back = flyout:CreateTexture(nil, "BACKGROUND")
	back:SetPoint("TOPLEFT", 1, -1)
	back:SetPoint("BOTTOMRIGHT", -1, 1)
	back:SetColorTexture(0.02, 0.015, 0.01, 0.94)
	-- Escape closes it, like a panel, out of combat (see EscapeCloses).
	if not InCombatLockdown() then
		tinsert(UISpecialFrames, flyout:GetName())
	end
	ns.Menu.flyoutItems = {}
	for _, entry in ipairs(FLYOUT) do
		if entry.available() then
			ns.Menu.flyoutItems[#ns.Menu.flyoutItems + 1] = MakeFlyoutButton(flyout, entry)
		end
	end
	-- A click anywhere else closes it.
	flyout:SetScript("OnShow", function(self)
		for _, button in ipairs(ns.Menu.flyoutItems) do
			button.sanctuaryOver, button.sanctuaryDown = false, false
			FlyoutState(button)
		end
		pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
	end)
	flyout:SetScript("OnHide", function(self)
		pcall(self.UnregisterEvent, self, "GLOBAL_MOUSE_DOWN")
	end)
	flyout:SetScript("OnEvent", function(self)
		local button = ns.Menu.flyoutButton
		if self:IsMouseOver() or (button and button:IsMouseOver()) then return end
		-- Protected: in combat it stays open until a plate or the menu button closes it.
		if InCombatLockdown() then return end
		self:Hide()
	end)
	return flyout
end

-- Escape hides UISpecialFrames entries in a loop that reads our (tainted) entry, so in combat
-- hiding the protected flyout that way would be blocked. It leaves the list for each fight;
-- in a fight the menu button or a plate closes it.
local function EscapeCloses(on)
	local name = "SanctuaryUIMenuFlyout"
	for i = #UISpecialFrames, 1, -1 do
		if UISpecialFrames[i] == name then
			if on then return end
			tremove(UISpecialFrames, i)
		end
	end
	if on then tinsert(UISpecialFrames, name) end
end

-- After the menu button's restricted click has shown or hidden the flyout.
ToggleFlyout = function()
	local flyout = ns.Menu.flyout
	if not flyout then return end
	-- No panel available on this client: the button is just the spellbook (no frame ref was
	-- handed over, so the restricted click did nothing).
	if #ns.Menu.flyoutItems == 0 then
		ToggleSpells()
		return
	end
	GameTooltip_Hide()
end

local FLYOUT_PAD = 3 -- panel margin around the plates, sheet px
local FLYOUT_PER_ROW = 6 -- longer flyouts wrap upward into more rows

local function LayoutFlyout(scale)
	local flyout, button = ns.Menu.flyout, ns.Menu.flyoutButton
	if not flyout or not button then return end
	local items = ns.Menu.flyoutItems
	-- Cells are 40 wide on a 31.3 pitch (the plates' transparent margins overlap, as in the
	-- console); each click area is trimmed to the pitch so neighbours meet with no gap.
	local w, h, pitch = CELL_W * scale, CELL_H * scale, PITCH * scale
	local margin = (CELL_W - PITCH) / 2 * scale
	local pad = FLYOUT_PAD * scale
	local cols = math.min(FLYOUT_PER_ROW, math.max(1, #items))
	local rows = math.max(1, math.ceil(#items / FLYOUT_PER_ROW))
	flyout:SetSize(pitch * cols + 2 * pad, h * rows + 2 * pad)
	flyout:ClearAllPoints()
	flyout:SetPoint("BOTTOM", button, "TOP", 0, 3 * scale)
	for i, item in ipairs(items) do
		local row, col = math.floor((i - 1) / FLYOUT_PER_ROW), (i - 1) % FLYOUT_PER_ROW
		item:SetSize(w, h)
		item:ClearAllPoints()
		item:SetPoint("TOPLEFT", flyout, "TOPLEFT", pad - margin + col * pitch, -(pad + row * h))
		item:SetHitRectInsets(margin, margin, 0, 0)
		FlyoutState(item)
	end
end

-- LibKeyBound hover-binding for buttons that are not LibActionButton buttons.
-- The binding lives in Bindings.xml; override bindings route it to the button.
function ns.Menu.KeyBindable(button, binding, label)
	button.GetActionName = function() return label end
	button.GetBindings = function()
		local keys = {}
		for k = 1, select("#", GetBindingKey(binding)) do
			keys[#keys + 1] = GetBindingText and GetBindingText((select(k, GetBindingKey(binding)))) or select(k, GetBindingKey(binding))
		end
		return table.concat(keys, ", ")
	end
	button.GetHotkey = function()
		local key = GetBindingKey(binding)
		local KeyBound = LibStub("LibKeyBound-1.0", true)
		return key and KeyBound and KeyBound:ToShortKey(key) or key
	end
	button.SetKey = function(_, key)
		SetBinding(key, binding)
	end
	button.ClearBindings = function()
		while GetBindingKey(binding) do
			SetBinding(GetBindingKey(binding), nil)
		end
	end
	button:HookScript("OnEnter", function(self)
		local KeyBound = LibStub("LibKeyBound-1.0", true)
		if KeyBound then
			KeyBound:Set(self)
		end
	end)
end

local function HearthCount()
	if C_Item and C_Item.GetItemCount then
		return C_Item.GetItemCount(Hearth()) or 0
	end
	return GetItemCount and GetItemCount(Hearth()) or 0
end

local function HearthCooldown()
	if C_Container and C_Container.GetItemCooldown then
		return C_Container.GetItemCooldown(Hearth())
	end
	if GetItemCooldown then
		return GetItemCooldown(Hearth())
	end
end

function ns.Menu.UpdateHearth()
	local hearth = ns.HearthButton
	if not hearth then return end
	local have = HearthCount() > 0
	hearth.sanctuaryDisabled = not have
	ShowState(hearth)
	local start, duration, enable = HearthCooldown()
	if ns.Secret(start) or ns.Secret(duration) or (start and duration) then
		pcall(CooldownFrame_Set, hearth.cooldown, start, duration, enable)
	end
end

local function MakeHearth(parent)
	local hearth = CreateFrame("Button", "SanctuaryUIHearthButton", parent, "SecureActionButtonTemplate")
	hearth:RegisterForClicks("AnyUp", "AnyDown")
	hearth:SetAttribute("type", "item")
	hearth:SetAttribute("item", "item:" .. Hearth())
	hearth.cooldown = CreateFrame("Cooldown", "SanctuaryUIHearthCooldown", hearth, "CooldownFrameTemplate")
	hearth.cooldown:SetAllPoints()
	hearth:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		if GameTooltip.SetItemByID then
			GameTooltip:SetItemByID(Hearth())
		else
			GameTooltip:SetText("Hearthstone")
		end
		AddBindingLine("SANCTUARYUIHEARTH")
		GameTooltip:Show()
	end)
	hearth:SetScript("OnLeave", GameTooltip_Hide)
	-- After SetScript: it replaces handlers, including hooks added before it.
	Art(hearth, "hearth")
	return hearth
end

function ns.Menu.ReassignBindings()
	local hearth = ns.HearthButton
	if not hearth or InCombatLockdown() then return end
	ClearOverrideBindings(hearth)
	for k = 1, select("#", GetBindingKey("SANCTUARYUIHEARTH")) do
		local key = select(k, GetBindingKey("SANCTUARYUIHEARTH"))
		if key and key ~= "" then
			SetOverrideBindingClick(hearth, false, key, hearth:GetName(), "LeftButton")
		end
	end
end

function ns.Menu.Layout(metrics, base)
	local cluster = ns.Cluster
	if not cluster or not ns.Menu.buttons then return end
	local scale = metrics.scale
	local level = cluster:GetFrameLevel() + ns.LEVEL.menu
	local function place(button, x0, y0, w, h)
		local x = (x0 + w / 2) * scale - metrics.width / 2
		local y = metrics.height / 2 - (y0 + h / 2) * scale
		button:SetSize(w * scale, h * scale)
		button:ClearAllPoints()
		button:SetPoint("CENTER", cluster, "BOTTOM", x, base + y)
		button:SetFrameLevel(level)
	end
	for i, button in ipairs(ns.Menu.buttons) do
		local cx = PANEL_X + PITCH / 2 + (i - 1) * PITCH
		place(button, cx - CELL_W / 2, PANEL_Y, CELL_W, CELL_H)
		button:SetHitRectInsets(CELL_W * scale * 0.18, CELL_W * scale * 0.18, 0, 0)
	end
	local c = HEARTH_CELL
	place(ns.HearthButton, c[1], c[2], c[3], c[4])
	LayoutFlyout(scale)
end

function ns.Menu.ApplySettings()
	local hearth = ns.HearthButton
	if not hearth or InCombatLockdown() then return end
	hearth:SetAttribute("item", "item:" .. Hearth())
	ns.Menu.UpdateHearth()
end

function ns.Menu.Init()
	local parent = ns.Cluster
	ns.Menu.buttons = {}
	for i, entry in ipairs(ENTRIES) do
		ns.Menu.buttons[i] = MakeMenuButton(parent, entry)
		if entry.flyout then
			ns.Menu.flyoutButton = ns.Menu.buttons[i]
		end
	end
	ns.Menu.flyout = MakeFlyout(parent)
	-- No flyout panels on this client: the button itself calls ToggleSpells.
	if ns.Menu.flyoutButton and #(ns.Menu.flyoutItems or {}) == 0 then
		MarkCombatHint(ns.Menu.flyoutButton, SPELL_BINDINGS)
	elseif ns.Menu.flyoutButton then
		ns.Menu.flyoutButton:SetFrameRef("flyout", ns.Menu.flyout)
	end
	ns.HearthButton = MakeHearth(parent)
	ns.Menu.KeyBindable(ns.HearthButton, "SANCTUARYUIHEARTH", "Hearthstone")

	local events = CreateFrame("Frame", nil, ns.HearthButton)
	events:RegisterEvent("BAG_UPDATE_COOLDOWN")
	events:RegisterEvent("BAG_UPDATE_DELAYED")
	events:RegisterEvent("PLAYER_ENTERING_WORLD")
	events:RegisterEvent("UPDATE_BINDINGS")
	events:RegisterEvent("PLAYER_REGEN_DISABLED")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:SetScript("OnEvent", function(_, event)
		if event == "UPDATE_BINDINGS" or event == "PLAYER_ENTERING_WORLD" then
			ns.Menu.ReassignBindings()
		end
		if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_ENTERING_WORLD" then
			RefreshCombatHints()
			EscapeCloses(event ~= "PLAYER_REGEN_DISABLED" and not InCombatLockdown())
		end
		ns.Menu.UpdateHearth()
	end)
	ns.Menu.UpdateHearth()
end
