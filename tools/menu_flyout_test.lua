-- Run from the repo root: lua5.1 tools/menu_flyout_test.lua [SanctuaryUI/Menu.lua]
-- Offline check for #61 and its follow-up: the console menu flyout opens the spellbook and professions book
-- through Blizzard's own micro buttons (a secure click), so their OnShow never runs from addon
-- code; the flyout is a secure header its plates close from restricted code, also in combat.
local fails = 0
local function check(label, got, want)
	local ok = got == want
	if not ok then fails = fails + 1 end
	print((ok and "ok   " or "FAIL ") .. label .. "  got " .. tostring(got) .. " want " .. tostring(want))
end

local inCombat = false
function InCombatLockdown() return inCombat end
function GetTime() return 100 end
function GetBindingKey() return nil end
function GetBindingText(k) return k end
function IsGamePadInUse() return false end
function GameTooltip_Hide() end
GameTooltip = setmetatable({}, { __index = function() return function() end end })
UIErrorsFrame = { AddMessage = function() end }
UISpecialFrames = { "SomeBlizzardFrame" }
PlayerSpellsUtil = { ToggleSpellBookFrame = function() _G.toggledSpells = (_G.toggledSpells or 0) + 1 end }
ToggleProfessionsBook = function() end
ToggleCollectionsJournal = function() end
function LibStub() return nil end
tinsert, tremove = table.insert, table.remove
C_Item = { GetItemCount = function() return 1 end }
C_Container = { GetItemCooldown = function() return 0, 0, 1 end }

local frames = {}
local Frame = {}
Frame.__index = Frame
local PROTECTED = { SecureActionButtonTemplate = true, SecureFrameTemplate = true,
	SecureHandlerBaseTemplate = true, SecureHandlerClickTemplate = true }
