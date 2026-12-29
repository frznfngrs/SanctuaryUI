SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.Options = ns.Options or {}

-- The options window (AceConfig). /sanctuary opens it standalone; it is also listed under
-- Esc > Options > AddOns. Every change goes through ns.Refresh(), which waits for combat
-- to end before touching secure frames.

local APP = "SanctuaryUI"

local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local VERSION = getMeta and getMeta("SanctuaryUI", "Version") or "?"

local function DB()
	return ns.DB()
end

local function Changed()
	ns.Refresh()
end

-- Previews turned on from this window end when it closes (standalone or in Blizzard's
-- options panel). One a /sanctuary command turned on is left running: the command calls
-- ns.Options.KeepPreview, and a preview already on when the window's control was used isn't
-- claimed. Party, totem and unit frame previews can't change in combat; those end after it.
local owned = {} -- key -> { on = function, stop = function }
local watcher = CreateFrame("Frame")

local function WindowShown()
	local Dialog = LibStub("AceConfigDialog-3.0")
	if Dialog.OpenFrames[APP] then return true end
	for _, group in pairs(Dialog.BlizOptions and Dialog.BlizOptions[APP] or {}) do
		if group.frame and group.frame:IsVisible() then return true end
	end
	return false
end

local function StopOwned()
	watcher:SetScript("OnUpdate", nil)
	for key, p in pairs(owned) do
		if p.on() then p.stop() end
		if not p.on() then owned[key] = nil end
	end
	if next(owned) then watcher:RegisterEvent("PLAYER_REGEN_ENABLED") end
end

local function WatchWindow()
	if not next(owned) then
		watcher:SetScript("OnUpdate", nil)
		return
	end
	watcher:SetScript("OnUpdate", function()
		if not WindowShown() then StopOwned() end
	end)
end

watcher:SetScript("OnEvent", function(self)
	self:UnregisterEvent("PLAYER_REGEN_ENABLED")
	if WindowShown() then WatchWindow() else StopOwned() end
end)

-- Wraps a control's set/func: when it turns preview `key` on from off, the window owns it.
local function Owning(key, on, stop, action)
	return function(...)
		local was = on()
		action(...)
		if not on() then
			owned[key] = nil
		elseif not was then
			owned[key] = { on = on, stop = stop }
			WatchWindow()
		end
	end
end

-- A /sanctuary command started or toggled this preview: closing the window leaves it alone.
function ns.Options.KeepPreview(key)
	owned[key] = nil
end

-- Globe aura test mode: the Test tab, Showcase loop and each skill's Preview all run in it.
local function AuraTesting() return ns.Watch.Testing() end
local function StopAuraTest()
	ns.GlobeAura.SetPreview(false)
	ns.Watch.SetTest(false)
end
local function OwningAuras(action)
	return Owning("auras", AuraTesting, StopAuraTest, action)
end

-- A preview with a flag and a SetPreview(on), like ns.Swing or ns.TargetPlate.
local function OwningFlag(key, M, action)
	return Owning(key, function() return M.preview and true or false end, function() M.SetPreview(false) end, action)
end

-- get/set for a key in the profile, or in a sub-table of it.
local function Field(path, key)
	local function tbl()
		local t = DB()
		local rest = path
		if path and path:find("^@raid") then
			-- The raid settings being edited: shared, or one raid size's own (Raid.lua).
			t, rest = ns.Raid.Edit(), path:sub(7)
		end
		if rest then
			for part in rest:gmatch("[^.]+") do
				t = t[tonumber(part) or part]
			end
		end
		return t
	end
	return function() return tbl()[key] end, function(_, value)
		tbl()[key] = value
		Changed()
	end
end

-- Every page sits on the same grid. Relative widths hold in the standalone window, inside a
-- tab and in Blizzard's options panel. Two halves or three thirds fill a row.
local HALF, THIRD = 0.5, 0.333

local function Width(option, share)
	option.width, option.relWidth = "relative", share
	return option
end

local function Third(option) return Width(option, THIRD) end

local function Toggle(order, name, desc, path, key)
	local get, set = Field(path, key)
	return Width({ type = "toggle", order = order, name = name, desc = desc, get = get, set = set }, HALF)
end

local function Range(order, name, desc, path, key, min, max, step, isPercent)
	local get, set = Field(path, key)
	return Width({ type = "range", order = order, name = name, desc = desc, get = get, set = set, min = min, max = max, step = step, isPercent = isPercent }, THIRD)
end

local TEXT_FONTS -- a font list (below): its selects draw each name in its own face

local function Select(order, name, desc, path, key, values, sorting)
	local get, set = Field(path, key)
	local option = Width({ type = "select", order = order, name = name, desc = desc, get = get, set = set, values = values, sorting = sorting }, THIRD)
	if values == TEXT_FONTS and TEXT_FONTS then option.itemControl = "SanctuaryFontItem" end
	return option
end

local function Gold(text)
	return "|cffd8b86a" .. text .. "|r"
end

local function Muted(text)
	return "|cffb3a78f" .. text .. "|r"
end

local function Header(order, name)
	return { type = "header", order = order, name = Gold(name) }
end

-- Text may be a function, for a note that changes with the settings.
local function Note(order, text)
	local name = type(text) == "function" and function() return Muted(text()) end or Muted(text)
	return { type = "description", order = order, name = name, fontSize = "medium" }
end

-- A titled box of related settings. extra adds fields such as hidden or disabled.
local function Card(order, name, args, extra)
	local card = { type = "group", inline = true, order = order, name = Gold(name), args = args }
	for key, value in pairs(extra or {}) do card[key] = value end
	return card
end

-- A tab on a tabbed page.
local function Tab(order, name, args, extra)
	local tab = { type = "group", order = order, name = name, args = args }
	for key, value in pairs(extra or {}) do tab[key] = value end
	return tab
end

-- A row of the tree, indented under its label and in cream, so the gold labels lead.
local function TreeRow(name)
	return "   |cffe6dfd0" .. name .. "|r"
end

-- A page in the tree. childGroups = "tab" turns its groups into tabs under its own settings.
local function Page(order, name, args, childGroups)
	return { type = "group", order = order, name = TreeRow(name), args = args, childGroups = childGroups }
end

-- A gold label in the tree. Disabled, so it can't be selected.
local function Section(order, name)
	return { type = "group", order = order, name = Gold(name:upper()), disabled = true, args = {} }
end

-- An empty row between sections of the tree.
local function Gap(order)
	return { type = "group", order = order, name = " ", disabled = true, args = {} }
end

local UNLOCK = "Tick Move to move just this, or unlock every frame on the General page; then drag its mover anywhere, or hover it and nudge it with the arrow keys."

-- Moving one frame alone (Core.lua ns.SetMoveOnly): group is its mover group.
local function MoveToggle(order, group, desc)
	return Width({
		type = "toggle", order = order, name = "Move",
		desc = desc or "Shows this frame's mover (and stand-ins where it has them) without unlocking the rest of the interface. Right-click the mover, or untick this, when done.",
		get = function() return ns.moveOnly == group end,
		set = function(_, value) ns.SetMoveOnly(value and group or nil) end,
	}, THIRD)
end

-- Every movable frame's Position card: where it sits now and how to put it back.
local function PositionCard(order, note, reset, notMoved, group)
	return Card(order, "Position", {
		note = Note(1, note),
		move = group and MoveToggle(1.5, group) or nil,
		reset = { type = "execute", order = 2, name = "Reset position", func = reset, disabled = notMoved },
	})
end

-- A statue's card on the Statues page (StatueEyes.lua): the buff that lights its eyes.
local function StatueEyesCard(order, key, title, what, toggle, noColour)
	local path = "statueEyes." .. key
	local function cfg() return ns.DB().statueEyes[key] end
	local function off() return not cfg().enabled end
	local get, set = Field(path, "spells")
	return Card(order, title, {
		enabled = Toggle(1, toggle or "Eyes glow under a buff", what, path, "enabled"),
		color = Width({
			type = "color", order = 2, name = "Colour", disabled = off, hidden = noColour,
			get = function() local c = cfg().color return c[1], c[2], c[3] end,
			set = function(_, r, g, b)
				cfg().color = { r, g, b }
				Changed()
			end,
		}, 0.25),
		preview = {
			type = "execute", order = 3, width = "relative", relWidth = 0.2,
			name = function() return ns.StatueEyes.Previewing(key) and "Stop preview" or "Preview" end,
			desc = "Shows the glow without the buff.",
			func = Owning("eyes:" .. key, function() return ns.StatueEyes.Previewing(key) end,
				function() ns.StatueEyes.Preview(key) end, function() ns.StatueEyes.Preview(key) end),
		},
		spells = {
			type = "input", order = 4, width = "full", disabled = off,
			name = "Buff name or spell ID",
			desc = "The buff that lights it while it is on you: its exact name (every rank counts) or a spell ID. Commas between several, e.g. Blessing of Might, Greater Blessing of Might.",
			get = get,
			set = function(info, value) set(info, (value or ""):gsub("^%s+", ""):gsub("%s+$", "")) end,
		},
		status = Note(5, function() return ns.StatueEyes.Describe(key) end),
	})
end

-- The target frame's looks (ns.Art.TARGET_STYLES, and D3's bar).
local TARGET_STYLES = {
	d3 = "Monster bar (Diablo III)",
	lintel = "Lintel",
	slim = "Slim Lintel",
	slab = "Slab (matches the party Slab)",
	bracket = "Forged Bracket",
	tablet = "Tablet",
}
local TARGET_STYLE_ORDER = { "d3", "lintel", "slim", "slab", "bracket", "tablet" }

-- One-click arrangements of the debuffs and buffs; the settings under them fine-tune any of it.
local AURA_LAYOUTS = {
	rows = { auraPos = "below", auraAlign = "left", auraGrow = "right", auraPerLine = 8, buffPos = "below", buffAlign = "left", buffGrow = "right", buffPerLine = 8 },
	split = { auraPos = "below", auraAlign = "left", auraGrow = "right", auraPerLine = 6, buffPos = "below", buffAlign = "right", buffGrow = "left", buffPerLine = 4 },
	over = { auraPos = "below", auraAlign = "left", auraGrow = "right", auraPerLine = 8, buffPos = "above", buffAlign = "left", buffGrow = "right", buffPerLine = 8 },
	side = { auraPos = "right", auraAlign = "left", auraGrow = "right", auraPerLine = 8, buffPos = "right", buffAlign = "left", buffGrow = "right", buffPerLine = 8 },
}
local AURA_LAYOUT_NAMES = {
	rows = "Rows under the frame",
	split = "Split: debuffs left, buffs right",
	over = "Buffs over, debuffs under",
	side = "Columns beside the frame",
	custom = "Custom",
}
local AURA_LAYOUT_ORDER = { "rows", "split", "over", "side", "custom" }

local AURA_POSITIONS = { below = "Below the frame", above = "Above the frame", right = "Right of the frame", left = "Left of the frame" }
local AURA_POSITION_ORDER = { "below", "above", "right", "left" }

local HEALTH_TEXTS = {
	none = "Nothing",
	percent = "Percent (62%)",
	current = "Hitpoints (1.54M)",
	both = "Hitpoints | percent",
	pctcur = "Percent | hitpoints",
	max = "Hitpoints / max",
	maxpct = "Hitpoints / max | percent",
	missing = "Missing hitpoints (-940K)",
}
local HEALTH_ORDER = { "none", "percent", "current", "both", "pctcur", "max", "maxpct", "missing" }
local POS_ORDER = { "left", "center", "right", "above", "below" }
local TEXT_POSITIONS = { left = "In the bar, left", center = "In the bar, centre", right = "In the bar, right", above = "Above the frame", below = "Below the frame" }
local LEVEL_POSITIONS = { badge = "Plaque on the portrait", left = "In the bar, left", center = "In the bar, centre", right = "In the bar, right", above = "Above the frame", below = "Below the frame" }
local LEVEL_ORDER = { "badge", "left", "center", "right", "above", "below" }

-- An element's own font (target frame text, damage meter): the addon's title or body font from
-- Options > Fonts ("d3" and "wow", the old Exocet and game font keys), or any face in its list.
-- Each label in a font list, to its key: the list's items look it up to draw the name in that face.
local fontOfLabel = {}

local function Remember(values)
	for key, label in pairs(values) do fontOfLabel[label] = key end
	return values
end

local function ElementFonts()
	local fonts = DB().fonts
	local values, sorting = ns.Fonts.Choices({
		{ "d3", "Title font  " .. Muted("(" .. ns.Fonts.Label(fonts.title) .. ")") },
		{ "wow", "Body font  " .. Muted("(" .. ns.Fonts.Label(fonts.body) .. ")") },
	})
	return Remember(values), sorting
end

function TEXT_FONTS()
	return (ElementFonts())
end

local function TEXT_FONT_ORDER()
	local _, sorting = ElementFonts()
	return sorting
end

-- Options > Fonts: the face for a role, its default marked.
local function FontPick(order, name, desc, role)
	local function choices()
		local values, sorting = ns.Fonts.Choices()
		local default = ns.Fonts.DEFAULT[role]
		if values[default] then values[default] = values[default] .. Muted("  (default)") end
		return Remember(values), sorting
	end
	local option = Select(order, name, desc, "fonts", role, function() return (choices()) end, function()
		local _, sorting = choices()
		return sorting
	end)
	option.itemControl = "SanctuaryFontItem"
	return Width(option, HALF)
end

-- A line of sample text in a role's font, redrawn whenever the page is (every change).
do
	local AceGUI = LibStub("AceGUI-3.0")
	local SIZES = { title = 22, body = 15 }
	local COLOURS = { title = { 0.93, 0.78, 0.47 }, body = { 0.9, 0.86, 0.78 } }
	for role, size in pairs(SIZES) do
		local kind = "SanctuaryFontPreview-" .. role
		AceGUI:RegisterWidgetType(kind, function()
			local widget = AceGUI.WidgetRegistry.Label()
			widget.type = kind
			widget.SetFontObject = function(self)
				ns.Fonts.Draw(self.label, role, size, "OUTLINE")
				self.label:SetTextColor(unpack(COLOURS[role]))
				self.label:SetShadowColor(0, 0, 0, 0.85)
				self.label:SetShadowOffset(1, -1)
				self:SetText(self.label:GetText()) -- re-measure the height for the new face
			end
			return widget
		end, 1)
	end

	-- A font list's row: the font's name in that font. Rows of other lists never come here, as
	-- this kind has its own pool.
	AceGUI:RegisterWidgetType("SanctuaryFontItem", function()
		local item = AceGUI.WidgetRegistry["Dropdown-Item-Toggle"]()
		item.type = "SanctuaryFontItem"
		local setText = item.SetText
		item.SetText = function(self, text)
			setText(self, text)
			local key = fontOfLabel[text]
			local ok = key and self.text:SetFont(ns.Fonts.Path(nil, key), 13, "")
			if ok == false or not key then self.text:SetFontObject(GameFontNormalSmall) end
		end
		return item
	end, 1)
end

local function FontPreview(order, role, text)
	return { type = "description", order = order, name = text, dialogControl = "SanctuaryFontPreview-" .. role }
end

local function ResetFonts(keys)
	local fonts, defaults = DB().fonts, ns.DEFAULTS.profile.fonts
	for _, key in ipairs(keys) do fonts[key] = defaults[key] end
	Changed()
end

