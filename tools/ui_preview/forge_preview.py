"""Offline look at the Forge (Forge.lua): the real Lua in lupa against wow.lua, drawn with the
addon's own art and fonts. Spell icons are D3 stand-ins (the game draws WoW's).

Shots: the Overpower alert with the effect gallery, the globes tab, a new alert's first step, the
spellbook, the conditions, the sounds, and the export panel; plus the preview stage mid-play.
Run: PYTHONPATH=~/.cache/sanctuary-preview-py ~/.venv/bin/python tools/ui_preview/forge_preview.py [out_dir]
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "shots")
sys.argv = [sys.argv[0], OUT]
src = open(os.path.join(HERE, "render.py")).read()
exec(compile(src[:src.index("def errors():")], "render.py", "exec"))
os.makedirs(OUT, exist_ok=True)

# Stand-in spell icons: D3's buff icons, by spell ID.
ICONS = Image.open(os.path.join(HERE, "..", "..", "art-src", "hud", "2DUIBuffIcons.png")).convert("RGBA")
ICON_AT = {7384: (1, 3), 6572: (2, 4), 5308: (0, 19), 34428: (1, 7), 7386: (1, 8), 1160: (1, 21), 2687: (0, 17),
           12536: (0, 28), 2457: (0, 30), 71: (2, 5), 2458: (0, 24), 1680: (0, 9), 1715: (1, 9), 100: (1, 4),
           772: (0, 7), 78: (1, 6), 6673: (1, 10), 6552: (1, 11), 23881: (0, 18), 1719: (0, 24), 136066: (0, 6)}
_art = art


def art(path):
    p = str(path)
    if p.startswith("icon:"):
        rc = ICON_AT.get(int(p[5:]), (2, 8))
        return ICONS.crop((rc[1] * 64, rc[0] * 64, rc[1] * 64 + 64, rc[0] * 64 + 64))
    return _art(path)


lua.execute(r'''
local ns = SanctuaryUI
local proto = getmetatable(UIParent)
local old = proto.__index
local function Fit(self)
	local f = self.fill
	if not f then return end
	local lo, hi, v = self.min or 0, self.max or 1, self.value or 0
	local frac = (hi > lo) and math.max(0, math.min(1, (v - lo) / (hi - lo))) or 0
	f.points = { { "TOPLEFT", self, "TOPLEFT", 0, 0 } }
	f.w, f.h = math.max(0.01, (self.w or 0) * frac), self.h or 0
end
local extra = {
	SetStatusBarTexture = function(self, p) self.fill = self.fill or self:CreateTexture(nil, "ARTWORK") self.fill.tex = p Fit(self) end,
	GetStatusBarTexture = function(self) return self.fill end,
	SetStatusBarColor = function(self, r, g, b, a) if self.fill then self.fill.vcolor = { r, g, b, a or 1 } end end,
	SetMinMaxValues = function(self, a, b) self.min, self.max = a, b Fit(self) end,
	SetValue = function(self, v) self.value = v Fit(self) end,
	SetSize = function(self, w, h) self.w, self.h = w, h Fit(self) end,
	SetText = function(self, t)
		if self.kind == "FontString" and not self.font then error("FontString:SetText(): Font not set", 2) end
		return old(self, "SetText")(self, t)
	end,
	GetAlpha = function(self) return self.alpha or 1 end,
	GetParent = function(self) return self.parent end,
	HasFocus = function() return false end,
	IsForbidden = function() return false end,
	GetEffectiveScale = function(self) local s, w = 1, self while w do s = s * (w.scale or 1) w = w.parent end return s end,
	RegisterUnitEvent = function(self, e) self.ev[e] = true end,
}
proto.__index = function(t, k)
	if extra[k] then return extra[k] end
	return old(t, k)
end
ns.Fonts.Set = function(fs, role, size) fs:SetFont(role, size) end
ns.Secret = function() return false end
ns.ProcGlow = { Light = function() end, Fade = function() end, Douse = function() end, LitOnBar = function() return false end, Force = function() end }
ns.MakeMover = function() return CreateFrame("Frame") end
ns.MovedPoint = function() return 0, 0 end
ns.Refresh = function() end
ns.ResizeAuraButtons = function() end
ns.DB = function() return PROFILE end
ns.db.global = {}
SPELLS = { [7384] = "Overpower", [6572] = "Revenge", [5308] = "Execute", [34428] = "Victory Rush", [7386] = "Sunder Armor",
	[1160] = "Demoralizing Shout", [2687] = "Bloodrage", [2457] = "Battle Stance", [71] = "Defensive Stance", [2458] = "Berserker Stance",
	[1680] = "Whirlwind", [1715] = "Hamstring", [100] = "Charge", [772] = "Rend", [78] = "Heroic Strike", [6673] = "Battle Shout",
	[6552] = "Pummel", [23881] = "Bloodthirst", [1719] = "Recklessness", [12536] = "Clearcasting", [136066] = "Poison",
	-- Classic records the Forever client still names though the talent is gone (Elemental Mastery
	-- was one): a suggestion's own ID mustn't count as proof it's on Forever.
	[12975] = "Last Stand", [12880] = "Enrage" }
local byName = {}
for id, n in pairs(SPELLS) do byName[n] = byName[n] or id end
C_Spell = {
	GetSpellName = function(id) return SPELLS[id] end,
	GetSpellTexture = function(s) local id = type(s) == "number" and s or byName[s] return id and ("icon:" .. id) end,
	IsSpellUsable = function() return false, false end,
	GetSpellInfo = function(n) return byName[n] and {} or nil end,
}
function GetSpellTexture(s) return C_Spell.GetSpellTexture(s) end
function UnitClass() return "Warrior", "WARRIOR" end
-- Known: what's in the spellbook below (a spell the client merely names isn't yours).
local KNOWN = {}
function IsPlayerSpell(id) return KNOWN[id] == true end
function IsSpellKnown(id) return KNOWN[id] == true end
function GetNumShapeshiftForms() return 3 end
local FORMS = { 2457, 71, 2458 }
function GetShapeshiftFormInfo(i) return "icon:" .. FORMS[i], i == 3, true, FORMS[i] end
function GetShapeshiftForm() return 3 end
-- A made-up Forever warrior tree: Flurry and Sweeping Strikes taken, Death Wish not; no Enrage,
-- Last Stand or Shield Wall talent (as if Forever had moved them).
local TALENTS = { { "Flurry", 3, 5 }, { "Sweeping Strikes", 1, 1 }, { "Death Wish", 0, 1 }, { "Improved Overpower", 2, 2 }, { "Anger Management", 0, 1 } }
-- Forever's talents are a trait tree (no GetNumTalentTabs/GetTalentInfo there): one node per
-- talent, its entry's definition naming the spell. Spell IDs 900001+ stand for Forever's own.
for i, t in ipairs(TALENTS) do SPELLS[900000 + i] = t[1] end
C_ClassTalents = { GetActiveConfigID = function() return 77 end }
C_Traits = {
	GetConfigInfo = function(id) return id == 77 and { treeIDs = { 5 } } or nil end,
	GetTreeNodes = function() local n = {} for i = 1, #TALENTS do n[i] = 100 + i end return n end,
	GetNodeInfo = function(_, node) local t = TALENTS[node - 100]
		return { ID = node, isVisible = true, entryIDs = { node * 10 }, ranksPurchased = t[2], maxRanks = t[3] } end,
	GetEntryInfo = function(_, entry) return { definitionID = entry + 1 } end,
	GetDefinitionInfo = function(def) return { spellID = 900000 + (def - 1) / 10 - 100 } end,
}
function IsInGroup() return false end
function UnitExists() return false end
function UnitIsDead() return false end
function UnitCanAttack() return false end
Enum.SpellBookSpellBank = { Player = 0 }
local BOOK = { 7384, 6572, 5308, 34428, 7386, 1160, 2687, 1680, 1715, 100, 772, 78, 6673, 6552, 23881, 1719, 2457, 71, 2458 }
for _, id in ipairs(BOOK) do KNOWN[id] = true end
C_SpellBook = {
	GetNumSpellBookSkillLines = function() return 1 end,
	GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #BOOK } end,
	GetSpellBookItemInfo = function(i) local id = BOOK[i] return { name = SPELLS[id], iconID = "icon:" .. id, spellID = id, isPassive = false } end,
}
C_XMLUtil = { GetTemplateInfo = function() return nil end }
''')
lua.execute("strmatch, strsub, strbyte, strchar, strfind, strlen, strrep, strformat = string.match, string.sub, string.byte, string.char, string.find, string.len, string.rep, string.format tremove, tconcat, floor = table.remove, table.concat, math.floor")
for lib in ("LibStub/LibStub.lua", "AceSerializer-3.0/AceSerializer-3.0.lua", "LibDeflate/LibDeflate.lua"):
    lua.execute(f'dofile("{SRC}/libs/{lib}")')
for f in ("AlertSpells", "AlertData", "AlertFX", "Alerts", "Forge"):
    load(f"{SRC}/{f}.lua")
lua.execute(r'''
local ns = SanctuaryUI
ns.Pods = {}
ns.Alerts.Init()
local list = PROFILE.alerts.list
local D = ns.AlertData
for _, key in ipairs({ "execute", "sunder", "bloodrage" }) do
	local a = D.New(key, "WARRIOR", list)
	list[#list + 1] = a
end
list[1].show.effects = { { kind = "socket" }, { kind = "edge" }, { kind = "globe", look = "fury", globe = "health" } }
list[1].show.sound = "chime"
list[2].only.combat = "combat"
list[4].on = false
ns.Alerts.ApplySettings()
ns.Forge.Open(list[1].id)
FORGE = ns.Forge.Debug()
''')


def shot(name, setup="", play=None, after="", post=""):
    lua.execute(setup + '''
    local d = FORGE
    d.ui.playFrom = nil
    SanctuaryUI.Forge.Debug().frame:Hide() SanctuaryUI.Forge.Debug().frame:Show()
    ''')
    lua.execute("SanctuaryUI.Forge.Open() " + after)
    if play is not None:
        lua.execute(f'''
        local d = FORGE
        d.ui.playFrom = GetTime() - {play}
        local tick = d.frame.scripts.OnUpdate
        tick(d.frame)
        d.ui.playFrom = d.stage.startedAt
        for i = 1, 3 do tick(d.frame) end
        ''')
    if post:
        lua.execute(post)
    lua.execute('''
    HIDDEN = {}
    for _, w in ipairs(ALL) do
        if w.shown and w.alpha == 0 then w.shown = false HIDDEN[#HIDDEN + 1] = w end
    end
    ''')
    draw(os.path.join(OUT, name), "SanctuaryUIForge", K=1.0, pad=10)
    lua.execute("for _, w in ipairs(HIDDEN) do w.shown = true end")
    print("wrote", name)


shot("forge-show.png", 'FORGE.ui.open = "show" FORGE.ui.tab = "screen"', play=1.0)
shot("forge-globes.png", 'FORGE.ui.open = "show" FORGE.ui.tab = "console"', play=1.0)
shot("forge-only.png", 'FORGE.ui.open = "only"')
shot("forge-only-more.png", 'FORGE.ui.open = "only" FORGE.ui.onlyTab = "numbers" local a = PROFILE.alerts.list[1] a.only.pctKind = "health" a.only.pctUnit = "target" a.only.pct = 20 a.only.countKind = "item" a.only.countItem = "Heavy Shot" a.only.countOp = "below" a.only.count = 50')
shot("forge-sound.png", 'FORGE.ui.open = "sound"')
lua.execute("SanctuaryUI.Forge.New()")
shot("forge-new.png")
shot("forge-spell.png", 'FORGE.ui.open = "spell" local a = PROFILE.alerts.list[#PROFILE.alerts.list] a.trigger.kind = "cast" a.trigger.outcomes = { ["player:BLOCK"] = true }')
shot("forge-export.png", after='SanctuaryUI.Forge.ShowShare("export")')
shot("forge-buffs.png", 'FORGE.ui.open = "spell" local a = PROFILE.alerts.list[#PROFILE.alerts.list] a.trigger.kind = "buff" a.spell = ""')
# The socket's look: a bigger buff socket, its time as a bar, stacks above it, a small name.
shot("forge-look.png", 'FORGE.ui.open = "look" local a = PROFILE.alerts.list[#PROFILE.alerts.list] a.trigger.kind = "buff" a.spell = "Maelstrom Weapon" a.show.effects = { { kind = "socket" } } a.show.size = 80 a.show.time = "bar" a.show.count = "ABOVE" a.show.countSize = 1.4 a.show.nameSize = 0.75', play=1.0)
shot("forge-cleanse.png", 'FORGE.ui.open = "when" local a = PROFILE.alerts.list[#PROFILE.alerts.list] a.trigger.kind = "cleanse" a.trigger.cleanse = "pick" a.trigger.types = { Poison = true, Curse = true } a.spell = "" a.show.effects = { { kind = "socket" } }')
shot("forge-targetcast.png", 'FORGE.ui.open = "when" local a = PROFILE.alerts.list[#PROFILE.alerts.list] a.trigger.kind = "targetcast" a.spell = "Pummel" a.trigger.interrupt = true')
# The stage playing the new ground and screen effects (ADD glows drawn as plain overlays here).
lua.execute('''
local list = PROFILE.alerts.list
local a = list[1]
a.show.effects = { { kind = "sigil" }, { kind = "pillar" }, { kind = "orbit" }, { kind = "shockwave" } }
a.show.color = "holy"
SanctuaryUI.Alerts.ApplySettings()
FORGE.ui.selected = a.id
''')
shot("forge-stage-fx.png", 'FORGE.ui.open = "show" FORGE.ui.tab = "screen"', play=0.45,
     post="for _, w in ipairs(ALL) do if w.blend == 'ADD' then w.blend = 'ADDX' end end")
lua.execute("for _, w in ipairs(ALL) do if w.blend == 'ADDX' then w.blend = 'ADD' end end")
e, p = lua.eval("ERRORS"), lua.eval("PRINTED")
errs = [e[i] for i in range(1, len(e) + 1)]
logs = [p[i] for i in range(1, len(p) + 1) if "forge" in str(p[i]).lower() or "error" in str(p[i]).lower()]
print("errors:", errs[:10], "logs:", logs[:10])

# ---- clicking through a new alert, as a player would, and what it saves
lua.execute(r'''
local ns = SanctuaryUI
local F = ns.Forge
local function visible(w) while w do if not w.shown then return false end w = w.parent end return true end
local function inside(w, root)
	if not root then return true end
	while w do if w == root then return true end w = w.parent end
	return false
end
function CLICK(text, where)
	local root = where == "drawer" and FORGE.frame.drawer or where == "left" and nil
	for _, w in ipairs(ALL) do
		if w.kind == "FontString" and w.text == text and visible(w) and inside(w, root) then
			local b = w.parent
			while b and not (b.scripts and b.scripts.OnClick) do b = b.parent end
			if b then b.scripts.OnClick(b) return true end
		end
	end
	error("nothing to click says " .. text .. " (drawer: " .. tostring(FORGE.ui.open) .. ")")
end
FAILS = {}
function CHECK(ok, what) io.write((ok and "ok   " or "FAIL ") .. what .. "\n") if not ok then FAILS[#FAILS + 1] = what end end
SanctuaryUI.Forge.Open()
local before = #PROFILE.alerts.list
F.New()
local list = PROFILE.alerts.list
local a = list[#list]
CHECK(#list == before + 1 and a.trigger.kind == "", "Forge a new alert adds a blank one")
CLICK("Something happens in the fight")
CHECK(a.trigger.kind == "reaction" and a.trigger.outcomes["target:DODGE"], "picking the moment fills it in (your target dodges)")
CHECK(FORGE.ui.open == "spell", "and walks on to the spell")
CLICK("Revenge", "drawer")
CHECK(a.spell == "Revenge" and a.name == "Revenge", "a suggestion names it")
CHECK(a.trigger.outcomes["player:BLOCK"] and a.trigger.outcomes["player:PARRY"] and not a.trigger.outcomes["target:DODGE"] and a.trigger.stance == 71,
	"and fills in its outcomes and stance (block, dodge or parry; Defensive Stance)")
CHECK(FORGE.ui.open == "show", "its length known, it skips straight to the effects")
CLICK("5 seconds")
CLICK("8 seconds")
CHECK(a.trigger.seconds == 8 and FORGE.ui.open == "show", "the length can still be changed: 8 seconds")
-- The x on a word takes it away.
local function CLEAR(label)
	for _, w in ipairs(ALL) do
		if w.kind == "FontString" and w.text == label and visible(w) then
			local chip = w.parent
			if chip.clear and chip.clear.shown then chip.clear.scripts.OnClick(chip.clear) return true end
		end
	end
	error("no x on " .. label)
end
CLICK("ON YOUR SCREEN", "drawer")
CLICK("Shout", "drawer")
CLICK("Edge glow", "drawer")
CHECK(#a.show.effects == 3 and a.show.effects[2].kind == "shout" and a.show.effects[3].kind == "edge", "effects stack (socket, shout, edge)")
CLICK("Big socket", "drawer")
CHECK(#a.show.effects == 2 and a.show.effects[1].kind == "shout", "clicking one again takes it off")
CLICK("GLOBES & STATUES")
CLICK("Rime", "drawer")
CHECK(a.show.effects[3] and a.show.effects[3].kind == "globe" and a.show.effects[3].look == "rime", "a globe look goes on")
CLICK("health globe")
CHECK(a.show.effects[3].globe == "health", "and onto the health globe")
FORGE.ui.onlyTab = nil
CLICK("any time")
CLICK("In combat", "drawer")
CLICK("In a dungeon or raid", "drawer")
CHECK(a.only.combat == "combat" and a.only.place == "instance", "conditions")
CLICK("NUMBERS: HEALTH, POWER, COUNTS", "drawer")
CLICK("My target's", "drawer")
CLICK("20%", "drawer")
CHECK(a.only.pctKind == "health" and a.only.pctUnit == "target" and a.only.pct == 20 and a.only.pctOp == "below", "my target's health below 20%")
CLICK("Combo points", "drawer")
CLICK("5", "drawer")
CHECK(a.only.countKind == "combo" and a.only.count == 5 and a.only.countOp == "atleast", "at least 5 combo points")
CHECK(pcall(CLICK, "my target's health below 20%") and pcall(CLICK, "at least 5 combo points"), "both read in the sentence")
CLEAR("my target's health below 20%")
CLEAR("at least 5 combo points")
CHECK(a.only.pctKind == "off" and a.only.countKind == "off", "and their x's take them off")
FORGE.ui.onlyTab = nil
F.RenderDrawer()
CLICK("None")
CLICK("> War horn")
CHECK(a.show.sound == "horn", "a sound")
CLEAR("War horn")
CHECK(a.show.sound == "none", "its x takes it off again")
CLEAR("in combat")
CHECK(a.only.combat == "any" and a.only.place == "instance", "a condition's x clears just that one")
local before = #a.show.effects
CLEAR("Shout")
CHECK(#a.show.effects == before - 1 and a.show.effects[1].kind == "edge", "an effect's x removes it")
CHECK(not pcall(CLICK, "your own attacks only"), "no own-attacks word when only your own outcomes count (Revenge)")
-- A recipe, one click (the left column's).
local n = #list
FORGE.ui.open = "when"
F.Open()
CLICK("Victory Rush")
CHECK(#list == n + 1 and list[#list].template == "victoryRush", "a recipe adds a ready alert")
-- A buff alert can't keep effects the game can't run.
local r = list[#list - 1]
FORGE.ui.selected = r.id
FORGE.ui.open = "when"
F.Open()
CLICK("A buff lands on you")
local kinds = {}
for _, e in ipairs(r.show.effects) do kinds[#kinds + 1] = e.kind end
CHECK(r.trigger.kind == "buff" and table.concat(kinds, ",") == "edge", "turning it into a buff alert keeps only what the game can run: " .. table.concat(kinds, ","))
-- The second set of kinds, from the cards.
F.New()
local k2 = list[#list]
CLICK("Your target casts")
CHECK(k2.trigger.kind == "targetcast" and FORGE.ui.open == "spell", "your target casts: on to the skill that answers it")
CLICK("Pummel", "drawer")
CHECK(k2.spell == "Pummel" and k2.name == "Pummel", "Pummel, suggested for a warrior")
FORGE.ui.open = "when"
F.Open()
CLICK("Only ones I can interrupt", "drawer")
CHECK(k2.trigger.interrupt == true, "only casts that can be interrupted")
CLICK("In or out of range")
FORGE.ui.open = "when"
F.Open()
CLICK("Out of range", "drawer")
CHECK(k2.trigger.kind == "range" and k2.trigger.range == "out", "range: out of range")
CLICK("A buff is missing")
CHECK(k2.trigger.kind == "missing", "a buff is missing")
FORGE.ui.open = "when"
F.Open()
CLICK("You're poisoned, cursed...")
local kinds2 = {}
for _, e in ipairs(k2.show.effects) do kinds2[#kinds2 + 1] = e.kind end
CHECK(k2.trigger.kind == "cleanse" and k2.trigger.cleanse == "pick" and k2.trigger.types.Poison and k2.trigger.types.Magic,
	"cleanse, for a class that can't: all four kinds picked")
CHECK(FORGE.ui.open == "show" and #kinds2 > 0, "and no spell to pick: straight to the effects (" .. table.concat(kinds2, ",") .. ")")
FORGE.ui.open = "when"
F.Open()
CLICK("Curses", "drawer")
CHECK(not k2.trigger.types.Curse and k2.trigger.types.Poison, "a kind clicked off")
-- Suggestions follow Forever's talents (the client's list): Death Wish and Sweeping Strikes are
-- talents here, Last Stand and Shield Wall's talents aren't, Enrage has no talent.
local names = {}
for _, sg in ipairs(SanctuaryUI.AlertData.Suggestions("WARRIOR", "cast")) do names[sg.name] = true end
CHECK(names["Death Wish"] and names["Sweeping Strikes"] and names["Sunder Armor"], "talent and trainable suggestions show")
CHECK(not names["Last Stand"], "a suggestion whose talent Forever doesn't list is left out")
local buffs = {}
for _, sg in ipairs(SanctuaryUI.AlertData.Suggestions("WARRIOR", "buff")) do buffs[sg.name] = true end
CHECK(buffs["Flurry"] and not buffs["Enrage"] and buffs["Battle Shout"], "procs: Flurry (a talent) yes, Enrage (no talent here) no, Battle Shout (trained) yes")
-- Round trip through the share panel.
F.ShowShare("export")
local text = D and nil
''')
lua.execute(r'''
local ns = SanctuaryUI
local list = PROFILE.alerts.list
local text = ns.AlertData.Encode({ list[1], list[2] })
local got = ns.AlertData.Decode(text)
local desc = {}
for _, e in ipairs(got and got[1].show.effects or {}) do desc[#desc + 1] = e.kind .. ":" .. tostring(e.look) end
local want = {}
for _, e in ipairs(list[1].show.effects) do want[#want + 1] = e.kind .. ":" .. tostring(e.look) end
CHECK(got and #got == 2 and table.concat(desc, ",") == table.concat(want, ","), "export and import keep the effects: " .. (got and got[1].name or "?") .. " " .. table.concat(desc, ","))
''')
f = lua.eval("FAILS")
print("FORGE FLOW:", "all passed" if len(f) == 0 else f"{len(f)} failed")