function CreateFrame(kind, name, parent, template)
	local f = setmetatable({ kind = kind, name = name, parent = parent, template = template,
		attrs = {}, scripts = {}, hooks = {}, events = {}, shown = true, wraps = {} }, Frame)
	if name then _G[name] = f end
	frames[#frames + 1] = f
	return f
end
function Frame:IsProtected() return PROTECTED[self.template or ""] or false, PROTECTED[self.template or ""] or false end
function Frame:SetAttribute(k, v) self.attrs[k] = v end
function Frame:GetAttribute(k) return self.attrs[k] end
function Frame:SetFrameRef(k, f) self.attrs["frameref-" .. k] = f end
function Frame:GetFrameRef(k) return self.attrs["frameref-" .. k] end
function Frame:SetScript(k, fn) self.scripts[k] = fn; self.hooks[k] = nil end
function Frame:GetScript(k) return self.scripts[k] end
function Frame:HookScript(k, fn) self.hooks[k] = self.hooks[k] or {}; table.insert(self.hooks[k], fn) end
function Frame:WrapScript(f, script, pre)
	assert(self:IsProtected(), "header must be protected")
	f.wraps[script] = { header = self, pre = pre }
end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:Show()
	if inCombat and self:IsProtected() and not self.restricted then error("blocked Show on " .. tostring(self.name)) end
	if not self.shown then self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
end
function Frame:Hide()
	if inCombat and self:IsProtected() and not self.restricted then error("blocked Hide on " .. tostring(self.name)) end
	if self.shown then self.shown = false; if self.scripts.OnHide then self.scripts.OnHide(self) end end
end
function Frame:IsShown() return self.shown end
function Frame:GetParent() return self.parent end
function Frame:GetName() return self.name end
function Frame:IsMouseOver() return false end
setmetatable(Frame, { __index = function(_, k) return function() end end })
function Frame:CreateTexture() return setmetatable({}, { __index = function() return function() end end }) end
for _, m in ipairs({ "SetFrameStrata", "SetClampedToScreen", "EnableMouse", "RegisterForClicks", "SetAlpha",
	"SetSize", "ClearAllPoints", "SetPoint", "SetHitRectInsets", "SetFrameLevel", "SetAllPoints",
	"SetNormalTexture", "SetHighlightTexture", "SetPushedTexture", "SetMotionScriptsWhileDisabled" }) do
	Frame[m] = function() end
end

-- Runs a restricted snippet with self as given (restricted calls are allowed in combat).
local function Restricted(body, self, button, down)
	local env = setmetatable({ self = self, button = button, down = down }, { __index = _G })
	local fn = assert(loadstring(body))
	setfenv(fn, env)
	return fn()
end

-- A mouse click on a button: wrap pre-body, its own handler (secure or not), then hooks.
local function Click(f, mouseButton, down)
	mouseButton = mouseButton or "LeftButton"
	local w = f.wraps.OnClick
	if w then
		w.header.restricted = true
		Restricted(w.pre, f, mouseButton, down)
		w.header.restricted = false
	end
	if f.template == "SecureHandlerClickTemplate" then
		local flyout = f:GetFrameRef("flyout")
		if flyout then flyout.restricted = true end
		Restricted(f.attrs._onclick, f, mouseButton, down)
		if flyout then flyout.restricted = false end
	elseif f.template == "SecureActionButtonTemplate" then
		if not down and f.attrs.type == "click" then local cb = f.attrs.clickbutton; cb.clicked = (rawget(cb, "clicked") or 0) + 1 end
	elseif f.scripts.OnClick then
		f.scripts.OnClick(f, mouseButton, down)
	end
	for _, h in ipairs(f.hooks.OnClick or {}) do h(f, mouseButton, down) end
end

local function Load(withMicro)
	SanctuaryUI = nil
	frames = {}
	_G.SanctuaryUIMenuFlyout = nil
	UISpecialFrames = { "SomeBlizzardFrame" }
	SpellbookMicroButton = withMicro and CreateFrame("Button", "SpellbookMicroButton") or nil
	ProfessionMicroButton = withMicro and CreateFrame("Button", "ProfessionMicroButton") or nil
	CharacterMicroButton = CreateFrame("Button", "CharacterMicroButton")
	TalentMicroButton = CreateFrame("Button", "TalentMicroButton")
	QuestLogMicroButton = CreateFrame("Button", "QuestLogMicroButton")
	local f = assert(io.open(arg[1] or "SanctuaryUI/Menu.lua")); local src = f:read("*a"); f:close()
	SanctuaryUI = {}
	local ns = SanctuaryUI
	ns.DB = function() return { journal = {}, cookbook = {}, mining = {}, alerts = {} } end
	ns.Art = { Apply = function() return true end, Path = function() return nil end, Require = function() end }
	ns.Try = function(_, fn) return pcall(fn) end
	ns.Print = function() end
	ns.Cluster = CreateFrame("Frame", "Cluster")
	ns.LEVEL = { menu = 1 }
	ns.Secret = function() return false end
	assert(loadstring(src, "Menu.lua"))()
	ns.Menu.Init()
	return ns
end

local function InList(name)
	for _, v in ipairs(UISpecialFrames) do if v == name then return true end end
	return false
end

-- With Blizzard's micro buttons (Forever).
local ns = Load(true)
local flyout = ns.Menu.flyout
local spells, profs = _G.SanctuaryUIMenuFlyout_spellbook, _G.SanctuaryUIMenuFlyout_professions
local collections = _G.SanctuaryUIMenuFlyout_collections
check("flyout is a secure header", flyout.template, "SecureHandlerBaseTemplate")
check("spellbook plate is a secure action button", spells.template, "SecureActionButtonTemplate")
check("  clicks SpellbookMicroButton", spells.attrs.clickbutton, SpellbookMicroButton)
check("professions plate clicks ProfessionMicroButton", profs.attrs.clickbutton, ProfessionMicroButton)
check("collections plate is protected", (collections:IsProtected()), true)
for _, item in ipairs(ns.Menu.flyoutItems) do
	check("plate " .. item.entry.key .. " closes the flyout from restricted code", item.wraps.OnClick and item.wraps.OnClick.header, flyout)
end
check("flyout button toggles from restricted code", ns.Menu.flyoutButton.template, "SecureHandlerClickTemplate")
check("  with the flyout as frame ref", ns.Menu.flyoutButton:GetFrameRef("flyout"), flyout)
check("flyout starts hidden", flyout:IsShown(), false)
check("Escape closes it out of combat", InList("SanctuaryUIMenuFlyout"), true)

-- Out of combat: open, pick Spellbook.
Click(ns.Menu.flyoutButton, "LeftButton", false)
check("menu button opens the flyout", flyout:IsShown(), true)
check("  listens for clicks elsewhere", flyout.events.GLOBAL_MOUSE_DOWN, true)
_G.toggledSpells = 0
Click(spells, "LeftButton", true)
Click(spells, "LeftButton", false)
check("spellbook plate: Blizzard's button clicked once", SpellbookMicroButton.clicked, 1)
check("  addon toggle never called", _G.toggledSpells, 0)
check("  flyout closed", flyout:IsShown(), false)

-- In combat: the flyout opens and closes without blocked calls.
local events
for i = #frames, 1, -1 do if frames[i].scripts.OnEvent and frames[i].events.PLAYER_REGEN_DISABLED then events = frames[i]; break end end
events.scripts.OnEvent(events, "PLAYER_REGEN_DISABLED")
inCombat = true
check("Escape list dropped for the fight", InList("SanctuaryUIMenuFlyout"), false)
check("  Blizzard's own entries kept", InList("SomeBlizzardFrame"), true)
local ok, err = pcall(Click, ns.Menu.flyoutButton, "LeftButton", false)
check("menu button opens it in combat", ok and flyout:IsShown(), true)
ok, err = pcall(flyout.scripts.OnEvent, flyout, "GLOBAL_MOUSE_DOWN")
check("a click elsewhere in combat does not try to hide it", ok, true)
check("  still open", flyout:IsShown(), true)
ok, err = pcall(Click, profs, "LeftButton", false)
check("professions plate in combat: no blocked call", ok, true)
check("  Blizzard's button clicked", ProfessionMicroButton.clicked, 1)
check("  flyout closed", flyout:IsShown(), false)
Click(ns.Menu.flyoutButton, "LeftButton", false)
ok, err = pcall(Click, collections, "LeftButton", false)
check("ordinary plate in combat: no blocked call", ok, true)
check("  flyout closed", flyout:IsShown(), false)
inCombat = false
events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
check("Escape list back after the fight", InList("SanctuaryUIMenuFlyout"), true)
events.scripts.OnEvent(events, "PLAYER_REGEN_ENABLED")
local n = 0
for _, v in ipairs(UISpecialFrames) do if v == "SanctuaryUIMenuFlyout" then n = n + 1 end end
check("  listed once", n, 1)
Click(ns.Menu.flyoutButton, "LeftButton", false)
flyout.scripts.OnEvent(flyout, "GLOBAL_MOUSE_DOWN")
check("a click elsewhere out of combat closes it", flyout:IsShown(), false)

-- Without the micro buttons: the spellbook plate falls back to the addon toggle.
ns = Load(false)
spells = _G.SanctuaryUIMenuFlyout_spellbook
check("fallback plate is protected but has no action", spells.template, "SecureFrameTemplate")
_G.toggledSpells = 0
Click(ns.Menu.flyoutButton, "LeftButton", false)
Click(spells, "LeftButton", false)
check("fallback plate runs the addon toggle out of combat", _G.toggledSpells, 1)
check("  and closes the flyout", ns.Menu.flyout:IsShown(), false)

-- The other Blizzard panels (#61 follow-up, professions book closed in combat): every entry
-- with a Blizzard button behind it clicks that button securely, so a panel it pushes aside
-- (the spellbook, the professions book) closes untainted. The rest refuse while a Blizzard
-- panel is open, or in combat.
for _, name in ipairs({ "QuickJoinToastButton", "GuildMicroButton", "CollectionsMicroButton",
	"AchievementMicroButton", "LFDMicroButton" }) do
	CreateFrame("Button", name)
end
ToggleAchievementFrame = function() end
ToggleGroupFinderFrame = function() end
local pvpOpened = 0
TogglePVPUI = function() pvpOpened = pvpOpened + 1 end
local leftPanel = CreateFrame("Frame", "ProfessionsBookFrame")
leftPanel.shown = false
GetUIPanel = function(slot) if slot == "left" then return leftPanel end end
ns = Load(true)
local social = _G.SanctuaryUIMenu_social
check("social button is a secure action button", social.template, "SecureActionButtonTemplate")
check("  left click: Blizzard's friends button", social.attrs.clickbutton, QuickJoinToastButton)
check("  right click: the guild micro button", social.attrs.clickbutton2, GuildMicroButton)
check("collections plate clicks CollectionsMicroButton", _G.SanctuaryUIMenuFlyout_collections.attrs.clickbutton, CollectionsMicroButton)
check("achievements plate clicks AchievementMicroButton", _G.SanctuaryUIMenuFlyout_achievements.attrs.clickbutton, AchievementMicroButton)
check("group finder plate clicks LFDMicroButton", _G.SanctuaryUIMenuFlyout_groupfinder.attrs.clickbutton, LFDMicroButton)
local pvp = _G.SanctuaryUIMenuFlyout_pvp
check("pvp plate has no Blizzard button", pvp.template, "SecureFrameTemplate")
leftPanel.shown = true
Click(pvp, "LeftButton", false)
check("pvp refused while the professions book is open", pvpOpened, 0)
leftPanel.shown = false
Click(ns.Menu.flyoutButton, "LeftButton", false)
Click(pvp, "LeftButton", false)
check("pvp opens with no Blizzard panel open", pvpOpened, 1)
check("RefusedUnsafe exported for the calendar socket", type(ns.Menu.RefusedUnsafe), "function")
leftPanel.shown = true
check("  refuses while a panel is open", ns.Menu.RefusedUnsafe("the calendar", "TOGGLECALENDAR"), true)
leftPanel.shown = false
check("  allows with none open", ns.Menu.RefusedUnsafe("the calendar 2", "TOGGLECALENDAR"), false)
GetUIPanel = nil

print(fails == 0 and "all passed" or (fails .. " failed"))
os.exit(fails == 0 and 0 or 1)
