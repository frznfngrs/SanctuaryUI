SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.AlertData = ns.AlertData or {}
local D = ns.AlertData

-- Skill alerts, the data side: what an alert is, the recipes each class starts from, the
-- effects an alert can show, the sentence that says what it does, and the strings alerts are
-- shared with. The Forge (Forge.lua) edits these; Alerts.lua and AlertFX.lua play them.
--
-- An alert is plain data (no code, ever), so one pasted from someone else can only be a wrong
-- setting, never a script. Clean() keeps only the fields below, of the right type and in range.
--
--   id, name, on, class (nil = any class), template (the recipe it came from), spell (a name or
--   an ID; for buffs, several with commas), spellID (for the icon), trigger, only, show
--   trigger.kind:
--     usable    the game says you can press the skill (Execute, Victory Rush, Hammer of Wrath)
--     reaction  for `seconds` after an outcome in the fight (Overpower after a dodge); `yours`
--               counts your target's outcomes only when your own attack caused them; `stance`
--               is the stance the skill needs (shown on the corner, and its usability trusted)
--     cast      for `seconds` after you cast the spell; `targetBound` ends it on a new target
--     buff      while the buff is on you, shown by the client itself (exact in combat), so
--               only the effects in BUFF_EFFECTS, no conditions and no sound
--     missing   while none of the buffs is on you: read out of combat; in combat it holds what
--               it knew and clears when you cast one of them (the game hides buffs then)
--     cleanse   while a debuff is on you of a kind you can cleanse (`cleanse` = "mine"), or of
--               the kinds in `types` ("pick"); shown by the client itself, like buff
--     targetcast while your enemy target casts; `interrupt` keeps to casts that can be
--               interrupted (when the game says); the spell is the skill that answers it
--     range     while your enemy target is in (`range` = "in") or out ("out") of the
--               spell's range
--   only: combat (any | combat | calm), stance (0 = any, or a stance/form's spell ID),
--     target (any | enemy | boss), group (any | group | solo), place (any | instance | world),
--     pctKind (off | health | power) of pctUnit (player | target | focus), pctOp (below |
--       above) pct (a percent): in combat the game hides these, so there the alert only fades
--       by them (the game turns the hidden value into opacity; see Alerts.lua Gate)
--     countKind (off | combo | item, countItem a name or ID), countOp (atleast | below) count
--   show: effects (a list, see EFFECTS), color (COLORS), icon (blank = the spell's), text
--     (blank = the spell's name), timer, sound; the socket's look: size (0 = Options' socket
--     size), time (TIME_STYLES: how its time left shows), count (COUNT_SPOTS: where a buff's
--     stacks sit), countSize (of the usual), countX / countY (a nudge, in pixels), nameSize
--     (its name's size, of the usual; 0 hides the name)

D.PREFIX = "!SUIA1!"
local MAX_LEN = 512 * 1024
local MAX_ALERTS = 60
local MAX_EFFECTS = 8

D.KINDS = { "reaction", "usable", "cast", "buff", "missing", "cleanse", "targetcast", "range" }
D.KIND_NAMES = {
	usable = "A skill lights up",
	reaction = "Something happens in the fight",
	cast = "You cast a spell",
	buff = "A buff lands on you",
	missing = "A buff is missing",
	cleanse = "You're poisoned, cursed...",
	targetcast = "Your target casts",
	range = "In or out of range",
}
D.KIND_HELP = {
	usable = "The game says you can press it now: Execute, Victory Rush, Hammer of Wrath.",
	reaction = "Your target dodges, you parry, you block... Overpower, Revenge, Riposte.",
	cast = "A timer runs after it: Sunder Armor, a shout, a debuff you keep up.",
	buff = "Clearcasting, Shadow Trance, Slice and Dice. Exact even in combat.",
	missing = "Battle Shout fell off; no Inner Fire before the pull.",
	cleanse = "A poison, curse, disease or magic on you. Exact even in combat.",
	targetcast = "Time to Pummel, Kick or Counterspell.",
	range = "Charge range; too far for melee. Works in combat.",
}
-- Kinds the game draws itself (an AuraContainer): exact in combat, but only BUFF_EFFECTS, no
-- conditions and no sound.
D.GAME_DRAWN = { buff = true, cleanse = true }
function D.GameDrawn(kind)
	return D.GAME_DRAWN[kind] == true
end
-- What a kind's alert shows when no spell names it (a texture, or a spell to take one from).
D.KIND_ICON = { cleanse = 136066, targetcast = 6552, missing = 6673 }
D.DISPEL_TYPES = { "Magic", "Curse", "Poison", "Disease" }
D.DISPEL_NAMES = { Magic = "Magic", Curse = "Curses", Poison = "Poisons", Disease = "Diseases" }
-- What each kind is, in combat, on this client (the Forge's note under the preview).
D.KIND_TRUTH = {
	reaction = "Works in combat: the game tells us every dodge, parry and block. In a group only the ones your own swings and skills caused count.",
	usable = "Works in combat: the game answers \"can I press this now?\" at any time.",
	cast = "Works in combat: your own casts are always known. The time is the spell's usual length; the game hides the real debuff on your target.",
	buff = "Exact in combat, with the real time left and stacks, because the game itself shows it. The catch: only a socket, an edge glow and a shout, and no sound or \"only if\".",
	missing = "Exact out of combat, where it matters most: before the pull. In combat the game hides buffs from addons, so it keeps what it knew as the fight began, and clears when you cast the buff.",
	cleanse = "Exact in combat, with the debuff's own icon and time, because the game itself shows it. The catch, as with buffs: only a socket, an edge glow and a shout, and no sound or \"only if\".",
	targetcast = "The game tells addons when your target starts and stops a cast. Whether a cast can be interrupted may be hidden in combat; then every cast shows. Not yet tried in game: tell us how it goes.",
	range = "Works in combat: the game answers \"is my target in range of this?\" at any time. Needs an enemy target.",
}

-- Melee outcomes UNIT_COMBAT reports in plain words, on you and your target.
D.OUTCOMES = {
	["target:DODGE"] = "Your target dodges",
	["target:PARRY"] = "Your target parries",
	["target:BLOCK"] = "Your target blocks",
	["player:DODGE"] = "You dodge",
	["player:PARRY"] = "You parry",
	["player:BLOCK"] = "You block",
}
D.OUTCOME_ORDER = { "target:DODGE", "target:PARRY", "target:BLOCK", "player:DODGE", "player:PARRY", "player:BLOCK" }

D.SOUNDS = {
	none = false,
	chime = { 12889, "ALARM_CLOCK_WARNING_3" },
	warning = { 8959, "RAID_WARNING" },
	bell = { 8960, "READY_CHECK" },
	gong = { 8458, "PVP_THROUGH_QUEUE" },
	horn = { 8459, "PVP_ENTER_QUEUE" },
	anvil = { 3175, "UI_BLACKSMITHING_CRAFT" },
}
D.SOUND_NAMES = { none = "None", chime = "Chime", warning = "Raid warning", bell = "Ready check", gong = "Gong", horn = "War horn", anvil = "Anvil" }
D.SOUND_ORDER = { "none", "chime", "warning", "bell", "gong", "horn", "anvil" }

-- Colours an alert's effects take. tint: GlobeAura.lua's for globe looks.
D.COLORS = {
	ice = { 0.56, 0.82, 1.0, tint = "frost", name = "Ice" },
	ember = { 1.0, 0.6, 0.25, tint = "fire", name = "Ember" },
	blood = { 0.9, 0.2, 0.15, tint = "blood", name = "Blood" },
	holy = { 1.0, 0.86, 0.5, tint = "holy", name = "Holy" },
	fel = { 0.5, 1.0, 0.4, tint = "nature", name = "Fel" },
	void = { 0.7, 0.48, 1.0, tint = "shadow", name = "Void" },
	storm = { 0.45, 0.7, 1.0, tint = "storm", name = "Storm" },
	steel = { 0.8, 0.84, 0.9, tint = "steel", name = "Steel" },
}
D.COLOR_ORDER = { "ice", "ember", "blood", "holy", "fel", "void", "storm", "steel" }

-- The effects an alert can show. thumb: its picture's place in Art/forge.png's gallery.
D.EFFECTS = {
	socket = { name = "Big socket", desc = "over your head, with its time", thumb = 22, tab = "screen" },
	shout = { name = "Shout", desc = "its name, in big letters", thumb = 23, tab = "screen" },
	bar = { name = "Timer bar", desc = "a D3 bar draining", thumb = 24, tab = "screen" },
	edge = { name = "Edge glow", desc = "the screen's edges pulse", thumb = 25, tab = "screen" },
	vignette = { name = "Screen pulse", desc = "one heartbeat of colour", thumb = 26, tab = "screen" },
	sigil = { name = "Sigil", desc = "a rune circle turning on the ground at your feet", thumb = 27, tab = "screen" },
	cursor = { name = "Ring on your cursor", desc = "follows the mouse", thumb = 28, tab = "screen" },
	shockwave = { name = "Shockwave", desc = "a ring bursts out from you", thumb = 32, tab = "screen" },
	pillar = { name = "Pillar of light", desc = "a column of light on you", thumb = 33, tab = "screen" },
	orbit = { name = "Orbiting embers", desc = "motes circling you", thumb = 34, tab = "screen" },
	barglow = { name = "Light its socket", desc = "the bar's proc light on the skill", thumb = 29, tab = "bars" },
	globe = { name = "Globe look", tab = "console" },
	statue = { name = "Statue", tab = "console" },
}
-- The socket's look, per alert.
D.SOCKET_MIN, D.SOCKET_MAX = 24, 160
D.TIME_STYLES = {
	{ key = "sweep", name = "Sweep", desc = "the icon darkens round like a clock as the time runs out" },
	{ key = "number", name = "Number", desc = "the seconds left in big numbers over the icon" },
	{ key = "both", name = "Sweep and number", desc = "the clock sweep with the seconds over it" },
	{ key = "bar", name = "Timer bar", desc = "a thin bar under the icon that drains" },
	{ key = "none", name = "Nothing", desc = "no time shown" },
}
D.TIME_NAMES = {}
for _, t in ipairs(D.TIME_STYLES) do D.TIME_NAMES[t.key] = t.name end
-- Where a buff's stacks sit: corners and middle inside the icon, or above and below it.
D.COUNT_SPOTS = {
	{ key = "BOTTOMRIGHT", name = "Bottom right" },
	{ key = "BOTTOMLEFT", name = "Bottom left" },
	{ key = "TOPRIGHT", name = "Top right" },
	{ key = "TOPLEFT", name = "Top left" },
	{ key = "CENTER", name = "Middle" },
	{ key = "ABOVE", name = "Above it" },
	{ key = "BELOW", name = "Below it" },
}
D.COUNT_NAMES = {}
for _, c in ipairs(D.COUNT_SPOTS) do D.COUNT_NAMES[c.key] = c.name end

-- An alert's socket look, filled for alerts saved before it existed.
function D.SocketLook(a, defaultSize)
	local sh = a.show
	local time = D.TIME_NAMES[sh.time or ""] and sh.time or (sh.timer == false and "none" or "sweep")
	local size = (sh.size and sh.size > 0) and sh.size or defaultSize
	return size, time, D.COUNT_NAMES[sh.count or ""] and sh.count or "BOTTOMRIGHT",
		sh.countSize or 1, sh.countX or 0, sh.countY or 0, sh.nameSize or 1
end

D.SCREEN_ORDER = { "socket", "shout", "bar", "edge", "vignette", "sigil", "shockwave", "pillar", "orbit", "cursor" }
D.BUFF_EFFECTS = { socket = true, edge = true, shout = true }

-- The sigil's styles: D3's own ground runes (tools/build_alert_d3fx.py).
D.SIGIL_STYLES = {
	{ key = "runes", name = "Rune ring", desc = "the Demon Hunter's trap rune", thumb = 37, slot = "alertSigilRunes" },
	{ key = "thorn", name = "Thorn ring", desc = "Marked for Death's ring", thumb = 27, slot = "alertSigilThorn" },
	{ key = "necro", name = "Necro sigil", desc = "the Necromancer's leech rune", thumb = 36, slot = "alertSigilNecro" },
	{ key = "pentagram", name = "Pentagram", desc = "Diablo's shadow port", thumb = 38, slot = "alertSigilPentagram" },
}
D.SIGIL_BY_KEY = {}
for _, st in ipairs(D.SIGIL_STYLES) do D.SIGIL_BY_KEY[st.key] = st end

-- Globe looks (GlobeAura.lua draws them): look/choice as GlobeAura's LookOf reads them.
D.LOOKS = {
	{ key = "radiate", name = "Radiance", desc = "rays off the glass", thumb = 0, choice = "radiate" },
	{ key = "storm", name = "Storm", desc = "arcs crawl on the globe", thumb = 1, storm = true },
	{ key = "swirl", name = "Swirl", desc = "light wheels round it", thumb = 2, choice = "swirl" },
	{ key = "fury", name = "Fury", desc = "the gargoyle wakes, a whirlpool", thumb = 3, choice = "fury", globe = "health" },
	{ key = "pour", name = "Pour", desc = "light pours in", thumb = 4, choice = "pour" },
	{ key = "inhale", name = "Inhale", desc = "rays drawn inward", thumb = 5, choice = "inhale" },
	{ key = "upwell", name = "Upwell", desc = "the liquid glows and rises", thumb = 6, choice = "upwell" },
	{ key = "shell", name = "Crystal shell", desc = "facets over the glass", thumb = 7, choice = "shell" },
	{ key = "aegis", name = "Aegis", desc = "a golden rune band", thumb = 8, choice = "aegis" },
	{ key = "rime", name = "Rime", desc = "frost grows in", thumb = 9, choice = "rime" },
	{ key = "hex", name = "Hex ward", desc = "violet ward lines", thumb = 10, choice = "hex" },
	{ key = "bulwark", name = "Bulwark", desc = "iron plates", thumb = 11, choice = "bulwark" },
	{ key = "halo", name = "Halo", desc = "a ring of light above", thumb = 12, choice = "halo" },
	{ key = "bloom", name = "Bloom", desc = "leaves drift up", thumb = 13, choice = "bloom" },
	{ key = "vines", name = "Vines", desc = "a vine over the glass", thumb = 14, choice = "vines" },
	{ key = "veil", name = "Veil", desc = "curtains of light", thumb = 15, choice = "veil" },
	{ key = "rain", name = "Rain", desc = "drops ring the liquid", thumb = 16, choice = "rain" },
	{ key = "pulse", name = "Pulse", desc = "a beat through the liquid", thumb = 17, choice = "pulse" },
	{ key = "embers", name = "Embers", desc = "sparks rise", thumb = 18, choice = "embers" },
}
D.LOOK_BY_KEY = {}
for _, l in ipairs(D.LOOKS) do D.LOOK_BY_KEY[l.key] = l end
D.STATUES = {
	{ key = "angel", name = "Angel's eyes", desc = "blue and wispy", thumb = 19 },
	{ key = "gargoyle", name = "Gargoyle's eyes", desc = "red and burning", thumb = 20 },
	{ key = "wings", name = "Angel's wings", desc = "golden light", thumb = 21 },
}
D.STATUE_BY_KEY = {}
for _, s in ipairs(D.STATUES) do D.STATUE_BY_KEY[s.key] = s end
D.GLOBE_NAMES = { health = "health globe", power = "resource globe" }

D.COMBAT_NAMES = { any = "Any time", combat = "In combat", calm = "Out of combat" }
D.TARGET_NAMES = { any = "Any target", enemy = "An enemy targeted", boss = "Your target is a boss" }
D.GROUP_NAMES = { any = "Alone or grouped", group = "In a group", solo = "Alone" }
D.PLACE_NAMES = { any = "Anywhere", instance = "In a dungeon or raid", world = "Out in the world" }
D.PCT_KINDS = { off = "Off", health = "Health", power = "Power" }
D.PCT_UNITS = { player = "Mine", target = "My target's", focus = "My focus's" }
D.PCT_OPS = { below = "below", above = "above" }
D.PCT_STEPS = { 10, 20, 30, 35, 50, 75, 90 }
D.COUNT_KINDS = { off = "Off", combo = "Combo points", item = "An item in my bags" }
D.COUNT_OPS = { atleast = "at least", below = "fewer than" }
D.COUNT_STEPS = { 1, 2, 3, 4, 5 } -- combo points
D.ITEM_STEPS = { 1, 5, 10, 20, 50, 100 }

-- The percent condition in words ("my target's health below 20%"), or nil when off.
function D.PctWords(only)
	if not only or only.pctKind == "off" or not D.PCT_KINDS[only.pctKind or "off"] then return nil end
	local whose = ({ player = "my", target = "my target's", focus = "my focus's" })[only.pctUnit] or "my"
	local what = only.pctKind == "power" and "power" or "health"
	return ("%s %s %s %d%%"):format(whose, what, only.pctOp == "above" and "above" or "below", only.pct or 35)
end

-- The count condition in words ("at least 5 combo points", "fewer than 20 Heavy Shot"), or nil.
function D.CountWords(only)
	if not only or only.countKind == "off" or not D.COUNT_KINDS[only.countKind or "off"] then return nil end
	local what = only.countKind == "combo" and "combo points" or ((only.countItem or "") ~= "" and only.countItem or "(an item)")
	return ("%s %d %s"):format(only.countOp == "below" and "fewer than" or "at least", only.count or 1, what)
end

-- Recipes: what "New alert" offers per class, ready to use. id: a spell to name it by (so it
-- reads in your language); name: the English name if the id gives nothing. seed: added on a
-- character's first visit, so a class has something useful before the Forge is ever opened.
local S = function(kind, more) local t = { kind = kind } for k, v in pairs(more or {}) do t[k] = v end return t end
D.TEMPLATES = {
	{ key = "overpower", class = "WARRIOR", id = 7384, name = "Overpower", seed = true, note = "after your target dodges",
		trigger = S("reaction", { outcomes = { ["target:DODGE"] = true }, yours = true, seconds = 5, stance = 2457 }),
		effects = { { kind = "socket" }, { kind = "barglow" } }, color = "ice" },
	{ key = "revenge", class = "WARRIOR", id = 6572, name = "Revenge", note = "after you block, dodge or parry",
		trigger = S("reaction", { outcomes = { ["player:DODGE"] = true, ["player:PARRY"] = true, ["player:BLOCK"] = true }, seconds = 5, stance = 71 }),
		effects = { { kind = "socket" } }, color = "steel" },
	{ key = "execute", class = "WARRIOR", id = 5308, name = "Execute", note = "when your target is low",
		trigger = S("usable"), effects = { { kind = "shout" }, { kind = "vignette" } }, color = "blood" },
	{ key = "victoryRush", class = "WARRIOR", id = 34428, name = "Victory Rush", note = "after a killing blow",
		trigger = S("usable"), effects = { { kind = "socket" } }, color = "holy" },
	{ key = "sunder", class = "WARRIOR", id = 7386, name = "Sunder Armor", note = "a 30 s timer",
		trigger = S("cast", { seconds = 30, targetBound = true }), effects = { { kind = "bar" } }, color = "ember" },
	{ key = "demoShout", class = "WARRIOR", id = 1160, name = "Demoralizing Shout", note = "a 30 s timer",
		trigger = S("cast", { seconds = 30 }), effects = { { kind = "bar" } }, color = "ember" },
	{ key = "bloodrage", class = "WARRIOR", id = 2687, name = "Bloodrage", note = "the gargoyle wakes",
		trigger = S("cast", { seconds = 10 }), effects = { { kind = "globe", look = "fury", globe = "health" } }, color = "blood" },
	{ key = "riposte", class = "ROGUE", id = 14251, name = "Riposte", seed = true, note = "after you parry",
		trigger = S("reaction", { outcomes = { ["player:PARRY"] = true }, seconds = 5 }),
		effects = { { kind = "socket" }, { kind = "edge" } }, color = "ember" },
	{ key = "sliceAndDice", class = "ROGUE", id = 5171, name = "Slice and Dice", note = "while it's on you",
		trigger = S("buff"), effects = { { kind = "socket" } }, color = "holy" },
	{ key = "counterattack", class = "HUNTER", id = 19306, name = "Counterattack", seed = true, note = "after you parry",
		trigger = S("reaction", { outcomes = { ["player:PARRY"] = true }, seconds = 5 }), effects = { { kind = "socket" } }, color = "ember" },
	{ key = "mongooseBite", class = "HUNTER", id = 1495, name = "Mongoose Bite", seed = true, note = "after your target dodges",
		trigger = S("reaction", { outcomes = { ["target:DODGE"] = true }, yours = true, seconds = 5 }), effects = { { kind = "socket" } }, color = "fel" },
	{ key = "quickShots", class = "HUNTER", id = 6150, name = "Quick Shots", note = "while it's on you",
		trigger = S("buff"), effects = { { kind = "socket" }, { kind = "edge" } }, color = "ember" },
	{ key = "clearcastingMage", class = "MAGE", id = 12536, name = "Clearcasting", seed = true, note = "a free spell",
		trigger = S("buff"), effects = { { kind = "socket" }, { kind = "edge" } }, color = "ice" },
	{ key = "shadowTrance", class = "WARLOCK", id = 17941, name = "Shadow Trance", seed = true, note = "an instant Shadow Bolt",
		trigger = S("buff"), effects = { { kind = "socket" }, { kind = "edge" } }, color = "void" },
	{ key = "clearcastingDruid", class = "DRUID", id = 16870, name = "Clearcasting", seed = true, note = "a free spell",
		trigger = S("buff"), effects = { { kind = "socket" }, { kind = "edge" } }, color = "fel" },
	{ key = "clearcastingShaman", class = "SHAMAN", id = 16246, name = "Clearcasting", note = "cheaper spells",
		trigger = S("buff"), effects = { { kind = "socket" } }, color = "storm" },
	{ key = "hammerOfWrath", class = "PALADIN", id = 24275, name = "Hammer of Wrath", note = "when your target is low",
		trigger = S("usable"), effects = { { kind = "shout" }, { kind = "socket" } }, color = "holy" },
	{ key = "surgeOfLight", class = "PRIEST", name = "Surge of Light", note = "a free Smite or Flash Heal",
		trigger = S("buff"), effects = { { kind = "socket" }, { kind = "edge" } }, color = "holy" },
	-- The second set: missing buffs, debuffs to cleanse, target casts, range.
	{ key = "cleanseMe", name = "Cleanse!", note = "a debuff on you that you can cleanse",
		trigger = S("cleanse", { cleanse = "mine" }), effects = { { kind = "socket" }, { kind = "edge" } }, color = "fel" },
	{ key = "battleShoutMissing", class = "WARRIOR", id = 6673, name = "Battle Shout", note = "missing, out of combat",
		trigger = S("missing"), only = { combat = "calm" }, effects = { { kind = "socket" } }, color = "blood" },
	{ key = "pummel", class = "WARRIOR", id = 6552, name = "Pummel", note = "your target is casting",
		trigger = S("targetcast"), effects = { { kind = "socket" }, { kind = "shout" }, { kind = "barglow" } }, color = "blood" },
	{ key = "chargeRange", class = "WARRIOR", id = 100, name = "Charge", note = "in Charge range",
		trigger = S("range", { range = "in" }), only = { combat = "calm" }, effects = { { kind = "socket" } }, color = "ember" },
	{ key = "kick", class = "ROGUE", id = 1766, name = "Kick", note = "your target is casting",
		trigger = S("targetcast"), effects = { { kind = "socket" }, { kind = "shout" } }, color = "blood" },
	{ key = "counterspell", class = "MAGE", id = 2139, name = "Counterspell", note = "your target is casting",
		trigger = S("targetcast"), effects = { { kind = "socket" }, { kind = "shout" } }, color = "ice" },
	{ key = "arcaneIntellectMissing", class = "MAGE", id = 1459, name = "Arcane Intellect", note = "missing, out of combat",
		trigger = S("missing"), only = { combat = "calm" }, effects = { { kind = "socket" } }, color = "ice" },
	{ key = "earthShock", class = "SHAMAN", id = 8042, name = "Earth Shock", note = "your target is casting",
		trigger = S("targetcast"), effects = { { kind = "socket" }, { kind = "shout" } }, color = "storm" },
	{ key = "lightningShieldMissing", class = "SHAMAN", id = 324, name = "Lightning Shield", note = "missing",
		trigger = S("missing"), effects = { { kind = "socket" } }, color = "storm" },
	{ key = "innerFireMissing", class = "PRIEST", id = 588, name = "Inner Fire", note = "missing",
		trigger = S("missing"), effects = { { kind = "socket" } }, color = "holy" },
	{ key = "fortitudeMissing", class = "PRIEST", id = 1243, name = "Power Word: Fortitude", note = "missing, out of combat",
		trigger = S("missing"), only = { combat = "calm" }, effects = { { kind = "socket" } }, color = "holy" },
	{ key = "markMissing", class = "DRUID", id = 1126, name = "Mark of the Wild", note = "missing, out of combat",
		trigger = S("missing"), only = { combat = "calm" }, effects = { { kind = "socket" } }, color = "fel" },
	{ key = "demonSkinMissing", class = "WARLOCK", id = 687, name = "Demon Skin", note = "missing",
		trigger = S("missing"), effects = { { kind = "socket" } }, color = "void" },
	{ key = "righteousFuryMissing", class = "PALADIN", id = 25780, name = "Righteous Fury", note = "missing, for tanking",
		trigger = S("missing"), only = { place = "instance" }, effects = { { kind = "socket" } }, color = "holy" },
	{ key = "hunterDeadZone", class = "HUNTER", id = 75, name = "Auto Shot", note = "too close to shoot",
		trigger = S("range", { range = "out" }), only = { combat = "combat" }, effects = { { kind = "edge" } }, color = "ember" },
}
local byKey = {}
for _, t in ipairs(D.TEMPLATES) do byKey[t.key] = t end
D.TEMPLATE_BY_KEY = byKey

local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id) return GetSpellInfo and (GetSpellInfo(id)) end

local function Plain(v)
	return v ~= nil and not (ns.Secret and ns.Secret(v))
end

local function SpellName(id)
	if type(id) ~= "number" then return nil end
	local ok, name = pcall(GetSpellName, id)
	return ok and Plain(name) and type(name) == "string" and name ~= "" and name or nil
end
D.SpellName = SpellName

function D.TemplateName(t)
	return SpellName(t.id) or t.name
end

local function Copy(v)
	if type(v) ~= "table" then return v end
	local out = {}
	for k, x in pairs(v) do out[k] = Copy(x) end
	return out
end
D.Copy = Copy

local function NewID(list)
	local used = {}
	for _, a in ipairs(list or {}) do used[a.id or ""] = true end
	local n = #(list or {}) + 1
	while used["a" .. n] do n = n + 1 end
	return "a" .. n
end
D.NewID = NewID

-- Every field an alert can have, with the value a missing one means.
local function Blank(kind)
	return {
		on = true,
		name = "",
		spell = "",
		trigger = {
			kind = kind or "usable",
			outcomes = {},
			yours = true,
			seconds = 5,
			stance = 0,
			power = false,
			targetBound = false,
			range = "in",
			interrupt = false,
			cleanse = "mine",
			types = {},
		},
		only = { combat = "any", stance = 0, target = "any", group = "any", place = "any",
			pctKind = "off", pctUnit = "player", pctOp = "below", pct = 35,
			countKind = "off", countItem = "", countOp = "atleast", count = 5 },
		show = { effects = { { kind = "socket" } }, color = "ice", icon = "", text = "", timer = true, sound = "none",
			size = 0, time = "sweep", count = "BOTTOMRIGHT", countSize = 1, countX = 0, countY = 0, nameSize = 1 },
	}
end

-- Fills what an alert lacks (an older one, an import) so readers never meet a nil.
function D.Fill(a)
	local blank = Blank(a.trigger and a.trigger.kind)
	for k, v in pairs(blank) do
		if a[k] == nil then
			a[k] = Copy(v)
		elseif type(v) == "table" and type(a[k]) == "table" then
			for k2, v2 in pairs(v) do
				if a[k][k2] == nil then a[k][k2] = Copy(v2) end
			end
		end
	end
	-- The first version had a glow switch on the socket instead of a list of effects.
	a.show.glow = nil
	-- Sigils from before the styles: the rune ring. Effects since taken out (the lightning) go.
	for i = #a.show.effects, 1, -1 do
		local e = a.show.effects[i]
		if type(e) ~= "table" or not D.EFFECTS[e.kind] then
			table.remove(a.show.effects, i)
		elseif e.kind == "sigil" and not e.style then
			e.style = "runes"
		end
	end
	return a
end

-- A new alert from a recipe key, or blank of a kind ("blank:reaction", or "blank" for none yet).
function D.New(from, class, list)
	local a
	local kind = type(from) == "string" and from:match("^blank:?(%a*)$")
	if kind then
		a = Blank(kind ~= "" and kind or nil)
		if kind == "" then a.trigger.kind = "" end -- the Forge asks for it first
		a.class = class
		a.name = "New alert"
		if kind == "reaction" then a.trigger.outcomes = { ["target:DODGE"] = true } end
		if kind == "cast" then a.trigger.seconds = 10 end
	else
		local t = byKey[from]
		if not t then return nil end
		a = Blank(t.trigger.kind)
		for k, v in pairs(t.trigger) do a.trigger[k] = Copy(v) end
		a.class = t.class
		a.template = t.key
		local name = D.TemplateName(t)
		a.name = name
		a.spell = name
		a.spellID = t.id
		a.show.effects = Copy(t.effects or { { kind = "socket" } })
		a.show.color = t.color or "ice"
		for k, v in pairs(t.only or {}) do a.only[k] = v end
		if t.key == "cleanseMe" then a.spell, a.spellID = "", nil end
	end
	a.id = NewID(list)
	return a
end

-- Whether an effect can go on an alert of this kind (buff alerts: only what the client runs).
function D.EffectAllowed(a, kind)
	if D.GameDrawn(a.trigger.kind) then return D.BUFF_EFFECTS[kind] == true end
	return true
end

---------------------------------------------------------------------------
-- The spell lists (AlertSpells.lua, generated from WhatsTraining's Forever class files plus a
-- curated set of moments worth an alert; refreshed weekly). Checked against this client: an ID
-- it lacks, or names differently, is dropped and the entry goes by its name.

local suggestCache, rankCache, trainCache = {}, {}, {}
local talentList, talentNames

-- Forever's talents are the game's trait tree (C_Traits; Blizzard_PlayerSpells' Camelot UI): one
-- tree per class, the three talent trees its groups. The old GetNumTalentTabs/GetTalentInfo are
-- nil there (ForeverDungeonJournal found the same), so they're only a fallback. Each node's
-- entries name their spell through their definition.
local function TraitConfig()
	local id
	if C_ClassTalents and C_ClassTalents.GetActiveConfigID then
		local ok, v = pcall(C_ClassTalents.GetActiveConfigID)
		if ok and Plain(v) and type(v) == "number" then id = v end
	end
	local S = C_SpecializationInfo
	if not id and S and S.GetActiveSpecGroup and S.GetCombatConfigIDForSpecGroup then
		local ok, group = pcall(S.GetActiveSpecGroup)
		if ok and Plain(group) then
			local ok2, v = pcall(S.GetCombatConfigIDForSpecGroup, group)
			if ok2 and Plain(v) and type(v) == "number" then id = v end
		end
	end
	return id
end

local function TraitTalents(add)
	local T = C_Traits
	if not (T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo and T.GetEntryInfo and T.GetDefinitionInfo) then return end
	local configID = TraitConfig()
	if not configID then return end
	local okC, config = pcall(T.GetConfigInfo, configID)
	if not (okC and type(config) == "table" and type(config.treeIDs) == "table") then return end
	for _, treeID in ipairs(config.treeIDs) do
		local okN, nodes = pcall(T.GetTreeNodes, treeID)
		for _, nodeID in ipairs(okN and type(nodes) == "table" and nodes or {}) do
			local okI, info = pcall(T.GetNodeInfo, configID, nodeID)
			if okI and type(info) == "table" and info.isVisible ~= false and type(info.entryIDs) == "table" then
				local rank = Plain(info.ranksPurchased) and info.ranksPurchased or 0
				if rank <= 0 and Plain(info.activeRank) then rank = info.activeRank end
				local active = type(info.activeEntry) == "table" and info.activeEntry.entryID
				for _, entryID in ipairs(info.entryIDs) do
					local okE, entry = pcall(T.GetEntryInfo, configID, entryID)
					local defID = okE and type(entry) == "table" and entry.definitionID
					local okD, def = false, nil
					if defID then okD, def = pcall(T.GetDefinitionInfo, defID) end
					local spellID = okD and type(def) == "table" and (def.spellID or def.overriddenSpellID)
					local name = spellID and Plain(spellID) and SpellName(spellID)
					if name then
						-- A choice node's rank is the chosen entry's.
						local mine = (#info.entryIDs == 1 or active == entryID) and rank or 0
						add(name, spellID, mine, Plain(info.maxRanks) and info.maxRanks or 1)
					end
				end
			end
		end
	end
end

local function LegacyTalents(add)
	if not (GetNumTalentTabs and GetNumTalents and GetTalentInfo) then return end
	local okTabs, tabs = pcall(GetNumTalentTabs)
	for tab = 1, (okTabs and Plain(tabs) and tabs or 0) do
		local okN, n = pcall(GetNumTalents, tab)
		for i = 1, (okN and Plain(n) and n or 0) do
			local ok, name, icon, _, _, rank, maxRank = pcall(GetTalentInfo, tab, i)
			if ok and Plain(name) and type(name) == "string" and name ~= "" then
				add(name, nil, Plain(rank) and rank or 0, Plain(maxRank) and maxRank or 0, Plain(icon) and icon or nil)
			end
		end
	end
end

-- Whether this client can list its talents at all (if not, suggestions can't be checked).
function D.HasTalentAPI()
	return (C_Traits and C_Traits.GetTreeNodes and true) or (GetNumTalentTabs and GetTalentInfo and true) or false
end

-- Your class's talents as this client lists them (Forever reworked the trees, so no public list
-- is right): { name, spellID, icon, rank, maxRank }, the ones you've taken first. nil without
-- the API, or before the game has them ready.
function D.Talents()
	if talentList then return talentList end
	local list, byName = {}, {}
	local function Add(name, spellID, rank, maxRank, icon)
		local t = byName[name]
		if t then
			t.rank = math.max(t.rank, rank)
			return
		end
		if not icon and spellID then
			local fn = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
			local ok, tex = pcall(fn, spellID)
			icon = ok and Plain(tex) and tex or nil
		end
		t = { name = name, spellID = spellID, icon = icon, rank = rank, maxRank = maxRank }
		byName[name] = t
		list[#list + 1] = t
	end
	pcall(TraitTalents, Add)
	if #list == 0 then pcall(LegacyTalents, Add) end
	table.sort(list, function(x, y)
		if (x.rank > 0) ~= (y.rank > 0) then return x.rank > 0 end
		return x.name < y.name
	end)
	if #list == 0 then return nil end
	talentList = list
	talentNames = {}
	for _, t in ipairs(list) do talentNames[t.name:lower()] = t end
	return talentList
end

-- Read the talents and suggestions again (the Forge does on opening: points may have moved).
function D.Refresh()
	talentList, talentNames = nil, nil
	wipe(suggestCache)
end

-- Whether a name is one of the class's trainable spells on Forever (WhatsTraining's Camelot lists,
-- named by this client), any rank. Talent-granted ranks are in those lists too.
local function Trainable(class, name)
	local set = trainCache[class]
	if not set then
		set = {}
		local data = ns.AlertSpells and ns.AlertSpells[class]
		for _, id in ipairs(data and data.ids or {}) do
			local n = SpellName(id)
			if n then set[n:lower()] = true end
		end
		if next(set) then trainCache[class] = set end -- the client may not name them yet
	end
	return set[name:lower()] == true
end

-- A spell you have (a starting one like Auto Shot or rank 1 Smite is on no trainer's list).
local function Knows(id)
	if type(id) ~= "number" or id <= 0 or not IsPlayerSpell then return false end
	local ok, known = pcall(IsPlayerSpell, id)
	return ok and Plain(known) and known == true
end

-- A class's suggestions for one kind of alert: { name, id (nil if this client lacks it), icon,
-- note, secs, outcomes, yours, stance, targetBound }.
function D.Suggestions(class, kind)
	local key = (class or "") .. ":" .. (kind or "")
	if suggestCache[key] then return suggestCache[key] end
	local list = {}
	local data = ns.AlertSpells and ns.AlertSpells[class]
	D.Talents()
	for _, s in ipairs(data and data.suggest or {}) do
		-- Only what Forever's class has: a trainable spell, or a talent the client lists (for a
		-- proc, the talent that grants it). Without the talent API, everything shows.
		-- Never the suggestion's own ID as proof: the Forever client still names classic spells
		-- whose talents it took out (Elemental Mastery).
		local here = true
		if talentNames then
			here = Trainable(class, s.name) or talentNames[(s["from"] or s.name):lower()] ~= nil
				or talentNames[s.name:lower()] ~= nil or Knows(s.id)
		end
		if s.kind == kind and here then
			local clientName = SpellName(s.id)
			local ok = clientName ~= nil and clientName == s.name
			local fn = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
			local okIcon, icon = pcall(fn, ok and s.id or s.name)
			list[#list + 1] = {
				name = s.name, id = ok and s.id or nil, icon = okIcon and Plain(icon) and icon or nil, note = s.note,
				secs = s.secs, outcomes = s.outcomes, yours = s.yours, stance = s.stance, targetBound = s.targetBound,
			}
		end
	end
	-- Talents not loaded yet (early after login): show all, but ask again next time.
	if talentNames or not D.HasTalentAPI() then suggestCache[key] = list end
	return list
end

-- Every rank's ID of a class spell by its name (lower case), from the trainable lists and the
-- suggestions, named by this client. nil when the name isn't one of the class's.
function D.RankIDs(class, name)
	if not class or not name then return nil end
	local map = rankCache[class]
	if not map then
		map = {}
		local data = ns.AlertSpells and ns.AlertSpells[class]
		local function Put(id)
			local n = SpellName(id)
			if n then
				local k = n:lower()
				map[k] = map[k] or {}
				map[k][#map[k] + 1] = id
			end
		end
		for _, id in ipairs(data and data.ids or {}) do Put(id) end
		for _, s in ipairs(data and data.suggest or {}) do Put(s.id) end
		rankCache[class] = map
	end
	return map[name:lower()]
end

---------------------------------------------------------------------------
-- Cleaning untrusted alerts (imports, profiles from elsewhere).

local function Str(v, max)
	if type(v) ~= "string" then return nil end
	-- No escape sequences: colour codes, links and textures stay out of pasted text.
	v = v:gsub("|", "/")
	return v:sub(1, max)
end

local function Bool(v)
	if type(v) == "boolean" then return v end
	return nil
end

local function Num(v, lo, hi)
	if type(v) ~= "number" or v ~= v then return nil end
	return math.max(lo, math.min(hi, v))
end

local function OneOf(v, set)
	if type(v) == "string" and set[v] ~= nil then return v end
	return nil
end

local KIND_SET = { [""] = true } -- "": a new alert whose moment isn't picked yet
for _, k in ipairs(D.KINDS) do KIND_SET[k] = true end
local GLOBE_SET = { health = true, power = true }
local RANGE_SET = { ["in"] = true, out = true }
local CLEANSE_SET = { mine = true, pick = true }

local function CleanEffect(raw)
	if type(raw) ~= "table" then return nil end
	local kind = OneOf(raw.kind, D.EFFECTS)
	if not kind then return nil end
	local e = { kind = kind }
	if kind == "globe" then
		e.look = OneOf(raw.look, D.LOOK_BY_KEY)
		if not e.look then return nil end
		e.globe = OneOf(raw.globe, GLOBE_SET) or "power"
	elseif kind == "sigil" then
		e.style = OneOf(raw.style, D.SIGIL_BY_KEY) or "runes"
	elseif kind == "statue" then
		e.statue = OneOf(raw.statue, D.STATUE_BY_KEY)
		if not e.statue then return nil end
	end
	return e
end

-- A cleaned copy of one alert, or nil if it isn't one.
function D.Clean(raw)
	if type(raw) ~= "table" or type(raw.trigger) ~= "table" then return nil end
	local kind = OneOf(raw.trigger.kind, KIND_SET)
	if not kind then return nil end
	local a = Blank(kind)
	a.id = Str(raw.id, 24)
	a.name = Str(raw.name, 48) or ""
	a.on = Bool(raw.on) ~= false
	a.class = type(raw.class) == "string" and raw.class:match("^%u+$") and raw.class:sub(1, 16) or nil
	a.template = type(raw.template) == "string" and byKey[raw.template] and raw.template or nil
	a.spell = Str(raw.spell, 200) or ""
	a.spellID = Num(raw.spellID, 1, 10000000)
	if a.spellID then a.spellID = math.floor(a.spellID) end

	local t = raw.trigger
	if type(t.outcomes) == "table" then
		for key in pairs(D.OUTCOMES) do
			if t.outcomes[key] == true then a.trigger.outcomes[key] = true end
		end
	end
	local yours = Bool(t.yours)
	if yours ~= nil then a.trigger.yours = yours end
	a.trigger.seconds = Num(t.seconds, 0.5, 600) or a.trigger.seconds
	a.trigger.stance = math.floor(Num(t.stance, 0, 10000000) or 0)
	a.trigger.power = Bool(t.power) or false
	a.trigger.targetBound = Bool(t.targetBound) or false
	a.trigger.range = OneOf(t.range, RANGE_SET) or "in"
	a.trigger.interrupt = Bool(t.interrupt) or false
	a.trigger.cleanse = OneOf(t.cleanse, CLEANSE_SET) or "mine"
	if type(t.types) == "table" then
		for _, dt in ipairs(D.DISPEL_TYPES) do
			if t.types[dt] == true then a.trigger.types[dt] = true end
		end
	end

	if type(raw.only) == "table" then
		a.only.combat = OneOf(raw.only.combat, D.COMBAT_NAMES) or "any"
		a.only.stance = math.floor(Num(raw.only.stance, 0, 10000000) or 0)
		a.only.target = OneOf(raw.only.target, D.TARGET_NAMES) or "any"
		a.only.group = OneOf(raw.only.group, D.GROUP_NAMES) or "any"
		a.only.place = OneOf(raw.only.place, D.PLACE_NAMES) or "any"
		a.only.pctKind = OneOf(raw.only.pctKind, D.PCT_KINDS) or "off"
		a.only.pctUnit = OneOf(raw.only.pctUnit, D.PCT_UNITS) or "player"
		a.only.pctOp = OneOf(raw.only.pctOp, D.PCT_OPS) or "below"
		a.only.pct = math.floor(Num(raw.only.pct, 1, 99) or 35)
		a.only.countKind = OneOf(raw.only.countKind, D.COUNT_KINDS) or "off"
		a.only.countItem = Str(raw.only.countItem, 60) or ""
		a.only.countOp = OneOf(raw.only.countOp, D.COUNT_OPS) or "atleast"
		a.only.count = math.floor(Num(raw.only.count, 0, 9999) or 5)
	end
	if type(raw.show) == "table" then
		a.show.icon = Str(raw.show.icon, 200) or ""
		a.show.text = Str(raw.show.text, 48) or ""
		local timer = Bool(raw.show.timer)
		if timer ~= nil then a.show.timer = timer end
		a.show.sound = OneOf(raw.show.sound, D.SOUND_NAMES) or "none"
		a.show.size = math.floor(Num(raw.show.size, 0, D.SOCKET_MAX) or 0)
		if a.show.size > 0 and a.show.size < D.SOCKET_MIN then a.show.size = D.SOCKET_MIN end
		a.show.time = OneOf(raw.show.time, D.TIME_NAMES) or (timer == false and "none" or "sweep")
		a.show.timer = a.show.time ~= "none"
		a.show.count = OneOf(raw.show.count, D.COUNT_NAMES) or "BOTTOMRIGHT"
		a.show.countSize = Num(raw.show.countSize, 0.5, 3) or 1
		a.show.countX = math.floor(Num(raw.show.countX, -60, 60) or 0)
		a.show.countY = math.floor(Num(raw.show.countY, -60, 60) or 0)
		a.show.nameSize = Num(raw.show.nameSize, 0, 3) or 1
		if a.show.nameSize > 0 and a.show.nameSize < 0.5 then a.show.nameSize = 0.5 end
		a.show.color = OneOf(raw.show.color, D.COLORS) or "ice"
		if type(raw.show.effects) == "table" then
			a.show.effects = {}
			for _, e in ipairs(raw.show.effects) do
				local clean = CleanEffect(e)
				if clean and #a.show.effects < MAX_EFFECTS and D.EffectAllowed(a, clean.kind) then
					a.show.effects[#a.show.effects + 1] = clean
				end
			end
		elseif raw.show.glow == false then
			a.show.effects = { { kind = "socket" } }
		end
	end
	return a
end

-- Cleans a whole list (a profile's, after import): bad entries go, IDs stay unique.
function D.CleanList(list)
	if type(list) ~= "table" then return {} end
	local out, seen = {}, {}
	for _, raw in ipairs(list) do
		local a = D.Clean(raw)
		if a and #out < MAX_ALERTS then
			if not a.id or seen[a.id] then a.id = NewID(out) end
			seen[a.id] = true
			out[#out + 1] = a
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Words.

local function Lower(s)
	return (s:gsub("^%u", string.lower))
end

function D.Seconds(n)
	if n == math.floor(n) then return ("%d s"):format(n) end
	return ("%.1f s"):format(n)
end

-- The name the alert is about: the spell's name, its ID's name, or what was typed.
function D.SpellLabel(a)
	local text = a.spell or ""
	local id = tonumber(text)
	if id then return SpellName(id) or ("spell " .. id) end
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	if text == "" then return nil end
	return text
end

-- What sets an alert off, in a few words ("your target dodges (your own attacks)").
function D.WhenWords(a)
	local t = a.trigger
	if t.kind == "reaction" then
		local parts = {}
		for _, key in ipairs(D.OUTCOME_ORDER) do
			if t.outcomes[key] then parts[#parts + 1] = Lower(D.OUTCOMES[key]) end
		end
		return #parts > 0 and table.concat(parts, " or ") or nil
	elseif t.kind == "missing" then
		return "a buff is missing"
	elseif t.kind == "cleanse" then
		return "a debuff lands on me"
	elseif t.kind == "targetcast" then
		return "my target casts"
	elseif t.kind == "range" then
		return t.range == "out" and "my target is out of range" or "my target is in range"
	end
	return t.kind ~= "" and D.KIND_NAMES[t.kind] and Lower(D.KIND_NAMES[t.kind]) or nil
end

-- The debuffs a cleanse alert watches, in words: "a debuff you can cleanse", "a poison or curse".
function D.CleanseWords(a)
	local t = a.trigger
	if t.cleanse ~= "pick" then return "a debuff you can cleanse" end
	local parts = {}
	for _, dt in ipairs(D.DISPEL_TYPES) do
		if t.types[dt] then parts[#parts + 1] = dt:lower() end
	end
	if #parts == 0 then return "(no kind picked)" end
	if #parts == 4 then return "any poison, curse, disease or magic" end
	return "a " .. table.concat(parts, " or ")
end

function D.EffectName(e)
	if e.kind == "globe" then
		local l = D.LOOK_BY_KEY[e.look]
		return (l and l.name or e.look) .. " · " .. (D.GLOBE_NAMES[e.globe] or "globe")
	elseif e.kind == "sigil" then
		local st = D.SIGIL_BY_KEY[e.style or "runes"]
		return "Sigil · " .. (st and st.name:lower() or "rune ring")
	elseif e.kind == "statue" then
		local s = D.STATUE_BY_KEY[e.statue]
		return s and s.name or e.statue
	end
	local info = D.EFFECTS[e.kind]
	return info and info.name or e.kind
end

-- One line for the list: what it does.
function D.Sentence(a)
	local spell = D.SpellLabel(a) or "(no spell yet)"
	local t = a.trigger
	if t.kind == "reaction" then
		return ("%s for %s after %s%s"):format(spell, D.Seconds(t.seconds), D.WhenWords(a) or "(nothing picked)",
			(t.yours and (t.outcomes["target:DODGE"] or t.outcomes["target:PARRY"] or t.outcomes["target:BLOCK"])) and " (yours)" or "")
	elseif t.kind == "usable" then
		return ("When %s can be pressed"):format(spell)
	elseif t.kind == "cast" then
		return ("For %s after %s"):format(D.Seconds(t.seconds), spell)
	elseif t.kind == "buff" then
		return ("While %s is on you"):format(spell)
	elseif t.kind == "missing" then
		return ("While %s is missing"):format(D.SpellLabel(a) or "(no buff yet)")
	elseif t.kind == "cleanse" then
		return ("While %s is on you"):format(D.CleanseWords(a))
	elseif t.kind == "targetcast" then
		local skill = D.SpellLabel(a)
		return skill and ("%s when your target casts"):format(skill) or "When your target casts"
	elseif t.kind == "range" then
		return ("While your target is %s of %s"):format(t.range == "out" and "out of range" or "in range", spell)
	end
	return "Pick a moment"
end

---------------------------------------------------------------------------
-- Share strings: "!SUIA1!" then the alerts, AceSerializer'd, deflated, printable.

local function Libs()
	local ser = LibStub and LibStub("AceSerializer-3.0", true)
	local deflate = LibStub and LibStub("LibDeflate", true)
	return ser, deflate
end

function D.Encode(alerts)
	local ser, deflate = Libs()
	if not ser or not deflate then return nil, "The export libraries didn't load." end
	local list = {}
	for _, a in ipairs(alerts) do
		local c = Copy(a)
		c.id = nil -- the importer gives each its own
		list[#list + 1] = c
	end
	local packed = deflate:CompressDeflate(ser:Serialize({ v = 1, alerts = list }), { level = 9 })
	return D.PREFIX .. deflate:EncodeForPrint(packed)
end

-- The alerts in a pasted string, cleaned, or nil and why.
function D.Decode(text)
	if type(text) ~= "string" then return nil, "Nothing pasted." end
	text = text:gsub("%s", "")
	if text == "" then return nil, "Nothing pasted." end
	if #text > MAX_LEN then return nil, "That is far too long to be a list of alerts." end
	if text:sub(1, #D.PREFIX) ~= D.PREFIX then
		if text:sub(1, 6) == "!SUI1!" then
			return nil, "That's a whole profile: import it under Setup > Import / Export."
		end
		return nil, "That isn't a SanctuaryUI alert string (it should start with " .. D.PREFIX .. ")."
	end
	local ser, deflate = Libs()
	if not ser or not deflate then return nil, "The import libraries didn't load." end
	local packed = deflate:DecodeForPrint(text:sub(#D.PREFIX + 1))
	local raw = packed and deflate:DecompressDeflate(packed)
	if not raw then return nil, "The string is damaged or cut short: copy all of it again." end
	local ok, payload = ser:Deserialize(raw)
	if not ok or type(payload) ~= "table" or type(payload.alerts) ~= "table" then
		return nil, "The string is damaged: its alerts couldn't be read."
	end
	local list = {}
	for _, raw in ipairs(payload.alerts) do
		local a = D.Clean(raw)
		if a and #list < MAX_ALERTS then list[#list + 1] = a end
	end
	if #list == 0 then return nil, "There are no alerts this version can use in that string." end
	return list
end