-- Options > Globe auras.
local function GlobeAuraArgs()
	local DATA = ns.WatchData
	local _, myClass = UnitClass("player")
	local testClass = myClass
	local function Refresh()
		local registry = LibStub("AceConfigRegistry-3.0", true)
		if registry then registry:NotifyChange(APP) end
	end
	local function off() return not DB().globeAuras.enabled end
	local LOOK_NAMES = DATA.LOOK_NAMES -- one table for every list below (WatchEffects.lua)
	-- A look dropdown's values and order: its own first entries, then the given choices.
	local function LookChoices(order, first)
		local values, sorting = {}, {}
		for _, entry in ipairs(first) do
			values[entry[1]] = entry[2]
			sorting[#sorting + 1] = entry[1]
		end
		for _, key in ipairs(order) do
			values[key] = LOOK_NAMES[key]
			sorting[#sorting + 1] = key
		end
		return values, sorting
	end

	-- A skill's Preview: its whole life on the globe, on its own, then back to your real buffs.
	local function PreviewButton(order, key, isDisabled)
		return {
			type = "execute", order = order, name = "Preview", width = "relative", relWidth = 0.16,
			desc = "Plays this on your globes for a few seconds, from lighting up to how it ends. Not in combat.",
			disabled = function() return InCombatLockdown() or (isDisabled and isDisabled()) end,
			func = OwningAuras(function() ns.GlobeAura.PreviewSkill(key) end),
		}
	end

	local hots = {}
	for _, effect in ipairs(DATA.EFFECTS) do
		if effect.hot then hots[#hots + 1] = effect end
	end
	-- The look they share, or "mixed" once they differ.
	local function HotLook()
		local looks = DB().globeAuras.looks
		local look = looks[hots[1].key] or "default"
		for _, effect in ipairs(hots) do
			if (looks[effect.key] or "default") ~= look then return "mixed" end
		end
		return look
	end
	local HOT_LOOKS, HOT_LOOK_SORTING = LookChoices(DATA.LOOK_ORDER, { { "default", "Each skill's default" }, { "mixed", "Set per skill" } })
	-- Red tints are left out: they'd vanish against the health globe.
	local HOT_TINTS = {
		default = "Each skill's own", nature = "Nature green", fel = "Fel green", innervate = "Teal", water = "Blue",
		frost = "Ice", holy = "Gold", arcaneViolet = "Violet", shadow = "Shadow", steel = "Silver",
	}
	local HOT_TINT_ORDER = { "default", "nature", "fel", "innervate", "water", "frost", "holy", "arcaneViolet", "shadow", "steel" }

	-- Tabs: the look, each skill by class (yours first), and a test page for any class's casts.
	local skills = Tab(2, "Skills", {
		note = Note(0.5, "Turn each skill on or off, pick its look, and press Preview to see it."),
	}, { childGroups = "select" })
	local args = {
		intro = Note(1, "Light on the globes while a buff is up. In combat this client hides your buffs from addons, so they are followed from your casts; one cancelled by hand can stay lit until its time would have run out. /sanctuary watch shows what is known."),
		enabled = Toggle(2, "Enabled", nil, "globeAuras", "enabled"),
		look = Tab(1, "Look", {
			light = Card(1, "Light", {
				intensity = Range(1, "Brightness", nil, "globeAuras", "intensity", 0.25, 1.5, 0.05, true),
				spacer = Note(1.5, ""),
				rays = Toggle(2, "Rays", "God rays turning slowly behind a radiating globe.", "globeAuras", "rays"),
				sparks = Toggle(3, "Sparks", "Motes of light rising off a radiating globe's rim.", "globeAuras", "sparks"),
				catch = Toggle(4, "Light on the glass", "Radiance wraps round onto the top of the globe's glass.", "globeAuras", "catch"),
				settleLong = Toggle(5, "Long buffs settle down", "Buffs kept up for minutes (Lightning Shield, Inner Fire) light up in full when cast, then calm to a quiet glow after a few seconds. They still flare when recast, discharge when their charges are spent and blink in their last seconds.", "globeAuras", "settleLong"),
			}),
			rendered = Card(2, "Rendered effects", {
				renderedStorm = Toggle(1, "Rendered lightning", "Lightning Shield's arcs branch and strike round the rim, crawl over the glass, and spending its charges flings bolts off the whole rim. Off, it uses the older static and bolts. Uses about 20 MB of video memory, only for characters who can have it.", "globeAuras", "renderedStorm"),
				renderedBreak = Toggle(2, "Rendered shield break", "The Shatter break cracks along its seams and flies apart with a 3D render, and blows run light along the Crystal shell. Off, they use the drawn shards and ripple. The art uses about 20 MB of video memory, only while this is on. The other shield looks and breaks are set per skill on the Skills tab.", "globeAuras", "renderedBreak"),
			}),
			healing = Card(3, "Healing over time", {
				note = Note(1, "Renew, Rejuvenation, Regrowth and Frenzied Regeneration on your health globe. The Skills tab sets the look one skill at a time."),
				look = Width({
					type = "select", order = 2, name = "Look",
					desc = "What healing over time shows on the health globe.",
					values = HOT_LOOKS,
					sorting = HOT_LOOK_SORTING,
					get = HotLook,
					set = function(_, value)
						if value == "mixed" then return end
						for _, effect in ipairs(hots) do
							DB().globeAuras.looks[effect.key] = value ~= "default" and value or nil
						end
						Changed()
						-- A preview running shows the new look from its start.
						local key = ns.GlobeAura.previewKey
						local effect = key and ns.Watch.Effect(key)
						if effect and effect.hot then ns.GlobeAura.PreviewSkill(key) end
					end,
				}, THIRD),
				tint = Select(3, "Colour", nil, "globeAuras", "hotTint", HOT_TINTS, HOT_TINT_ORDER),
				strength = Range(4, "Brightness", "On top of the overall brightness above.", "globeAuras", "hotStrength", 0.25, 2, 0.05, true),
				preview = (function()
					local key = myClass == "PRIEST" and "renew" or "rejuvenation"
					-- The button's own disabled replaces the card's, so it checks Enabled too.
					return PreviewButton(5, key, function() return off() or not DB().globeAuras.effects[key] end)
				end)(),
			}, { disabled = off }),
		}),
		skills = skills,
	}

	-- One page per class, with your class first.
	for i, class in ipairs(DATA.CLASSES) do
		local page = {
			type = "group",
			order = class == myClass and 20 or 21 + i,
			name = DATA.CLASS_NAMES[class] .. (class == myClass and " (you)" or ""),
			disabled = off,
			args = {},
		}
		local n = 0
		for _, effect in ipairs(DATA.EFFECTS) do
			if effect.class == class then
				n = n + 1
				local flareOnly = effect.look == "flare"
				page.args[effect.key] = {
					type = "toggle",
					order = n,
					name = effect.label,
					desc = effect.desc:sub(1, 1):upper() .. effect.desc:sub(2) .. ".",
					width = "relative", relWidth = 0.33,
					get = function() return DB().globeAuras.effects[effect.key] end,
					set = function(_, value)
						DB().globeAuras.effects[effect.key] = value
						Changed()
					end,
				}
				page.args[effect.key .. "Preview"] = PreviewButton(n + 0.7, effect.key, function()
					return not DB().globeAuras.enabled or not DB().globeAuras.effects[effect.key]
				end)
				local native = flareOnly and (effect.heal or "burst") or effect.look == "surge" and (effect.surge or "swirl")
					or effect.look == "shell" and (effect.shell or "shell") or effect.look == "radiate" and effect.tally and "tally" or effect.look
				local lookValues, lookSorting = LookChoices(flareOnly and DATA.FLARE_ORDER or DATA.LOOK_ORDER,
					{ { "default", "Default (" .. LOOK_NAMES[native] .. ")" } })
				page.args[effect.key .. "Look"] = {
					type = "select",
					order = n + 0.5,
					name = "",
					desc = "What this skill shows on the globe. Default is " .. LOOK_NAMES[native] .. "." ..
						(flareOnly and " A part going out of a globe (Life Tap's cost) stays a burst." or ""),
					width = "relative", relWidth = 0.25,
					values = lookValues,
					sorting = lookSorting,
					disabled = function() return not DB().globeAuras.effects[effect.key] end,
					get = function() return DB().globeAuras.looks[effect.key] or "default" end,
					set = function(_, value)
						DB().globeAuras.looks[effect.key] = value ~= "default" and value or nil
						Changed()
						-- A preview of this skill running shows the new look from its start.
						if ns.GlobeAura.previewKey == effect.key then ns.GlobeAura.PreviewSkill(effect.key) end
					end,
				}
				-- Only damage shields break (Watch.lua IconLost), so only they choose how.
				if effect.absorb or effect.kind == "absorb" then
					local BREAK_NAMES = DATA.BREAK_NAMES
					local nativeBreak = effect.shellBreak or "shatter"
					local breakValues, breakSorting = { default = "Break: Default (" .. BREAK_NAMES[nativeBreak] .. ")" }, { "default" }
					for _, key in ipairs(DATA.BREAK_ORDER) do
						breakValues[key] = "Break: " .. BREAK_NAMES[key]
						breakSorting[#breakSorting + 1] = key
					end
					page.args[effect.key .. "Break"] = {
						type = "select",
						order = n + 0.6,
						name = "",
						desc = "How this shield goes when it breaks. Default is " .. BREAK_NAMES[nativeBreak] .. ".",
						width = "relative", relWidth = 0.25,
						values = breakValues,
						sorting = breakSorting,
						disabled = function() return not DB().globeAuras.effects[effect.key] end,
						-- Shown as anything but a shell it just fades when it breaks.
						hidden = function() return ns.GlobeAura.LookOf(effect) ~= "shell" end,
						get = function() return DB().globeAuras.breaks[effect.key] or "default" end,
						set = function(_, value)
							DB().globeAuras.breaks[effect.key] = value ~= "default" and value or nil
							Changed()
							if ns.GlobeAura.previewKey == effect.key then ns.GlobeAura.PreviewSkill(effect.key) end
						end,
					}
				end
			end
		end
		skills.args["class" .. class] = page
	end

	-- Test: any class's casts, played through the same path as real ones.
	local testArgs = {
		note = Note(1, "Play casts yourself, on any class: your real buffs and casts are ignored while testing, nothing is learned or saved, and mana effects show on whatever your resource globe holds. From chat or a macro: /sanctuary aura <name> (\"shield wall\", \"lightning\"), or break, spend, judge, fade, clear, die, off."),
		mode = {
			type = "toggle", order = 2, name = "Test mode", width = "full",
			get = function() return ns.Watch.Testing() end,
			set = OwningAuras(function(_, value) ns.Watch.SetTest(value) end),
		},
		length = Range(3, "Test buffs last (seconds)", "Real buffs keep their own lengths; shorter shows the whole life of an effect sooner.", "globeAuras", "testLength", 5, 60, 1),
		class = {
			type = "select", order = 4, name = "Class",
			values = function()
				local values = {}
				for _, class in ipairs(DATA.CLASSES) do values[class] = DATA.CLASS_NAMES[class] end
				return values
			end,
			sorting = DATA.CLASSES,
			get = function() return testClass end,
			set = function(_, value) testClass = value end,
		},
		casts = Header(10, "Cast"),
		moments = Header(60, "Moments"),
		preview = {
			type = "toggle", order = 80, name = "Showcase loop", width = "full",
			desc = "Loops a run of effects through test mode: Lightning Shield, Innervate, a Power Word: Shield that takes a hit and shatters, Life Tap, Arcane Power, Divine Shield, then everything running out.",
			get = function() return ns.GlobeAura.preview end,
			set = OwningAuras(function(_, value) ns.GlobeAura.SetPreview(value) end),
		},
	}
	for i, effect in ipairs(DATA.EFFECTS) do
		testArgs["cast" .. effect.key] = {
			type = "execute", order = 10 + i / 100, name = effect.label,
			desc = effect.look == "flare" and "Plays it once." or "Casts it on you. Cast it again while it is up to recast it.",
			hidden = function() return effect.class ~= testClass end,
			func = OwningAuras(function()
				ns.Watch.Test(effect.key)
				Refresh()
			end),
		}
	end
	local moments = {
		{ "judge", "Judgement", "Test a Judgement with a seal active. The seal should stay lit and keep its timer.", function() return testClass ~= "PALADIN" end },
		{ "break", "Break shield", "The shield breaks and shatters." },
		{ "spend", "Spend charges", "A charge buff (Lightning Shield, Inner Fire) runs out of charges." },
		{ "hit", "Shield takes a hit", "The shell's facets flash, as when an absorb soaks a blow." },
		{ "fade", "Last seconds", "Jumps everything lit to 6.5 seconds left, to watch it gutter and run out." },
		{ "clear", "Clear", "Everything goes out quietly, as when a buff is cancelled." },
		{ "die", "Die", "Everything goes out, as on death." },
	}
	for i, m in ipairs(moments) do
		testArgs["m" .. m[1]] = {
			type = "execute", order = 60 + i, name = m[2], desc = m[3], hidden = m[4],
			func = OwningAuras(function()
				if m[1] == "hit" then
					if not ns.GlobeAura.Hit() then ns.Print("test: no shield up to take the hit") end
				else
					ns.Watch.Test(m[1])
				end
				Refresh()
			end),
		}
	end
	args.test = Tab(3, "Test", testArgs)
	return args
end

-- CVar toggles (Blizzard settings that also drive the action buttons).
local function CVarToggle(order, name, desc, cvar)
	local GetCVar = C_CVar and C_CVar.GetCVar or GetCVar
	return {
		type = "toggle",
		order = order,
		name = name,
		desc = desc,
		width = "relative",
		relWidth = HALF,
		get = function() return GetCVar(cvar) == "1" end,
		set = function(_, value)
			ns.AskCVarReload(cvar, value and "1" or "0", ("Turn Blizzard's %s %s?"):format(name, value and "on" or "off"))
		end,
	}
end

---------------------------------------------------------------------------
-- Keybinding widgets

local function SaveBindings_()
	local set = GetCurrentBindingSet and GetCurrentBindingSet() or 1
	if SaveBindings then
		SaveBindings(set)
	elseif AttemptToSaveBindings then
		AttemptToSaveBindings(set)
	end
end

-- A keybinding field for a Blizzard binding name, or a CLICK binding on a button.
local function KeyField(order, name, binding, buttonName)
	local target = binding or ("CLICK " .. buttonName .. ":Keybind")
	return {
		type = "keybinding",
		order = order,
		name = name,
		get = function() return GetBindingKey(target) end,
		set = function(_, key)
			if InCombatLockdown() then
				ns.Print("cannot change keybinds in combat")
				return
			end
			while GetBindingKey(target) do
				SetBinding(GetBindingKey(target), nil)
			end
			if key and key ~= "" then
				if binding then
					SetBinding(key, binding)
				else
					SetBindingClick(key, buttonName, "Keybind")
				end
			end
			SaveBindings_()
			ns.ActionBar.ReassignBindings()
			ns.Menu.ReassignBindings()
		end,
	}
end

local function KeybindArgs()
	local args = {
		intro = Note(1, "Hover-binding works like Bartender4: turn it on, hover a button, press a key. Escape clears the button's binding. Or set keys directly below."),
		mode = {
			type = "execute",
			order = 2,
			name = "Hover-bind mode",
			desc = "Toggle LibKeyBound's hover-binding mode.",
			func = function()
				local KeyBound = LibStub("LibKeyBound-1.0", true)
				if KeyBound and not InCombatLockdown() then
					KeyBound:Toggle()
				end
			end,
		},
		hearth = KeyField(3, "Hearthstone", "SANCTUARYUIHEARTH"),
		main = Card(10, "Main bar", {}),
	}
	for i = 1, 9 do
		args.main.args["b" .. i] = KeyField(i, "Socket " .. i, "ACTIONBUTTON" .. i)
	end
	if ns.Totem and ns.Totem.HasTotems() then
		local group = Card(9, "Totem bar", {})
		for i, element in ipairs(ns.Totem.ELEMENTS) do
			group.args["t" .. i] = KeyField(i, element.label .. " totem", "SANCTUARYUITOTEM" .. i)
		end
		args.totems = group
	end
	if DB().trinkets.enabled then
		args.trinkets = Card(9.5, "Trinkets", {
			t1 = KeyField(1, "Use trinket 1", "SANCTUARYUITRINKET1"),
			t2 = KeyField(2, "Use trinket 2", "SANCTUARYUITRINKET2"),
		})
	end
	for idx, n in ipairs(ns.ActionBar.ROW_IDS) do
		local opt = DB().rows[n]
		if opt.enabled then
			local spec = ns.ActionBar.RowSpec(n)
			local group = Card(10 + idx, "Bar " .. n, {})
			for i = 1, spec.count do
				local binding = spec.binding and spec.binding:format(spec.bindingOffset + i)
				group.args["b" .. i] = KeyField(i, "Button " .. i, binding, ("SanctuaryUIRow%dButton%d"):format(n, i))
			end
			args["row" .. n] = group
		end
	end
	return args
end

---------------------------------------------------------------------------
-- Pie menus (PieMenu.lua)

local function PieRingCard(n)
	local function ring() return ns.Pie.Ring(n) end
	local key = KeyField(2, "Hotkey", nil, ns.Pie.ButtonName(n))
	key.desc = "Hold this key to open the ring at the mouse; release it over a skill to use that skill."
	return Card(10 + n, "Ring " .. n, {
		name = Third({
			type = "input", order = 1, name = "Name",
			desc = "Shown in the middle of the ring while nothing is selected.",
			get = function() return ring().name or "" end,
			set = function(_, value)
				ring().name = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
				Changed()
			end,
		}),
		key = Third(key),
		edit = Third({
			type = "execute", order = 3, name = "Edit skills",
			desc = "Closes this window and shows the ring, so you can drag spells, items and macros onto it.",
			func = function()
				LibStub("AceConfigDialog-3.0"):Close(APP)
				ns.Pie.Edit(n)
			end,
		}),
		skills = Note(4, function() return ns.Pie.Describe(n) end),
	})
end

local function PieArgs()
	local args = {
		latched = Note(1.5, function() return ns.Pie.LatchedNote() or "" end),
		intro = Note(1, "A pie menu is a ring of up to 8 skills. Hold its hotkey and it opens at the mouse; move toward a skill and release the key to use it. Release in the middle, or just tap the key, and nothing happens. Give a ring a hotkey, then press Edit skills and drag spells, items or macros onto it."),
		look = Card(2, "Look", {
			scale = Range(1, "Ring size", "How big the rings are drawn.", "pie", "scale", 0.6, 1.6, 0.01, true),
		}),
	}
	args.latched.hidden = function() return ns.Pie.LatchedNote() == nil end
	for n = 1, ns.Pie.MAX_RINGS do
		args["ring" .. n] = PieRingCard(n)
	end
	return args
end

---------------------------------------------------------------------------
-- Trinkets (Trinket.lua) and the swing timer (SwingTimer.lua)

local MAX_LISTED = 12

local function Notify()
	local registry = LibStub("AceConfigRegistry-3.0", true)
	if registry then registry:NotifyChange(APP) end
end

-- One trinket socket's auto-swap list: on/off, then a row per trinket with up, down, remove.
local function AutoSwapCard(order, i)
	local function char() return ns.db.char.trinkets[i] end
	local function count() return #char().list end
	local args = {
		auto = Width({
			type = "toggle", order = 1, name = "Auto-swap",
			desc = "Out of combat, once this trinket is on a cooldown longer than the 30 seconds an equip costs, the first trinket on the list that's ready goes on. A ready trinket higher on the list replaces a lower one. A trinket you pick from the menu stays until you've used it, and one whose effect is on you stays until it fades.",
			get = function() return char().auto end,
			set = function(_, value) char().auto = value ns.Trinket.Update() end,
		}, HALF),
		empty = Note(2, ("Alt + %s-click a trinket in the menu to add it here. Its place on the list shows in the menu's %s corner."):format(i == 1 and "left" or "right", i == 1 and "top left" or "top right")),
	}
	args.empty.hidden = function() return count() > 0 end
	for n = 1, MAX_LISTED do
		local function hidden() return n > count() end
		local function entry() return ns.Trinket.List(i)[n] end
		args["name" .. n] = Width({
			type = "description", order = 10 + n * 4, fontSize = "medium", hidden = hidden,
			name = function()
				local e = entry()
				if not e then return "" end
				return ("%d.  |T%s:16:16:0:0:64:64:5:59:5:59|t  %s"):format(n, tostring(e.icon or 134400), e.name)
			end,
		}, 0.55)
		args["up" .. n] = Width({
			type = "execute", order = 11 + n * 4, name = "Up", hidden = hidden,
			disabled = function() return n == 1 end,
			func = function() ns.Trinket.MoveListed(i, n, -1) Notify() end,
		}, 0.15)
		args["down" .. n] = Width({
			type = "execute", order = 12 + n * 4, name = "Down", hidden = hidden,
			disabled = function() return n == count() end,
			func = function() ns.Trinket.MoveListed(i, n, 1) Notify() end,
		}, 0.15)
		args["remove" .. n] = Width({
			type = "execute", order = 13 + n * 4, name = "Remove", hidden = hidden,
			func = function() ns.Trinket.RemoveListed(i, n) Notify() end,
		}, 0.15)
	end
	return Card(order, "Auto-swap: trinket " .. i, args)
end

local function TrinketArgs()
	return {
		intro = Note(1, "Your two trinkets in sockets: click one, or press its keybind, to use it. Hover a socket for the trinkets in your bags: left-click one to equip it as trinket 1, right-click for trinket 2. In combat the game won't change trinkets, so your pick waits in the socket's corner and goes on when combat ends. Keybinds are under Keybinds, Key Bindings > AddOns > SanctuaryUI, or hover-binding."),
		enabled = Toggle(2, "Enabled", nil, "trinkets", "enabled"),
		menu = Card(3, "Menu", {
			menu = Select(1, "Opens", "What opens the menu of bag trinkets over a socket.", "trinkets", "menu", { hover = "On mouseover", shift = "Shift + mouseover", off = "Never" }, { "hover", "shift", "off" }),
			menuDir = Select(2, "Direction", nil, "trinkets", "menuDir", { up = "Up", down = "Down", left = "Left", right = "Right" }, { "up", "down", "left", "right" }),
			menuPerLine = Range(3, "Trinkets per line", nil, "trinkets", "menuPerLine", 1, 10, 1),
			menuScale = Range(4, "Menu socket size", "Of a trinket socket.", "trinkets", "menuScale", 0.5, 1.2, 0.05, true),
		}),
		size = Card(4, "Size and spacing", {
			scale = Range(1, "Button size", "Relative to a main-bar socket.", "trinkets", "scale", 0.4, 1.2, 0.01, true),
			spacing = Range(2, "Spacing", nil, "trinkets", "spacing", 0, 20, 1),
			vertical = Third(Toggle(3, "Vertical", "Stack the two sockets instead of a row.", "trinkets", "vertical")),
		}),
		ready = Card(5, "When a trinket is ready", {
			notify = Toggle(1, "Flash its socket", "When a trinket's cooldown ends, its socket flashes.", "trinkets", "notify"),
			notifyChat = Toggle(2, "Say so in chat", nil, "trinkets", "notifyChat"),
		}),
		show = Card(6, "Visibility", {
			alpha = Range(1, "Opacity", nil, "trinkets", "alpha", 0, 1, 0.05, true),
			mouseover = Toggle(2, "Show on mouseover only", nil, "trinkets", "mouseover"),
		}),
		auto1 = AutoSwapCard(7, 1),
		auto2 = AutoSwapCard(8, 2),
		place = PositionCard(9, "Right of the console by default. " .. UNLOCK, function() ns.Trinket.ResetPosition() end, function() return not DB().trinkets.moved end, "trinket"),
	}
end

-- Options > Professions > Fishing tools (Fishing.lua).
-- A key field for a fishing binding. A bare left or right click can't be caught here (the field
-- uses those to start and stop listening), and a mouse button taken off the binding goes back
-- to moving and turning the camera rather than to nothing.
local function FishKeyField(order, name, binding, desc)
	local field = KeyField(order, name, binding)
	local set = field.set
	field.desc = desc
	field.set = function(info, key)
		local before = { GetBindingKey(binding) }
		set(info, key)
		if InCombatLockdown() then return end
		local fixed = false
		for _, old in ipairs(before) do
			local action = ns.Fishing.MOUSE_ACTIONS[old]
			if action and (GetBindingAction(old) or "") == "" then
				SetBinding(old, action)
				fixed = true
			end
		end
		if fixed then SaveBindings_() end
	end
	return field
end

local function FishingToolsArgs()
	local function F() return ns.Fishing end
	return {
		intro = Note(1, "Quality of life for fishing. With a fishing pole on: double right-click the water to cast, and the first double-click with no lure on your pole puts on the best lure you carry. Or fish with one key: it puts your fishing outfit on, then a lure, casts, and hooks the bobber. Catches are looted for you, a panel keeps the session's tally, and the console can fade back while you fish."),
		casting = Tab(2, "Casting", {
			doubleClick = Toggle(1, "Double right-click to cast", "With a fishing pole on, out of combat, and not mounted, swimming or flying. A right-click on your bobber still reels it in.", "fishing", "doubleClick"),
			autoLure = Toggle(2, "Lure on the same click", "With no lure on the pole, the double-click puts the best lure in your bags on first; the next one casts.", "fishing", "autoLure"),
			autoLoot = Toggle(3, "Loot catches", "Take everything from the bobber at once. Off, or with the game's own auto loot on, nothing changes.", "fishing", "autoLoot"),
			lureWarn = Toggle(4, "Lure warning", "A message and a chime a minute before your lure runs out, while you fish.", "fishing", "lureWarn"),
			key = Note(5, "One key does it all. Each press does the next thing: your fishing outfit on, a lure on, a cast, and while the line is out, a hook. To change the key, click the box and press a new one; Escape clears it. It's also in Key Bindings > AddOns. If double-clicking doesn't cast, /sanctuary fish clicks shows what the addon saw."),
			fishKey = Width(FishKeyField(5.1, "Fishing key", "CLICK SanctuaryUIFishingCast:LeftButton", "Fish (outfit, lure, cast, hook). Click, then press a key, a modified click or a side mouse button. Escape clears it."), HALF),
			outfitKey = Width(FishKeyField(5.2, "Outfit on / off key", "SANCTUARYUIFISHOUTFIT", "Puts your fishing outfit on, or takes it off. Click, then press a key. Escape clears it."), HALF),
			oneKey = Toggle(6, "The key hooks the bobber too", "While your line is out, the Fishing key works as the game's Interact with Target, which picks the bobber when it's the nearest thing you can interact with. Needs the interact set-up below.", "fishing", "oneKey"),
			interact = Width({
				type = "execute", order = 7,
				name = "Set up the interact key",
				desc = "Turns on the game's soft targeting for its Interact key and lets it reach 30 yards, so it finds your bobber. It changes Blizzard settings, so it asks first and reloads.",
				hidden = function() return F().InteractReady() end,
				func = function() F().SetUpInteract() end,
			}, HALF),
			interactDone = (function()
				local note = Note(7.1, "The interact set-up is done: the Fishing key can hook your bobber.")
				note.hidden = function() return not F().InteractReady() end
				return note
			end)(),
		}),
		outfit = Tab(2.5, "Outfit", {
			about = Note(1, function() return F().OutfitText() end),
			how = Note(2, "Put your pole and fishing gear on, then press Remember: the pole and everything with Fishing on it is your outfit. The Fishing key puts it on when you have no pole in hand; \"Fishing outfit on or off\" (Key Bindings > AddOns, or /sanctuary fish outfit) swaps either way. Taking it off puts back what you wore before."),
			remember = Width({
				type = "execute", order = 3, name = "Remember this outfit",
				desc = "Remembers the pole and every piece you're wearing with Fishing on it.",
				func = function() F().RememberOutfit() end,
			}, HALF),
			toggle = Width({
				type = "execute", order = 4, name = "Outfit on / off",
				disabled = function() return not F().HasOutfit() end,
				func = function() F().ToggleOutfit() end,
			}, HALF),
			combatWeapons = Toggle(5, "Weapons back when attacked", "Something attacks you with the pole in your hands: your weapons go back on at once (the game allows weapon swaps in combat; your hat and boots wait).", "fishing", "combatWeapons"),
		}),
		panel = Tab(3, "Session panel", {
			panel = Toggle(1, "Show while fishing", "Your skill, the lure's time, this session's catches, fish an hour, got-aways, skill-ups and the catches to your next point. It stays three minutes after your last cast.", "fishing", "panel"),
			extravaganza = Toggle(2, "Extravaganza tracker", "On Sunday afternoons in Stranglethorn: your Tastyfish against 40, the race's time left, and when your oldest catch rots.", "fishing", "extravaganza"),
			panelScale = Range(3, "Scale", nil, "fishing", "panelScale", 0.5, 2, 0.05, true),
			preview = Width({
				type = "toggle", order = 4, name = "Preview",
				desc = "Show the panel with sample numbers, to place and size it. Turns off when this window closes.",
				get = function() return F().preview end,
				set = OwningFlag("fishingPanel", ns.Fishing, function(_, value) F().SetPreview(value) end),
			}, THIRD),
		}),
		fade = Tab(4, "Fishing mode", {
			fade = Toggle(1, "Fade the console while fishing", "The console and globes fade back while you fish, and come back at once in combat or under the mouse.", "fishing", "fade"),
			fadeAlpha = Range(2, "Faded to", nil, "fishing", "fadeAlpha", 0, 0.9, 0.05, true),
			splash = Toggle(3, "Louder splash", "While you fish: sound effects at full, music and ambience at a quarter, so you hear the bobber. Put back after. This changes Blizzard's sound settings while you play, which can upset Blizzard's own frames: if you see errors from Blizzard's UI after fishing, turn it off and /reload.", "fishing", "splash"),
		}),
		place = Tab(5, "Position", { place = PositionCard(1, "The panel sits left of the console by default. " .. UNLOCK, function() F().ResetPosition() end, function() return not DB().fishing.panelPos.moved end, "fishing") }),
	}
end

-- Options > Professions > Fishing journal (FishingJournal.lua).
local function JournalArgs()
	local function J() return ns.Journal end
	return {
		intro = Note(1, "A fishing guide for WoW Forever in a D3 journal: where to fish for your skill, what bites where, lures, poles, camps, the Sunday Extravaganza. It reads your fishing skill, zone and lure as you go, and keeps a diary of this character's catches. Open it with /sanctuary fish, its key (Key Bindings > AddOns) or the fish in the console menu's flyout."),
		open = {
			type = "execute", order = 2, name = "Open the journal",
			func = function()
				LibStub("AceConfigDialog-3.0"):Close(APP)
				J().Open("now")
			end,
		},
		diary = Tab(3, "Diary", {
			diary = Toggle(1, "Write diary entries", "Firsts, new kinds of fish, milestones, treasure, the odd boot: a line in the diary each time.", "journal", "diary"),
			chat = Toggle(2, "Print them in chat", "Each new diary line also shows in your chat window.", "journal", "chat"),
			log = {
				type = "execute", order = 2.5, width = "relative", relWidth = HALF,
				name = "What the game said",
				desc = "Prints the last messages the game gave while you fished, and the escapes counted. If got-aways aren't counted, this shows the line to match.",
				func = function() J().PrintHeard() end,
			},
			clear = {
				type = "execute", order = 3, width = "relative", relWidth = HALF,
				name = "Clear this character's diary",
				desc = "Forgets this character's catches, tally and entries. The guide stays.",
				confirm = true,
				confirmText = "Throw this character's angling diary in the lake?",
				func = function()
					local log = J().Log()
					if not log then return end
					wipe(log.catches) wipe(log.names) wipe(log.zones) wipe(log.entries) wipe(log.days) wipe(log.junkDays)
					wipe(log.trophies) wipe(log.rareDays) wipe(log.quality)
					wipe(log.field.zones) wipe(log.field.unknown)
					log.total, log.dayCount, log.escapes, log.missed, log.treasure, log.junk, log.rare = 0, 0, 0, 0, 0, 0, 0
					log.started, log.skillSeen, log.rankSeen, log.sunday = nil, nil, nil, nil
					J().Refresh()
				end,
			},
		}),
		popup = Tab(3.5, "Pop-up", {
			note = Note(0, "Each new diary line slides in on D3's \"new lore\" notice, glowing as it arrives. Hover to hold it, click to open the diary, right-click to dismiss. Unlock frames to move it. The Cookbook's diary uses the same pop-up, with these settings."),
			toast = Toggle(1, "Show the pop-up", nil, "journal", "toast"),
			toastSound = Toggle(2, "Page-turn sound", nil, "journal", "toastSound"),
			toastScale = Range(3, "Scale", nil, "journal", "toastScale", 0.5, 2, 0.05, true),
			toastTime = Range(4, "Seconds shown", "How long it rests before fading. Long lines stay a little longer.", "journal", "toastTime", 3, 20, 1),
			preview = {
				type = "execute", order = 5, width = "relative", relWidth = THIRD,
				name = "Show a sample",
				func = function() J().PreviewToast() end,
			},
			reset = {
				type = "execute", order = 6, width = "relative", relWidth = HALF,
				name = "Reset its position",
				disabled = function() return not DB().journal.toastPos.moved end,
				func = function() J().ResetToastPosition() end,
			},
		}),
		look = Tab(4, "Look", {
			scale = Range(1, "Scale", nil, "journal", "scale", 0.5, 1.6, 0.01, true),
			textScale = Range(2, "Text size", "The page's text, on top of the window's scale. The Cookbook follows it, and the two fonts below.", "journal", "textScale", 0.8, 1.4, 0.05, true),
			diaryFont = Select(3, "Diary hand", "The diary's lines and chapter openers. Diablo Script by default.", "journal", "diaryFont", TEXT_FONTS, TEXT_FONT_ORDER),
			pageFont = Select(4, "Page font", "The guide's text and tables. Diablo Serif by default.", "journal", "pageFont", TEXT_FONTS, TEXT_FONT_ORDER),
			flyout = Width(Toggle(5, "Fish in the console menu's flyout", "A fish plate among the Spellbook & Panels flyout's buttons. Takes effect after a /reload.", "journal", "flyout"), 0.666),
		}),
		dock = Tab(4.5, "Fishing window", {
			dock = Toggle(1, "Open beside the Fishing window", "When the game's Fishing window opens, the journal opens on Camp, docked to its right edge and sized to match. It closes with the window, and can't be dragged away while docked.", "journal", "dock"),
			skin = Toggle(2, "Dress it in D3 stone", "While Fishing is open, the window wears the book's stone, with a bobber in its medallion, so the two read as one spread. Its buttons, lists and crafting are the game's own; any other profession looks as Blizzard made it.", "journal", "skin"),
		}),
		place = Tab(5, "Position", { place = PositionCard(1, "Left of centre by default. Drag the window by its stone or header to move it.", function() J().ResetPosition() end, function() return not DB().journal.moved end) }),
	}
end

-- Options > Professions > Cookbook (Cookbook.lua).
local function CookbookArgs()
	local function C() return ns.Cookbook end
	return {
		intro = Note(1, "A cooking guide for WoW Forever, the Angler's journal's sister: what your bags can become right now, every recipe with what goes in and where it's learned, what each fish is for, what to eat, where the meat lives, the camp and the Iron Oven. It reads your Cooking skill, your bags and the recipes you know, and keeps a kitchen diary. Open it with /sanctuary cook, its key (Key Bindings > AddOns) or the cauldron in the console menu's flyout."),
		open = {
			type = "execute", order = 2, name = "Open the Cookbook",
			func = function()
				if not C() then return end -- a new file: not loaded until the game restarts
				LibStub("AceConfigDialog-3.0"):Close(APP)
				C().Open("larder")
			end,
		},
		diary = Tab(3, "Diary", {
			diary = Toggle(1, "Write diary entries", "The first time you cook a dish, new recipes, milestones: a line in the diary each time.", "cookbook", "diary"),
			chat = Toggle(2, "Print them in chat", "Each new diary line also shows in your chat window.", "cookbook", "chat"),
			toast = Toggle(3, "Show the pop-up", "Each new line slides in on the diary pop-up, the same one the Angler's journal uses.", "cookbook", "toast"),
			preview = {
				type = "execute", order = 4, width = "relative", relWidth = HALF,
				name = "Show a sample",
				func = function() if C() then C().PreviewToast() end end,
			},
			clear = {
				type = "execute", order = 5, width = "relative", relWidth = HALF,
				name = "Clear this character's diary",
				desc = "Forgets this character's dishes, tally and entries. The guide stays.",
				confirm = true,
				confirmText = "Feed this character's kitchen diary to the fire?",
				func = function() if C() then C().Clear() end end,
			},
		}),
		look = Tab(4, "Look", {
			scale = Range(1, "Scale", nil, "cookbook", "scale", 0.5, 1.6, 0.01, true),
			flyout = Width(Toggle(2, "Cauldron in the console menu's flyout", "A cauldron plate among the Spellbook & Panels flyout's buttons. Takes effect after a /reload.", "cookbook", "flyout"), 0.666),
			shared = Note(3, "The two books share their page: text size, the diary hand, the page font, and the pop-up's size, sound, time and place are set once, under Fishing journal."),
		}),
		dock = Tab(4.5, "Cooking window", {
			dock = Toggle(1, "Open beside the Cooking window", "When the game's Cooking window opens, the Cookbook opens on The Larder, docked to its right edge and sized to match. It closes with the window, and can't be dragged away while docked.", "cookbook", "dock"),
			skin = Toggle(2, "Dress it in D3 stone", "While Cooking is open, the window wears the book's stone, with an egg in a pan in its medallion, so the two read as one spread. Its buttons, lists and crafting are the game's own; any other profession looks as Blizzard made it.", "cookbook", "skin"),
		}),
		place = Tab(5, "Position", { place = PositionCard(1, "Right of centre by default, so both books can lie open. Drag the window by its stone or header to move it.", function() if C() then C().ResetPosition() end end, function() return not DB().cookbook.moved end) }),
	}
end

-- Options > Professions > Rock Bottom (Mining.lua).
local finds = {} -- the sharing card's export and import boxes

-- Vein pins > Vein kinds to show: a tick per vein, in skill order; unticked kinds stay off the
-- maps (MiningMap.lua). Ghost veins never have pins, so they aren't offered.
-- Two columns, filled top to bottom: the longest label ("Lesser Bloodstone Deposit  75", about
-- 170 px in the 12 pt game font) doesn't reliably fit a third of the card (about 175 px of text
-- in the 900 px window, less once resized or inside Blizzard's panel), and AceGUI would cut it.
local KIND_COLS = 2
local function VeinKindsCard(order)
	local function hide() return DB().mining.pins.hide end
	local d = ns.MiningData
	local list = {}
	for _, v in ipairs(d and d.VEINS or {}) do
		if not (d.GHOST and d.GHOST[v.key]) then list[#list + 1] = v end
	end
	table.sort(list, function(a, b)
		if a.skill ~= b.skill then return a.skill < b.skill end
		return a.name < b.name
	end)
	-- How many of the offered kinds are unticked (a stale key from an older version isn't counted).
	local function Hidden()
		local n, off = 0, hide()
		for _, v in ipairs(list) do
			if off[v.key] then n = n + 1 end
		end
		return n
	end
	local args = {
		intro = Note(0, "Untick a kind to hide its pins on the world map and minimap, even if it still gives skill-ups. This hides your own finds and other miners' too. The book's Show on the world map button still works for any vein."),
	}
	-- The flow lays options out a row at a time, so give each its place in that order: the first
	-- half of the list down the left column, the rest down the right.
	local rows = math.ceil(#list / KIND_COLS)
	for i, v in ipairs(list) do
		local col, row = math.floor((i - 1) / rows), (i - 1) % rows
		args[v.key] = Width({
			type = "toggle", order = row * KIND_COLS + col + 1,
			name = ("|cffe8dcc0%s|r  %s"):format(v.name, Muted(tostring(v.skill))),
			desc = ("Needs Mining %d. Untick to hide %s pins on the world map and minimap."):format(v.skill, v.name),
			get = function() return not hide()[v.key] end,
			set = function(_, value)
				hide()[v.key] = (not value) or nil
				Changed() -- ns.Refresh > MiningMap.ApplySettings: world map, continent counts and minimap redraw
			end,
		}, 1 / KIND_COLS)
	end
	-- Its own row, below both columns.
	args.gap = { type = "description", order = rows * KIND_COLS + 1, name = " ", width = "full" }
	args.all = Width({
		type = "execute", order = rows * KIND_COLS + 2, name = "Show every kind",
		desc = "Ticks every kind again.",
		disabled = function() return next(hide()) == nil end,
		func = function()
			wipe(hide())
			Changed()
		end,
	}, HALF)
	local card = Card(order, "Vein kinds to show", args)
	card.name = function()
		local n = Hidden()
		return Gold(n > 0 and ("Vein kinds to show (%d hidden)"):format(n) or "Vein kinds to show")
	end
	return card
end
local function MiningArgs()
	local function M() return ns.Mining end
	local function S() return ns.MiningShare end
	return {
		intro = Note(1, "Rock Bottom: A Miner's Memoir, a mining guide for WoW Forever and the third of the books: where to mine for your skill, every vein with where it grows and what it gives, the smelts and where they're learned, gems and stone, the kit, and the people. It reads your Mining skill and bags, and keeps a memoir that writes itself as you mine. Open it with /sanctuary mine, its key (Key Bindings > AddOns) or the pick in the console menu's flyout."),
		open = {
			type = "execute", order = 2, name = "Open Rock Bottom",
			func = function()
				if not M() then return end -- a new file: not loaded until the game restarts
				LibStub("AceConfigDialog-3.0"):Close(APP)
				M().Open("seam")
			end,
		},
		diary = Tab(3, "Memoir", {
			diary = Toggle(1, "Write memoir entries", "Your first vein, new kinds, gems, veins the maps don't know, smelting, milestones: a line in the memoir each time.", "mining", "diary"),
			chat = Toggle(2, "Print them in chat", "Each new memoir line also shows in your chat window.", "mining", "chat"),
			toast = Toggle(3, "Show the pop-up", "Each new line slides in on the diary pop-up the other books use.", "mining", "toast"),
			preview = {
				type = "execute", order = 4, width = "relative", relWidth = HALF,
				name = "Show a sample",
				func = function() if M() then M().PreviewToast() end end,
			},
			clear = {
				type = "execute", order = 5, width = "relative", relWidth = HALF,
				name = "Clear this character's memoir",
				desc = "Forgets this character's veins, finds, tally and entries. The guide stays.",
				confirm = true,
				confirmText = "Bury this character's memoir under a rockfall?",
				func = function() if M() then M().Clear() end end,
			},
		}),
		look = Tab(4, "Look", {
			scale = Range(1, "Scale", nil, "mining", "scale", 0.5, 1.6, 0.01, true),
			flyout = Width(Toggle(2, "Pick in the console menu's flyout", "A pick plate among the Spellbook & Panels flyout's buttons. Takes effect after a /reload.", "mining", "flyout"), 0.666),
			shared = Note(3, "The books share their page: text size, the diary hand, the page font, and the pop-up's size, sound, time and place are set once, under Fishing journal."),
		}),
		dock = Tab(4.5, "Mining window", {
			dock = Toggle(1, "Open beside the Mining window", "When the game's Mining window shows its smelting, Rock Bottom opens on The Smelter, docked to its right edge and sized to match. It closes with the window, and can't be dragged away while docked.", "mining", "dock"),
			skin = Toggle(2, "Dress it in D3 stone", "While Mining is open, the window wears the book's stone, with ingots over a forge in its medallion, so the two read as one spread. Its buttons, lists and smelting are the game's own; any other profession looks as Blizzard made it.", "mining", "skin"),
		}),
		pins = Tab(5, "Vein pins", {
			world = Toggle(1, "On the world map", "A pin on every known spot of the veins you want on a zone's map; on a continent, one pin per zone with the count.", "mining.pins", "world"),
			minimap = Toggle(2, "On the minimap", "The same veins within the minimap's reach. They turn with \"rotate minimap\".", "mining.pins", "minimap"),
			show = Select(3, "Which veins", "Every vein you can mine (the ones you've outgrown drawn dim), only those that still teach you skill, or every vein. The book's \"Show on the world map\" links always show the vein they name.", "mining.pins", "show",
				{ mine = "You can mine", teach = "Still teach you", all = "Every vein" }, { "mine", "teach", "all" }),
			near = Select(4, "Close to you", "The game's Find Minerals shows a live vein as a yellow dot. Pins this close fade so that dot shows through; a faded pin with no dot is a vein somebody got to first.", "mining.pins", "near",
				{ fade = "Fade", hide = "Hide", full = "Leave as they are" }, { "fade", "hide", "full" }),
			nearYards = Range(5, "Close means (yards)", nil, "mining.pins", "nearYards", 20, 200, 5),
			finds = Toggle(6, "Your own finds", "Veins you mined where the maps had no spot, ringed in gold.", "mining.pins", "finds"),
			worldSize = Range(7, "World map pin size", nil, "mining.pins", "worldSize", 8, 28, 1),
			miniSize = Range(8, "Minimap pin size", nil, "mining.pins", "miniSize", 6, 22, 1),
			kinds = VeinKindsCard(8.5),
			note = Note(9, "Spots are where veins grow, from GatherLite's Forever database (Wowhead's coordinates), not live nodes. Ghost veins (Season of Discovery's) stay off the maps."),
		}),
		share = Tab(5.5, "Sharing", {
			intro = Note(0, "A find is a vein you mined where the maps had no spot. SanctuaryUI miners pass them on: yours go to your group and guild as you find them, theirs come to you, and they show on your maps ringed in blue."),
			group = Toggle(1, "Tell my group", "Your party or raid hears each new find, and your latest finds when you join a group.", "mining.share", "group"),
			guild = Toggle(2, "Tell my guild", "Your guild hears each new find, and your latest finds once after you log in.", "mining.share", "guild"),
			hear = Toggle(3, "Keep what others tell me", "Finds from other SanctuaryUI miners are kept for all your characters. Only veins that already grow in that zone are taken.", "mining.share", "hear"),
			show = Toggle(4, "Show them on the maps", "Other miners' finds, ringed in blue on the world map and the minimap.", "mining.share", "show"),
			heardCount = Note(5, function()
				local n = S() and #S().Heard() or 0
				local log = M() and M().Log and M().Log()
				return ("You've found %d veins the maps didn't have, and heard of %d from other miners."):format(log and #log.finds or 0, n)
			end),
			export = Width({
				type = "execute", order = 6, name = "Export my finds",
				func = function()
					if not S() then return end
					local text, n = S().Export()
					finds.export = text
					finds.exportNote = text and ("%d finds. Click in the box, press Ctrl+A, then Ctrl+C. Paste it to a friend, or onto the mining finds form so every copy of SanctuaryUI gets them: %s"):format(n, S().ISSUE_URL) or n
				end,
			}, HALF),
			forget = Width({
				type = "execute", order = 7, name = "Forget other miners' finds",
				confirm = true, confirmText = "Forget every find other miners told you about? Your own finds stay.",
				func = function() if S() then S().ClearHeard() end end,
			}, HALF),
			exportNote = Note(8, function() return finds.exportNote or "" end),
			exportText = {
				type = "input", order = 9, name = "", width = "full", multiline = 5,
				get = function() return finds.export or "" end,
				set = function() end, -- read only
				hidden = function() return not finds.export end,
			},
			importText = {
				type = "input", order = 10, name = "Import a friend's finds", width = "full", multiline = 4,
				desc = "Paste a string that starts with RB1: and press Accept.",
				get = function() return "" end,
				set = function(_, value)
					if not S() then return end
					local r, why = S().Import(value)
					if not r then
						finds.importNote = "|cffff6060" .. why .. "|r"
					else
						finds.importNote = ("%d new finds, %d confirmed again, %d you already had%s."):format(r.new, r.again, r.known,
							r.bad > 0 and (", %d left out (a vein that doesn't grow there, or one this version doesn't know)"):format(r.bad) or "")
					end
				end,
			},
			importNote = Note(11, function() return finds.importNote or "" end),
		}),
		place = Tab(6, "Position", { place = PositionCard(1, "In the middle of the screen by default; the other two books sit to its sides. Drag the window by its stone or header to move it.", function() if M() then M().ResetPosition() end end, function() return not DB().mining.moved end) }),
	}
end

-- Combat > Combat text (CombatText.lua)
local CT_LABELS = {
	hit = "Hits", crit = "Crits", dot = "Damage over time", heal = "Your heals on others", miss = "Dodge, Parry, Miss",
	interrupt = "Interrupts", kill = "Killing blows", inDamage = "Damage on you", inCrit = "Crits on you", inHeal = "Heals on you",
	avoid = "Your dodges and parries", proc = "Procs", buffGain = "Buff gained", buffFade = "Buff faded",
	debuffGain = "Debuff gained", debuffFade = "Debuff faded", power = "Power gains", combat = "Entering and leaving combat",
	rep = "Reputation", honor = "Honor", xp = "Experience", money = "Money", loot = "Loot", skill = "Skill gains",
}

-- One kind of text: on/off, colour, size, sound, and a button that shows it now.
local function CombatTextEvent(order, kind)
	local path = "combatText.events." .. kind
	local function cfg() return DB().combatText.events[kind] end
	local own = ns.CombatText.OWN_SWITCH[kind]
	local onToggle
	if own then
		onToggle = Toggle(1, "Show", nil, "combatText", own)
	elseif kind == "hit" or kind == "crit" then
		onToggle = nil
	else
		onToggle = Toggle(1, "Show", nil, path, "on")
	end
	if onToggle then onToggle.width, onToggle.relWidth = "relative", 0.16 end
	local function off() return not ns.CombatText.EventOn(kind) end
	local sound = Select(4, "Sound", nil, path, "sound", function() return (ns.CombatText.Sounds()) end, function()
		local _, sorting = ns.CombatText.Sounds()
		return sorting
	end)
	sound.disabled, sound.width, sound.relWidth = off, "relative", 0.26
	local size = Range(3, "Size", nil, path, "size", 10, 60, 1)
	size.disabled, size.width, size.relWidth = off, "relative", 0.26
	return Card(order, CT_LABELS[kind] or kind, {
		on = onToggle,
		color = Width({
			type = "color", order = 2, name = "Colour", disabled = off,
			get = function() local c = cfg().color return c[1], c[2], c[3] end,
			set = function(_, r, g, b)
				cfg().color = { r, g, b }
				Changed()
			end,
		}, 0.14),
		size = size,
		sound = sound,
		show = Width({ type = "execute", order = 5, name = "Show", func = function() ns.CombatText.Sample(kind) end, disabled = off }, 0.14),
	})
end

-- One scroll area: how its text moves, and where it starts.
local function CombatTextArea(order, area, title, note, places, placeOrder, posKey)
	local path = "combatText.areas." .. area
	local args = {
		note = Note(1, note),
		style = Select(2, "Motion", "D3 spray: out to either side and up, like Diablo III. The rest are MikScrollingBattleText's: straight lanes, curves, slides, angled, or fading where it starts.", path, "style", ns.CombatText.STYLES, ns.CombatText.STYLE_ORDER),
		align = Select(3, "Text alignment", "For the lane styles.", path, "align", { left = "Left", center = "Centre", right = "Right" }, { "left", "center", "right" }),
		height = Range(5, "Travel", "How far text moves.", path, "height", 0, 300, 5),
		duration = Range(6, "Time on screen", "Seconds.", path, "duration", 0.5, 4, 0.1),
		size = Range(7, "Size", nil, path, "size", 0.5, 2, 0.05, true),
		move = MoveToggle(7.5, "combatText", "Shows the combat text spots' movers without unlocking the rest of the interface. Right-click a mover, or untick this, when done."),
		reset = { type = "execute", order = 8, name = "Reset spot", func = function() ns.CombatText.ResetPosition(posKey) end,
			disabled = function() return not DB().combatText[posKey].moved end },
	}
	if places then
		args.place = Select(4, "Starts", nil, area == "hits" and "combatText" or path, area == "hits" and "hitsAt" or "place", places, placeOrder)
	end
	return Card(order, title, args)
end

local function CombatTextArgs()
	local function T(order, name, desc, key) return Toggle(order, name, desc, "combatText", key) end
	local function off() return not DB().combatText.enabled end
	local function outOff() return off() or not DB().combatText.outgoing end
	local events = {}
	for i, kind in ipairs(ns.CombatText.EVENT_ORDER) do
		local area = ns.CombatText.EVENT_AREA[kind] or "notify"
		events[kind] = CombatTextEvent(i + (area == "hits" and 10 or area == "incoming" and 40 or 70), kind)
	end
	events.headHits = Header(10, "Your hits")
	events.headIn = Header(40, "On you")
	events.headNotify = Header(70, "Notifications")
	return {
		intro = Note(1, "Numbers in Diablo III's manner, shaped like MikScrollingBattleText: three scroll areas (your hits, on you, notifications), each with its own motion, and every kind of text with its own colour, size and sound."),
		enabled = T(2, "Enabled", nil, "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "A made-up fight on a loop: hits at the fixed spot, damage and heals on you, a proc and a buff. Turns off when this window closes.",
			get = function() return ns.CombatText.preview end,
			set = OwningFlag("combatText", ns.CombatText, function(_, value) ns.CombatText.SetPreview(value) end),
			disabled = off,
		}, HALF),
		general = Tab(4, "General", {
			hits = Card(1, "Your hits", {
				note = Note(1, "The game hides who hit what from addons. SanctuaryUI reads your own actions from a combat log filter of its own (the Sanctuary button on the combat log tab), so while this is on your combat log tab lists only what you do. Setting it up also turns off Blizzard's damage numbers over enemies. Both need a reload; turning this off puts them back."),
				outgoing = Width({
					type = "toggle", order = 2, name = "Show your hits",
					get = function() return DB().combatText.outgoing end,
					set = function(_, value) ns.CombatText.SetOutgoing(value) end,
				}, HALF),
				setup = Width({
					type = "execute", order = 3, name = "Set up",
					desc = "Pick the Sanctuary combat log filter and turn off Blizzard's damage numbers over enemies, then reload.",
					func = function() ns.CombatText.Setup() end,
					disabled = function() return outOff() or ns.CombatText.Ready() end,
				}, THIRD),
				status = Note(4, function() return ns.CombatText.Status() end),
				autos = T(6, "Auto attacks", "Your white swings and auto shots.", "autos"),
				autosInGroup = T(7, "Auto attacks in a group", "A swing's number reaches the enemy a moment after the swing (up to a second and a half with a slow weapon), and in a group another player's hit can land in that moment. When two physical hits land on your target at once, neither is shown; now and then a groupmate's hit could still show as yours.", "autosInGroup"),
				hideWorldNumbers = T(11, "Turn off Blizzard's numbers", "Setting up turns off Blizzard's own damage numbers over enemies, so they don't show twice.", "hideWorldNumbers"),
			}, { disabled = off }),
			crits = Card(2, "Crits", {
				critStyle = Select(1, "Style", "With the hit: pops big and rises with the rest (D3). Pow: bursts big where it lands, stays, fades. Jiggle: stays where it lands and trembles. Hold above you: flies from the enemy up to a spot above your character and holds there; several stack.", "combatText", "critStyle", ns.CombatText.CRIT_STYLES, ns.CombatText.CRIT_STYLE_ORDER),
				critSigil = T(2, "Red sigil", "The Forge's rune sigil flares and spins out behind a crit.", "critSigil"),
				critScale = Range(3, "Crit size", nil, "combatText", "critScale", 0.6, 2, 0.05, true),
				reset = { type = "execute", order = 4, name = "Reset hold spot", func = function() ns.CombatText.ResetPosition("critPos") end,
					disabled = function() return not DB().combatText.critPos.moved end,
					hidden = function() return DB().combatText.critStyle ~= "hold" end },
			}, { disabled = off }),
			onYou = Card(3, "On you", {
				hideBlizzard = T(1, "Hide Blizzard's own", "Blizzard's scrolling text over your character goes invisible, so nothing shows twice.", "hideBlizzard"),
				note = Note(2, "Which kinds show, and their colours, are on the Events tab."),
			}, { disabled = off }),
		}),
		areas = Tab(5, "Areas", {
			note = Note(0, "Each spot can be dragged, or hovered and nudged with the arrow keys: turn on Move spots, or unlock all frames on the General page."),
			moving = Width({
				type = "toggle", order = 0.5, name = "Move spots",
				desc = "Shows only combat text's spots, ready to drag: your hits' fixed spot, plus the On you and Notifications spots when they start At a spot, and the crit hold spot with Hold above you. Right-click a spot, turn this off, or start a fight to finish.",
				get = function() return ns.CombatText.moving end,
				set = function(_, value) ns.CombatText.SetMoving(value) end,
			}, HALF),
			hits = CombatTextArea(1, "hits", "Your hits", "Hits, crits, damage over time, your heals on others, misses and interrupts.",
				{ plate = "Over the enemy", spot = "At a fixed spot" }, { "plate", "spot" }, "freePos"),
			topLimit = Range(1.5, "Highest point", "Your hits never climb above this height on the screen: a big or distant enemy's nameplate near the top edge starts its numbers lower, over its body.", "combatText", "topLimit", 0.4, 1, 0.01, true),
			incoming = CombatTextArea(2, "incoming", "On you", "Damage, crits and heals on you, and your dodges and parries.",
				{ globe = "Off the health globe", spot = "At a spot" }, { "globe", "spot" }, "incomingPos"),
			notify = CombatTextArea(3, "notify", "Notifications", "Procs, buffs and debuffs, power gains, combat, reputation, honor, experience, money, loot and skill gains.",
				{ globe = "Over the resource globe", spot = "At a spot" }, { "globe", "spot" }, "notifyPos"),
		}, { disabled = off }),
		events = Tab(6, "Events", events, { disabled = off }),
		look = Tab(7, "Look", {
			look = Card(1, "Text", {
				scale = Range(1, "Text size", "All of it.", "combatText", "scale", 0.5, 2, 0.05, true),
				font = Select(2, "Number font", "Diablo Sans is D3's own.", "combatText", "font", TEXT_FONTS, TEXT_FONT_ORDER),
				wordFont = Select(3, "Word font", "Dodge, Parry, Interrupted, procs and combat.", "combatText", "wordFont", TEXT_FONTS, TEXT_FONT_ORDER),
				schoolColors = T(4, "Spell school colours", "Your hits and the hits on you in their school's colour: fire orange, frost blue, nature green, shadow purple, arcane pink, holy yellow. Physical keeps its kind's colour.", "schoolColors"),
				icons = T(5, "Spell icons", "The icon of your last cast beside your spell hits and heals. The game doesn't say which spell hit, so it's a guess and now and then wrong; swings and damage over time get none.", "icons"),
			}),
		}, { disabled = off }),
	}
end

local function ThreatArgs()
	local function warnOff() return not DB().threat.warn end
	return {
		intro = Note(1, "Who is closest to pulling your enemy, on the damage meter's rails: your target's threat list, or your target's target while you have a friend targeted (target the tank to watch their enemy). A gold rail holds aggro; a molten rail is above the tank and about to pull; 100% pulls it. In combat the game may hide the percentages from addons: the rails still fill and show them, but they are ordered by who holds aggro instead of by threat, and the place numbers go. /sanctuary threat probe writes down what this client hides."),
		enabled = Toggle(2, "Enabled", nil, "threat", "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "Show a made-up pull on the rails, with two loose enemies, to judge and place it without a group. Also shown while frames are unlocked. Turns off when this window closes.",
			get = function() return ns.Threat.preview end,
			set = OwningFlag("threat", ns.Threat, function(_, value) ns.Threat.SetPreview(value) end),
		}, HALF),
		lookTab = Tab(4, "Look", {
			style = Card(1, "Style", {
				style = Select(1, "Style", "The damage meter's three: red glass header, glass with a dark panel behind, or D3's red plaque.", "threat", "style", ns.Meter.STYLES, ns.Meter.STYLE_ORDER),
				panelAlpha = Range(2, "Panel darkness", "For the Glass and shadow style.", "threat", "panelAlpha", 0.2, 1, 0.02, true),
				ranks = Toggle(3, "Place numbers", "A numbered stud left of each rail, while the game lets the list be put in order.", "threat", "ranks"),
			}),
			size = Card(2, "Size", {
				scale = Range(1, "Scale", nil, "threat", "scale", 0.5, 2.5, 0.05, true),
				width = Range(2, "Rail length", nil, "threat", "width", 300, 900, 10),
				railHeight = Range(3, "Rail height", "The text grows and shrinks with it.", "threat", "railHeight", 26, 80, 2),
				rows = Range(4, "Rails", "How many players are listed. When the list runs past you, the last rail is yours.", "threat", "rows", 2, 10, 1),
				textScale = Range(5, "Text size", nil, "threat", "textScale", 0.6, 1.6, 0.05, true),
			}),
			text = Card(3, "Text", {
				font = Select(1, "Text font", "Names and percentages. Body font follows Options > Fonts.", "threat", "font", TEXT_FONTS, TEXT_FONT_ORDER),
				titleFont = Select(2, "Title font", "The title strip and the warnings.", "threat", "titleFont", TEXT_FONTS, TEXT_FONT_ORDER),
			}),
			place = PositionCard(4, "On the right edge of the screen, above the damage meter, by default. " .. UNLOCK, function() ns.Threat.ResetPosition() end, function() return not DB().threat.moved end, "threat"),
		}),
		showsTab = Tab(5, "Shows", {
			shows = Card(1, "Shows", {
				show = Select(1, "Visible", nil, "threat", "show", {
					always = "Always",
					combat = "Only in combat",
					group = "Only in a group",
					groupCombat = "In combat, in a group",
				}, { "groupCombat", "combat", "group", "always" }),
				tank = Select(2, "You are", "Automatic: the tank when your group role says so, or in Defensive Stance, Bear Form or Dire Bear Form, or with Righteous Fury on. A tank gets the loose enemies and the Lost aggro warning; everyone else gets Threat high and You have aggro.", "threat", "tank", {
					auto = "Automatic",
					tank = "Always the tank",
					dps = "Never the tank",
				}, { "auto", "tank", "dps" }),
				pets = Toggle(3, "Pets", "Pets on the rails, and as holders of loose enemies.", "threat", "pets"),
			}),
			loose = Card(2, "Loose enemies", {
				note = Note(1, "For the tank: enemies fighting your group that someone other than a tank holds, under the rails with who they are on. Read from nameplates, so enemy nameplates must be on (V) and only enemies with a plate on screen count."),
				loose = Toggle(2, "List loose enemies", nil, "threat", "loose"),
				looseRows = Range(3, "Lines", nil, "threat", "looseRows", 1, 6, 1),
			}),
		}),
		warnTab = Tab(6, "Warnings", {
			warn = Card(1, "Warnings", {
				note = Note(1, "Big letters above the console, only in a group and only in combat."),
				warn = Toggle(2, "Enabled", nil, "threat", "warn"),
				warnInstance = Toggle(2.5, "Only in dungeons and raids", "Out in the world a group often quests apart, and every pull of your own would warn you.", "threat", "warnInstance"),
				test = Width({ type = "execute", order = 3, name = "Show them all", func = function() ns.Threat.TestWarnings() end, disabled = warnOff }, HALF),
				warnHigh = Toggle(4, "Threat high", "Not the tank: you passed the tank's threat on an enemy and will pull it soon.", "threat", "warnHigh"),
				warnAggro = Toggle(5, "You have aggro", "Not the tank: an enemy turned to you.", "threat", "warnAggro"),
				warnLost = Toggle(6, "Lost aggro", "The tank: your target turned to someone else.", "threat", "warnLost"),
				warnLoose = Toggle(7, "Loose enemy", "The tank: one more enemy loose on the group.", "threat", "warnLoose"),
				warnSound = Toggle(8, "Sound", "The raid warning sound with each one.", "threat", "warnSound"),
				warnScale = Range(9, "Size", nil, "threat", "warnScale", 0.5, 2.5, 0.05, true),
			}),
			place = PositionCard(2, "Above the middle of the screen by default. " .. UNLOCK, function() ns.Threat.ResetWarnPosition() end, function() return not DB().threat.warnPos.moved end, "threat"),
		}),
	}
end

-- Unit frames > Raid (Raid.lua)
local function RaidArgs()
	local function R() return ns.Raid.Edit() end
	local function Off() return not DB().raid.enabled end
	-- Width and height belong to the look in use: each look keeps its own.
	local function SizeField(key, label, min, max)
		return Width({
			type = "range", order = key == "w" and 2 or 3, name = label, min = min, max = max, step = 1, disabled = Off,
			get = function()
				local w, h = ns.Raid.Size()
				return key == "w" and w or h
			end,
			set = function(_, value)
				local style = ns.Raid.Style()
				R().size = R().size or {}
				local w, h = ns.Raid.Size()
				R().size[style] = { w = key == "w" and value or w, h = key == "h" and value or h }
				Changed()
			end,
		}, THIRD)
	end
	local function Watch(i)
		local function W()
			local opt = R()
			opt.watch = opt.watch or {}
			opt.watch[i] = opt.watch[i] or { spells = "", color = { 1, 1, 1 } }
			return opt.watch[i]
		end
		local function none() return Off() or R().watchOn == false end
		return Card(10 + i, "Gem " .. i, {
			spells = Width({
				type = "input", order = 1, name = "Buff name or spell ID", disabled = none,
				desc = "Your buff to watch on each member: its exact name (every rank counts) or a spell ID. Commas between several share this gem.",
				get = function() return W().spells or "" end,
				set = function(_, value)
					W().spells = (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
					Changed()
				end,
			}, 0.6),
			color = Width({
				type = "color", order = 2, name = "Colour", disabled = none,
				get = function() local c = W().color or { 1, 1, 1 } return c[1], c[2], c[3] end,
				set = function(_, r, g, b)
					W().color = { r, g, b }
					Changed()
				end,
			}, 0.2),
			status = Note(3, function() return ns.Raid.DescribeWatch(i) end),
		})
	end
	local groups = {}
	for g = 1, 8 do
		groups["g" .. g] = Width({
			type = "toggle", order = g, name = "Group " .. g, disabled = Off,
			get = function() return not (R().groups and R().groups[g] == false) end,
			set = function(_, value)
				R().groups = R().groups or {}
				R().groups[g] = value and nil or false
				Changed()
			end,
		}, 0.25)
	end
	return {
		intro = Note(1, "Shown in raids and battlegrounds; 5-man groups keep the party frames. Click-casting addons (Clique) work on them. Turning this off brings Blizzard's raid frames back after a reload."),
		enabled = Toggle(2, "Enabled", nil, "raid", "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "A stand-in raid of twenty in every state the frames show: leader, assistant, aggro, marks, heals and shields, debuffs you can remove, dead, offline, out of range, ready check, your buff gems. Also shown while frames are unlocked, so you can place the blocks. Hidden in a raid, where the real frames are.",
			get = function() return ns.Raid.preview end,
			set = OwningFlag("raid", ns.Raid, function(_, value) ns.Raid.SetPreview(value) end),
			disabled = Off,
		}, HALF),
		sizeFor = Width({
			type = "select", order = 3.5, name = "Settings for",
			desc = "Each raid size can keep settings of its own: look, layout, auras, position, everything below. A raid uses its size's: the instance's (Warsong Gulch 10, Arathi Basin 15, Zul'Gurub 20, Molten Core and Alterac Valley 40), or how many are in the raid outside one. Sizes without their own use the shared settings. The preview shows the size picked here.",
			values = function()
				local list = { all = "Every size (shared)" }
				for _, n in ipairs(ns.Raid.SIZES) do
					list[tostring(n)] = ("%d players%s"):format(n, ns.Raid.Own(n) and " (own settings)" or "")
				end
				return list
			end,
			sorting = (function()
				local order = { "all" }
				for _, n in ipairs(ns.Raid.SIZES) do order[#order + 1] = tostring(n) end
				return order
			end)(),
			get = function() return ns.Raid.editSize and tostring(ns.Raid.editSize) or "all" end,
			set = function(_, value)
				ns.Raid.SetEditSize(tonumber(value))
				Changed()
			end,
			disabled = Off,
		}, HALF),
		own = Width({
			type = "toggle", order = 3.6,
			name = function() return ("Own settings for %d players"):format(ns.Raid.editSize or 0) end,
			desc = "On: this size gets a copy of the shared settings to change on its own. Off: it goes back to the shared settings, and its own are forgotten.",
			hidden = function() return not ns.Raid.editSize end,
			get = function() return ns.Raid.Own(ns.Raid.editSize) and true or false end,
			set = function(_, value)
				ns.Raid.SetOwn(ns.Raid.editSize, value)
				ns.Raid.SizeChanged()
				Changed()
			end,
			disabled = Off,
		}, HALF),
		sizeNote = Note(3.7, function()
			local n = ns.Raid.editSize
			if not n then return "Changes below apply to every raid size without settings of its own." end
			if ns.Raid.Own(n) then return ("Changes below apply to %d-player raids only."):format(n) end
			return ("%d-player raids use the shared settings, so changes below apply to every size without its own. Tick Own settings to set this size apart."):format(n)
		end),
		frames = Tab(4, "Look", {
			look = Card(1, "Look and size", {
				style = Select(1, "Style", "Forged bars: iron-rimmed glass bars with the health poured in as liquid. Liquid cells: square iron sockets the health rises in, like the globes; the most compact for forty. Slate: flat dark slate with a gold hairline, the lightest. Each keeps its own width and height.", "@raid", "style",
					{ forged = "Forged bars", cells = "Liquid cells", slate = "Slate" }, { "forged", "cells", "slate" }),
				width = SizeField("w", "Width", 40, 220),
				height = SizeField("h", "Height", 14, 80),
				scale = Range(4, "Scale", "Everything at once: frames, spacing, text.", "@raid", "scale", 0.5, 2, 0.05, true),
				spacing = Range(5, "Spacing", "Between members.", "@raid", "spacing", -2, 20, 1),
				subScale = Range(6, "Pets and targets", "The pets' and tank targets' frames against the members'.", "@raid", "subScale", 0.5, 1.2, 0.05, true),
			}, { disabled = Off }),
			health = Card(2, "Health", {
				healthColor = Select(1, "Health colour", "Class colour, your health globe's red, or dark (with names in class colour).", "@raid", "healthColor",
					{ class = "Class colour", globe = "Globe red", dark = "Dark" }, { "class", "globe", "dark" }),
				healthText = Select(2, "Health text", nil, "@raid", "healthText",
					{ none = "None", percent = "Percent", current = "Hitpoints", missing = "Missing (-1.2k)" }, { "missing", "percent", "current", "none" }),
				hideFull = Toggle(3, "Hide at full health", nil, "@raid", "hideFull"),
				healPrediction = Toggle(4, "Incoming heals and shields", nil, "@raid", "healPrediction"),
				power = Select(5, "Resource strip", "A thin strip under the health: everyone's, healers' only (their mana), or none.", "@raid", "power",
					{ all = "Everyone", healers = "Healers only", none = "None" }, { "healers", "all", "none" }),
			}, { disabled = Off }),
			name = Card(3, "Names and icons", {
				nameSize = Range(1, "Name size", nil, "@raid", "nameSize", 7, 16, 1),
				nameLength = Range(2, "Name letters", "Cut names to this many letters. 0 shows as many as fit.", "@raid", "nameLength", 0, 12, 1),
				nameColor = Select(3, "Name colour", "In class colour when the health isn't, or always cream.", "@raid", "nameColor", { class = "Class colour", plain = "Cream" }, { "class", "plain" }),
				roleIcon = Toggle(4, "Role medallions", "A shield for tanks, a cross for healers, a sword for damage, from the roles players set (right-click a member > Set Role, or the raid's role check).", "@raid", "roleIcon"),
				marks = Toggle(5, "Raid markers", nil, "@raid", "marks"),
				targetGold = Toggle(6, "Gold on your target", "Your target's frame turns gold (a gold line on Slate).", "@raid", "targetGold"),
				threat = Toggle(7, "Aggro flag", "A red corner on whoever has aggro, orange as they near it.", "@raid", "threat"),
				rangeFade = Toggle(8, "Fade out of range", nil, "@raid", "rangeFade"),
			}, { disabled = Off }),
		}),
		layout = Tab(5, "Layout", {
			grouping = Card(1, "Grouping and sorting", {
				groupBy = Select(1, "Group by", "Raid group: a block per group. Role: tanks, healers, damage and no role, each a block. Class: a block per class. None: everyone in one block.", "@raid", "groupBy",
					{ group = "Raid group", role = "Role", class = "Class", none = "None (one block)" }, { "group", "role", "class", "none" }),
				sortBy = Select(2, "Sort by", "Inside each block: raid order or name.", "@raid", "sortBy", { index = "Raid order", name = "Name" }, { "index", "name" }),
				allOrder = Width(Select(3, "One block's order", "With Group by None: keep tanks, healers and damage together, classes together, groups together, or none.", "@raid", "allOrder",
					{ group = "By group", role = "By role", class = "By class", none = "None" }, { "group", "role", "class", "none" }), THIRD),
				noRoleBlock = Toggle(4, "Block for no role", "Grouped by role: a block for players with no role set. Off, they don't show.", "@raid", "noRoleBlock"),
				headers = Toggle(5, "Block labels", "GROUP 1, TANKS, HEALERS... above each block.", "@raid", "headers"),
			}, { disabled = Off }),
			flow = Card(2, "Flow", {
				grow = Select(1, "Members run", "Down: each block a column, blocks side by side. Across: each block a row, blocks stacked.", "@raid", "grow", { down = "Down", across = "Across" }, { "down", "across" }),
				perLine = Range(2, "Per column", "How many members before a block starts its next column (or row). Groups always hold five.", "@raid", "perLine", 1, 40, 1),
				blockGap = Range(3, "Gap between blocks", nil, "@raid", "blockGap", 0, 40, 1),
			}, { disabled = Off }),
			groups = Card(3, "Groups shown", groups, { disabled = Off }),
		}),
		auras = Tab(6, "Auras", {
			debuffs = Card(1, "Debuffs", {
				debuffs = Select(1, "Show", "All their debuffs, only the ones you can remove, or none. The ones you can remove come first and glow in their type's colour.", "@raid", "debuffs",
					{ all = "All", dispellable = "Ones you can remove", none = "None" }, { "all", "dispellable", "none" }),
				maxDebuffs = Range(2, "Most debuffs", nil, "@raid", "maxDebuffs", 1, 6, 1),
				debuffSize = Range(3, "Icon size", "0 sizes them from the frame's height.", "@raid", "debuffSize", 0, 30, 1),
				dispelGlow = Toggle(4, "Dispel glow", "A pulsing glow round the frame, in the debuff's colour, while they have one you can remove.", "@raid", "dispelGlow"),
				dispelIcons = Toggle(5, "Removable first", "Debuffs you can remove move to the front and glow.", "@raid", "dispelIcons"),
			}, { disabled = Off }),
			watchCard = Card(2, "Buff watch", {
				note = Note(1, "Up to four of your own buffs (heals over time, shields) as coloured gems on each member, with the time left swept over them. Shown in combat too: the client draws them."),
				watchOn = Toggle(2, "Show buff gems", nil, "@raid", "watchOn"),
			}, { disabled = Off }),
			w1 = Watch(1), w2 = Watch(2), w3 = Watch(3), w4 = Watch(4),
		}),
		extra = Tab(7, "Tanks & pets", {
			tanks = Card(1, "Tanks", {
				note = Note(1, "Main tanks and players marked tank in a block of their own, each with what they're targeting beside them. It has its own mover."),
				enabled = Toggle(2, "Tank block", nil, "@raid.tanks", "enabled"),
				targets = Toggle(3, "Their targets", nil, "@raid.tanks", "targets"),
				reset = { type = "execute", order = 4, name = "Reset position", func = function() ns.Raid.ResetTankPosition() end,
					disabled = function() return not R().tanks.place.moved end },
			}, { disabled = Off }),
			pets = Card(2, "Pets", {
				enabled = Toggle(1, "Pet block", "Hunters' and warlocks' pets in a block of their own, with its own mover.", "@raid.pets", "enabled"),
				reset = { type = "execute", order = 2, name = "Reset position", func = function() ns.Raid.ResetPetPosition() end,
					disabled = function() return not R().pets.place.moved end },
			}, { disabled = Off }),
		}),
		position = Tab(8, "Position", {
			move = Card(2, "Blocks", {
				split = Width(Toggle(2, "Move blocks one by one", "Each block (a group, a role, a class) gets a mover of its own. Blocks you haven't moved stay in line, closing up round the ones you have.", "@raid", "split"), HALF),
				resetBlocks = { type = "execute", order = 3, name = "Reset blocks",
					desc = "Puts every block back in line.",
					func = function() ns.Raid.ResetBlockPositions() end,
					disabled = function() return not R().split or not next(R().blocks or {}) end },
			}, { disabled = Off }),
			place = PositionCard(1, "Top left by default; the tank block to its right, pets under it. Stand-ins show while they move. " .. UNLOCK .. " Changes wait for the end of combat.", function() ns.Raid.ResetPosition() end, function() return not R().moved end, "raid"),
		}),
	}
end

-- Unit frames > Nameplates (Plates.lua)
local function PlatesArgs()
	local function T(order, name, desc, key) return Toggle(order, name, desc, "plates", key) end
	return {
		intro = Note(0, "Nameplates in Diablo III's look: monsters in D3's silver frame, elites in its gold frame with blue names, rare elites with yellow names, bosses in the scroll banner; friends as names, as D3 shows townsfolk. Turning them on or off needs a reload."),
		conflict = {
			type = "description", order = 0.5, fontSize = "medium",
			name = function()
				local other = ns.Plates and ns.Plates.Conflict()
				return other and ("|cffff6060%s is on, so these stay off. Turn one of them off.|r"):format(other) or ""
			end,
			hidden = function() return not (ns.Plates and ns.Plates.Conflict()) end,
		},
		gameOff = {
			type = "description", order = 0.6, fontSize = "medium",
			name = function()
				return (ns.Plates and ns.Plates.EnemyPlatesOff()) and "|cffff6060The game's enemy nameplates are off, so nothing shows over monsters. Press V, or tick Enemy nameplates below.|r" or ""
			end,
			hidden = function() return not (ns.Plates and ns.Plates.EnemyPlatesOff()) end,
		},
		enabled = T(1, "Enabled", nil, "enabled"),
		showEnemies = CVarToggle(1.5, "Enemy nameplates", "The game's own switch for enemy nameplates (its V key). SanctuaryUI's plates sit on the game's, so with this off nothing shows over monsters.", "nameplateShowEnemies"),
		preview = Width({
			type = "toggle", order = 2, name = "Preview",
			desc = "A made-up pull in the middle of the screen: casts, your target, aggro, a quest mob, execute range, an elite, a rare, a boss and a Searing Totem, taking hits. Turns off when this window closes. /sanctuary plates does the same.",
			get = function() return ns.Plates and ns.Plates.preview end,
			set = ns.Plates and OwningFlag("plates", ns.Plates, function(_, value) ns.Plates.SetPreview(value) end) or function() end,
			disabled = function() return not ns.Plates end,
		}, HALF),
		look = Tab(3, "Enemy look", {
			note = Note(0, "Enemy plates. Friendly plates have their own tab."),
			look = Width(Select(1, "Look", "Framed: D3's frames, by rank. Thin: D3's bare bar, as it draws over monsters.", "plates", "look", { framed = "Framed (Diablo III frames)", thin = "Thin (bare bar)" }), HALF),
			width = Range(3, "Width", nil, "plates", "width", 80, 220, 1),
			barHeight = Range(4, "Bar height", nil, "plates", "barHeight", 4, 18, 1),
			scale = Range(5, "Scale", nil, "plates", "scale", 0.5, 2, 0.05, true),
			targetScale = Range(6, "Your target's scale", "How much bigger your target's plate is than the rest.", "plates", "targetScale", 1, 1.6, 0.05, true),
			othersAlpha = Range(7, "Others while you have a target", "Fade the plates that aren't your target, so it stands out.", "plates", "othersAlpha", 0.2, 1, 0.05, true),
			healthColor = Select(8, "Health colour", "D3's red: the fill D3 draws on monsters. By reaction: red for hostile, yellow for neutral. Custom: your own colour. Neutral enemies, enemy players (in class colours) and enemies tapped by others (grey) keep their own.", "plates", "healthColor", { d3 = "D3's red", reaction = "By reaction", custom = "Custom" }),
			healthRGB = Width({
				type = "color", order = 9, name = "Custom colour",
				hidden = function() return DB().plates.healthColor ~= "custom" end,
				get = function() local c = DB().plates.healthRGB or { 0.8, 0.1, 0.1 } return c[1], c[2], c[3] end,
				set = function(_, r, g, b)
					DB().plates.healthRGB = { r, g, b }
					Changed()
				end,
			}, THIRD),
			classFill = T(10, "Enemy players in class colours", nil, "classFill"),
		}),
		totems = Tab(3.2, "Totems", {
			note = Note(0, "Enemy totems. A small icon, the name and a short health bar in the element's colour (earth, fire, water, air), instead of a full player plate. The made-up pull includes a Searing Totem."),
			showTotems = T(1, "Show enemy totems", "Off hides them. On, they use the sizes below.", "showTotems"),
			totemWidth = Range(2, "Width", nil, "plates", "totemWidth", 40, 160, 1),
			totemBar = Range(3, "Bar height", nil, "plates", "totemBar", 2, 12, 1),
			totemIcon = Range(4, "Icon size", nil, "plates", "totemIcon", 8, 32, 1),
			totemName = Range(5, "Name size", nil, "plates", "totemName", 7, 16, 1),
		}),
		text = Tab(3.5, "Enemy text", {
			note = Note(0, "Enemy plates. Friendly names have their own settings on the Friendly tab."),
			names = Card(1, "Names", {
				nameFont = Select(1, "Font", "Title font and Body font follow Options > Fonts.", "plates", "nameFont", TEXT_FONTS, TEXT_FONT_ORDER),
				nameSize = Range(2, "Size", nil, "plates", "nameSize", 7, 18, 1),
				nameOutline = Select(3, "Outline", nil, "plates", "nameOutline", { outline = "Outline", thick = "Thick outline", none = "Shadow only" }),
				nameColor = Select(4, "Colour", "By rank: as D3 colours monsters (elites blue, rares yellow, bosses orange). By reaction: hostile red, neutral yellow. Players always show their class colour.", "plates", "nameColor", { rank = "By rank (Diablo III)", reaction = "By reaction", white = "White" }),
				namePos = Select(5, "Position", "Above the frame, or on the bar itself (best with a taller bar).", "plates", "namePos", { above = "Above the frame", inside = "On the bar" }),
				showLevel = Third(T(6, "Level", "Coloured by how hard the enemy is for you; ?? in red when it's far above you.", "showLevel")),
			}),
			small = Card(2, "Smaller text", {
				note = Note(0, "The level, health percent, cast names and guilds."),
				textFont = Select(1, "Font", "Title font and Body font follow Options > Fonts.", "plates", "textFont", TEXT_FONTS, TEXT_FONT_ORDER),
				textSize = Range(2, "Size", nil, "plates", "textSize", 6, 16, 1),
				textOutline = Select(3, "Outline", nil, "plates", "textOutline", { outline = "Outline", thick = "Thick outline", none = "Shadow only" }),
				healthText = Select(4, "Health percent", nil, "plates", "healthText", { target = "On your target", all = "On every plate", none = "Never" }),
				healthTextPos = Select(5, "Percent position", nil, "plates", "healthTextPos", { center = "Centre of the bar", right = "Right of the bar" }),
			}),
		}),
		friends = Tab(8, "Friendly", {
			note = Note(0, "Friendly plates outside dungeons and raids (inside them the game keeps its own). Everything for them is here; the enemy tabs don't change them."),
			friendly = Width(Select(1, "Friendly plates", "Names: the name in D3's font, NPCs in soft gold and players in class colour with their guild, and a thin health strip while they're hurt or fighting.", "plates", "friendly", { names = "Names (Diablo III)", off = "The game's own" }), HALF),
			neutral = Width(Select(1.5, "Neutral NPCs", "Yellow NPCs such as goblin town guards: a friendly name plate while they're calm, the enemy plate once they're fighting. Or the enemy plate always. Needs Friendly plates on Names.", "plates", "neutral", { names = "Names until they fight", enemy = "Enemy plates" }), HALF),
			names = Card(2, "Names", {
				friendlyFont = Select(1, "Font", "Title font and Body font follow Options > Fonts.", "plates", "friendlyFont", TEXT_FONTS, TEXT_FONT_ORDER),
				friendlyNameSize = Range(2, "Size", nil, "plates", "friendlyNameSize", 7, 18, 1),
				friendlyOutline = Select(3, "Outline", nil, "plates", "friendlyOutline", { outline = "Outline", thick = "Thick outline", none = "Shadow only" }),
				friendlyColor = Select(4, "NPC names", "Players always show their class colour.", "plates", "friendlyColor", { gold = "Soft gold (Diablo III)", white = "White", green = "Green" }),
			}),
			guilds = Card(3, "Titles and guilds", {
				friendlyTitle = Third(T(0.5, "NPC titles", "What an NPC does, under its name: <Warrior Trainer>, <Innkeeper>, <Flight Master>. Read from its tooltip out of combat.", "friendlyTitle")),
				friendlyDetails = Third(T(0.7, "Level and faction", "An NPC's level and faction under its name (Level 20 · Darnassus), as its tooltip has them; under its title when it has one.", "friendlyDetails")),
				friendlyGuild = Third(T(1, "Players' guilds", nil, "friendlyGuild")),
				friendlyGuildFont = Select(2, "Font", nil, "plates", "friendlyGuildFont", TEXT_FONTS, TEXT_FONT_ORDER),
				friendlyGuildSize = Range(3, "Size", nil, "plates", "friendlyGuildSize", 6, 14, 1),
			}),
			health = Card(4, "Health", {
				friendlyStrip = Select(1, "Health strip", nil, "plates", "friendlyStrip", { hurt = "While hurt or fighting", always = "Always", never = "Never" }),
			}),
		}),
		marks = Tab(4, "Marks", {
			note = Note(0, "Enemy plates; the target diamonds and raid markers show on friendly plates too."),
			targetMark = T(1, "Mark your target", "A gold glow and a gold diamond either side of your target's plate.", "targetMark"),
			threat = T(2, "Threat glow", "Red when an enemy is on you, orange when you're about to pull it. As the tank, orange when one is loose on someone else.", "threat"),
			threatFill = T(2.1, "Threat colours the bar", "Not on you (as the tank: held by you) keeps the bar's colour; about to pull it (as the tank: losing it) turns gold; on you (as the tank: loose on someone else) turns orange. In a group, unless Also when solo is on.", "threatFill"),
			threatSolo = T(2.2, "Also when solo", "Alone, everything fighting you is on you, so every bar would be orange.", "threatSolo"),
			threatPulse = T(2.3, "Orange pulses", nil, "threatPulse"),
			threatWarnRGB = Width({
				type = "color", order = 2.4, name = "About to pull",
				disabled = function() return DB().plates.threatFill == false end,
				get = function() local c = DB().plates.threatWarnRGB or { 0.95, 0.75, 0.15 } return c[1], c[2], c[3] end,
				set = function(_, r, g, b)
					DB().plates.threatWarnRGB = { r, g, b }
					Changed()
				end,
			}, THIRD),
			threatDangerRGB = Width({
				type = "color", order = 2.5, name = "On you",
				disabled = function() return DB().plates.threatFill == false end,
				get = function() local c = DB().plates.threatDangerRGB or { 1, 0.5, 0.08 } return c[1], c[2], c[3] end,
				set = function(_, r, g, b)
					DB().plates.threatDangerRGB = { r, g, b }
					Changed()
				end,
			}, THIRD),
			quest = T(3, "Quest mobs", "A gold ! beside enemies you still need for a quest. Read from the tooltip out of combat.", "quest"),
			raidIcon = T(4, "Raid markers", nil, "raidIcon"),
			softIcon = T(4.5, "Soft-target icon", "The game's icon for what your action key would hit or use, beside the level. The game's own Interface settings choose which of them show.", "softIcon"),
			questieIcons = T(4.7, "Questie's quest icons", "With Questie's nameplate icons on (a sword for mobs to kill, a bag for mobs that drop a quest item), they move onto the plate, at the end of the name row in place of the gold !.", "questieIcons"),
			execute = T(5, "Execute range", "Below the line the fill turns molten.", "execute"),
			executeAt = Range(6, "Execute below", nil, "plates", "executeAt", 5, 50, 1),
			executeTick = T(7, "Mark the line", "A faint line on the frame where execute range starts.", "executeTick"),
		}),
		casts = Tab(5, "Casts", {
			cast = T(1, "Cast bars", "D3's thin bar under the plate, filling as a spell is cast and draining as it's channelled. Grey with a lock when it can't be interrupted.", "cast"),
			castIcon = T(1.5, "Spell icon", "The spell's icon at the left of the bar.", "castIcon"),
			castScale = Range(1.7, "Bar height", nil, "plates", "castScale", 0.6, 2, 0.05, true),
			castTarget = T(2, "Who it's cast at", "The name of whoever the spell is aimed at, or a red \"» YOU\" when it's you.", "castTarget"),
			interrupter = T(3, "Who interrupted it", "\"Interrupted\" with the name of whoever kicked it, in their class colour.", "interrupter"),
		}),
		auras = Tab(6, "Auras", {
			note = Note(0, "Above the name, soonest to expire first, with the time left (the game draws the numbers when its cooldown numbers setting is on). Every change here applies after a reload."),
			auras = T(1, "Your debuffs on enemies", nil, "auras"),
			auraSize = Range(2, "Icon size", nil, "plates", "auraSize", 10, 30, 1),
			maxAuras = Range(3, "Most shown", nil, "plates", "maxAuras", 1, 8, 1),
			otherAuras = T(4, "Everyone else's debuffs on enemies", "Other players' (and monsters') debuffs, after yours on the same line, at their own size: smaller by default, so yours stand out.", "otherAuras"),
			otherAuraSize = (function()
				local option = Range(5, "Icon size", nil, "plates", "otherAuraSize", 8, 30, 1)
				option.disabled = function() return not DB().plates.otherAuras end
				return option
			end)(),
			maxOtherAuras = (function()
				local option = Range(6, "Most shown", nil, "plates", "maxOtherAuras", 1, 8, 1)
				option.disabled = function() return not DB().plates.otherAuras end
				return option
			end)(),
			friendlyAuras = T(7, "Your buffs on friendly plates", "Your heals over time, shields and blessings over a friend's name. Needs the friendly plates on (Friendly tab); the game keeps friendly plates to itself in dungeons and raids.", "friendlyAuras"),
			friendlyAuraSize = (function()
				local option = Range(8, "Icon size", nil, "plates", "friendlyAuraSize", 8, 30, 1)
				option.disabled = function() return not DB().plates.friendlyAuras end
				return option
			end)(),
			maxFriendlyAuras = (function()
				local option = Range(9, "Most shown", nil, "plates", "maxFriendlyAuras", 1, 8, 1)
				option.disabled = function() return not DB().plates.friendlyAuras end
				return option
			end)(),
		}),
		effects = Tab(7, "Effects", {
			trail = T(1, "Lost health trail", "The health a hit takes stays pale for a moment, then drains away.", "trail"),
			hitFlash = T(2, "Hit flash", "The bar flashes as the enemy's health changes.", "hitFlash"),
			deathBurst = T(3, "Death burst", "Embers burst where an enemy's plate was when it dies.", "deathBurst"),
		}),
	}
end

-- Combat > Cast bar (CastRail.lua): your casts on the XP rail, on a bar of their own, or both.
local function CastArgs()
	return {
		cast = Card(2, "Casts", {
			castRail = Toggle(1, "SanctuaryUI cast bar", "Your casts on the XP rail, on a bar of their own, or both. A cast that lands flares; one interrupted turns red where it stopped; channels drain in blue. Blizzard's cast bar is off while this is on (turning it off again asks for a reload).", nil, "castRail"),
			preview = Width({
				type = "toggle", order = 2, name = "Preview",
				desc = "Loop a cast that lands, one interrupted and a channel. Turns off when this window closes. /sanctuary cast does the same.",
				get = function() return ns.CastRail and ns.CastRail.preview end,
				set = ns.CastRail and OwningFlag("castRail", ns.CastRail, function(_, value) ns.CastRail.SetPreview(value) end) or function() end,
				disabled = function() return DB().castRail == false or not ns.CastRail end,
			}, HALF),
			castWhere = Width(Select(3, "Show casts", nil, nil, "castWhere", { rail = "On the XP rail", bar = "On a bar of their own", both = "Both" }), HALF),
		}),
		railCast = Card(3, "On the rail", {
			castMedallion = Toggle(1, "Spell icon in the medallion", "The level medallion on the skull wears the spell's icon while you cast, darkened by a clockwise sweep as the cast runs.", nil, "castMedallion"),
			castHaze = Toggle(2, "Ember glow", "The fill glows past the rail's edges, and its spark drags a short trail.", nil, "castHaze"),
			castPlates = Toggle(3, "Dark plates behind the words", "So the spell's name and the time read over bright ground.", nil, "castPlates"),
			castTextSize = Range(4, "Text size", "The spell name and time over the rail.", nil, "castTextSize", 8, 22, 1),
		}, { hidden = function() return DB().castWhere == "bar" end }),
		barCast = Card(4, "On its own bar", {
			style = Width(Select(1, "Look", "Paragon: D3's Paragon bar, the spell's icon sweeping in its spiked ring. Demon: D3's boss bar with the ram skull beneath it. Both fill with D3's lava. Tick Move (or unlock frames) to move it.", "castBar", "style", { paragon = "Paragon", demon = "Demon (ram skull)" }), HALF),
			width = Range(2, "Width", nil, "castBar", "width", 180, 600, 1),
			scale = Range(3, "Scale", nil, "castBar", "scale", 0.5, 2, 0.05, true),
			textSize = Range(4, "Text size", nil, "castBar", "textSize", 8, 22, 1),
			move = MoveToggle(4.5, "castRail"),
			reset = { type = "execute", order = 5, name = "Reset position", func = function() ns.CastRail.ResetBar() end, disabled = function() return not DB().castBar.moved end },
		}, { hidden = function() return (DB().castWhere or "rail") == "rail" end }),
	}
end

local function SwingArgs()
	return {
		intro = Note(1, "A bar for each weapon that fills as your next auto attack winds up, and stays full while the swing is ready. While your target is out of a weapon's reach, its bar dims once the swing in hand is done. Haste mid-swing stretches or shortens what's left. Blizzard has a swing timer of its own (Options > Combat); turn one of them off so you don't see two."),
		unsupported = {
			type = "description", order = 1.5, fontSize = "medium",
			name = "|cffff6060This client has no swing timer events, so the bars can't run.|r",
			hidden = function() return ns.Swing.Supported() end,
		},
		enabled = Toggle(2, "Enabled", nil, "swing", "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "Show every enabled bar on looping practice swings. Also shown while frames are unlocked, so you can place them. Turns off when this window closes.",
			get = function() return ns.Swing.preview end,
			set = OwningFlag("swing", ns.Swing, function(_, value) ns.Swing.SetPreview(value) end),
		}, HALF),
		bars = Card(4, "Bars", {
			mainHand = Third(Toggle(1, "Main hand", nil, "swing", "mainHand")),
			offHand = Third(Toggle(2, "Off hand", "Shown while you dual wield.", "swing", "offHand")),
			ranged = Third(Toggle(3, "Ranged", "Auto Shot, Shoot and throws.", "swing", "ranged")),
			show = Width(Select(4, "Shown", nil, "swing", "show", {
				combat = "In combat, once that weapon has swung",
				always = "Always",
				swinging = "Only while a swing runs",
			}, { "combat", "always", "swinging" }), 1),
		}),
		look = Card(5, "Look", {
			scale = Range(1, "Scale", "100% is the D3 bar's own size.", "swing", "scale", 0.5, 2.5, 0.05, true),
			width = Range(2, "Length", "In the bar's art pixels; D3's own bar is 296.", "swing", "width", 120, 600, 1),
			spacing = Range(3, "Spacing", nil, "swing", "spacing", 0, 20, 1),
			icons = Third(Toggle(4, "Weapon icons", nil, "swing", "icons")),
			time = Third(Toggle(5, "Time left", nil, "swing", "time")),
			rangeFade = Third(Toggle(6, "Dim out of reach", "Dim a bar, and redden its icon, while your target is out of that weapon's reach.", "swing", "rangeFade")),
		}),
		resets = Card(5.5, "Skills that reset the swing", {
			note = Note(1, function()
				local _, class = UnitClass("player")
				local names = {}
				for _, id in ipairs(ns.Swing.RESETS[class] or {}) do
					local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
					names[#names + 1] = (name and not ns.Secret(name)) and name or tostring(id)
				end
				local own = #names > 0 and ("Yours already: " .. table.concat(names, ", ") .. ". ") or ""
				return "Some skills start your main-hand swing over without the game counting a swing, so the bar would run on. " .. own .. "If another skill does it, name it here."
			end),
			resets = Width({
				type = "input", order = 2, name = "More skills",
				desc = "Skill names or spell IDs, commas between, e.g. Pummel, 6552. Every rank of a named skill counts.",
				get = function() return DB().swing.resets end,
				set = function(_, value) DB().swing.resets = value Changed() end,
			}, 1),
		}),
		place = PositionCard(6, "Under your character by default. " .. UNLOCK, function() ns.Swing.ResetPosition() end, function() return not DB().swing.moved end, "swing"),
	}
end

-- Combat > Skill alerts: alerts are made in the Forge (Forge.lua); here only what applies to all.
local function AlertArgs()
	return {
		intro = Note(1, "Skill alerts are made in the Forge: a window of its own where each alert reads as a sentence (when this happens, show that), with recipes for your class, a gallery of effects on your screen, globes, statues and bars, a live preview, and alert strings to share. /forge opens it too."),
		open = Width({
			type = "execute", order = 2, name = "Open the Forge",
			func = function()
				if ns.Forge and ns.Forge.Open then ns.Forge.Open() else ns.Print("the Forge loads after a full restart of the game (new files).") end
			end,
		}, HALF),
		enabled = Toggle(3, "Enabled", "Turns every alert off or on.", "alerts", "enabled"),
		flyout = Width(Toggle(3.5, "Hammers in the console menu's flyout", "A hammers plate among the Spellbook & Panels flyout's buttons opens the Forge. The minimap button's middle-click does too. Takes effect after a /reload.", "alerts", "flyout"), 0.666),
		look = Card(4, "Every alert", {
			size = Range(1, "Socket size", "The alert socket's width in pixels. An alert can have its own size, time display, stack spot and name size: its LOOK line in the Forge.", "alerts", "size", 36, 128, 1),
			names = Third(Toggle(2, "Names", "Each alert's words under its socket.", "alerts", "names")),
			time = Third(Toggle(3, "Seconds left", "On alerts with a time running down.", "alerts", "time")),
			stanceHint = Toggle(4, "Stance to switch to", "Out of the stance a skill needs, that stance sits in a small socket on the alert's corner.", "alerts", "stanceHint"),
			quietOnBar = Toggle(5, "Quiet when a bar shows it", "A skill on a bar you can see already lights up there (Buttons > Proc highlight) when the game calls it usable. Then its alert stays away.", "alerts", "quietOnBar"),
		}),
		place = PositionCard(5, "The alert sockets sit over your character's head by default. " .. UNLOCK, function() ns.Alerts.ResetPosition() end, function() return not DB().alerts.moved end, "alerts"),
	}
end

---------------------------------------------------------------------------
-- Rows

local VISIBILITY = {
	always = "Always",
	combat = "In combat only",
	nocombat = "Out of combat only",
	custom = "Custom conditional",
}

-- "Page 6", or "Page 6 (bar 3)" while something else shows it. Bar n itself doesn't count.
-- Damage meter (Meter.lua)
-- The minimap (Map.lua) and the overlay map (MapOverlay.lua)
local ZOOMS = { [-1] = "As you leave it", [0] = "0 (widest)", [1] = "1", [2] = "2", [3] = "3", [4] = "4", [5] = "5 (tightest)" }
local ZOOM_ORDER = { -1, 0, 1, 2, 3, 4, 5 }
local function MapArgs()
	local function off() return DB().map.style == "blizzard" end
	local function noMarkers() return off() or not DB().map.markers end
	local function B() return DB().map.buttons end
	local function noButtons() return off() or B().show == "never" end
	local function free() return B().side == "free" end
	local function noHeader() return off() or not (DB().map.zone or DB().map.clock or DB().map.difficulty) end
	-- A field of map.buttons with its own disabled rule.
	local function ButtonField(option, key, disabled)
		option.get = function() return B()[key] end
		option.set = function(_, value) B()[key] = value Changed() end
		option.disabled = disabled
		return option
	end
	return {
		intro = Note(1, "The game's own minimap in a SanctuaryUI setting, with markers on its rim for what lies off the map. Inside a dungeon the game hides positions from addons, so the markers and the trail rest there. Scroll the mouse wheel over the map to zoom."),
		style = Width(Select(2, "Style", "Parchment: Diablo III's torn sheet, a little see-through. Scrying globe: the map under glass in a forged ring. Borderless: no frame, the map's edge fades into the world. Blizzard's: the game's minimap, untouched (changing to it needs a reload).", "map", "style", {
			parchment = "Parchment",
			globe = "Scrying globe",
			fade = "Borderless",
			blizzard = "Blizzard's own",
		}, { "parchment", "globe", "fade", "blizzard" }), HALF),
		map = Tab(3, "Map", {
			look = Card(1, "Size", {
				size = Range(1, "Map size", nil, "map", "size", 120, 360, 2),
				scale = Range(2, "Scale", "Scales the map with its name, buttons and markers.", "map", "scale", 0.5, 2, 0.05, true),
				opacity = Range(3, "Map opacity", "How solid the map itself is. Lower, and the world shows through it. Inside buildings and in cities built as interiors (Ironforge, Stormwind's districts) the map is always solid: the game can only draw a floor plan that way.", "map", "opacity", 0.3, 1, 0.01, true),
			}, { disabled = off }),
			marks = Card(2, "Markers and trail", {
				markers = Toggle(1, "Rim markers", "A marker on the map's edge pointing at each thing that lies beyond it.", "map", "markers"),
				markerYards = Width({
					type = "toggle", order = 2, name = "Distance in yards", disabled = noMarkers,
					get = function() return DB().map.markerYards end,
					set = function(_, value) DB().map.markerYards = value Changed() end,
				}, HALF),
				party = Width({
					type = "toggle", order = 3, name = "Group members", desc = "Your party, in their class colours. Not shown in a raid.", disabled = noMarkers,
					get = function() return DB().map.party end,
					set = function(_, value) DB().map.party = value Changed() end,
				}, HALF),
				rangeYards = Width({
					type = "range", order = 3.5, name = "Within reach", desc = "A group member's distance turns green when they are within this many yards, on the minimap and the overlay. 0 for never.",
					min = 0, max = 100, step = 1,
					get = function() return DB().map.rangeYards end,
					set = function(_, value) DB().map.rangeYards = value Changed() end,
				}, HALF),
				raidCount = Width({
					type = "range", order = 3.7, name = "In a raid, the nearest", desc = "In a raid or battleground only this many of the nearest members are marked, on the minimap and the overlay, so the map is not buried. 0 for none. The ally ring has its own limit.",
					min = 0, max = 10, step = 1, disabled = function() return noMarkers() or not DB().map.party end,
					get = function() return DB().map.raidCount end,
					set = function(_, value) DB().map.raidCount = value Changed() end,
				}, HALF),
				pings = Width({
					type = "toggle", order = 3.8, name = "Pings", disabled = noMarkers,
					desc = "When someone in your group clicks their minimap: a ripple at the spot for a few seconds, and a marker on the rim with the distance when the spot lies off your map. The game does not tell addons who pinged. /sanctuary map ping shows one.",
					get = function() return DB().map.pings end,
					set = function(_, value) DB().map.pings = value Changed() end,
				}, HALF),
				quests = Width({
					type = "toggle", order = 4, name = "Quests", desc = "The nearest quests the zone map shows for you.", disabled = noMarkers,
					get = function() return DB().map.quests end,
					set = function(_, value) DB().map.quests = value Changed() end,
				}, HALF),
				trail = Toggle(5, "Trail", "A dotted line where you have walked, fading with distance. Also drawn on the overlay map.", "map", "trail"),
				trailLength = Range(6, "Trail length", "In yards.", "map", "trailLength", 50, 1500, 50),
				deathView = Toggle(7, "Death view", "While you are dead: a cold wash over the map and a gold line to your corpse, with its distance. On the overlay map too.", "map", "deathView"),
			}, { disabled = off }),
			zoom = Card(2.5, "Zoom", {
				autoZoom = Toggle(1, "Zoom by itself", "The map keeps a zoom for each way of getting about and changes to it as you mount up, step into a building or enter a city. Zoom with the mouse wheel and it remembers that for where you are.", "map", "autoZoom"),
				note = Note(2, "0 is the widest view, 5 the tightest. \"As you leave it\" takes whatever zoom is in use the first time."),
				foot = Width(Select(3, "On foot", nil, "map.zoom", "foot", ZOOMS, ZOOM_ORDER), THIRD),
				mounted = Width(Select(4, "Riding or flying", nil, "map.zoom", "mounted", ZOOMS, ZOOM_ORDER), THIRD),
				indoors = Width(Select(5, "Inside a building", nil, "map.zoom", "indoors", ZOOMS, ZOOM_ORDER), THIRD),
				city = Width(Select(6, "In a city", "Cities built as interiors: Ironforge, Stormwind's districts.", "map.zoom", "city", ZOOMS, ZOOM_ORDER), THIRD),
			}, { disabled = function() return off() end }),
			place = PositionCard(3, "Top right by default. " .. UNLOCK, function() ns.Map.ResetPosition() end, function() return not DB().map.moved end, "map"),
		}),
		buttons = Tab(4, "Buttons", {
			intro = Note(1, "Mail, tracking, the calendar and the drawer of addon buttons, or other addons' buttons round the map."),
			shown = Card(2, "Shown", {
				show = Width(ButtonField({
					type = "select", order = 1, name = "When",
					desc = "These buttons and other addons' buttons alike. On mouseover: out of sight until the mouse is on the map or on the buttons. They stay up while frames are unlocked.",
					values = { always = "Always", hover = "On mouseover", never = "Never" }, sorting = { "always", "hover", "never" },
				}, "show", off), HALF),
				mail = Third(ButtonField({ type = "toggle", order = 2, name = "Mail", desc = "Only while you have mail waiting." }, "mail", noButtons)),
				tracking = Third(ButtonField({ type = "toggle", order = 3, name = "Tracking", desc = "Opens the game's tracking menu." }, "tracking", noButtons)),
				calendar = Third(ButtonField({ type = "toggle", order = 4, name = "Calendar", desc = "Click for the calendar, right-click for the stopwatch and alarm." }, "calendar", noButtons)),
				queue = Third(ButtonField({ type = "toggle", order = 4.5, name = "Queue eye", desc = "While you are queued for a battleground or a dungeon, the game's queue eye sits here: hover it for the wait, click it to leave or enter. It stays in view even when the buttons show on mouseover. Off, it goes back where the game puts it." }, "queue", noButtons)),
				drawer = Width({
					type = "toggle", order = 5, name = "Gather addon buttons", disabled = off,
					desc = "Other addons' minimap buttons leave the map's rim for one button that opens on hover. Off, they sit round the map's edge instead, fitted to its shape, and can be dragged along it: see Addon buttons on the rim. Either way they follow When above.",
					get = function() return DB().map.drawer end,
					set = function(_, value) DB().map.drawer = value Changed() end,
				}, HALF),
			}),
			rim = Card(2.5, "Addon buttons on the rim", {
				note = Note(1, "Drag a button round the map to pin it to that spot; the others run on from the start and close up round it. They follow the style's shape: the parchment's square, the globe's ring, the borderless map's edge."),
				start = Select(3, "Start at", "Where the first button that has not been dragged sits.", "map.rim", "start", {
					[90] = "Top", [45] = "Top right", [0] = "Right", [315] = "Bottom right",
					[270] = "Bottom", [225] = "Bottom left", [180] = "Left", [135] = "Top left",
				}, { 90, 45, 0, 315, 270, 225, 180, 135 }),
				clockwise = Third(Toggle(4, "Run clockwise", "The way the others run from the start.", "map.rim", "clockwise")),
				scale = Range(5, "Button size", nil, "map.rim", "scale", 0.5, 1.5, 0.05, true),
				distance = Range(6, "In or out", "Moves the line they sit on toward the map's middle or away from it.", "map.rim", "distance", -40, 40, 1),
				gap = Range(7, "Spacing", nil, "map.rim", "gap", 0, 20, 1),
				reset = {
					type = "execute", order = 8, name = "Forget dragged spots", func = function() ns.Map.ResetRim() end,
					disabled = function() return next(DB().map.rim.pos) == nil end,
				},
			}, { hidden = function() return DB().map.drawer end, disabled = noButtons }),
			where = Card(3, "Place", {
				side = Width(ButtonField({
					type = "select", order = 1, name = "Where",
					desc = "Beside the map, or Anywhere: then they get a mover of their own while frames are unlocked.",
					values = { below = "Below the map", above = "Above the map", left = "Left of the map", right = "Right of the map", free = "Anywhere" },
					sorting = { "below", "above", "left", "right", "free" },
				}, "side", noButtons), THIRD),
				align = Width(ButtonField({
					type = "select", order = 2, name = "Along that side",
					desc = "Where along the map's edge they sit. Start is the left of a row or the top of a column. The style's own: to the right on the Parchment, centred otherwise.",
					values = { style = "The style's own", start = "Start", center = "Middle", ["end"] = "End" }, sorting = { "style", "start", "center", "end" },
				}, "align", function() return noButtons() or free() end), THIRD),
				vertical = Third(ButtonField({ type = "toggle", order = 3, name = "In a column", desc = "For Anywhere: stacked rather than in a row." }, "vertical",
					function() return noButtons() or not free() end)),
				x = Width(ButtonField({ type = "range", order = 4, name = "Nudge across", min = -200, max = 200, step = 1 }, "x",
					function() return noButtons() or free() end), THIRD),
				y = Width(ButtonField({ type = "range", order = 5, name = "Nudge up", min = -200, max = 200, step = 1 }, "y",
					function() return noButtons() or free() end), THIRD),
				reset = {
					type = "execute", order = 6, name = "Reset place", func = function() ns.Map.ResetButtons() end,
					disabled = function() local b = B() return noButtons() or (not b.moved and b.x == 0 and b.y == 0) end,
				},
			}),
			size = Card(4, "Size", {
				size = Width(ButtonField({ type = "range", order = 1, name = "Button size", min = 14, max = 56, step = 1 }, "size", noButtons), THIRD),
				gap = Width(ButtonField({ type = "range", order = 2, name = "Spacing", min = 0, max = 24, step = 1 }, "gap", noButtons), THIRD),
			}),
		}),
		header = Tab(5, "Name and time", {
			shown = Card(1, "Shown", {
				zone = Toggle(1, "Place name", nil, "map", "zone"),
				clock = Toggle(2, "Time", "With the zone's name beside it when the place name is a part of the zone.", "map", "clock"),
				difficulty = Toggle(3, "Instance difficulty", "Inside a dungeon or raid: its difficulty and size, on the time's line.", "map", "difficulty"),
			}, { disabled = off }),
			where = Card(2, "Place and size", {
				headerPlace = Width({
					type = "select", order = 1, name = "Where", disabled = noHeader,
					desc = "The style's own: above the map, or on the plaque under the Scrying globe.",
					values = { style = "The style's own", above = "Above the map", below = "Below the map" }, sorting = { "style", "above", "below" },
					get = function() return DB().map.headerPlace end,
					set = function(_, value) DB().map.headerPlace = value Changed() end,
				}, THIRD),
				headerAlign = Width({
					type = "select", order = 2, name = "Aligned", disabled = noHeader,
					desc = "The style's own: to the right on the Parchment, centred otherwise. The globe's plaque is always centred.",
					values = { style = "The style's own", left = "Left", center = "Centre", right = "Right" }, sorting = { "style", "left", "center", "right" },
					get = function() return DB().map.headerAlign end,
					set = function(_, value) DB().map.headerAlign = value Changed() end,
				}, THIRD),
				headerScale = Width({
					type = "range", order = 3, name = "Text size", disabled = noHeader, min = 0.6, max = 2.5, step = 0.05, isPercent = true,
					get = function() return DB().map.headerScale end,
					set = function(_, value) DB().map.headerScale = value Changed() end,
				}, THIRD),
			}),
		}),
	}
end

local function AllyRingArgs()
	local function off() return not DB().allyRing.enabled end
	-- Your own totem settings only for characters that know a totem.
	local function ShamanOnly(option)
		option.hidden = function() return not (ns.Totem and ns.Totem.Knows and ns.Totem.Knows()) end
		return option
	end
	return {
		intro = Note(1, "Your group around your character, in your field of view: each ally a pip in their class colour at their true bearing (up is the way you face), nearer the middle the nearer they are, with the distance under it. Allies inside the dashed circle are within reach, and their number turns green. Inside a dungeon the game hides positions from addons, so the ring rests there."),
		enabled = Toggle(2, "Enabled", nil, "allyRing", "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "Four stand-in allies drifting round the ring, to place and size it without a group. Also /sanctuary ring.",
			get = function() return ns.AllyRing.preview and true or false end,
			set = function(_, value) ns.AllyRing.SetPreview(value) end,
		}, HALF),
		when = Tab(4, "Shown", {
			show = Width(Select(1, "When", nil, "allyRing", "show", {
				pvp = "In PvP: flagged, or in a battleground",
				combat = "In combat",
				group = "Whenever you are in a group",
			}, { "pvp", "combat", "group" }), HALF),
			maxYards = Range(2, "Farthest ally shown", "In yards. Allies beyond this are left off the ring.", "allyRing", "maxYards", 20, 200, 5),
			reach = Width({
				type = "range", order = 3, name = "Within reach", desc = "The dashed circle, and the distance at which an ally's number turns green. Shared with the minimap and the overlay map.",
				min = 0, max = 100, step = 1,
				get = function() return DB().map.rangeYards end,
				set = function(_, value) DB().map.rangeYards = value Changed() end,
			}, THIRD),
		}, { disabled = off }),
		look = Tab(5, "Look", {
			radius = Width({
				type = "range", order = 1, name = "Scale", desc = "How far the ring spreads: the farthest allies and totems sit at its edge.",
				min = 0.4, max = 2.2, step = 0.05, isPercent = true,
				get = function() return DB().allyRing.radius / 230 end,
				set = function(_, value) DB().allyRing.radius = math.floor(value * 230 + 0.5) Changed() end,
			}, THIRD),
			inner = Width({
				type = "range", order = 2, name = "Clear middle", desc = "How far from the middle the nearest allies sit, so they don't cover your character. Not used while Your dot is on: then everything is drawn true to you in the middle.",
				min = 0, max = 200, step = 5, disabled = function() return off() or DB().allyRing.selfDot end,
				get = function() return DB().allyRing.inner end,
				set = function(_, value) DB().allyRing.inner = value Changed() end,
			}, THIRD),
			iconSize = Range(3, "Size", "Pips, totem icons and the dots that mark who a totem reaches.", "allyRing", "iconSize", 0.5, 2.5, 0.05, true),
			opacity = Range(4, "Opacity", nil, "allyRing", "opacity", 0.2, 1, 0.01, true),
			offsetY = Width({
				type = "range", order = 5, name = "Up or down", desc = "Moves the ring off the middle of the screen, to sit on your character. Not used once you have dragged the ring somewhere.",
				min = -400, max = 400, step = 5, disabled = function() return off() or DB().allyRing.moved end,
				get = function() return DB().allyRing.offsetY end,
				set = function(_, value) DB().allyRing.offsetY = value Changed() end,
			}, THIRD),
			circle = Third(Toggle(6, "Reach circle", nil, "allyRing", "circle")),
			names = Third(Toggle(7, "Names", nil, "allyRing", "names")),
			target = Third(Toggle(8, "Targeted member", "A pale gold halo round the pip of the group member you have targeted. Only group members can be marked: the game gives addons no position for an enemy or a stranger.", "allyRing", "target")),
			selfDot = Third(Toggle(9, "Your dot", "A pip for you in the middle of the ring, with the same dots for the totems that reach you. While it shows, allies are drawn true to it too (the clear middle is set aside), so the whole ring measures from you the same way. Totems are always drawn true to the middle.", "allyRing", "selfDot")),
		}, { disabled = off }),
		totems = Tab(6, "Totems", {
			note = Note(1, "Each totem is pinned on the ring where it was dropped, with its time running out on the icon. The game gives addons no position for a totem, so the ring remembers the spot. A totem whose reach you are outside of turns grey. Other shamans' totems show only if they run SanctuaryUI: the game hides which spell a group member cast, so their addon tells yours. Not in dungeons or battlegrounds, where the game hides positions and refuses addon messages, and a reload forgets totems already down."),
			totems = ShamanOnly(Third(Toggle(2, "Show my totems", "Your totems also bring the ring up when you are alone.", "allyRing", "totems"))),
			shareTotems = ShamanOnly(Third(Toggle(3, "Share my totems", "Tell group members running SanctuaryUI where your totems are, over hidden addon messages.", "allyRing", "shareTotems"))),
			groupTotems = Third(Toggle(4, "Group members' totems", "Totems of group members running SanctuaryUI, drawn a little smaller.", "allyRing", "groupTotems")),
			totemReach = Third(Toggle(5, "Reach outline", "Each totem's reach, read from its spell's text, outlined in its element's colour, drawn true to the ring's scale. Allies inside it are within reach; near the middle, where the ring keeps your character clear, that is a close guide rather than exact. The icon itself turns grey when you are out of reach.", "allyRing", "totemReach")),
			totemMarks = Third(Toggle(6, "Covered allies", "A small dot in the element's colour by each ally's pip for every totem that reaches them, worked out from their true distance to the totem. Exact, where the outlines are a guide.", "allyRing", "totemMarks")),
		}, { disabled = off }),
		place = Tab(7, "Position", {
			place = PositionCard(1, "On the middle of the screen by default. While frames are unlocked the ring shows, with stand-ins if you have no group, and a handle at its middle to drag. " .. UNLOCK,
				function() ns.AllyRing.ResetPosition() end, function() local o = DB().allyRing return not o.moved and o.offsetY == 0 end, "allyRing"),
		}),
	}
end

local function OverlayArgs()
	local function off() return not DB().map.overlay.enabled end
	local function notInk() return off() or DB().map.overlay.mode ~= "ink" end
	return {
		intro = Note(1, "A see-through map across the middle of the screen, centred on you, that you keep playing through. It marks your group with their distance, your quests and the trail you have walked. Give it a key below; /sanctuary map also toggles it. Inside a dungeon the game gives addons no zone map, so it shows the enlarged minimap there."),
		enabled = Toggle(2, "Enabled", nil, "map.overlay", "enabled"),
		key = Width(KeyField(3, "Key", "SANCTUARYUIMAP"), HALF),
		how = Card(4, "How it opens", {
			hold = Toggle(1, "Only while the key is held", "Off: the key opens it and closes it.", "map.overlay", "hold"),
			mode = Width(Select(2, "Drawn from", "The zone's map: the whole zone within reach, ground you have explored brighter. The live minimap: the real minimap enlarged, which shows what the minimap shows (nodes, people) but only as far as it reaches.", "map.overlay", "mode", {
				ink = "The zone's map",
				live = "The live minimap",
			}, { "ink", "live" }), HALF),
			cityInk = Width({
				type = "toggle", order = 3, name = "Zone's map in cities and buildings",
				desc = "There the minimap is a coarse floor plan on solid black, which the game will not draw see-through. With this on, the live minimap gives way to the zone's map while you are in a city or a building.",
				disabled = function() return off() or DB().map.overlay.mode ~= "live" end,
				get = function() return DB().map.overlay.cityInk end,
				set = function(_, value) DB().map.overlay.cityInk = value Changed() end,
			}, 1),
		}, { disabled = off }),
		look = Card(5, "Look", {
			size = Range(1, "Size", "Of the screen's height.", "map.overlay", "size", 0.4, 1, 0.01, true),
			opacity = Range(2, "Opacity", nil, "map.overlay", "opacity", 0.15, 1, 0.01, true),
			offsetY = Range(3, "Up or down", "Moves the map's centre off the middle of the screen, to sit on your character.", "map.overlay", "offsetY", -300, 300, 5),
			look = Width({
				type = "select", order = 4, name = "Zone map look", disabled = notInk,
				desc = "Ghost: the map as pale light over the world, its dark paint gone. Painted: the zone's map art as it is.",
				values = { ghost = "Ghost", painted = "Painted" }, sorting = { "ghost", "painted" },
				get = function() return DB().map.overlay.look end,
				set = function(_, value) DB().map.overlay.look = value Changed() end,
			}, THIRD),
			reach = Width({
				type = "range", order = 5, name = "Reach", desc = "How many yards the zone map shows from edge to edge.", disabled = notInk,
				min = 200, max = 3000, step = 50,
				get = function() return DB().map.overlay.reach end,
				set = function(_, value) DB().map.overlay.reach = value Changed() end,
			}, THIRD),
		}, { disabled = off }),
		marks = Card(6, "Marks", {
			names = Toggle(1, "Names", "The name beside each mark, over its distance.", "map.overlay", "names"),
			tether = Range(2, "Thread to stragglers", "A thread from you to any group member at least this many yards away. 0 for none.", "map.overlay", "tether", 0, 500, 10),
			note = Note(3, "Which things are marked, and the trail, are set on the Minimap page."),
		}, { disabled = off }),
	}
end

local function MeterArgs()
	local views, viewOrder = {}, {}
	for _, v in ipairs(ns.Meter.VIEWS) do
		views[v.key] = v.label
		viewOrder[#viewOrder + 1] = v.key
	end
	return {
		intro = Note(1, "The game's own damage and healing tallies on forged rails. Left-click the title to choose what is shown, right-click it to choose the fight. In combat the game hides the numbers from addons: the rails still draw them, but shares and the verdict appear half a second after the fight, and a player's abilities open with a click once it is over."),
		missing = {
			type = "description", order = 1.5, fontSize = "medium",
			name = "|cffff6060This client has no damage meter data for addons, so the meter can't run.|r",
			hidden = function() return ns.Meter.Supported() end,
		},
		enabled = Toggle(2, "Enabled", nil, "meter", "enabled"),
		preview = Width({
			type = "toggle", order = 3, name = "Preview",
			desc = "Show a made-up five-player fight on the rails, to judge a style without fighting. Also shown while frames are unlocked. Turns off when this window closes.",
			get = function() return ns.Meter.preview end,
			set = OwningFlag("meter", ns.Meter, function(_, value) ns.Meter.SetPreview(value) end),
		}, HALF),
		lookTab = Tab(4, "Look", {
			style = Card(1, "Style", {
				style = Select(1, "Style", "Red glass header: the stained glass strip, nothing behind the rails. Glass and shadow: the same with a dark panel behind, for bright scenery. Red plaque: D3's red button plate as the title.", "meter", "style", ns.Meter.STYLES, ns.Meter.STYLE_ORDER),
				panelAlpha = Range(5, "Panel darkness", "For the Glass and shadow style.", "meter", "panelAlpha", 0.2, 1, 0.02, true),
			}),
			size = Card(2, "Size", {
				scale = Range(2, "Scale", nil, "meter", "scale", 0.5, 2.5, 0.05, true),
				width = Range(3, "Rail length", nil, "meter", "width", 360, 900, 10),
				railHeight = Range(3.2, "Rail height", "How tall each rail is. The text grows and shrinks with it.", "meter", "railHeight", 30, 100, 2),
				rows = Range(4, "Rails", "How many players are listed. The mouse wheel scrolls a longer list.", "meter", "rows", 3, 20, 1),
			}),
			text = Card(3, "Text", {
				font = Select(3.6, "Text font", "The names and numbers on the rails. Body font follows Options > Fonts; pick any other face to set the meter apart.", "meter", "font", TEXT_FONTS, TEXT_FONT_ORDER),
				titleFont = Select(3.8, "Title font", "The title strip: what is shown and the fight's clock.", "meter", "titleFont", TEXT_FONTS, TEXT_FONT_ORDER),
				textScale = Range(3.4, "Text size", "The text on the rails, on top of what the rail height gives it.", "meter", "textScale", 0.6, 1.6, 0.05, true),
			}),
			place = PositionCard(4, "On the right edge of the screen by default. " .. UNLOCK, function() ns.Meter.ResetPosition() end, function() return not DB().meter.moved end, "meter"),
		}),
		showsTab = Tab(5, "Shows", {
			shows = Card(1, "Shows", {
				view = Select(1, "Showing", nil, "meter", "view", views, viewOrder),
				show = Select(2, "Visible", nil, "meter", "show", {
					always = "Always",
					combat = "Only in combat",
					group = "Only in a group",
				}, { "always", "combat", "group" }),
				names = Select(2.5, "Player names", "Characters here have a first and a last name. In combat the game hides names from addons, so other players show their first name alone until the fight ends (cut by narrowing the text, so a very long first name may lose its end); the initials appear once it is over.", "meter", "names", {
					first = "First name only",
					firstInitial = "First name, last initial",
					initialLast = "First initial, last name",
					full = "First and last",
				}, { "first", "firstInitial", "initialLast", "full" }),
			}),
			rails = Card(2, "On the rails", {
				ranks = Toggle(3, "Place numbers", "A numbered stud left of each rail.", "meter", "ranks"),
				goldLeader = Toggle(4, "Gold rail for first place", nil, "meter", "goldLeader"),
				pinSelf = Toggle(5, "Always list me", "When the list runs past you, the last rail shows you with your real place.", "meter", "pinSelf"),
				headers = Toggle(5.5, "Column headings", "Small labels over the numbers: per second, total, and share once a fight is over.", "meter", "headers"),
				verdict = Toggle(6, "Verdict after a fight", "A line under the list when a fight ends: where you placed in damage and by how much.", "meter", "verdict"),
			}),
		}),
		gloryTab = Tab(6, "Competition", {
			glory = Card(1, "Competition", {
				note = Note(1, "Private surprises: only you see and hear them, nothing is said to your group. /sanctuary meter glory plays them all once."),
				glory = Toggle(2, "Enabled", nil, "meter", "glory"),
				test = Width({ type = "execute", order = 3, name = "Play them all", func = function() ns.MeterGlory.Test() end }, HALF),
			}),
			fight = Card(2, "In a fight", {
				gloryLead = Toggle(4, "Lead changes in a fight", "When you take the lead in damage your rail flashes and a line says so; when someone passes you, their name is shown. The lead counts from six seconds into a fight.", "meter", "gloryLead"),
				gloryGroupOnly = Toggle(5, "Only in a group", "Off, strangers hitting your enemy in the open world count as rivals for the lead too.", "meter", "gloryGroupOnly"),
				gloryStatues = Toggle(6, "Statue eyes", "The console angel's eyes glow while you lead; the gargoyle's flare when you lose it.", "meter", "gloryStatues"),
				gloryStreakRail = Toggle(8, "Molten rail on a streak", "Your rail turns molten while you have topped three or more group fights in a row.", "meter", "gloryStreakRail"),
			}),
			after = Card(3, "After a fight", {
				gloryBanners = Toggle(7, "Lines after a fight", "Top damage in a group fight, a streak of fights on top (3, 5, then every 5), and a new personal best: your damage per second on the same boss, or in a solo or group fight of 30 seconds or more.", "meter", "gloryBanners"),
				gloryAwards = Toggle(9, "Run awards in chat", "On leaving a dungeon or raid, who led each tally over the run, printed in your chat only. The Run Report shows them too. /sanctuary meter awards shows them early.", "meter", "gloryAwards"),
			}),
			lines = Card(4, "The lines", {
				gloryScale = Range(11, "Text size", "The lines that appear beside the meter.", "meter", "gloryScale", 0.6, 1.8, 0.05, true),
				gloryPlace = Select(11.5, "Where", "The lines sit against the meter, never in the middle of the screen.", "meter", "gloryPlace", {
					auto = "Above the meter (below near the top)",
					above = "Above the meter",
					below = "Below the meter",
				}, { "auto", "above", "below" }),
				glorySounds = Toggle(10, "Sounds", "A short sound with each line. Off by default.", "meter", "glorySounds"),
			}),
			rival = Card(5, "Rival", {
				rival = Width({
					type = "input", order = 12, name = "Rival",
					desc = "A player's name, first name or full. Each group fight you share adds to a win and loss tally under the meter. Changing the name starts the tally over.",
					get = function() return DB().meter.rival end,
					set = function(_, value)
						local name = (value or ""):match("^%s*(.-)%s*$")
						local old = DB().meter.rival or ""
						DB().meter.rival = name
						-- Enter on the same name (any case) keeps the tally; a new name starts it over.
						if name:lower() ~= old:lower() then ns.MeterHistory.ResetRival() end
					end,
				}, THIRD),
				tally = Note(13, function()
					local m = ns.MeterHistory.Store()
					if not m then return "" end
					local rival = DB().meter.rival
					local line = ("%d fights saved for this character. Streak: %d."):format(#m.fights, m.streak or 0)
					if rival and rival ~= "" then line = line .. (" Against %s: %d won, %d lost."):format(rival, m.rivalWins or 0, m.rivalLosses or 0) end
					return line
				end),
			}),
		}),
		fightsTab = Tab(7, "Fights", {
			data = Card(1, "Clearing", {
				note = Note(1, "The numbers are the game's. They only count while the game's own damage meter is turned on in its options. To stop Blizzard's window showing beside this one, set its Visibility to Hidden in Edit Mode."),
				reset = { type = "execute", order = 2, name = "Clear all fights", desc = "Clears the game's own tallies. Saved fights and records stay.", func = function() ns.Meter.Reset() end },
				groupReset = Select(2.5, "Clear when your group changes", "On joining or leaving a group, clear the game's tallies so the last fight's players and verdict don't linger. Waits until a fight is over. Saved fights and records stay.", "meter", "groupReset", {
					never = "Never",
					ask = "Ask",
					always = "Always",
				}, { "never", "ask", "always" }),
			}),
			saved = Card(2, "Saved fights", {
				history = Toggle(3, "Save fights", "Keep each fight, per character, for the analysis window, records, streaks and awards.", "meter", "history"),
				historyKeep = {
					type = "range", order = 3.5, name = "Fights kept", min = 10, max = 250, step = 10, width = "relative", relWidth = THIRD,
					desc = "How many saved fights each character keeps. The oldest are dropped first; lowering this drops them straight away. Personal bests, the streak and the rival tally are kept apart and stay.",
					get = function() return DB().meter.historyKeep end,
					set = function(_, value)
						DB().meter.historyKeep = value
						ns.MeterHistory.Trim()
					end,
				},
				forget = { type = "execute", order = 4, name = "Forget saved fights", desc = "Deletes this character's saved fights, personal bests, streak and rival tally.", confirm = true, func = function() ns.MeterHistory.Clear() end },
			}),
			runs = Card(2.5, "Run report", (function()
			-- RunReport.lua is a new file: until the game is restarted it isn't loaded.
			local function Run(name)
				return function()
					if ns.RunReport and ns.RunReport[name] then
						ns.RunReport[name]()
					else
						ns.Print("the run report loads after a full restart of the game (a new file).")
					end
				end
			end
			return {
				note = Note(1, "One dungeon or raid visit, page by page: the bosses and every attempt, each pull on a timeline, any player's abilities, every death with the blow that killed, and your past runs. Built from saved fights, so Save fights must be on. Also opened by the crossed swords on the meter's title, or /sanctuary meter run."),
				open = Width({ type = "execute", order = 2, name = "Open the last run", func = Run("Open") }, THIRD),
				preview = Width({ type = "execute", order = 2.5, name = "Preview", desc = "The report with a made-up Deadmines run and four before it, to see every page without a dungeon.", func = Run("Preview") }, THIRD),
				bannerTest = Width({ type = "execute", order = 2.7, name = "Show the banner", desc = "The line that waits beside the meter when a run ends, with made-up numbers.", func = Run("PreviewBanner") }, THIRD),
				runBanner = Toggle(3, "Banner when a run ends", "When the dungeon's final boss dies (or, failing that, when you leave), \"Run complete\" with a Report button comes up at the top of the screen and waits until you click it or start the next pull. Nothing opens by itself. Unlock frames to move it.", "meter", "runBanner"),
				runSound = Toggle(3.2, "Chime with it", "One sound as the banner comes up, even with the meter's other sounds off.", "meter", "runSound"),
				runBannerScale = (function()
					local option = Range(3.4, "Banner size", nil, "meter", "runBannerScale", 0.5, 2, 0.05, true)
					local set = option.set
					option.set = function(...)
						set(...)
						if ns.RunReport and ns.RunReport.PlaceBanner then ns.RunReport.PlaceBanner() end
					end
					return option
				end)(),
				runScale = (function()
					local option = Range(4, "Window scale", "The whole window, text included.", "meter", "runScale", 0.5, 1.6, 0.05, true)
					local set = option.set
					option.set = function(...)
						set(...)
						if ns.RunReport then ns.RunReport.Relayout() end
					end
					return option
				end)(),
				runsKeep = {
					type = "range", order = 5, name = "Runs kept", min = 5, max = 50, step = 1, width = "relative", relWidth = THIRD,
					desc = "How many runs each character keeps for the report and its Past runs page. Kept apart from saved fights, so a long raid stays whole.",
					get = function() return DB().meter.runsKeep end,
					set = function(_, value)
						DB().meter.runsKeep = value
						ns.MeterHistory.TrimRuns()
					end,
				},
				place = Width({ type = "execute", order = 6, name = "Reset position", desc = "Drag the report by its header to move it. This puts it back in the middle.", func = Run("ResetPosition") }, THIRD),
				bannerPlace = Width({ type = "execute", order = 6.5, name = "Reset banner position", desc = "Unlock frames to drag the banner. This puts it back at the top of the screen.", func = Run("ResetBannerPosition") }, THIRD),
			}
			end)()),
			analysis = Card(3, "Analysis window", {
				note = Note(1, "Every fight the game still remembers, everyone in it side by side, and each player's abilities. Out of combat only. Also opened by shift-clicking the meter's title, or from its menus."),
				open = { type = "execute", order = 2, name = "Open analysis", func = function() ns.MeterAnalysis.Open() end },
				scale = (function()
					local option = Range(3, "Window scale", "The whole window, text included.", "meter", "analysisScale", 0.5, 1.6, 0.05, true)
					local set = option.set
					option.set = function(...)
						set(...)
						-- Only Open reads the scale, so an open window is opened again to take it.
						if ns.MeterAnalysis.IsOpen() then ns.MeterAnalysis.Open() end
					end
					return option
				end)(),
				shape = {
					type = "execute", order = 4, name = "Reset size and panes",
					desc = "Drag the window's bottom right corner to resize it, and the lines between its three panes to give one more room. This puts them back.",
					func = function()
						DB().meter.analysis = { w = 2200, h = 1080, left = 360, mid = 1010 }
						if ns.MeterAnalysis.IsOpen() then ns.MeterAnalysis.Open() end
					end,
				},
			}),
		}),
	}
end

local function PageLabel(page, n)
	local users = ns.ActionBar.PageUsers(page, n)
	if #users > 0 then
		return ("Page %d (%s)"):format(page, table.concat(users, ", "))
	end
	return "Page " .. page
end

-- The main bar's last 3 buttons are too few for the console's twelve sockets.
local function OffersMainButtons(n)
	return not (n and DB().rows[n].docked)
end

local function SourceValues(n)
	local values = {}
	if OffersMainButtons(n) then
		values.main = "Main bar's last 3 buttons"
	end
	for _, page in ipairs(ns.ActionBar.PAGE_LIST) do
		values[page] = PageLabel(page, n)
	end
	return values
end

local function SourceOrder(n)
	local order = {}
	if OffersMainButtons(n) then
		order[1] = "main"
	end
	for _, page in ipairs(ns.ActionBar.PAGE_LIST) do
		order[#order + 1] = page
	end
	return order
end

-- A bar setting that only applies outside the console.
local function Undocked(n, option)
	option.disabled = function() return DB().rows[n].docked end
	return option
end

-- Bars > Bar n: this bar's own page for each stance or form. Nil for classes without any.
local function RowFormGroup(n)
	local _, class = UnitClass("player")
	local map = ns.ActionBar.CLASS_PAGES[class]
	if not map then return nil end
	local opt = function() return DB().rows[n] end
	local pages = ns.ActionBar.PAGE_LIST
	local args = {
		follow = {
			type = "toggle",
			order = 1,
			name = "Change with stance or form",
			desc = "This bar shows another action page in each form you pick. Each page holds its own spells: shift, then drag spells onto the bar.",
			width = "full",
			get = function() return opt().followForms end,
			set = function(_, value)
				opt().followForms = value
				Changed()
			end,
		},
		clashes = {
			type = "description",
			order = 50,
			name = function()
				return "|cffff8a60Shared pages:|r " .. table.concat(ns.ActionBar.RowFormClashes(n), "; ") .. ". Spells changed in one place change in the other."
			end,
			hidden = function() return #ns.ActionBar.RowFormClashes(n) == 0 end,
		},
	}
	for i, form in ipairs(map) do
		local key = class .. "." .. form.key
		local stay = form.sameAs and ("Same as " .. form.sameAs) or "Stay on this bar's page"
		local sorting = { 0 }
		for _, page in ipairs(pages) do
			sorting[#sorting + 1] = page
		end
		args[form.key] = {
			type = "select",
			order = 1 + i,
			name = form.label,
			width = "relative",
			relWidth = THIRD,
			values = function()
				local values = { [0] = stay }
				for _, page in ipairs(pages) do
					values[page] = PageLabel(page, n)
				end
				return values
			end,
			sorting = sorting,
			disabled = function() return not opt().followForms end,
			get = function() return tonumber(opt().formPages[key]) or 0 end,
			set = function(_, value)
				opt().formPages[key] = value ~= 0 and value or nil
				Changed()
			end,
		}
	end
	return {
		type = "group",
		inline = true,
		order = 4,
		name = Gold("Stances and forms"),
		hidden = function() return opt().source == "main" end,
		args = args,
	}
end

local function RowGroup(n, order)
	local path = "rows." .. n
	local opt = function() return DB().rows[n] end
	local source = Width(Select(1, "Spells from", "WoW keeps your spells on numbered pages of 12 buttons. Pick which page this bar shows. Two bars on the same page show the same spells. Pages 3-6 and 13-15 use the keys set for Blizzard's action bars in Key Bindings; for other pages, set keys with hover-binding.", path, "source", function() return SourceValues(n) end, function() return SourceOrder(n) end), HALF)
	source.get = function()
		local value = opt().source
		return value == "main" and "main" or tonumber(value)
	end
	return {
		type = "group",
		order = order,
		-- Bars that are off read dimmed on the tabs, so the ones in use stand out.
		name = function()
			return opt().enabled and ("Bar " .. n) or ("|cff808080Bar " .. n .. "|r")
		end,
		args = {
			enabled = Toggle(1, "Enabled", nil, path, "enabled"),
			docked = (function()
				local option = Toggle(2, "In the console", "Set this bar into the console: a row of twelve stone sockets between the globes, with the XP rail and the centre skull lifted to sit on top. Up to three bars, stacked in bar order. In the console the bar fills all twelve sockets, so a bar on the main bar's last 3 buttons moves to a free action page and takes its spells and keys with it. Size, spacing and position below don't apply while it's in the console.", path, "docked")
				option.set = function(_, value)
					opt().docked = value
					if value then
						local page = ns.ActionBar.LeaveMainSource(n)
						if page then
							ns.Print(("bar %d now shows action page %d, so all twelve console sockets take spells"):format(n, page))
						end
					end
					Changed()
				end
				return option
			end)(),
			spells = Card(3, "Spells", {
				source = source,
				-- The main bar has 12 actions and the console holds 9, so a main-bar row has at most
				-- 3. Two sliders so the range matches the source.
				count = Width({
					type = "range",
					order = 2,
					name = "Buttons",
					min = 1,
					max = 12,
					step = 1,
					get = function() return ns.ActionBar.RowSpec(n).count end,
					set = function(_, value)
						opt().count = value
						Changed()
					end,
					disabled = function() return ns.ActionBar.DockIndex(n) ~= nil end,
					hidden = function() return opt().source == "main" end,
				}, THIRD),
				countMain = Width({
					type = "range",
					order = 2,
					name = "Buttons",
					min = 1,
					max = 3,
					step = 1,
					get = function() return ns.ActionBar.RowSpec(n).count end,
					set = function(_, value)
						opt().count = value
						Changed()
					end,
					hidden = function() return opt().source ~= "main" end,
				}, THIRD),
				countNote = {
					type = "description",
					order = 3,
					name = Muted("The console shows the main bar's first 9 buttons, so these are the 3 left over. They change along with the main bar. Pick a page for a full 12-button bar."),
					hidden = function() return opt().source ~= "main" end,
				},
				countDocked = {
					type = "description",
					order = 4,
					name = Muted("In the console this bar fills all twelve sockets."),
					hidden = function() return not ns.ActionBar.DockIndex(n) end,
				},
			}),
			forms = RowFormGroup(n),
			size = Card(5, "Size and spacing", {
				scale = Undocked(n, Range(1, "Button size", "Relative to a main-bar socket.", path, "scale", 0.5, 1.2, 0.01, true)),
				spacing = Undocked(n, Range(2, "Spacing", nil, path, "spacing", 0, 20, 1)),
				perLine = Undocked(n, Range(3, "Buttons per line", "Wrap the bar into a grid. 1 makes it vertical.", path, "perLine", 1, 12, 1)),
			}),
			show = Card(6, "Visibility", {
				visibility = Select(1, "Show", nil, path, "visibility", VISIBILITY),
				alpha = Range(2, "Opacity", nil, path, "alpha", 0, 1, 0.05, true),
				mouseover = Width(Toggle(3, "Show on mouseover only", "Invisible until the mouse is over the bar.", path, "mouseover"), THIRD),
				custom = (function()
					local get, set = Field(path, "custom")
					return {
						type = "input",
						order = 4,
						name = "Custom conditional",
						desc = "A macro conditional, e.g. [combat][mod:shift] show; hide",
						width = "full",
						get = get,
						set = set,
						hidden = function() return opt().visibility ~= "custom" end,
					}
				end)(),
			}),
			place = PositionCard(7, function()
				if opt().docked then
					return ns.ActionBar.DockIndex(n) and "In the console." or "In the console, but three bars are there already: this one stacks above."
				end
				if opt().moved then
					return "Moved: this bar keeps its own position."
				end
				return "Stacked above the console. " .. UNLOCK
			end, function() ns.ActionBar.ResetRowPosition(n) end, function() return not opt().moved or opt().docked end, "bar" .. n),
		},
	}
end

---------------------------------------------------------------------------
-- Paging

-- Main bar: the console's sockets and what swaps its page.
local function MainBarArgs()
	local path = "paging"
	local args = {
		sockets = Card(1, "Sockets", {
			iconSize = Range(1, "Icon size", "Skill icons in the console's sockets, docked bars included. Below 100% they sit centred in the socket with its stone around them; the console keeps its size.", nil, "iconSize", 0.6, 1, 0.01, true),
		}),
		paging = Card(2, "Paging", {
			note = Note(1, "Swaps the main bar, and bars set to follow it, to another action page. Page numbers follow Blizzard's action pages."),
			possess = Toggle(2, "Vehicle, possess and override bars", "Swap to the vehicle or possess bar when one is active.", path, "possess"),
			barPaging = Toggle(3, "Action bar paging", "Follow Blizzard's bar page (Shift + number, Shift + mouse wheel).", path, "barPaging"),
			stances = Toggle(4, "Stance and form pages", nil, path, "stances"),
		}),
		mods = Card(4, "Modifier pages (0 = off)", {
			ctrl = Range(1, "Ctrl page", nil, path, "ctrl", 0, 10, 1),
			alt = Range(2, "Alt page", nil, path, "alt", 0, 10, 1),
			shift = Range(3, "Shift page", nil, path, "shift", 0, 10, 1),
		}),
		adv = Card(5, "Advanced", {
			custom = (function()
				local get, set = Field(path, "custom")
				return {
					type = "input",
					order = 1,
					name = "Custom page conditional",
					desc = "Replaces everything above, e.g. [mod:ctrl]2;[bonusbar:1]7;0. Leave empty to use the settings above.",
					width = "full",
					multiline = 2,
					get = get,
					set = set,
				}
			end)(),
			current = {
				type = "description",
				order = 2,
				name = function() return Gold("In use:") .. " " .. ns.ActionBar.PageDriver() end,
			},
		}),
	}
	local _, class = UnitClass("player")
	local map = ns.ActionBar.CLASS_PAGES[class]
	if map then
		args.forms = Card(3, "Forms", {})
		for i, entry in ipairs(map) do
			local key = class .. "." .. entry.key
			args.forms.args[entry.key] = Width({
				type = "toggle",
				order = i,
				name = ("%s (page %d)"):format(entry.label, entry.page),
				get = function() return DB().paging.forms[key] end,
				set = function(_, value)
					DB().paging.forms[key] = value
					Changed()
				end,
				disabled = function() return not DB().paging.stances end,
			}, HALF)
		end
	end
	return args
end

---------------------------------------------------------------------------

-- The tree says what you're setting up, grouped by where it is on screen; tabs and cards on
-- a page split it by aspect. Settings keep their saved names wherever a page puts them.
-- The Target and Focus pages: one layout (TargetPlate.lua builds both frames), for the settings
-- ns.DB()[K] and the frame's module M.
local function UnitPlatePage(K, M, order, title, intro, placeNote)
	local WHO = title:lower() -- "target" or "focus", in the descriptions
	local TOT = "Target of " .. WHO
	-- Greys a target aura setting out while its buffs / debuffs are off.
	local function TargetAura(key, option)
		option.disabled = function() return not ns.DB()[K][key] end
		return option
	end

	-- A target of target option, greyed out while it's off.
	local function TotToggle(order, name, desc, key)
		local option = Toggle(order, name, desc, K, key)
		option.disabled = function() return DB()[K].tot == false end
		return option
	end
	-- A custom colour, shown while its mode select is on Custom.
	local function TargetRGB(order, modeKey, rgbKey, fallback, mode)
		return Width({
			type = "color", order = order, name = "Custom colour",
			hidden = function() return (mode and mode() or DB()[K][modeKey]) ~= "custom" end,
			get = function()
				local c = DB()[K][rgbKey] or fallback
				return c[1], c[2], c[3]
			end,
			set = function(_, r, g, b)
				DB()[K][rgbKey] = { r, g, b }
				Changed()
			end,
		}, THIRD)
	end
	local function NameColorMode()
		local t = DB()[K]
		return t.nameColor or (t.classColor == false and "rank" or "class")
	end

	-- A target text option, greyed out while that text is off.
	local function TargetText(key, option)
		option.disabled = function()
			local value = ns.DB()[K][key]
			return value == false or value == "none"
		end
		return option
	end

	local function StyledTarget()
		return (ns.DB()[K].style or "d3") ~= "d3"
	end

	local function AuraLayoutKey()
		local t = ns.DB()[K]
		for key, layout in pairs(AURA_LAYOUTS) do
			local match = true
			for field, value in pairs(layout) do
				if t[field] ~= value then
					match = false
					break
				end
			end
			if match then return key end
		end
		return "custom"
	end

	-- Beside the frame, "Align to" means top, middle or bottom, and icons run in columns.
	local function AuraSide(posKey)
		local pos = ns.DB()[K][posKey]
		return pos == "left" or pos == "right"
	end

	local function AuraAlignValues(posKey)
		return function()
			if AuraSide(posKey) then
				return { left = "Top", center = "Middle", right = "Bottom" }
			end
			return { left = "Left", center = "Centre", right = "Right" }
		end
	end

	return Page(order, title, {
		intro = Note(1, intro),
		enabled = Toggle(2, "Enabled", nil, K, "enabled"),
		preview = Width({
			type = "toggle",
			order = 3,
			name = "Preview",
			desc = "With no " .. WHO .. ", show a stand-in monster that cycles the normal, elite, rare and boss frames while its health drops, to judge the look in game.",
			get = function() return M.preview end,
			set = OwningFlag(K, M, function(_, value) M.SetPreview(value) end),
		}, HALF),
		frame = Tab(1, "Frame", {
			look = Card(1, "Style and size", {
				style = Select(1, "Style", "The look of the frame. Monster bar is D3's own enemy bar. The others are rendered for SanctuaryUI: a portrait socket, one health bar and a resource bar.", K, "style", TARGET_STYLES, TARGET_STYLE_ORDER),
				scale = Range(2, "Scale", "100% is D3's own size: the art one-to-one at 1080p, the same share of the screen at any resolution.", K, "scale", 0.5, 2, 0.05, true),
				width = Range(3, "Width", "Stretches the frame and bar between their ornaments; the portrait and the frame's ends keep their size.", K, "width", 0.6, 2.5, 0.05, true),
				height = Range(4, "Height", "Makes the health bar taller or shorter; the frame's lips and ornaments keep their size. In the other styles the portrait socket grows with it, and Bracket's ring stays round.", K, "height", 0.7, 3, 0.05, true),
				rankWidth = (function()
					local option = Select(5, "Width by rank", "D3 draws bosses far wider than ordinary monsters. Same frame width keeps the frame, the portrait and the target of target still as you change targets; same bar width keeps the health bar one length and lets the ornaments differ. Monster bar style only.", K, "rankWidth", { frame = "Same frame width", bar = "Same bar width", d3 = "Grows with rank (D3)" }, { "frame", "bar", "d3" })
					option.disabled = StyledTarget
					return option
				end)(),
			}),
			shows = Card(2, "Shows", {
				portrait = (function()
					local option = Toggle(1, title .. " portrait", "The " .. WHO .. "'s moving WoW portrait in a D3 hero portrait frame, left of the bar: silver for ordinary monsters, gold for elites and rares, the winged demon for bosses. The rendered styles always show it, in their own socket.", K, "portrait")
					option.disabled = StyledTarget
					return option
				end)(),
				cast = Toggle(2, "Cast bar", nil, K, "cast"),
				castPlace = (function()
					local option = Select(2.5, "Cast bar place", "In the health bar: a strip along the top of the health bar, opposite the resource along its bottom, with the spell's name and icon on the bar in place of the " .. WHO .. "'s name while it casts. A bar of its own: D3's thin bar under the frame (the other styles carry it in a groove or on a rail above).", K, "castPlace", { embed = "In the top of the health bar", bar = "A bar of its own" }, { "embed", "bar" })
					option.disabled = function() return not DB()[K].cast end
					return option
				end)(),
				power = Toggle(3, "Resource bar", "The " .. WHO .. "'s mana, rage or energy. In the Monster bar it runs along the bottom of the health bar; the other styles have a groove for it.", K, "power"),
				healPrediction = Toggle(4, "Heal prediction", "Heals on their way to your " .. WHO .. " show in green past the end of its health, damage shields in silver after them, and a silver glow lights the bar's end when the shield is bigger than the health missing.", K, "healPrediction"),
				raidIcon = Toggle(5, "Raid marker", "The skull, cross or other marker on the " .. WHO .. ", for anyone in your group who set one.", K, "raidIcon"),
				classIcon = Toggle(7, "Class icon on players", "The class crest at the portrait's corner. With no portrait, in a row left of the frame.", K, "classIcon"),
				factionIcon = Toggle(8, "Faction emblem on players", "Alliance or Horde, whether or not they are flagged for PvP.", K, "factionIcon"),
			}),
			colours = Card(2.5, "Colours", {
				healthColor = Select(1, "Health colour", "By reaction: D3's red on enemies, green on friends, amber on neutrals, grey when tapped by others. Class colour: players in their class colour, everything else by reaction. Custom: one colour for every " .. WHO .. ". The " .. TOT:lower() .. " follows it.", K, "healthColor", { reaction = "By reaction", class = "Class colour", custom = "Custom" }, { "reaction", "class", "custom" }),
				healthRGB = TargetRGB(2, "healthColor", "healthRGB", { 0.72, 0.1, 0.08 }),
				note = Note(3, "The name, health and level text colours are on the Text tab."),
			}),
			effects = Card(3, "Effects", {
				liquid = Third(Toggle(1, "Liquid in the bar", "The globes' liquid drifting through the health bar.", K, "liquid")),
				edgeGlow = Third(Toggle(2, "Edge glow", "An ember burning at the health bar's leading edge.", K, "edgeGlow")),
				textGlow = Third(Toggle(3, "Soft glow behind text", "A soft dark glow around the name and numbers on the bars, so they stay easy to read on red, green or amber.", K, "textGlow")),
			}),
			place = PositionCard(4, placeNote .. " " .. UNLOCK, function() M.ResetPosition() end, function() return not DB()[K].moved end, K),
		}),
		tot = Tab(2, TOT, {
			card = Card(1, TOT, {
				tot = Toggle(1, "Show " .. TOT:lower(), "Who your " .. WHO .. " is attacking: a small monster bar with its portrait, right of the " .. WHO .. "'s frame. Its name turns red when it's you. Left-click targets it, right-click opens its menu.", K, "tot"),
				totPortrait = (function()
					local option = Toggle(2, "Portrait", "The " .. TOT:lower() .. "'s portrait in its silver ring, left of its bar. Off, the bar alone sits beside the " .. WHO .. "'s frame.", K, "totPortrait")
					option.disabled = function() return DB()[K].tot == false or StyledTarget() end
					return option
				end)(),
				totWidth = (function()
					local option = Range(3, "Width", "Stretches its frame and bar between their ornaments.", K, "totWidth", 0.6, 3, 0.05, true)
					option.disabled = function() return DB()[K].tot == false end
					return option
				end)(),
				totHeight = (function()
					local option = Range(4, "Height", "Makes its bar taller or shorter. In the other styles its ring keeps its size.", K, "totHeight", 0.7, 3, 0.05, true)
					option.disabled = function() return DB()[K].tot == false end
					return option
				end)(),
				totLevel = TotToggle(5, "Level", "On a small plaque under its portrait, or in its bar's left end with no portrait. Coloured as the " .. WHO .. "'s level is (Text > Level > Colour).", "totLevel"),
				totClassColor = TotToggle(6, "Class colour on player names", "A player's name in their class colour. Your own name stays red when it's you.", "totClassColor"),
				totClassIcon = TotToggle(7, "Class icon on players", "The class crest by its portrait. With no portrait, in a row over its bar.", "totClassIcon"),
				totFactionIcon = TotToggle(8, "Faction emblem on players", "Alliance or Horde, whether or not they are flagged for PvP.", "totFactionIcon"),
				totRaidIcon = TotToggle(9, "Raid marker", "The skull, cross or other marker on it, for anyone in your group who set one.", "totRaidIcon"),
			}),
		}),
		text = Tab(3, "Text", {
			health = Card(1, "Health", {
				healthText = Select(1, "Show", "Works in combat too, where enemy health is hidden from addons: the client fills the numbers in.", K, "healthText", HEALTH_TEXTS, HEALTH_ORDER),
				healthNumbers = TargetText("healthText", Select(2, "Numbers", nil, K, "healthNumbers", { short = "Short (2.48M)", full = "Full (2,480,000)", raw = "Plain (2480000)" })),
				healthHideFull = TargetText("healthText", Third(Toggle(3, "Hide at full health", nil, K, "healthHideFull"))),
				healthPos = TargetText("healthText", Select(4, "Position", nil, K, "healthPos", TEXT_POSITIONS, POS_ORDER)),
				healthFont = TargetText("healthText", Select(5, "Font", nil, K, "healthFont", TEXT_FONTS, TEXT_FONT_ORDER)),
				healthSize = TargetText("healthText", Range(6, "Size", nil, K, "healthSize", 6, 24, 1)),
				healthX = TargetText("healthText", Range(7, "Nudge left / right", nil, K, "healthX", -200, 200, 1)),
				healthY = TargetText("healthText", Range(8, "Nudge up / down", nil, K, "healthY", -60, 60, 1)),
				healthTextColor = TargetText("healthText", Select(9, "Colour", "Class colour: a player's class colour; cream on everything else.", K, "healthTextColor", { plain = "Cream", class = "Class colour", custom = "Custom" }, { "plain", "class", "custom" })),
				healthTextRGB = TargetText("healthText", TargetRGB(10, "healthTextColor", "healthTextRGB", { 0.95, 0.9, 0.8 })),
			}),
			name = Card(2, "Name", {
				nameShow = Third(Toggle(1, "Show name", nil, K, "nameShow")),
				namePos = TargetText("nameShow", Select(2, "Position", nil, K, "namePos", TEXT_POSITIONS, POS_ORDER)),
				nameFont = TargetText("nameShow", Select(3, "Font", nil, K, "nameFont", TEXT_FONTS, TEXT_FONT_ORDER)),
				nameSize = TargetText("nameShow", Range(4, "Size", nil, K, "nameSize", 6, 24, 1)),
				nameX = TargetText("nameShow", Range(5, "Nudge left / right", nil, K, "nameX", -200, 200, 1)),
				nameY = TargetText("nameShow", Range(6, "Nudge up / down", nil, K, "nameY", -60, 60, 1)),
				surnames = TargetText("nameShow", Third(Toggle(7, "Last names", "A player's full name, first and last, here and on the " .. TOT:lower() .. ". Off, first names only.", K, "surnames"))),
				nameColor = TargetText("nameShow", Width({
					type = "select", order = 8, name = "Colour",
					desc = "Class colour: players in their class colour, monsters by rank as D3 colours them (elites blue, rares yellow, bosses orange). By rank: everyone by rank, players cream. Custom: one colour for every name.",
					values = { class = "Class colour", rank = "By rank (Diablo III)", custom = "Custom" }, sorting = { "class", "rank", "custom" },
					get = NameColorMode,
					set = function(_, value)
						DB()[K].nameColor = value
						Changed()
					end,
				}, THIRD)),
				nameRGB = TargetText("nameShow", TargetRGB(9, "nameColor", "nameRGB", { 0.95, 0.9, 0.8 }, NameColorMode)),
			}),
			level = Card(3, "Level", {
				levelShow = Third(Toggle(1, "Show level", nil, K, "levelShow")),
				levelColor = TargetText("levelShow", Select(2, "Colour", "By difficulty: grey, green, yellow, orange or red against your level, as Blizzard colours it. Class colour: a player's class colour, cream on monsters. The " .. TOT:lower() .. "'s level follows Plain, By difficulty and Custom.", K, "levelColor", { plain = "Plain", difficulty = "By difficulty", class = "Class colour", custom = "Custom" }, { "plain", "difficulty", "class", "custom" })),
				levelRGB = TargetText("levelShow", TargetRGB(2.5, "levelColor", "levelRGB", { 0.95, 0.9, 0.8 })),
				levelPos = TargetText("levelShow", Select(3, "Position", "The plaque sits under the portrait frame, in its metal. With the portrait off, the level goes in the bar's left end.", K, "levelPos", LEVEL_POSITIONS, LEVEL_ORDER)),
				levelFont = TargetText("levelShow", Select(4, "Font", nil, K, "levelFont", TEXT_FONTS, TEXT_FONT_ORDER)),
				levelSize = TargetText("levelShow", Range(5, "Size", nil, K, "levelSize", 6, 24, 1)),
				levelX = TargetText("levelShow", Range(6, "Nudge left / right", nil, K, "levelX", -200, 200, 1)),
				levelY = TargetText("levelShow", Range(7, "Nudge up / down", nil, K, "levelY", -60, 60, 1)),
			}),
		}),
		auras = Tab(4, "Auras", {
			arrange = Card(1, "Arrangement", {
				auraLayout = Width({
					type = "select", order = 1, name = "Arrange debuffs and buffs",
					desc = "A starting point, for any style. It sets the position, alignment and icons per line below, and clears their nudges; change those for anything else. Turn on Buffs below to see them.",
					values = AURA_LAYOUT_NAMES, sorting = AURA_LAYOUT_ORDER,
					get = AuraLayoutKey,
					set = function(_, value)
						local layout = AURA_LAYOUTS[value]
						if not layout then return end
						local t = DB()[K]
						for field, v in pairs(layout) do t[field] = v end
						t.auraX, t.auraY, t.buffX, t.buffY = 0, 0, 0, 0
						Changed()
					end,
				}, HALF),
			}),
			debuffs = Card(2, "Debuffs", {
				debuffs = Third(Toggle(1, "Show debuffs", "Every debuff on the " .. WHO .. ", yours first in a gold socket.", K, "debuffs")),
				greyOthers = Third(TargetAura("debuffs", Toggle(1.5, "Grey everyone else's debuffs", "Other players' (and monsters') debuffs greyed and faded, so yours stand out.", K, "greyOthers"))),
				maxDebuffs = TargetAura("debuffs", Range(2, "How many", "For your debuffs and other players' debuffs separately: the client hides how many of each there are in combat, so up to twice this can show.", K, "maxDebuffs", 1, 24, 1)),
				auraSize = TargetAura("debuffs", Range(3, "Icon size", nil, K, "debuffSize", 14, 48, 1)),
				myDebuffSize = TargetAura("debuffs", Range(3.5, "Your debuffs' size", "Your own debuffs at a size of their own, so they stand out from everyone else's. 0 keeps them at Icon size.", K, "myDebuffSize", 0, 64, 1)),
				auraPos = TargetAura("debuffs", Select(4, "Position", "Beside the frame, icons run down in columns (Icons per line sets how many in each).", K, "auraPos", AURA_POSITIONS, AURA_POSITION_ORDER)),
				auraAlign = TargetAura("debuffs", Select(5, "Align to", "Where each line starts: the bar's left end, centre or right end. Beside the frame: its top, middle or bottom.", K, "auraAlign", AuraAlignValues("auraPos"))),
				auraGrow = (function()
					local option = TargetAura("debuffs", Select(6, "Grow", "From a left or right end, which way the icons run. Centred lines grow both ways.", K, "auraGrow", { right = "To the right", left = "To the left" }))
					local off = option.disabled
					option.disabled = function() return off() or AuraSide("auraPos") end
					return option
				end)(),
				auraPerLine = TargetAura("debuffs", Range(7, "Icons per line", nil, K, "auraPerLine", 1, 24, 1)),
				auraSpacing = TargetAura("debuffs", Range(8, "Spacing", nil, K, "auraSpacing", 0, 16, 1)),
				auraSpacer = Note(8.5, ""),
				auraX = TargetAura("debuffs", Range(9, "Nudge left / right", nil, K, "auraX", -300, 300, 1)),
				auraY = TargetAura("debuffs", Range(10, "Nudge up / down", nil, K, "auraY", -200, 200, 1)),
			}),
			buffs = Card(3, "Buffs", {
				buffs = Third(Toggle(1, "Show buffs", "The " .. WHO .. "'s buffs, laid out on their own: yours first, then the ones the game marks important, then those you can spellsteal, then the rest.", K, "buffs")),
				maxBuffs = TargetAura("buffs", Range(2, "How many", "For each kind separately (yours, important, spellstealable, the rest): the client hides how many of each there are in combat, so more than this can show when several kinds are up.", K, "maxBuffs", 1, 24, 1)),
				purgeGlow = Third(TargetAura("buffs", Toggle(2.5, "Purgeable glow", function()
					-- Greyed while Show buffs is off, but the tooltip still shows (a disabled control keeps its OnEnter).
					return "Glows in the dispel colour (blue for magic) around " .. WHO .. " buffs you can remove: Purge, Dispel Magic, Devour Magic, or Spellsteal. Nothing glows if your class can't remove buffs."
						.. (ns.DB()[K].buffs and "" or " Turn on Show buffs to use this.")
				end, K, "purgeGlow"))),
				buffSize = TargetAura("buffs", Range(3, "Icon size", nil, K, "buffSize", 14, 48, 1)),
				myBuffSize = TargetAura("buffs", Range(3.5, "Your buffs' size", "Your own buffs (heals over time, shields, blessings) first and at a size of their own. 0 keeps them at Icon size.", K, "myBuffSize", 0, 64, 1)),
				buffPos = TargetAura("buffs", Select(4, "Position", "Laid out the same as the debuffs, the buffs start on the line (or column) after them.", K, "buffPos", AURA_POSITIONS, AURA_POSITION_ORDER)),
				buffAlign = TargetAura("buffs", Select(5, "Align to", "Where each line starts: the bar's left end, centre or right end. Beside the frame: its top, middle or bottom.", K, "buffAlign", AuraAlignValues("buffPos"))),
				buffGrow = (function()
					local option = TargetAura("buffs", Select(6, "Grow", "From a left or right end, which way the icons run. Centred lines grow both ways.", K, "buffGrow", { right = "To the right", left = "To the left" }))
					local off = option.disabled
					option.disabled = function() return off() or AuraSide("buffPos") end
					return option
				end)(),
				buffPerLine = TargetAura("buffs", Range(7, "Icons per line", nil, K, "buffPerLine", 1, 24, 1)),
				buffSpacing = TargetAura("buffs", Range(8, "Spacing", nil, K, "buffSpacing", 0, 16, 1)),
				buffSpacer = Note(8.5, ""),
				buffX = TargetAura("buffs", Range(9, "Nudge left / right", nil, K, "buffX", -300, 300, 1)),
				buffY = TargetAura("buffs", Range(10, "Nudge up / down", "Laid out the same as the debuffs, this is from the end of the debuffs.", K, "buffY", -200, 200, 1)),
			}),
		}),
	}, "tab")
end

-- Setup > Import / Export (Share.lua): the current profile as a string, and a pasted one back.
local share = {} -- export, exportNote, pasted, info, err, name, result
-- Options > Inventory > Gear upgrades (Gear*.lua).
local gearBox = {} -- the import box's text
local function GearArgs()
	local function Gear() return ns.Gear end
	local function off() return not DB().gear.enabled end
	local function PresetValues()
		local out, order = { auto = "Pick for my talents (recommended)" }, { "auto" }
		local G = Gear()
		local class = ns.GearChar and ns.GearChar.Class()
		if not (G and G.sv and class) then return out, order end
		for _, p in ipairs(ns.GearPresets.ForClass(class, G.UserPresets())) do
			out[p.id] = p.name .. (p.builtIn and (p.content == "leveling" and "" or "") or "  (yours)")
			order[#order + 1] = p.id
		end
		return out, order
	end
	return {
		intro = Note(1, "How every item compares with what you wear, picked for your class and talents with no setup: hover an item for its \"Upgrade +4.2%\" line, hold Shift for the stats behind it. Your character sheet badges the slots that have an upgrade, and a panel beside it says what to get first and where."),
		enabled = Width(Toggle(2, "Gear upgrades on", nil, "gear", "enabled"), 1),
		basics = Tab(3, "Tooltips", {
			tooltip = Toggle(1, "Upgrade line on item tooltips", "\"Upgrade +4.2% (Head: Barbaric Iron Helm)\" on bags, loot, vendors, quest rewards, the auction house and links.", "gear", "tooltip"),
			detail = Width(Select(2, "Detail", "Line: the line alone, Shift shows the stats that change. Detail: always both.", "gear", "tooltipDetail", { line = "One line (Shift for more)", detail = "Always the stats too" }, { "line", "detail" }), HALF),
			alts = Toggle(3, "Mention my alts", "Bind-on-equip items that would be an upgrade for another of your characters say so: \"Also an upgrade for ...\".", "gear", "alts"),
			arrows = Toggle(4, "Arrows in the bag and bank windows", "A small arrow on items that are upgrades, in SanctuaryUI's own bag and bank windows.", "gear", "arrows"),
			arrowMin = Range(5, "Arrows from", "Only mark upgrades at least this big (percent).", "gear", "arrowMin", 0, 25, 1),
			panel = Toggle(5.1, "Upgrades button on the character sheet", "A button below the sheet's side tabs opens the Upgrades pane: what to get next, where it comes from, your shopping list.", "gear.sheet", "enabled"),
			badges = Toggle(5.2, "Badges on the character sheet's slots", "A green badge on slots with an upgrade; hover for the best few and where they come from.", "gear.sheet", "badges"),
			docked = Toggle(5.3, "Dock the panel to the sheet", "Off: drag the panel by its header anywhere.", "gear.sheet", "docked"),
			panelScale = Range(5.4, "Pane size", nil, "gear.sheet", "scale", 0.6, 1.6, 0.01, true),
			panelWidth = Range(5.5, "Pane width", nil, "gear.sheet", "width", 420, 700, 10),
			quest = Toggle(6, "Mark the best quest reward", "Rings the reward that's the biggest upgrade, or the best vendor price when none is. It never picks for you.", "gear", "questHelper"),
			loot = Toggle(7, "Say it on loot rolls", "A line over group loot rolls: an upgrade for you (and how much), or not.", "gear", "lootHelper"),
		}, { disabled = off }),
		weights = Tab(4, "Weights", {
			note = Note(1, function()
				local G = Gear()
				local p, auto = G and G.sv and G.Preset()
				if not p then return "Weights load after a restart of the game (new files)." end
				return ("This character uses: %s%s. %s"):format(p.name, auto and " (picked for your talents)" or "", p.source and p.source.name and ("Source: " .. p.source.name .. ".") or "")
			end),
			choice = Width({
				type = "select", order = 2, name = "Weights for this character",
				values = function() return (PresetValues()) end,
				sorting = function() return select(2, PresetValues()) end,
				get = function() local G = Gear() return G and G.sv and G.Choice() or "auto" end,
				set = function(_, v) local G = Gear() if G and G.sv then G.Choose(v) end end,
			}, 0.666),
			content = Select(3, "At level 60", "Raid weights count hit up to the raid cap; dungeon weights up to the dungeon cap.", "gear", "content", { raid = "Raids", dungeon = "Dungeons" }, { "raid", "dungeon" }),
			enchants = Toggle(4, "Count enchants", "Your worn enchants count toward what you wear, so a bare item isn't compared with an enchanted one unfairly.", "gear", "assumeEnchants"),
		}, { disabled = off }),
		advanced = Tab(4.5, "Advanced", (function()
			-- Numbers for every stat the weights use (and any you add), the caps, and enchants.
			-- A change to shipped weights makes your own copy first ("... (mine)").
			local function Current()
				local G2 = Gear()
				return G2 and G2.sv and G2.Preset()
			end
			local function Mine()
				local G2 = Gear()
				local p = Current()
				if not p then return end
				if not p.builtIn and p.id and p.id:find("^user:") then return p end
				local copy = ns.GearPresets.Fork(p, "user:" .. ns.GearChar.NewId(), (p.name or "Weights") .. " (mine)")
				copy.class = ns.GearChar.Class()
				ns.GearSync.SavePreset(G2.sv, copy)
				G2.Choose(copy.id)
				return copy
			end
			local function Save(p)
				ns.GearSync.SavePreset(Gear().sv, p)
				Gear().Invalidate()
			end
			local args = {
				note = Note(1, function()
					local p = Current()
					return p and ("Editing: %s.%s"):format(p.name, p.builtIn and " Your first change makes your own copy." or "") or "Weights load after a restart of the game."
				end),
				add = Width({
					type = "select", order = 2, name = "Add a stat",
					values = function()
						local out = {}
						local p = Current()
						for _, st in ipairs(ns.GearStats.LIST) do
							if st.group ~= "type" and not (p and p.stats and p.stats[st.key]) then out[st.key] = st.label end
						end
						return out
					end,
					get = function() return nil end,
					set = function(_, key) local p = Mine() if p then p.stats[key] = 0.1 Save(p) end end,
				}, HALF),
				capPct = Width({
					type = "range", order = 3, name = "Hit cap (percent)", min = 0, max = 20, step = 0.5,
					desc = "Hit above this counts at the \"over cap\" share. 0: no cap.",
					get = function() local p = Current() local c = p and p.caps and p.caps[1] return c and c.targetPercent or 0 end,
					set = function(_, v)
						local p = Mine()
						if not p then return end
						if v <= 0 then p.caps = {} else
							p.caps = { { stat = "HIT_RATING", targetPercent = v, over = (p.caps and p.caps[1] and p.caps[1].over) or 0, nonGearPercent = "auto", label = ("Hit cap (%s%%)"):format(v) } }
						end
						Save(p)
					end,
				}, THIRD),
				capOver = Width({
					type = "range", order = 4, name = "Hit past the cap counts", min = 0, max = 1, step = 0.05, isPercent = true,
					get = function() local p = Current() local c = p and p.caps and p.caps[1] return c and c.over or 0 end,
					set = function(_, v) local p = Mine() if p and p.caps and p.caps[1] then p.caps[1].over = v Save(p) end end,
					disabled = function() local p = Current() return not (p and p.caps and p.caps[1]) end,
				}, THIRD),
			}
			for i, st in ipairs(ns.GearStats.LIST) do
				if st.group ~= "type" then
					args["w_" .. st.key] = Width({
						type = "range", order = 10 + i, name = st.label, min = -2, max = 10, softMin = 0, softMax = 3, step = 0.01, bigStep = 0.05,
						hidden = function() local p = Current() return not (p and p.stats and p.stats[st.key] ~= nil) end,
						get = function() local p = Current() return p and p.stats[st.key] or 0 end,
						set = function(_, v) local p = Mine() if p then p.stats[st.key] = v ~= 0 and v or nil Save(p) end end,
					}, THIRD)
				end
			end
			return args
		end)(), { disabled = off }),
		strings = Tab(5, "Import / Export", {
			note = Note(1, "Share weights as a string (starts with !SUG1!) or bring in a Pawn scale tag: ( Pawn: v1: \"Name\": Strength=1, ... ). An import becomes one of your presets and this character switches to it."),
			box = Width({ type = "input", order = 2, name = "Paste here", multiline = 6,
				get = function() return gearBox.text or "" end, set = function(_, v) gearBox.text = v end }, 1),
			import = { type = "execute", order = 3, name = "Import", func = function()
				local G = Gear()
				if not (G and G.sv) then return end
				local okI, msg = G.Import(gearBox.text or "")
				gearBox.text = nil
				ns.Print("Gear: " .. msg)
			end },
			character = { type = "execute", order = 3.5, name = "Export this character", hidden = function() return not (Gear() and Gear().ONLINE) end, desc = "A string for the portal at sanctuary.umacorp.org: paste it on the front page to plan on the web.", func = function()
				local G = Gear()
				if G and G.sv then gearBox.text = G.ExportCharacter() end
			end },
			export = { type = "execute", order = 4, name = "Export my weights", func = function()
				local G = Gear()
				local p = G and G.sv and G.Preset()
				if p then gearBox.text = ns.GearSync.ExportPreset(p) end
			end },
			pawn = { type = "execute", order = 5, name = "As a Pawn scale", func = function()
				local G = Gear()
				local p = G and G.sv and G.Preset()
				local class = ns.GearChar.Class()
				if p then gearBox.text = (ns.GearPresets.ToPawn(p, p.name, class and (class:sub(1, 1) .. class:sub(2):lower()))) end
			end },
		}, { disabled = off }),
		play = Tab(6, "How you play", {
			note = Note(1, "Used to rank what to get first: how often you'd win a drop, and what your time is worth in gold."),
			group = Select(2, "Loot", nil, "gear", "playstyle", { solo = "Mostly solo or personal loot", guild = "Guild groups", pug = "Pick-up groups" }, { "solo", "guild", "pug" }),
			window = Select(2.1, "Upgrades to show", "Usable now: what you can wear at your level, from quests and dungeons your level can do. Next levels: aim ahead. Range: pick the levels yourself.", "gear", "levelWindow", { now = "Usable now", ahead = "The next few levels", range = "A level range" }, { "now", "ahead", "range" }),
			ahead = Range(2.2, "Levels ahead", nil, "gear", "levelAhead", 1, 20, 1),
			levelMin = Range(2.3, "From level", nil, "gear", "levelMin", 1, 60, 1),
			levelMax = Range(2.4, "To level", nil, "gear", "levelMax", 1, 60, 1),
			gold = Range(3, "Gold per hour", "What an hour of farming earns you, to weigh buying against farming. 0: the data's estimate.", "gear", "goldPerHour", 0, 500, 5),
			future = Toggle(4, "Show items not in the game yet", "Above the level cap or never put in: listed dimmed.", "gear", "showFuture"),
			classic = Toggle(5, "Show Classic-only sources", "Where a source is known only from Classic data, list it marked \"Classic data\".", "gear", "showClassic"),
		}, { disabled = off }),
		data = Tab(7, "Sync & data", {
			-- hidden until the web side is out (Gear.ONLINE)
			note = Note(1, function()
				local G = Gear()
				local sv = G and G.sv
				if not sv then return "Loads after a restart of the game." end
				local inbox = SanctuaryUIGearInbox
				local data = SanctuaryUIGearData
				return ("Data: %s. Companion: %s. Changes waiting for the companion: %s.\n\nWith the SanctuaryUI Gear companion app on your PC, weights and your shopping list sync with the portal at %s, applied on /reload. Without it, use Import / Export."):format(
					type(data) == "table" and data.meta and ("build " .. tostring(data.meta.build) .. ", " .. tostring(data.meta.generatedAt)) or "not installed (tooltips work; sources need SanctuaryUI Gear Data)",
					type(inbox) == "table" and inbox.generatedAt and ("last wrote " .. date("%d %b %H:%M", inbox.generatedAt)) or "not seen",
					sv.outbox.pending and "yes (saved on /reload or logout)" or "none", "sanctuary.umacorp.org")
			end),
			conflicts = Card(3, "Conflicts", (function()
				local args = { none = Note(0, function()
					local sv = Gear() and Gear().sv
					return (sv and #sv.sync.conflicts > 0) and "The same setting changed in game and on the web; the later change won. Undo puts the other back." or "None: nothing has been changed in two places at once."
				end) }
				for i = 1, 5 do
					args["c" .. i] = Width({ type = "execute", order = i,
						hidden = function() local sv = Gear() and Gear().sv return not (sv and sv.sync.conflicts[i]) end,
						name = function()
							local c = Gear().sv.sync.conflicts[i]
							return c and (("Undo: %s (%s won)"):format(ns.GearSync.PathLabel(c.path), c.from == "web" and "the web" or "the game") .. (c.undone and " - undone" or "")) or ""
						end,
						disabled = function() local c = Gear().sv.sync.conflicts[i] return not c or c.undone end,
						func = function() ns.GearSync.Undo(Gear().sv, i) Gear().Invalidate() end }, 1)
				end
				return args
			end)()),
			contribute = Width(Toggle(2, "Share anonymous gear data", "Notes what drops where, vendor prices, quest rewards and item stats this client sees, with no names, chat or gold, for the shared database. Only the companion app sends it. Off: nothing is noted.", "gear", "contribute"), 1),
		}, { disabled = off, hidden = function() return not (Gear() and Gear().ONLINE) end }),
	}
end

local function ShareArgs()
	local function Class(token)
		local name = token and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]
		return name and (" (a " .. name .. "'s)") or ""
	end
	return {
		export = Card(1, "Export", {
			note = Note(0, "Your current profile as one line of text, to paste to a friend or onto another account. Only the settings you have changed go in. Your keybindings (the game keeps those), damage meter history and fishing and cooking notes stay here."),
			make = Width({
				type = "execute", order = 1, name = "Export this profile",
				func = function()
					local text, n = ns.Share.Export()
					share.export = text
					share.exportNote = text and ("%d settings from profile %s. Click in the box, press Ctrl+A, then Ctrl+C."):format(n, ns.db:GetCurrentProfile()) or n
				end,
			}, HALF),
			status = Note(2, function() return share.exportNote or "" end),
			text = {
				type = "input", order = 3, name = "", width = "full", multiline = 8,
				get = function() return share.export or "" end,
				set = function() end, -- read only: typing in it changes nothing
				hidden = function() return not share.export end,
			},
		}),
		import = Card(2, "Import", {
			note = Note(0, "Paste a profile string into the box and press Accept. Then import it as a new profile (your current one stays as it is) or over the profile you're using. Pie menu macros come in by name only: they use your own macro of that name."),
			text = {
				type = "input", order = 1, name = "", width = "full", multiline = 8,
				get = function() return share.pasted or "" end,
				set = function(_, value)
					share.pasted, share.result = value, nil
					share.info, share.err = ns.Share.Decode(value)
					share.name = share.info and ns.Share.FreeName(share.info.name) or nil
				end,
			},
			summary = Note(2, function()
				if share.result then return share.result end
				if share.err then return "|cffff6060" .. share.err .. "|r" end
				local info = share.info
				if not info then return "" end
				local lines = { ("Profile %s%s from SanctuaryUI %s: %d settings."):format(Gold(info.name), Class(info.class), info.addon, info.count) }
				if info.dropped > 0 then
					lines[#lines + 1] = ("%d settings this version can't use were left out."):format(info.dropped)
				end
				if info.macros > 0 then
					lines[#lines + 1] = ("%d pie menu macros come in by name only."):format(info.macros)
				end
				return table.concat(lines, " ")
			end),
			name = Width({
				type = "input", order = 3, name = "New profile name",
				get = function() return share.name or "" end,
				set = function(_, value) share.name, share.err = value, nil end,
				hidden = function() return not share.info end,
			}, HALF),
			spacer = Width(Note(3.5, ""), HALF),
			asNew = Width({
				type = "execute", order = 4, name = "Import as a new profile",
				hidden = function() return not share.info end,
				func = function()
					local ok, why = ns.Share.Import(share.info, "new", share.name)
					if ok then
						share.result = ("Imported as %s, now in use."):format(Gold(ns.db:GetCurrentProfile()))
						share.info, share.pasted = nil, nil
					else
						share.err = why
					end
				end,
			}, HALF),
			replace = Width({
				type = "execute", order = 5, name = "Replace the current profile",
				hidden = function() return not share.info end,
				confirm = function() return ("Replace every setting in profile %s with the imported ones? This can't be undone."):format(ns.db:GetCurrentProfile()) end,
				func = function()
					local ok, why = ns.Share.Import(share.info, "replace")
					if ok then
						share.result = ("Imported over %s."):format(Gold(ns.db:GetCurrentProfile()))
						share.info, share.pasted = nil, nil
					else
						share.err = why
					end
				end,
			}, HALF),
		}),
	}
end

-- Search: the tree's first page. A word or two finds settings by name, description and
-- the choices in their lists, plus pages, tabs and cards by title; a result's button opens
-- the page (and tab) it lives on. The table is walked on each search, so pages rebuilt on
-- open (Keybinds) and options hidden right now are always current.
local SEARCH_MAX = 40
local search = { text = "" }

local function Plain(text)
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|n", " ")
	return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- An option's name or desc as plain text. One that's a function needing the dialog's info
-- comes back empty.
local function Text(value)
	if type(value) == "function" then
		local ok, result = pcall(value)
		value = ok and result or nil
	end
	return type(value) == "string" and Plain(value) or ""
end

local function Choices(option)
	local values = option.values
	if type(values) == "function" then
		local ok, result = pcall(values)
		values = ok and result or nil
	end
	if type(values) ~= "table" then return "" end
	local out = {}
	for _, label in pairs(values) do
		if type(label) == "string" then out[#out + 1] = Plain(label) end
	end
	return table.concat(out, " ")
end

local function IsHidden(option)
	local hidden = option.hidden
	if type(hidden) == "function" then
		local ok, result = pcall(hidden)
		hidden = ok and result
	end
	return hidden and true or false
end

local function SortedKeys(args)
	local keys = {}
	for key in pairs(args) do keys[#keys + 1] = key end
	local function order(key)
		local value = args[key].order
		return type(value) == "number" and value or 100
	end
	table.sort(keys, function(a, b)
		local oa, ob = order(a), order(b)
		if oa ~= ob then return oa < ob end
		return tostring(a) < tostring(b)
	end)
	return keys
end

local function Append(list, value)
	local copy = { unpack(list) }
	copy[#copy + 1] = value
	return copy
end

-- Lists everything under args in window order. path: the keys Dialog:SelectGroup takes to
-- get there (cards are inline, so they add to the trail but not the path).
local function Index(args, path, trail, out, tabbed)
	local top = #path == 0 and #trail == 0
	local section
	for _, key in ipairs(SortedKeys(args)) do
		local option = args[key]
		local name = Text(option.name)
		if IsHidden(option) or (top and key == "search") then
			-- not shown, or this page
		elseif option.type == "group" and option.disabled == true then
			-- a tree label (or the gap above it): the pages after it sit under its name
			if top then section = name ~= "" and (name:sub(1, 1) .. name:sub(2):lower()) or nil end
		elseif option.type == "group" then
			local here = option.inline and path or Append(path, key)
			local above = (top and section) and { section } or trail
			if name ~= "" then
				out[#out + 1] = {
					name = name, desc = Text(option.desc), choices = "", path = here, trail = above,
					group = option.inline and "card" or (tabbed and "tab" or "page"),
				}
			end
			Index(option.args or {}, here, name ~= "" and Append(above, name) or above, out, option.childGroups == "tab")
		elseif option.type ~= "header" and option.type ~= "description" and name ~= "" then
			out[#out + 1] = { name = name, desc = Text(option.desc), choices = Choices(option), path = path, trail = trail }
		end
	end
end

-- Every word has to be somewhere: in the name, in where it lives (so "party target" finds
-- the party's target settings), or in the description or choices. Words found only in
-- where it lives don't count, or a page's name would list the whole page.
local function Find(text, options)
	local words = {}
	for word in text:lower():gmatch("%S+") do words[#words + 1] = word end
	if #words == 0 then return {} end
	local all, hits = {}, {}
	Index(options.args, {}, {}, all, false)
	for index, entry in ipairs(all) do
		local name, place = entry.name:lower(), table.concat(entry.trail, " "):lower()
		local rest = (entry.desc .. " " .. entry.choices):lower()
		local found, own, allName, needsRest = true, false, true, false
		for _, word in ipairs(words) do
			if name:find(word, 1, true) then
				own = true
			else
				allName = false
				if rest:find(word, 1, true) then
					own = true
					if not place:find(word, 1, true) then needsRest = true end
				elseif not place:find(word, 1, true) then
					found = false
					break
				end
			end
		end
		if found and own then
			entry.rank = allName and (entry.group and 1 or 2) or (needsRest and 4 or 3)
			entry.index = index
			hits[#hits + 1] = entry
		end
	end
	table.sort(hits, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		return a.index < b.index
	end)
	return hits
end

local SetSearch

-- Setup > Alarm clock (Alarm.lua): a new alarm, the alarms, and how they ring.
local function AlarmArgs()
	local AL = ns.Alarm
	local draft = { time = "", label = "", rep = "once" }
	local listArgs = {}
	local function Notify()
		local registry = LibStub("AceConfigRegistry-3.0", true)
		if registry then registry:NotifyChange(APP) end
	end
	-- One row per alarm: what and when, on or off, remove.
	local function Rebuild()
		for k in pairs(listArgs) do listArgs[k] = nil end
		local list = AL.List()
		if #list == 0 then
			listArgs.none = Note(1, "No alarms yet.")
			return
		end
		for i, a in ipairs(list) do
			listArgs["what" .. i] = Width({
				type = "description", order = i, fontSize = "medium",
				name = function()
					local label = a.label ~= "" and ("  " .. a.label) or ""
					return Gold(AL.FormatTime(a.h, a.m)) .. "  " .. Muted((AL.REPEATS[a.rep] or a.rep) .. ", " .. AL.Describe(a)) .. "|cffe6dfd0" .. label .. "|r"
				end,
			}, 0.62)
			listArgs["on" .. i] = Width({
				type = "toggle", order = i + 0.1, name = "On",
				get = function() return a.on end,
				set = function(_, v) AL.SetOn(a, v) end,
			}, 0.16)
			listArgs["remove" .. i] = Width({
				type = "execute", order = i + 0.2, name = "Remove",
				func = function() AL.Remove(a) end,
			}, 0.2)
		end
	end
	AL.onChange = function() Rebuild() Notify() end
	Rebuild()
	local function off() return not DB().alarm.enabled end
	return {
		intro = Note(0, "Alarms ring at a time of day by your computer's clock, on every character. A window opens at the top of the screen, the sound repeats until you dismiss or snooze it, and the game's taskbar icon flashes. From chat: /alarm 14:30 Standup, /alarm 9:30am weekdays Standup, /alarm in 15 Tea, /alarm list."),
		enabled = Toggle(0.5, "Alarms on", "Off, nothing rings (the alarms are kept).", "alarm", "enabled"),
		test = Width({ type = "execute", order = 0.6, name = "Test", desc = "Ring a made-up alarm now, sound and all.", func = function() AL.Test() end, disabled = off }, HALF),
		add = Card(1, "New alarm", {
			time = Third({
				type = "input", order = 1, name = "Time", desc = "14:30, 2:30pm or 9am.",
				get = function() return draft.time end,
				set = function(_, v) draft.time = v end,
			}),
			rep = Third({
				type = "select", order = 2, name = "Repeat", values = AL.REPEATS, sorting = AL.REPEAT_ORDER,
				get = function() return draft.rep end,
				set = function(_, v) draft.rep = v end,
			}),
			label = Third({
				type = "input", order = 3, name = "What for", desc = "Shown when it rings, e.g. Standup.",
				get = function() return draft.label end,
				set = function(_, v) draft.label = v end,
			}),
			addButton = Third({
				type = "execute", order = 4, name = "Add alarm",
				disabled = function() return AL.ParseTime(draft.time) == nil end,
				func = function()
					local h, m = AL.ParseTime(draft.time)
					if not h then return end
					local a = AL.Add(h, m, (draft.label or ""):gsub("^%s+", ""):gsub("%s+$", ""), draft.rep)
					ns.Print(AL.Confirm(a))
					draft.time, draft.label = "", ""
				end,
			}),
			hint = Note(5, function()
				if draft.time == "" then return "" end
				local h, m = AL.ParseTime(draft.time)
				return h and ("Rings at " .. AL.FormatTime(h, m) .. ".") or "That isn't a time: try 14:30, 2:30pm or 9am."
			end),
		}),
		alarms = Card(2, "Alarms", listArgs),
		ring = Card(3, "Ringing", {
			lead = Range(1, "Heads-up", "Minutes before each alarm for a quieter Coming up window. 0 for none.", "alarm", "lead", 0, 30, 1),
			sound = Select(2, "Sound", nil, "alarm", "sound", (function()
				local v = {}
				for k, s in pairs(AL.SOUNDS) do v[k] = s[3] end
				return v
			end)(), AL.SOUND_ORDER),
			scale = Range(3, "Size", nil, "alarm", "scale", 0.6, 1.6, 0.05, true),
			repeatSound = Toggle(4, "Keep ringing", "The sound repeats every few seconds until you dismiss or snooze it, for two minutes at most.", "alarm", "repeatSound"),
			flash = Toggle(5, "Flash the taskbar", "The game's icon flashes on the taskbar, for when you're in another window.", "alarm", "flash"),
			background = Width({
				type = "execute", order = 6, name = "Ring in the background",
				desc = "WoW is silent while it isn't the window in front unless Sound in Background is on. This turns it on (it asks first, and reloads).",
				func = function()
					ns.AskCVarReload("Sound_EnableSoundWhenGameIsInBG", 1, "Turn on Sound in Background, so alarms are heard while WoW is behind another window.")
				end,
				hidden = function()
					local get = C_CVar and C_CVar.GetCVar or GetCVar
					local ok, v = pcall(get, "Sound_EnableSoundWhenGameIsInBG")
					return ok and v == "1"
				end,
			}, HALF),
		}, { disabled = off }),
		meetings = Card(3.5, "Outlook meetings", {
			meetings = Toggle(1, "Ring for meetings", "Meetings from Outlook ring at their start, with the same heads-up, like a one-off alarm.", "alarm", "meetings"),
			status = Note(2, function()
				local status = AL.CalendarStatus()
				if not status then
					return "Not set up. Outlook's meetings reach the game through a small helper on your PC (tools/outlook in SanctuaryUI's source) that copies them into an addon, SanctuaryUI_Calendar, every 15 minutes. The game reads it when you log in or /reload."
				end
				local list = AL.Meetings()
				local lines = { ("%s, %d coming up. New ones show after a /reload."):format(status:gsub("^%l", string.upper), #list) }
				for i = 1, math.min(6, #list) do
					lines[#lines + 1] = "|cffd8b86a" .. AL.MeetingTime(list[i].start) .. "|r  |cffe6dfd0" .. list[i].subject .. "|r"
				end
				return table.concat(lines, "\n")
			end),
		}, { disabled = off }),
		calendar = Card(3.7, "Game calendar", {
			calendar = Toggle(1, "Show on the calendar", "Meetings and alarms appear on the game's calendar (the calendar button under the minimap opens it): small rows on each day, in its tooltip, and a panel when you click one.", "alarm", "calendar"),
			about = Note(2, "Blue rows are Outlook meetings, orange ones alarms, grey ones won't ring. Click one to silence or remove it; the + on a day sets an alarm for that day. They're only drawn on your screen: nothing is added to the game's own calendar or sent anywhere."),
		}, { disabled = off }),
		place = PositionCard(4, "At the top of the screen by default. " .. UNLOCK, function() AL.ResetPosition() end, function() return not DB().alarm.moved end, "alarm"),
	}
end

local function SearchArgs()
	local args = {}
	if search.text == "" then
		args.note = Note(3, "Type a word or two in the search box at the top of the window.")
		return args
	end
	local hits = Find(search.text, ns.Options.table)
	local shown = math.min(#hits, SEARCH_MAX)
	local quoted = "\"" .. search.text:gsub("|", "||") .. "\""
	if #hits == 0 then
		args.note = Note(3, "Nothing matches " .. quoted .. ". Try one word, or a shorter one: \"bind\" finds Keybinds.")
	elseif #hits > SEARCH_MAX then
		args.note = Note(3, ("The first %d of %d matches for %s. Add a word to narrow it."):format(shown, #hits, quoted))
	else
		args.note = Note(3, ("%d %s for %s."):format(#hits, #hits == 1 and "match" or "matches", quoted))
	end
	for i = 1, shown do
		local hit = hits[i]
		local where = table.concat(hit.trail, " > ")
		if hit.group then where = (where ~= "" and where .. " > " or "") .. hit.name .. Muted("  (" .. hit.group .. ")") end
		local desc = hit.desc
		if #desc > 170 then desc = desc:sub(1, 167):gsub("%s+%S*$", "") .. "..." end
		args["go" .. i] = Third({
			type = "execute", order = 10 + i * 2, name = hit.name, desc = "Open " .. (hit.path[1] and "its page" or "it") .. ".",
			func = function() LibStub("AceConfigDialog-3.0"):SelectGroup(APP, unpack(hit.path)) end,
		})
		args["at" .. i] = Width({
			type = "description", order = 11 + i * 2, fontSize = "medium",
			name = Gold(where) .. (desc ~= "" and "\n" .. Muted(desc) or ""),
		}, 0.66)
	end
	return args
end

local boxes = {} -- the search boxes: the window's, and the one in Blizzard's options panel
local beforeSearch -- the page that was open when the search began: clearing the box returns to it

function SetSearch(text)
	search.text = (text or ""):match("^%s*(.-)%s*$")
	if ns.Options.table then ns.Options.table.args.search.args = SearchArgs() end
	for _, box in ipairs(boxes) do
		if not box:HasFocus() and box:GetText() ~= search.text then box:SetText(search.text) end
	end
end

local function NoSearch() return search.text == "" end

-- Runs the search and shows its results; an empty one goes back to the page before it.
local function ApplySearch(text)
	local Dialog = LibStub("AceConfigDialog-3.0")
	local status = Dialog:GetStatusTable(APP)
	local selected = status.groups and status.groups.selected
	if selected ~= "search" then beforeSearch = selected end
	SetSearch(text)
	if search.text ~= "" then
		Dialog:SelectGroup(APP, "search")
	elseif selected == "search" then
		Dialog:SelectGroup(APP, strsplit("\001", beforeSearch or "general"))
	else
		LibStub("AceConfigRegistry-3.0"):NotifyChange(APP) -- the results row leaves the tree
	end
end

-- Blizzard's search box (magnifier, placeholder, clear button). It searches as you type,
-- a moment after the last key; it isn't part of the page, so it keeps focus as results redraw.
local function SearchBox(parent)
	local box = CreateFrame("EditBox", "SanctuaryUIOptionsSearch" .. (#boxes + 1), parent, "SearchBoxTemplate")
	box:SetAutoFocus(false)
	box:SetSize(176, 20)
	local wait
	local function Tick(self, elapsed)
		wait = wait - elapsed
		if wait <= 0 then
			self:SetScript("OnUpdate", nil)
			ApplySearch(self:GetText())
		end
	end
	box:HookScript("OnTextChanged", function(self)
		if (self:GetText() or ""):match("^%s*(.-)%s*$") == search.text then
			self:SetScript("OnUpdate", nil)
		else
			wait = 0.25
			self:SetScript("OnUpdate", Tick)
		end
	end)
	box:SetScript("OnEnterPressed", function(self)
		self:SetScript("OnUpdate", nil)
		ApplySearch(self:GetText())
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	boxes[#boxes + 1] = box
	return box
end

-- The standalone window is an AceGUI frame from a pool shared with other addons, so the box
-- is put on it each time it opens (with the content moved down to make room) and taken off
-- when the window is released.
local windowBox, windowWidget
local CONTENT_TOP, CONTENT_TOP_SEARCH = -27, -38

local function DetachSearch()
	if windowWidget then windowWidget.content:SetPoint("TOPLEFT", 17, CONTENT_TOP) end
	windowWidget = nil
	windowBox:ClearFocus()
	windowBox:Hide()
	windowBox:SetParent(UIParent)
end

local function AttachSearch()
	local widget = LibStub("AceConfigDialog-3.0").OpenFrames[APP]
	if not widget or widget == windowWidget then return end
	if not windowBox then
		windowBox = SearchBox(UIParent)
		-- Shown with a frame that is no longer this window: some other addon's now.
		windowBox:HookScript("OnShow", function()
			if LibStub("AceConfigDialog-3.0").OpenFrames[APP] ~= windowWidget then DetachSearch() end
		end)
	end
	windowWidget = widget
	windowBox:SetParent(widget.frame)
	windowBox:SetFrameLevel(widget.frame:GetFrameLevel() + 5)
	windowBox:ClearAllPoints()
	windowBox:SetPoint("TOPLEFT", widget.frame, "TOPLEFT", 26, -13)
	windowBox:Show()
	widget.content:SetPoint("TOPLEFT", 17, CONTENT_TOP_SEARCH)
	widget:SetCallback("OnRelease", DetachSearch)
end

local function Build()
	-- A party target option, greyed out while their targets are off.
	-- A party pet option, greyed out while their pets are off (notFree: as below).
	local function PartyPet(option, notFree)
		option.disabled = function()
			local party = DB().party
			return party.pets == false or (notFree and party.petPos == "free") or false
		end
		return option
	end
	-- notFree: a nudge, which the free block doesn't use (it's dragged).
	local function PartyTarget(option, notFree)
		option.disabled = function()
			local party = DB().party
			return party.targets == false or (notFree and party.targetPos == "free") or false
		end
		return option
	end
	local options = {
		type = "group",
		name = "SanctuaryUI  " .. Muted("v" .. VERSION),
		childGroups = "tree",
		args = {
			search = { type = "group", order = -2, name = "|cffe6dfd0Search results|r", args = SearchArgs(), hidden = NoSearch },
			gapSearch = { type = "group", order = -1, name = " ", disabled = true, hidden = NoSearch, args = {} },
			sectionSetup = Section(0, "Setup"),
			general = Page(1, "General", {
				moving = Card(1, "Moving frames", {
					locked = Toggle(1, "Lock frames", "When unlocked, each frame shows a mover: drag it to move that frame, or hover it and use the arrow keys to nudge (Shift: 10). The target frame shows a stand-in while unlocked.", nil, "locked"),
					snapping = Toggle(2, "Bar snapping", "While dragging, the console, bars and other frames snap to each other's edges and centres and to the screen's edges and centre, as in Bartender4. Hold Shift while dragging to place one freely.", nil, "snapping"),
					grid = Toggle(3, "Show grid", "While frames are unlocked, draw a grid like Edit Mode's, its centre lines brighter, and snap frames' edges and centres to its lines (with Bar snapping on).", nil, "grid"),
					gridSize = (function()
						local option = Range(4, "Grid spacing", "Distance between grid lines, counted out from the screen's centre.", nil, "gridSize", ns.Snap.GRID_MIN, ns.Snap.GRID_MAX, 5)
						option.disabled = function() return not DB().grid end
						return option
					end)(),
				}),
				minimap = Card(2, "Minimap", {
					minimap = Width({
						type = "toggle",
						order = 1,
						name = "Minimap button",
						desc = "Left-click opens these options, right-click locks or unlocks frames. Drag it around the minimap.",
						get = function() return not ns.db.global.minimap.hide end,
						set = function(_, value) ns.Minimap.SetShown(value) end,
					}, HALF),
				}),
				news = Card(3, "What's new", {
					enabled = Toggle(1, "Show after an update", "Once per update, a few seconds after you log in: what the new version brought. /sanctuary news shows it again.", "news", "enabled"),
					show = Width({ type = "execute", order = 2, name = "Show what's new", func = function() ns.WhatsNew.Show() end }, HALF),
					scale = Range(3, "Size", nil, "news", "scale", 0.6, 1.6, 0.05, true),
				}),
				version = Note(4, "SanctuaryUI version " .. VERSION),
			}),

			fonts = Page(1.5, "Fonts", {
				intro = Note(0, "One set of fonts for all of SanctuaryUI. Titles are names, the globes' numbers and headings; text is the rest: hotkeys, counts, timers, labels and bag buttons. Fonts other addons share (ElvUI, Details, Plater...) are listed after Diablo III's and WoW's own. The target and focus frames and the damage meter can still pick their own face; set there to Title font or Body font, they follow this page."),
				restart = {
					type = "description",
					order = 0.5,
					fontSize = "medium",
					name = function()
						return "|cffff8a5c" .. ns.Fonts.MissingBundled() .. " of SanctuaryUI's fonts can't be loaded yet. Exit and restart the game to add them to the list: WoW only finds new addon files when it starts, and /reload is not enough.|r"
					end,
					hidden = function() return ns.Fonts.MissingBundled() == 0 end,
				},
				title = Card(1, "Titles", {
					face = FontPick(1, "Font", "Names on the unit frames and party, the globes' numbers, the pie menu and other headings. Exocet is Diablo III's title face.", "title"),
					size = Range(2, "Size", "On top of each title's own size (the globes' Number size, the target's Name size...).", "fonts", "titleScale", 0.6, 1.6, 0.05, true),
					reset = Third({ type = "execute", order = 3, name = "Default", desc = "Exocet at full size.", func = function() ResetFonts({ "title", "titleScale" }) end }),
					preview = FontPreview(4, "title", "Sanctuary   12,345   Lord of Terror"),
				}),
				body = Card(2, "Text", {
					face = FontPick(1, "Font", "Hotkeys, stack counts, cooldown and swing timers, levels, cast names, the inventory's buttons. Game font follows your client's language.", "body"),
					size = Range(2, "Size", "On top of each text's own size (the Hotkey size, the target's Health size...).", "fonts", "bodyScale", 0.6, 1.6, 0.05, true),
					reset = Third({ type = "execute", order = 3, name = "Default", desc = "The game font at full size.", func = function() ResetFonts({ "body", "bodyScale" }) end }),
					preview = FontPreview(4, "body", "Fireball  2.5   Elite   S-Q   1,204 dps   12 Silk Cloth"),
				}),
				style = Card(3, "Outline", {
					outline = Select(1, "Outline", "Each text's own: what SanctuaryUI gives it (an outline on most, none on the meter and pie menu). The others set every text the same.", "fonts", "outline", { element = "Each text's own", none = "None", outline = "Thin", thick = "Thick" }, { "element", "none", "outline", "thick" }),
					monochrome = Third(Toggle(2, "Monochrome", "Draw the letters without smoothing: crisp for pixel fonts, jagged for the rest.", "fonts", "monochrome")),
					reset = Third({ type = "execute", order = 3, name = "Reset all fonts", func = function() ResetFonts({ "title", "body", "titleScale", "bodyScale", "outline", "monochrome" }) end }),
				}),
			}),

			alarms = Page(1.7, "Alarm clock", AlarmArgs()),

			gap10 = Gap(9),
			sectionConsole = Section(10, "Console"),
			console = Page(10.5, "Size & menu", {
				size = Card(1, "Size", {
					scale = Range(1, "Bar scale", "The console between the globes: its bars, including bars set into it, the menu and the rail.", nil, "scale", 0.5, 1.8, 0.01, true),
					globeScale = Range(2, "Globe scale", "The globes and their statues. They stay on the ends of the bar, bottoms level, and the art round each globe is fitted to it whatever the two scales.", nil, "globeScale", 0.5, 1.8, 0.01, true),
					match = Width({
						type = "execute",
						order = 3,
						name = "Match globes to bars",
						desc = "Set the globe scale to the bar scale.",
						func = function()
							local db = DB()
							db.globeScale = db.scale
							Changed()
						end,
					}, THIRD),
					reset = {
						type = "execute",
						order = 4,
						name = "Reset position",
						func = function()
							local db = DB()
							db.point, db.rel, db.x, db.y, db.posUI = "BOTTOM", "BOTTOM", 0, 0, true
							Changed()
						end,
					},
				}),
				menu = Card(2, "Menu", {
					hideMicroMenu = Toggle(1, "Hide Blizzard micro menu", "The console's menu buttons replace it. If it comes back misplaced after turning this off, /reload.", nil, "hideMicroMenu"),
					hearthItem = Width({
						type = "input",
						order = 2,
						name = "Town portal item ID",
						desc = "The item the portal socket uses. 6948 is the Hearthstone.",
						get = function() return tostring(DB().hearthItem) end,
						set = function(_, value)
							DB().hearthItem = tonumber(value) or 6948
							Changed()
						end,
						validate = function(_, value)
							return tonumber(value) and true or "Enter an item ID number."
						end,
					}, THIRD),
				}),
			}),
			globes = Page(11, "Globes", {
				text = Card(1, "Numbers", {
					numbers = Select(1, "Show numbers", nil, nil, "numbers", { on = "Always", combat = "In combat (and on mouseover)", hover = "On mouseover (like D3)", off = "Never" }),
					numberSize = Range(2, "Number size", nil, nil, "numberSize", 12, 34, 1),
					numbersMax = Third(Toggle(3, "Show maximum under value", nil, nil, "numbersMax")),
				}),
				liquid = Card(2, "Liquid", {
					liquidStyle = Select(1, "Liquid style", "Classic is D3's layered tiles. Rendered is a test style: a looping 3D render with real depth, which boils at low health. It uses more video memory (about 48 MB) and only loads while it is selected. Changes straight away.", nil, "liquidStyle", { classic = "Classic", rendered = "Rendered (test)" }),
					liquidSpeed = Range(2, "Swirl speed", nil, nil, "liquidSpeed", 0.25, 3, 0.05, true),
					liquidAnimate = Third(Toggle(3, "Swirl", "Animate the globe liquid.", nil, "liquidAnimate")),
				}),
				warnings = Card(3, "Warnings", {
					lowHealthPulse = Toggle(1, "Low health heartbeat", "The health globe pulses below 35%, faster as it empties.", nil, "lowHealthPulse"),
					lowHealthAgitate = Toggle(2, "Restless at low health", "Below half health the health globe's liquid turns faster and sloshes on its own, more and more as health falls to 10%.", nil, "lowHealthAgitate"),
					pollution = Toggle(3, "Debuffs pollute the health globe", "While you carry a poison, disease, curse or magic debuff, its colour bleeds into your health globe until it wears off or is cleansed. /sanctuary pollute poison, disease, curse or magic shows the look without the debuff. Uses about 28 MB of video memory while on.", nil, "pollution"),
					freeze = Toggle(4, "Freezing debuffs ice the health globe", "While a frost debuff is on you (Frost Nova, Frostbolt's chill, Freezing Trap and the like), ice crystallises over your health globe and its liquid stops moving; when the debuff ends the ice shatters. /sanctuary freeze shows it without the debuff. In combat the game hides your debuffs from addons, so a freeze that starts mid-fight is only seen if the game says which spell rooted or stunned you. Uses about 38 MB of video memory once it has shown.", nil, "freeze"),
					freezeAnyControl = Toggle(5, "Freeze on any root or stun", "For combat, when the game won't say which spell took control of you: ice the globe for every root and stun, frost or not.", nil, "freezeAnyControl"),
				}),
				prediction = Card(4, "Prediction", {
					healPrediction = Toggle(1, "Incoming heals", "Heals on their way to you show as pale green liquid poured on top of the health globe.", nil, "healPrediction"),
					absorbPrediction = Toggle(2, "Absorb shields", "Damage shields (Power Word: Shield and the like) show as silver liquid above your health and incoming heals. A shield bigger than the room left, as at full health, lights a silver glow round the inside of the globe.", nil, "absorbPrediction"),
					costPrediction = Toggle(3, "Spell cost", "While you cast, the part of your resource the spell will spend lights up at the top of the resource globe.", nil, "costPrediction"),
				}),
				pet = Card(5, "Pet globe", {
					enabled = Toggle(1, "Pet health globe", "Your pet's health (and its mana or focus, split down the middle) in a small globe of the same liquid as the other globes, in a forged bezel sitting on the gargoyle, up and left of your health globe. It shows only while you have a pet (and while frames are unlocked, so it can be placed). Its number follows Show numbers. A hunter pet's happiness sits on the ring, with Blizzard's icon.", "petGlobe", "enabled"),
					scale = (function()
						local option = Range(2, "Pet globe size", "Of its default size, about a third of the health globe across. It follows the globe scale too. Capped at 150% so the bezel stays sharp.", "petGlobe", "scale", 0.5, 1.5, 0.01, true)
						option.disabled = function() return not DB().petGlobe.enabled end
						return option
					end)(),
					resource = (function()
						local option = Select(2.5, "Pet resource", "Split: the globe halves, health on the left and the pet's mana (warlock pets) or focus (hunter pets) on the right, each with its number. A pet without a resource stays whole.", "petGlobe", "resource",
							{ split = "Split: health | mana or focus (Default)", off = "Health only" }, { "split", "off" })
						option.disabled = function() return not DB().petGlobe.enabled end
						return option
					end)(),
					note = Note(3, UNLOCK),
					move = MoveToggle(3.5, "petGlobe"),
					reset = { type = "execute", order = 4, name = "Reset position", func = function() ns.Globes.ResetPetPosition() end, disabled = function() return not DB().petGlobe.moved end },
				}),
			}),
			globeAuras = Page(12, "Globe auras", GlobeAuraArgs(), "tab"),
			rail = Page(13, "XP & Reputation", {
				rail = Card(1, "Rail", {
					railMode = Width(Select(1, "Rail shows", nil, nil, "railMode", {
						auto = "Experience, then reputation at max level",
						xp = "Experience",
						rep = "Reputation (watched faction)",
					}), HALF),
					spacer = Note(1.5, ""),
					railRested = Toggle(2, "Show rested experience", nil, nil, "railRested"),
					levelPlaque = Toggle(3, "Your level on the console", "Your level in a D3 medallion resting on the skull at the console's top centre.", nil, "levelPlaque"),
					repBar = Toggle(3.5, "Reputation bar while levelling", "A second rail on top of the experience rail shows your watched faction until max level; the console's top rises to make room. At max level it goes away: the rail itself shows reputation (when Rail shows is Experience, then reputation). It needs a watched faction.", nil, "repBar"),
					repCrestRaise = (function()
						local option = Range(3.6, "Raise the crest", "With the reputation bar showing, how much taller the console's crest (the skull and its ornaments) stands, lifting your level with it, to leave room for the bar's text.", nil, "repCrestRaise", 0, 25, 1)
						option.disabled = function() return not DB().repBar end
						return option
					end)(),
					note = Note(4, "Reputation takes Blizzard's colour for your standing: red when hostile, yellow at neutral, green from friendly. Watch a faction from the Reputation panel."),
				}),
				text = Card(2, "Text on the rail", {
					railText = Select(1, "Show", "How far through your level (or reputation standing) you are, written over the rail. It fades while a cast runs on the rail.", nil, "railText", {
						none = "Nothing",
						percent = "Percentage",
						both = "Numbers and percentage",
					}, { "none", "percent", "both" }),
					railTextSize = (function()
						local option = Range(2, "Size", nil, nil, "railTextSize", 7, 20, 1)
						option.disabled = function() return (DB().railText or "none") == "none" end
						return option
					end)(),
					railTextX = (function()
						local option = Range(3, "Nudge left / right", nil, nil, "railTextX", -400, 400, 1)
						option.disabled = function() return (DB().railText or "none") == "none" end
						return option
					end)(),
					railTextY = (function()
						local option = Range(4, "Nudge up / down", nil, nil, "railTextY", -60, 60, 1)
						option.disabled = function() return (DB().railText or "none") == "none" end
						return option
					end)(),
				}),
			}),

			statues = Page(14, "Statues", {
				note = Note(0, "The console's statues can show a buff of yours: their eyes glow, or the angel's wings light up, while it is on you, in combat too. Only buffs on you count, not debuffs or cooldowns. A change made in combat applies when it ends."),
				angel = StatueEyesCard(1, "angel", "Angel", "Wisps of light stream from under the angel's hood while the buff below is on you."),
				gargoyle = StatueEyesCard(2, "gargoyle", "Gargoyle", "The gargoyle's eye burns, trailing wisps, while the buff below is on you."),
				wings = StatueEyesCard(3, "wings", "Angel's wings", "Golden light runs down the angel's wings, shedding sparks, with a glow behind the statue, while the buff below is on you. Nothing is chosen to start with: name a buff to use it.", "Wings light up under a buff", true),
			}),

			gap20 = Gap(19),
			sectionBars = Section(20, "Action bars"),
			buttons = Page(21, "Buttons", {
				intro = Note(0, "These apply to the buttons on every bar."),
				text = Card(1, "On the button", {
					hotkeys = Third(Toggle(1, "Show keybinds", nil, "buttons", "hotkeys")),
					hotkeySize = (function()
						local option = Range(2, "Keybind size", "Font size of the keybind text on every bar's buttons. Stance and totem sockets use one point less.", "buttons", "hotkeySize", 6, 24, 1)
						option.disabled = function() return not DB().buttons.hotkeys end
						return option
					end)(),
					macroNames = Third(Toggle(3, "Show macro names", nil, "buttons", "macroNames")),
					grid = Toggle(4, "Show empty sockets' grid", "Keep empty buttons visible so actions can be dropped on them.", "buttons", "grid"),
				}),
				behaviour = Card(2, "Behaviour", {
					lock = Toggle(1, "Lock buttons", "Locked buttons only pick up actions while holding Shift. Unlocked buttons drag freely.", "buttons", "lock"),
					keyDown = CVarToggle(2, "Cast on key down", "Blizzard's ActionButtonUseKeyDown.", "ActionButtonUseKeyDown"),
					range = Select(3, "Out of range", nil, "buttons", "range", { button = "Tint the icon", hotkey = "Tint the keybind", none = "Nothing" }),
					tooltips = Select(4, "Tooltips", nil, "buttons", "tooltips", { enabled = "Always", nocombat = "Out of combat", disabled = "Never" }),
				}),
				cooldowns = Card(3, "Cooldowns", {
					cooldownNumbers = (function()
						local option = Select(1, "Cooldown numbers", "The time left on a skill's cooldown, counted down on its button. The global cooldown never shows one.", "buttons", "cooldownNumbers", { cvar = "Blizzard setting", show = "Show", hide = "Hide" })
						local set = option.set
						option.set = function(...)
							-- Choosing Show again asks again to turn on Blizzard's setting.
							if ns.ActionBar then ns.ActionBar.countdownAsked = nil end
							return set(...)
						end
						return option
					end)(),
					cooldownTenths = (function()
						local option = Range(2, "Tenths of a second below", "Cooldowns with less than this many seconds left count down in tenths (4.7). 0 shows whole seconds only.", "buttons", "cooldownTenths", 0, 60, 1)
						option.disabled = function() return DB().buttons.cooldownNumbers == "hide" end
						return option
					end)(),
				}),
				highlights = Card(4, "Skill highlights", {
					procGlow = Toggle(1, "Proc highlight", "When a skill that needs a condition becomes available (Overpower, Revenge, Execute, Riposte, Hammer of Wrath), its socket flashes and sparks chase around it until it is used or lapses. /sanctuary proc shows it.", "buttons", "procGlow"),
					activeGlow = Toggle(2, "Active skill glow", "While a skill's buff, channel or totem is up, its socket burns like D3's.", "buttons", "activeGlow"),
					activeTimer = Toggle(3, "Active skill timer", "A tab in the socket with a yellow bar that drains until the effect ends.", "buttons", "activeTimer"),
					activeEndless = Toggle(4, "Light buffs with no duration", "Stances, paladin auras, aspects and other buffs that never run out glow too. Tracking (Find Minerals, Find Herbs) never does.", "buttons", "activeEndless"),
					activeTimerPos = Select(5, "Timer position", nil, "buttons", "activeTimerPos", { top = "Top of the socket", bottom = "Bottom of the socket" }),
					activeGlowMax = Range(6, "Glow up to (seconds)", "Short effects (Bloodrage, trinkets) burn and show the timer. Longer buffs (Battle Shout) show just the timer tab. Channels, totems and buffs with no duration always glow.", "buttons", "activeGlowMax", 0, 600, 5),
					activeMax = Range(7, "Longest buff to show (seconds)", "Buffs that last longer than this don't light their skill, so long buffs like Fortitude stay quiet. Channels and totems always show.", "buttons", "activeMax", 10, 600, 5),
				}),
			}),
			main = Page(22, "Main bar", MainBarArgs()),
			bars = Page(23, "Bars 2-9", {
				intro = Note(0, "Bars stack above the console, bar 2 lowest, or dock into it. Bars that are off read grey on the tabs."),
			}, "tab"),
			stance = Page(24, "Stance & pet bars", {
				intro = Note(1, "Stances, forms, auras, stealth: whatever your class has. Hidden for classes without any. Keybinds come from Blizzard's Stance Bar bindings, or use hover-binding."),
				enabled = Toggle(2, "Enabled", nil, "stance", "enabled"),
				size = Card(3, "Size and spacing", {
					scale = Range(1, "Button size", "Relative to a main-bar socket.", "stance", "scale", 0.4, 1.2, 0.01, true),
					spacing = Range(2, "Spacing", nil, "stance", "spacing", 0, 20, 1),
					perLine = Range(3, "Buttons per line", "1 makes a vertical bar.", "stance", "perLine", 1, 10, 1),
				}),
				show = Card(4, "Visibility", {
					alpha = Range(1, "Opacity", nil, "stance", "alpha", 0, 1, 0.05, true),
					mouseover = Toggle(2, "Show on mouseover only", nil, "stance", "mouseover"),
				}),
				place = PositionCard(5, "Above the health globe by default. " .. UNLOCK, function() ns.Stance.ResetPosition() end, function() return not DB().stance.moved end, "stance"),
				pet = Card(6, "Pet bar", {
					pets = Toggle(1, "Show the pet bar", "Pet actions above the bars when you have a pet. Left-click casts, right-click turns autocast on or off.", nil, "pets"),
					size = Range(2, "Button size", nil, "petBar", "size", 16, 64, 1),
					spacing = Range(3, "Spacing", nil, "petBar", "spacing", 0, 20, 1),
					perLine = Range(4, "Buttons per line", "1 makes a vertical bar, 5 two lines of five.", "petBar", "perLine", 1, 10, 1),
					alpha = Range(5, "Opacity", nil, "petBar", "alpha", 0, 1, 0.05, true),
					mouseover = Toggle(6, "Show on mouseover only", nil, "petBar", "mouseover"),
					hotkeySize = (function()
						local option = Range(6.5, "Keybind size", "Font size of the keybind text on the pet buttons, apart from the other bars' (Buttons > Keybind size).", "petBar", "hotkeySize", 6, 20, 1)
						option.disabled = function() return not DB().buttons.hotkeys end
						return option
					end)(),
					place = Note(7, "Centred above the bars by default. " .. UNLOCK),
					move = MoveToggle(8, "petBar"),
					reset = { type = "execute", order = 9, name = "Reset position", func = function() ns.ActionBar.ResetPetPosition() end, disabled = function() return not DB().petBar.moved end },
				}),
			}),
			exit = Page(24.5, "Exit button", {
				intro = Note(1, "Shows in a vehicle (or while you control something) to leave it, and on a flight path to land at the next flight point."),
				preview = Width({
					type = "toggle",
					order = 2,
					name = "Preview",
					desc = "Show the button now, to judge its size and place. Clicking it does nothing off a flight. Turns off when this window closes.",
					get = function() return ns.ExitButton.preview and true or false end,
					set = OwningFlag("exit", ns.ExitButton, function(_, value) ns.ExitButton.SetPreview(value) end),
				}, HALF),
				size = Card(3, "Size", {
					size = Range(1, "Button size", nil, "leaveButton", "size", 24, 96, 1),
				}),
				place = PositionCard(4, "Above the bars, right of centre, by default. " .. UNLOCK, function() ns.ExitButton.ResetPosition() end, function() return not DB().leaveButton.moved end, "leave"),
			}),
			totems = Page(25, "Totem bar", {
				intro = Note(1, "One socket per element, shown once you know a totem. A totem that is down lights its socket, and a round sweep runs out its time."),
				enabled = Toggle(2, "Enabled", nil, "totems", "enabled"),
				preview = Width({
					type = "toggle",
					order = 3,
					name = "Preview",
					desc = "Show the bar with every totem and two on timers, on any character. Nothing casts. Turns off when this window closes.",
					get = function() return ns.Totem.preview end,
					set = OwningFlag("totem", ns.Totem, function(_, value) ns.Totem.SetPreview(value) end),
				}, HALF),
				modeCard = Card(4, "Mode", {
					mode = Width(Select(1, "Mode", nil, "totems", "mode", {
						bar = "Totem bar: cast, pick each socket's totem from a flyout",
						tracker = "Tracker: only show totems that are down",
					}), 1),
					modeNote = Note(2, "Bar mode: left-click casts, right-click dismisses. Shift + right-click a socket to fan out that element's totems: left-click one to put it in the socket, right-click to cast it once. Tracker mode: right-click dismisses. Keybinds are under Key Bindings > AddOns > SanctuaryUI, or use hover-binding."),
				}),
				ring = Card(5, "Globe", {
					attach = Select(1, "Attach to", "Ring a globe's rim like the combo point pips, or stand free as a row you can drag anywhere.", "totems", "attach", {
						none = "Nothing: a free row",
						health = "Health globe",
						resource = "Resource globe",
					}),
					arc = Width({
						type = "range",
						order = 2,
						name = "Position on the rim",
						desc = "Angle of the ring's centre, in degrees: 90 is the top of the globe, 180 its left side, 0 its right. Or unlock frames on the General page and drag the totems around the globe.",
						min = 0,
						max = 359,
						step = 1,
						get = function()
							local opt = DB().totems
							return opt.attach == "health" and opt.arcHealth or opt.arcResource
						end,
						set = function(_, value)
							local opt = DB().totems
							if opt.attach == "health" then opt.arcHealth = value else opt.arcResource = value end
							Changed()
						end,
						hidden = function() return DB().totems.attach == "none" end,
					}, THIRD),
					ringGap = (function()
						local r = Range(3, "Distance from the rim", nil, "totems", "ringGap", -20, 40, 1)
						r.hidden = function() return DB().totems.attach == "none" end
						return r
					end)(),
					ringNote = {
						type = "description",
						order = 4,
						name = Muted("Attached, the sockets sit on the rim like the pips and follow the console; each picker fans out on a wider arc. The picker direction and vertical settings apply to the free row only."),
						hidden = function() return DB().totems.attach == "none" end,
					},
				}),
				size = Card(6, "Size and spacing", {
					scale = Range(1, "Button size", "Relative to a main-bar socket.", "totems", "scale", 0.4, 1.2, 0.01, true),
					spacing = Range(2, "Spacing", nil, "totems", "spacing", 0, 20, 1),
					flyout = Select(3, "Picker opens", nil, "totems", "flyout", { up = "Up", down = "Down" }),
					vertical = Toggle(4, "Vertical", "Stack the sockets instead of a row.", "totems", "vertical"),
				}),
				show = Card(7, "Visibility", {
					alpha = Range(1, "Opacity", nil, "totems", "alpha", 0, 1, 0.05, true),
					mouseover = Toggle(2, "Show on mouseover only", nil, "totems", "mouseover"),
				}),
				place = PositionCard(8, "Free row: above the resource globe by default. " .. UNLOCK, function() ns.Totem.ResetPosition() end, function() return not DB().totems.moved end, "totem"),
			}),
			keybinding = Page(26, "Keybinds", {}),
			pie = Page(27, "Pie menus", PieArgs()),

			gap30 = Gap(29),
			sectionUnits = Section(30, "Unit frames"),
			target = UnitPlatePage("target", ns.TargetPlate, 31, "Target", "Your target's frame. Left-click targets, right-click opens the unit menu. Turning it off brings back Blizzard's target frame.", "Top centre by default."),
			focus = UnitPlatePage("focus", ns.FocusPlate, 31.5, "Focus", "Your focus's frame: the same frame as the target's, for the unit you set with /focus (or Set Focus in a unit menu) and clear with /clearfocus. Left-click targets it, right-click opens the unit menu.", "Left of the target frame by default."),
			portraits = Page(32, "Portraits", {
				intro = Note(1, "D3 portraits, top left: your pet, and you if you want it. Left-click targets, right-click opens the unit menu. Turning it off brings back Blizzard's player frame."),
				enabled = Toggle(2, "Enabled", nil, "portraits", "enabled"),
				preview = Width({
					type = "toggle",
					order = 3,
					name = "Preview",
					desc = "Show both portraits (the pet's drawn from you when you have no pet) to judge them in game.",
					get = function() return ns.Portraits.preview end,
					set = OwningFlag("portraits", ns.Portraits, function(_, value) ns.Portraits.SetPreview(value) end),
				}, HALF),
				shows = Card(4, "Shows", {
					player = Third(Toggle(1, "Your portrait", "Right-click it for your unit menu (leave group, loot, raid markers).", "portraits", "player")),
					pet = Third(Toggle(2, "Pet portrait", nil, "portraits", "pet")),
					scale = Range(3, "Scale", "100% is D3's own size.", "portraits", "scale", 0.6, 2.5, 0.05, true),
				}),
				place = PositionCard(5, "Top left by default. " .. UNLOCK, function() ns.Portraits.ResetPosition() end, function() return not DB().portraits.moved end, "portraits"),
			}),
			plates = Page(33.5, "Nameplates", PlatesArgs(), "tab"),
			party = Page(33, "Party", {
				intro = Note(1, "Your party under your portrait. Left-click targets, right-click opens the unit menu, and click-casting addons (Clique) work on them. In a raid they hide and Blizzard's raid frames take over."),
				style = Select(2, "Style", "Globes: a small health globe of your own liquid for each member. Slab: a thin slab of D3 stone. Lintel, Slim Lintel, Forged Bracket, Tablet and Monster bar: the target frame's looks, smaller, gold on your target; pets get a small ring and bar. None: Blizzard's party frames (or another addon's) instead.", "party", "style",
					{ globes = "Globes", slab = "Slab", lintel = "Lintel", slim = "Slim Lintel", bracket = "Forged Bracket", tablet = "Tablet", d3 = "Monster bar (Diablo III)", none = "None (Blizzard or another addon)" },
					{ "globes", "slab", "lintel", "slim", "bracket", "tablet", "d3", "none" }),
				preview = Width({
					type = "toggle",
					order = 3,
					name = "Preview",
					desc = "Show four stand-in members (drawn from you) in different states: leader with aggro, your target with heals, a shield and a debuff you can dispel, dead, out of range. Also shown while frames are unlocked, so you can place them.",
					get = function() return ns.Party.preview end,
					set = OwningFlag("party", ns.Party, function(_, value) ns.Party.SetPreview(value) end),
					disabled = function() return not ns.Party.Style() end,
				}, HALF),
				frames = Tab(4, "Frames", {
					size = Card(1, "Size and spacing", {
						scale = Range(1, "Scale", "100% is the art's own size.", "party", "scale", 0.5, 2, 0.05, true),
						spacing = Range(2, "Spacing", "The space between party members. Lower squeezes them closer together; far enough in, they overlap.", "party", "spacing", -30, 20, 1),
						stone = Width({
							type = "range",
							order = 3,
							name = "Stone opacity",
							desc = "The slab's stone. Turn it down to let the world show through; the metal stays solid.",
							min = 0.2, max = 1, step = 0.05, isPercent = true,
							get = function() return DB().party.stone end,
							set = function(_, value) DB().party.stone = value Changed() end,
							disabled = function() return DB().party.style ~= "slab" end,
						}, THIRD),
					}),
					portraits = Card(1.5, "Portraits", {
						portraits = Toggle(1, "Portraits", "Each member's portrait. Off, the frame loses its socket (the medallion on the Globes, the ring on the Bracket and Monster bar) and gets narrower; leader, role and level stay at its left end. Pets and targets have their own switch on their tabs.", "party", "portraits"),
					}),
					shows = Card(2, "Shows", {
						healthText = Select(1, "Health text", nil, "party", "healthText",
							{ none = "Nothing", percent = "Percent (62%)", current = "Hitpoints (15.4K)", missing = "Missing hitpoints (-9.4K)" },
							{ "none", "percent", "current", "missing" }),
						spacer = Note(1.5, ""),
						portrait3d = Width({
							type = "toggle",
							order = 3,
							name = "3D portraits",
							desc = "The member's moving 3D bust in its socket or ring while they're in view (their 2D portrait otherwise). Globes always use the 2D portrait in the round medallion.",
							get = function() return DB().party.portrait3d end,
							set = function(_, value) DB().party.portrait3d = value Changed() end,
							disabled = function() local party = DB().party return party.style == "globes" or party.style == "none" or party.portraits == false end,
						}, HALF),
						healPrediction = Toggle(4, "Incoming heals and shields", "Heals on the way and damage shields poured on top of their health, as on your globe.", "party", "healPrediction"),
						threat = Toggle(5, "Threat halo", "A red halo on a member with aggro (orange as they near it).", "party", "threat"),
						rangeFade = Toggle(6, "Fade out of range", nil, "party", "rangeFade"),
						surnames = Toggle(7, "Last names", "Each member's full name, first and last. Off, first names only, which leaves more room on the Slab.", "party", "surnames"),
						healthColor = Select(8, "Health colour", "Each player's health in their class colour, or all in your health globe's red. Pets always use the red; targets that aren't players are red, green or amber. With class colours, names on the bar turn cream so they stay readable.", "party", "healthColor",
							{ class = "Class colour", globe = "Globe red" }, { "class", "globe" }),
					}),
				}),
				auras = Tab(5, "Auras", {
					auras = Card(1, "Auras", {
						debuffs = Toggle(1, "Debuffs", "Their debuffs in D3's debuff frame, coloured by type: blue magic, purple curse, brown disease, green poison.", "party", "debuffs"),
						maxDebuffs = Range(2, "Most debuffs", nil, "party", "maxDebuffs", 1, 8, 1),
						buffs = Toggle(3, "Buffs", "Buffs on each member, in D3's gold frame: yours (heals over time, shields) or everyone's.", "party", "buffs"),
						buffsFrom = Select(3.5, "Whose buffs", "Only the ones you cast, or every buff they have. Changes wait for the end of combat.", "party", "buffsFrom",
							{ mine = "Yours", all = "Everyone's" }, { "mine", "all" }),
						maxBuffs = Range(4, "Most buffs", nil, "party", "maxBuffs", 1, 16, 1),
						totemBuffs = Toggle(4.5, "Your totems' buffs", "For shamans: shows your totems' buffs on each party member (Windfury, Mana Spring...) after your own buffs. Needs Whose buffs set to Yours. Each totem is learned out of combat the first time its buff lands on you. Another shaman's totem of the same kind counts too.", "party", "totemBuffs"),
						dispelGlow = Toggle(5, "Dispel halo", "A pulsing halo in the debuff's colour while a member has one you can remove.", "party", "dispelGlow"),
						dispelIcons = Toggle(6, "Dispellable glow", "Debuffs you can remove move to the front of the row and glow in their colour: blue magic, purple curse, brown disease, green poison.", "party", "dispelIcons"),
					}),
				}),
				pets = Tab(5.5, "Pets", {
					card = Card(1, "Their pets", {
						pets = Toggle(1, "Show their pets", "Party pets, by their owner. Left-click targets the pet, right-click opens its menu.", "party", "pets"),
						petPortraits = Width({
							type = "toggle", order = 2, name = "Portraits",
							desc = "The pets' portraits. Off, their frames lose the socket or ring and get narrower. Globe pets have no portrait.",
							get = function() return DB().party.petPortraits ~= false end,
							set = function(_, value) DB().party.petPortraits = value Changed() end,
							disabled = function() local party = DB().party return party.pets == false or party.style == "globes" end,
						}, HALF),
						petPos = PartyPet(Select(3, "Position", "Under their frame: where the style hangs them (bolted to the globe's lower left, or under the slab or frame). Right of their frame: straight after it, ahead of a target placed there too; the auras move over. Right of their auras: past the longest buff row, after the targets. Free: a block of their own, dragged anywhere while frames are unlocked, each still level with its owner.", "party", "petPos",
							{ under = "Under their frame", before = "Right of their frame", after = "Right of their auras", free = "Free (drag it)" }, { "under", "before", "after", "free" })),
						petScale = PartyPet(Range(4, "Size", nil, "party", "petScale", 0.5, 2, 0.05, true)),
						petX = PartyPet(Range(5, "Nudge left / right", nil, "party", "petX", -200, 300, 1), true),
						petY = PartyPet(Range(6, "Nudge up / down", nil, "party", "petY", -60, 60, 1), true),
					}),
					place = Card(2, "Free position", {
						note = Note(1, "With Position set to Free, the pets get a mover of their own while frames are unlocked. " .. UNLOCK),
						reset = { type = "execute", order = 2, name = "Reset position", func = function() ns.Party.ResetPetPosition() end,
							disabled = function() local p = DB().party.petPlace return not (p and p.moved) end },
					}, { hidden = function() return DB().party.petPos ~= "free" end }),
				}),
				targets = Tab(6, "Targets", {
					card = Card(1, "Their targets", {
						targets = Toggle(1, "Show their targets", "Who each member has targeted, in a small frame. Red for foes, green for friends, amber for neutrals, players in their class colour; gold when it's your target too. Left-click targets it, right-click opens its menu.", "party", "targets"),
						targetStyle = PartyTarget(Select(2, "Look", "Their own look, apart from the party style. Same as party: the style's pet frame. Small globe, Small slab, or the ring and bar the target looks give pets.", "party", "targetStyle",
							{ same = "Same as party", globes = "Small globe", slab = "Small slab", ring = "Ring and bar" }, { "same", "globes", "slab", "ring" })),
						targetPos = PartyTarget(Select(3, "Position", "Right of their auras: a column past the longest buff row. Right of their frame: straight after it, and the auras move over to make room. Free: a block of their own, dragged anywhere while frames are unlocked, each still level with its member.", "party", "targetPos",
							{ after = "Right of their auras", before = "Right of their frame", free = "Free (drag it)" }, { "after", "before", "free" })),
						targetScale = PartyTarget(Range(4, "Size", nil, "party", "targetScale", 0.5, 2, 0.05, true)),
						targetPortraits = PartyTarget(Toggle(4.5, "Portraits", "Their portraits. Off, the frames lose the socket or ring and get narrower. The small globe has none.", "party", "targetPortraits")),
						targetX = PartyTarget(Range(5, "Nudge left / right", nil, "party", "targetX", -200, 300, 1), true),
						targetY = PartyTarget(Range(6, "Nudge up / down", nil, "party", "targetY", -60, 60, 1), true),
					}),
					place = Card(2, "Free position", {
						note = Note(1, "With Position set to Free, the targets get a mover of their own while frames are unlocked. " .. UNLOCK),
						reset = { type = "execute", order = 2, name = "Reset position", func = function() ns.Party.ResetTargetPosition() end,
							disabled = function() local p = DB().party.targetPlace return not (p and p.moved) end },
					}, { hidden = function() return DB().party.targetPos ~= "free" end }),
				}),
				position = Tab(7, "Position", {
					place = PositionCard(1, "Under your portrait by default. Stand-ins show while frames are unlocked. " .. UNLOCK .. " Changes wait for the end of combat.", function() ns.Party.ResetPosition() end, function() return not DB().party.moved end, "party"),
				}),
			}, "tab"),
			raid = Page(33.2, "Raid", RaidArgs(), "tab"),
			auras = Page(34, "Your buffs", {
				intro = Note(1, "Blizzard's buff and debuff frames set in stone sockets, because this client lets only Blizzard read your buffs in combat. Right-click a buff to cancel it. Turning this off gives Blizzard's look back."),
				enabled = Toggle(2, "Enabled", nil, "auras", "enabled"),
				shows = Card(3, "Shows", {
					duration = Toggle(1, "Time left under each icon", nil, "auras", "duration"),
					bars = Toggle(2, "Countdown bars", "A bar under each timed buff and debuff that runs down, turning red in its last 10 seconds. In combat it shows only while the client lets addons read the time left.", "auras", "bars"),
				}),
				editMode = Card(4, "Position and size", {
					note = Note(1, "Position, icon size, icons per row, how many and wrap direction are Edit Mode's (Esc > Edit Mode, then drag or click the Buff Frame and Debuff Frame). For the D3 look, place them just above the bars with Icon Wrap set to Up."),
				}),
				debuffPlace = Card(5, "Debuff position", {
					note = Note(1, "Where Edit Mode puts the Debuff Frame by default. " .. UNLOCK .. " Once moved here, your debuffs stay where you dropped them whatever Edit Mode's layout says; dragging the Debuff Frame in Edit Mode, or Reset position, gives it back to Edit Mode. Moves wait for the end of combat."),
					move = MoveToggle(1.5, "auras"),
					reset = { type = "execute", order = 2, name = "Reset position", func = function() ns.Auras.ResetDebuffPosition() end,
						disabled = function() return not DB().auras.debuffPos.moved end },
				}),
			}),

			gap35 = Gap(35),
			sectionCombat = Section(36, "Combat"),
			meter = Page(37, "Damage meter", MeterArgs(), "tab"),
			threat = Page(37.5, "Threat", ThreatArgs(), "tab"),
			combatText = Page(37.6, "Combat text", CombatTextArgs(), "tab"),
			castbar = Page(37.8, "Cast bar", CastArgs()),
			swing = Page(38, "Swing timer", SwingArgs()),
			alerts = Page(38.2, "Skill alerts", AlertArgs()),
			trinkets = Page(38.5, "Trinkets", TrinketArgs()),
			gapMap = Gap(39),
			sectionMap = Section(39.2, "Map"),
			map = Page(39.4, "Minimap", MapArgs(), "tab"),
			mapOverlay = Page(39.6, "Overlay map", OverlayArgs()),
			allyRing = Page(39.7, "Ally ring", AllyRingArgs(), "tab"),
			gap40 = Gap(39.8),
			sectionInventory = Section(40, "Inventory"),
			bags = Page(41, "Bags", {
				enabled = Width(Toggle(1, "Use the SanctuaryUI bag window", "Replaces Blizzard's bags. Turning it off needs a /reload to bring Blizzard's back.", "bags", "enabled"), 1),
				layout = Card(2, "Layout", {
					columns = Range(1, "Columns", nil, "bags", "columns", 6, 20, 1),
					slotSize = Range(2, "Slot size", nil, "bags", "slotSize", 28, 52, 1),
					spacing = Range(3, "Spacing", nil, "bags", "spacing", 0, 8, 1),
					scale = Range(4, "Scale", nil, "bags", "scale", 0.5, 1.6, 0.01, true),
					backpackPos = Select(5, "Backpack", "Where the backpack's slots sit among your bags. At the bottom, the bags run last to first and the backpack ends in the bottom-right corner.", "bags", "backpackPos", { top = "Top of the grid", bottom = "Bottom of the grid" }, { "top", "bottom" }),
					slotRowPos = Select(6, "Bag slots and search", nil, "bags", "slotRowPos", { top = "Above the items", bottom = "Below the items" }, { "top", "bottom" }),
					dividers = Toggle(7, "Divide bags", "Start each bag on its own line, with a divider between bags. Off: one combined grid.", "bags", "dividers"),
				}),
				look = Card(3, "Look and behaviour", {
					quality = Toggle(1, "Quality backgrounds", "D3's colored cell backgrounds for uncommon, rare, epic, legendary and heirloom items.", "bags", "quality"),
					bagSlots = Toggle(2, "Show bag slots", "Your backpack and bag slots in a line beside the search box: drag bags on to equip or swap them.", "bags", "bagSlots"),
					autoSellJunk = Toggle(3, "Sell junk automatically", "Sell grey items whenever a vendor opens. Off: use the Sell Junk button on the bag window.", "bags", "autoSellJunk"),
					spentQuest = Toggle(4, "Mark spent quest items", "Quest items whose quests you've all finished go grey with a small tick, their tooltip says which quest is done, and the bag window's Destroy Spent button deletes them one at a time, asking each time.", "bags", "spentQuest"),
				}),
				alts = Card(3.5, "Your other characters", {
					note = Note(0, "Each character on this realm is remembered at its last login: its bags, its bank as it was when last opened, and its gold."),
					altItems = Toggle(1, "Counts in item tooltips", "Item tooltips list who else has the item, bags and bank apart, with the total.", "bags", "altItems"),
					altGold = Toggle(2, "Gold on hover", "Hover the gold in the bag or bank window for every character's gold on this realm and the total.", "bags", "altGold"),
					forget = Width({
						type = "select", order = 3, name = "Forget a character",
						desc = "For a character you deleted or moved: it drops out of the tooltips. It comes back the next time it logs in.",
						values = function() return ns.Alts and ns.Alts.Others() or {} end,
						get = function() return nil end,
						set = function(_, name)
							if ns.Alts then ns.Alts.Forget(name) end
							ns.Print(("Forgot %s."):format(name))
						end,
						confirm = function(_, name) return ("Forget %s's bags, bank and gold?"):format(name) end,
						disabled = function() return not ns.Alts or next(ns.Alts.Others()) == nil end,
					}, HALF),
				}),
				place = PositionCard(4, "Drag the window by its stone to move it.", function()
					local opt = DB().bags
					opt.point, opt.x, opt.y = "BOTTOMRIGHT", -60, 260
					Changed()
				end),
			}),
			gap43 = Gap(43),
			sectionProfessions = Section(43.5, "Professions"),
			fishing = Page(44, "Fishing journal", JournalArgs(), "tab"),
			fishingTools = Page(44.5, "Fishing tools", FishingToolsArgs(), "tab"),
			cookbook = Page(44.7, "Cookbook", CookbookArgs(), "tab"),
			mining = Page(44.8, "Rock Bottom", MiningArgs(), "tab"),
			gear = Page(42.5, "Gear upgrades", GearArgs(), "tab"),
			bank = Page(42, "Bank", {
				enabled = Width(Toggle(1, "Use the SanctuaryUI bank window", "D3's stash in place of Blizzard's bank. Needs the bag window on. Turning it off needs a /reload.", "bank", "enabled"), 1),
				layout = Card(2, "Layout", {
					columns = Range(1, "Columns", nil, "bank", "columns", 6, 24, 1),
					slotSize = Range(2, "Slot size", nil, "bank", "slotSize", 28, 52, 1),
					spacing = Range(3, "Spacing", nil, "bank", "spacing", 0, 8, 1),
					scale = Range(4, "Scale", nil, "bank", "scale", 0.5, 1.6, 0.01, true),
					dividers = Width(Toggle(5, "Divide bank tabs", "Each bank tab on its own lines, with a divider between them.", "bank", "dividers"), 0.666),
				}),
				look = Card(3, "Look", {
					quality = Toggle(1, "Quality backgrounds", nil, "bank", "quality"),
					bagSlots = Toggle(2, "Show bank bag slots", "The base bank and your bank bag slots across the top: drag bags on to equip them.", "bank", "bagSlots"),
				}),
				place = PositionCard(4, "Drag the window by its stone to move it.", function()
					local opt = DB().bank
					opt.point, opt.x, opt.y = "TOPLEFT", 40, -120
					Changed()
				end),
			}),

			share = Page(2.5, "Import / Export", ShareArgs()),
			feedback = Page(3, "Feedback", {
				note = Note(1, "Each of these gives you a link to paste into a browser. Nothing is sent until you submit it on GitHub."),
				request = {
					type = "execute",
					order = 2,
					name = "Suggest a feature",
					func = function()
						LibStub("AceConfigDialog-3.0"):Close(APP)
						ns.ShowRequest()
					end,
				},
				report = {
					type = "execute",
					order = 3,
					name = "Report a bug",
					desc = "Makes a report from the errors SanctuaryUI has recorded on this version.",
					func = function()
						LibStub("AceConfigDialog-3.0"):Close(APP)
						ns.ShowReport()
					end,
				},
			}),
		},
	}
	for i, n in ipairs(ns.ActionBar.ROW_IDS) do
		options.args.bars.args["row" .. n] = RowGroup(n, i)
	end
	local profiles = LibStub("AceDBOptions-3.0"):GetOptionsTable(ns.db)
	profiles.order = 2
	profiles.name = TreeRow(profiles.name)
	options.args.profiles = profiles
	return options
end

-- The keybinding page lists the buttons of the rows in use, so it is rebuilt on open.
local function Table()
	local options = ns.Options.table or Build()
	ns.Options.table = options
	options.args.keybinding.args = KeybindArgs()
	return options
end

function ns.Options.Init()
	local AceConfig = LibStub("AceConfig-3.0")
	local Dialog = LibStub("AceConfigDialog-3.0")
	AceConfig:RegisterOptionsTable(APP, Table)
	Dialog:SetDefaultSize(APP, 900, 680)
	Dialog:AddToBlizOptions(APP, "SanctuaryUI")
	hooksecurefunc(Dialog, "Open", function(_, app) if app == APP then AttachSearch() end end)
	local panel = Dialog.BlizOptions and Dialog.BlizOptions[APP] and Dialog.BlizOptions[APP][APP]
	if panel then SearchBox(panel.frame):SetPoint("TOPRIGHT", panel.frame, "TOPRIGHT", -24, -14) end
end

-- /sanctuary search <words>: opens the window with the results, or with the box ready to type in.
function ns.Options.Search(text)
	local Dialog = LibStub("AceConfigDialog-3.0")
	if not Dialog.OpenFrames[APP] then Dialog:Open(APP) end
	ApplySearch(text)
	if search.text == "" and windowBox then windowBox:SetFocus() end
end
ns.Options.Find = Find

-- page: a tree row's key to open on (then the window opens rather than toggles).
function ns.Options.Open(page)
	local Dialog = LibStub("AceConfigDialog-3.0")
	if page then
		Dialog:Open(APP)
		Dialog:SelectGroup(APP, page)
	elseif Dialog.OpenFrames[APP] then
		Dialog:Close(APP)
	else
		Dialog:Open(APP)
	end
end
