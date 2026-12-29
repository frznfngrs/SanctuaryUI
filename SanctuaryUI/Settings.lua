SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI

-- Every setting, with its default. AceDB profiles hold these; Options.lua edits them and
-- ns.Refresh() applies them.
ns.DEFAULTS = {
	profile = {
		-- console
		point = "BOTTOM",
		rel = "BOTTOM",
		x = 0,
		y = 0,
		scale = 1, -- the bars: the console between the globes, its menu and rail
		globeScale = 1, -- the globes and their statues
		globesSeparate = false, -- old profiles: the globes kept globeScale instead of following scale
		scalesSplit = false, -- old profiles converted to separate bar and globe scales (Core.lua)
		posUI = false, -- x, y are the console's bottom centre in screen units (Core.lua ApplyPosition)
		iconSize = 1, -- console skill icons, of their socket; below 1 the stone shows around them
		locked = true,
		snapping = true, -- unlocked frames snap to each other and the screen edges while dragged
		grid = false, -- Edit Mode style grid while unlocked; frames snap to its lines
		gridSize = 40, -- grid spacing, UIParent units out from the screen's centre
		hideMicroMenu = true,

		-- fonts (Fonts.lua): a font key, or "lsm:<name>" for one another addon shared
		fonts = {
			title = "exocet", -- names, globe numbers, headings
			body = "default", -- hotkeys, counts, timers, labels: the game's font
			titleScale = 1,
			bodyScale = 1,
			outline = "element", -- element (each text's own) | none | outline | thick
			monochrome = false,
		},

		-- globes
		numbers = "combat", -- on | combat | hover | off
		numbersMax = true,
		numberSize = 22,
		liquidAnimate = true,
		liquidStyle = "classic", -- classic: D3's layered tiles; rendered: the Blender flipbooks (Liquid.lua)
		pollution = true, -- debuffs colour the health globe until they end or are cleansed (Pollution.lua)
		freeze = true, -- freezing debuffs ice the health globe over and stop its liquid (Freeze.lua)
		freezeAnyControl = false, -- in combat, when the client hides the spell, any root or stun freezes it
		-- the statues' eyes glow while a chosen buff is on you (StatueEyes.lua): names or spell IDs, commas between
		statueEyes = {
			angel = { enabled = true, spells = "Blessing of Wisdom, Greater Blessing of Wisdom", color = { 0.30, 0.62, 1.0 } },
			gargoyle = { enabled = true, spells = "Blessing of Might, Greater Blessing of Might", color = { 1.0, 0.16, 0.10 } },
			wings = { enabled = true, spells = "" }, -- golden light on the angel's wings (AngelRadiance.lua); no buff until one is named
		},
		liquidSpeed = 1,
		lowHealthPulse = true,
		lowHealthAgitate = true, -- the health globe turns faster and sloshes as health falls
		healPrediction = true, -- incoming heals poured on top of the health globe
		absorbPrediction = true, -- damage shields: silver liquid above the heals, a glow when full
		costPrediction = true, -- the cast's cost lit at the top of the resource globe
		-- your pet's health in a small globe of the same liquid, sitting on the gargoyle, up and left of the health globe (#45)
		petGlobe = {
			enabled = true,
			scale = 1, -- of its default size (about a third of the health globe across); at most 1.5
			resource = "split", -- split: health left, the pet's mana or focus right | off: health only
			moved = false,
			mx = 0,
			my = 0,
		},
		-- light radiating from behind a globe while a chosen buff is up (GlobeAura.lua)
		globeAuras = {
			enabled = true,
			intensity = 1,
			rays = true,
			sparks = true,
			catch = true, -- the light wrapping onto the globe's glass
			testLength = 30, -- seconds a test cast lasts (Watch.lua test mode)
			settleLong = true, -- 10-minute buffs (Inner Fire, Lightning Shield) calm down after lighting
			renderedStorm = true, -- Lightning Shield's drawn flipbook lightning (GlobeAura.lua STORM)
			renderedBreak = true, -- shields crack and shatter with the Blender render (GlobeAura.lua BREAK)
			effects = { ["*"] = true, innerFire = false }, -- by Watch.lua effect key
			looks = {}, -- by effect key, what that skill shows; unset: its default (GlobeAura.lua LookOf)
			breaks = {}, -- by effect key, how that shield breaks; unset: its default (GlobeAura.lua BreakOf)
			hotTint = "default", -- healing over time: a GlobeAura.lua colour, or each skill's own
			hotStrength = 1, -- healing over time: brightness against the skill's own
		},

		-- rail
		railMode = "auto", -- auto | xp | rep
		railRested = true,
		railText = "none", -- none | percent | both (numbers and percent), over the rail
		railTextSize = 11,
		railTextX = 0, -- nudges, in pixels from the rail's centre
		railTextY = 0,
		levelPlaque = true, -- your level on a D3 plaque over the console's centre skull
		repBar = false, -- a second rail over the XP rail for the watched faction, below max level
		repCrestRaise = 10, -- console px the crest (skull, ornaments, level) rises off the reputation rail
		castRail = true, -- your casts run on the rail; Blizzard's cast bar is off (CastRail.lua)
		castMedallion = true, -- the level medallion wears the spell's icon while you cast
		castTextSize = 13, -- the spell name and time over the rail
		castWhere = "rail", -- rail | bar (its own) | both
		castHaze = true, -- the rail's ember haze and spark trail
		castPlates = true, -- dark plates behind the rail's words
		castBar = { -- the cast bar of its own (CastRail.lua)
			style = "paragon", -- paragon (D3's Paragon bar, icon in its ring) | demon (its ram-skull boss bar)
			width = 340,
			scale = 1,
			textSize = 12,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- action buttons (main bar and rows)
		buttons = {
			hotkeys = true,
			hotkeySize = 11, -- keybind text on action buttons; stance and totem sockets use one less
			macroNames = false,
			range = "button", -- button | hotkey | none
			tooltips = "enabled", -- enabled | nocombat | disabled
			grid = true,
			cooldownNumbers = "show", -- cvar | show | hide
			cooldownTenths = 60, -- seconds; below this cooldown numbers count tenths (0: never)
			lock = false, -- locked buttons still pick up with the pickup modifier (Shift)
			procGlow = true, -- reveal and chasing sparks when a conditional skill becomes usable
			activeGlow = true, -- D3 burning frame while a skill's effect is up
			activeTimer = true, -- D3 tab in the socket with a bar draining to the end
			activeTimerPos = "top", -- top | bottom edge of the socket
			activeMax = 60, -- seconds; longer buffs don't light their skill
			activeGlowMax = 30, -- seconds; longer buffs get the timer tab without the glow
			activeEndless = false, -- buffs with no duration (stances, auras, aspects) light their skill too
		},

		-- main bar paging (rows with source "main" follow it too)
		paging = {
			possess = true,
			barPaging = true,
			stances = true,
			forms = { ["*"] = true, ["DRUID.moonkin"] = false },
			ctrl = 0,
			alt = 0,
			shift = 0,
			custom = "",
		},

		-- rows above the console. source: "main" (actions 10-12, paged with the main bar)
		-- or an action bar page 1-15.
		rows = {
			[2] = { enabled = true, source = "main", count = 3 },
			[3] = { enabled = false, source = 6, count = 12 },
			[4] = { enabled = false, source = 5, count = 12 },
			[5] = { enabled = false, source = 3, count = 12 },
			[6] = { enabled = false, source = 4, count = 12 },
			[7] = { enabled = false, source = 13, count = 12 },
			[8] = { enabled = false, source = 14, count = 12 },
			[9] = { enabled = false, source = 15, count = 12 },
			["**"] = {
				enabled = false,
				source = 2,
				count = 12,
				followForms = false, -- change page with stance or form (ActionBar.lua RowPageDriver)
				formPages = {}, -- by "CLASS.form" (ActionBar.lua CLASS_PAGES): the page shown in that form
				scale = 0.8,
				spacing = 5,
				visibility = "always", -- always | combat | nocombat | custom
				custom = "",
				alpha = 1,
				mouseover = false,
				perLine = 12,
				docked = false, -- in the console: a row of sockets under the lifted rail band
				-- Dragged rows leave the stack and keep their own spot (centre, UIParent bottom-left).
				moved = false,
				mx = 0,
				my = 0,
			},
		},

		pets = true,
		-- the pet action bar (ActionBar.lua): centred over the bar stack unless dragged
		petBar = {
			size = 28,
			hotkeySize = 8, -- its keybind text, apart from the other bars' (its buttons are small)
			spacing = 4,
			perLine = 10,
			alpha = 1,
			mouseover = false,
			moved = false,
			mx = 0,
			my = 0,
		},
		-- buffs and debuffs
		auras = {
			enabled = true,
			size = 30,
			spacing = 4,
			perLine = 12,
			maxBuffs = 16,
			maxDebuffs = 8,
			duration = true,
			bars = true, -- countdown bar under each timed aura
			moved = false,
			mx = 0,
			my = 0,
			-- Debuffs' own place, from their mover (#49). Not moved: Edit Mode's Debuff Frame
			-- position, untouched. w, h: the box they were dropped in (keeps their corner).
			debuffPos = { moved = false, mx = 0, my = 0 },
		},
		hearthItem = 6948,

		-- target plate, top of the screen
		target = {
			enabled = true,
			style = "d3", -- d3 (D3's monster bar) | lintel | slim | slab | bracket | tablet
			scale = 1, -- 1 = D3's own size (one art pixel per pixel at 1080p)
			width = 1, -- frame and bar width, stretched between the ornaments (d3 style)
			rankWidth = "frame", -- frame: every rank as wide | bar: every bar as long | d3: grows with rank
			height = 1, -- the bar's height, the frame's lips and ornaments unstretched (d3 style)
			totWidth = 1, -- the target of target bar's width (d3 style)
			totHeight = 1, -- the target of target bar's height (d3 style)
			power = true, -- the target's resource: a strip in D3's bar, a groove in the other styles
			classColor = true, -- old: a player's name in their class colour (nameColor, unset, falls back on it)
			-- nameColor: class (players in class colour, the rest by rank) | rank | custom. No default,
			-- so profiles that turned classColor off keep their look.
			nameRGB = { 0.95, 0.9, 0.8 },
			healthColor = "reaction", -- reaction (D3 red, friendly green, neutral amber) | class (players) | custom
			healthRGB = { 0.72, 0.1, 0.08 },
			healthTextColor = "plain", -- plain | class | custom
			healthTextRGB = { 0.95, 0.9, 0.8 },
			classIcon = true, -- a player's class icon on the portrait
			factionIcon = true, -- a player's Alliance or Horde emblem
			raidIcon = true, -- the raid marker (skull, cross...) on any target
			portrait = false, -- 3D portrait of the target in a skill socket, left of the bar
			edgeGlow = true, -- ember at the health bar's leading edge
			textGlow = true, -- a soft dark glow behind the bar's text, so it reads on any fill
			healPrediction = true, -- incoming heals and shields on the health bar, for healers
			-- text on the bar: name, level and health, each placed, sized and fonted
			-- pos: left | center | right (inside the bar) | above | below (the frame)
			-- font: d3 (Exocet) | wow (Friz Quadrata) | narrow (Arial Narrow)
			healthText = "percent", -- none | percent | current | both | pctcur | max | maxpct | missing
			healthNumbers = "short", -- short (2.48M) | full (2,480,000) | raw (2480000)
			healthHideFull = false,
			healthPos = "right",
			healthFont = "wow",
			healthSize = 10,
			healthX = 0,
			healthY = 0,
			nameShow = true,
			namePos = "center",
			nameFont = "d3",
			nameSize = 13,
			nameX = 0,
			nameY = 0,
			surnames = true, -- players' first and last names
			levelShow = true,
			levelPos = "badge", -- badge: a D3 level plaque on the portrait frame (needs the portrait)
			levelFont = "wow",
			levelSize = 10,
			levelColor = "plain", -- plain | difficulty | class | custom
			levelRGB = { 0.95, 0.9, 0.8 },
			levelX = 0,
			levelY = 0,
			cast = true,
			castPlace = "embed", -- embed: a strip along the top of the health bar | bar: a bar of its own
			tot = true, -- the target of target: a small monster bar with its portrait, right of the frame
			totPortrait = true, -- the target of target's portrait ring, left of its bar
			totLevel = true, -- its level: on a plaque under its portrait, or in its bar's left end
			totClassColor = true, -- a player's name in their class colour
			totClassIcon = true, -- a player's class icon by its portrait
			totFactionIcon = true, -- a player's Alliance or Horde emblem
			totRaidIcon = true, -- the raid marker on it
			liquid = true, -- the globes' liquid moving in the health bar
			debuffs = true,
			maxDebuffs = 16,
			buffs = true, -- yours, then important, spellstealable and the rest (as ElvUI orders them)
			maxBuffs = 8,
			purgeGlow = true, -- a glow on buffs you can purge or spellsteal (#57)
			debuffSize = 26, -- debuff icon size (the aura* keys below are the debuffs' layout)
			myDebuffSize = 0, -- your own debuffs' size; 0 = the same as the rest
			myBuffSize = 0, -- your own buffs' size; 0 = the same as the rest
			greyOthers = false, -- everyone else's debuffs greyed and faded (yours stay bright)
			auraPos = "below", -- below | above the bar | left | right of the frame (columns)
			auraAlign = "center", -- left | center | right edge of the bar
			auraGrow = "right", -- right | left, from a left or right edge
			auraPerLine = 12,
			auraSpacing = 4,
			auraX = 0,
			auraY = 0,
			-- the buffs' own layout; on the debuffs' side they start on the line after them
			buffPos = "below",
			buffAlign = "center",
			buffGrow = "right",
			buffSize = 26,
			buffPerLine = 12,
			buffSpacing = 4,
			buffX = 0,
			buffY = 0,
			buffSplit = false, -- set once the shared aura layout has been copied to the buffs
			moved = false,
			mx = 0,
			my = 0,
		},

		-- D3 party-style portraits, top left: your pet, and you if wanted
		-- enemy nameplates (Plates.lua)
		plates = {
			enabled = true,
			look = "framed", -- framed (D3's frames by rank) | thin (D3's bare bar)
			friendly = "names", -- names (D3 name, guild, a strip while hurt) | off (the game's own)
			neutral = "names", -- neutral NPCs: names (the friendly plate until they fight) | enemy
			width = 130,
			barHeight = 9,
			scale = 1,
			targetScale = 1.15,
			othersAlpha = 1, -- the other plates while you have a target
			nameSize = 10,
			nameFont = "d3", -- Title font, Body font ("wow") or any font key (Fonts.lua)
			nameOutline = "outline", -- outline | thick | none (a drop shadow)
			nameColor = "rank", -- rank (D3: elite blue, rare yellow, boss orange) | reaction | white
			namePos = "above", -- above the frame | inside (on the bar)
			textFont = "wow", -- level, percent, casts, guild
			textSize = 9,
			textOutline = "outline",
			showLevel = true,
			healthText = "target", -- target | all | none
			healthTextPos = "center", -- center | right
			healthColor = "d3", -- d3 (D3's red) | reaction | custom
			healthRGB = { 0.8, 0.1, 0.1 },
			castScale = 1,
			castIcon = true,
			friendlyNameSize = 10,
			friendlyFont = "d3",
			friendlyOutline = "outline",
			friendlyGuildFont = "wow",
			friendlyGuildSize = 8,
			friendlyColor = "gold", -- NPC names: gold | white | green
			friendlyGuild = true,
			friendlyTitle = true, -- NPC titles: <Warrior Trainer>, <Innkeeper>
			friendlyDetails = true, -- an NPC with no title: its level and faction
			friendlyStrip = "hurt", -- hurt (or fighting) | always | never
			classFill = true, -- enemy players' health in their class colour
			showTotems = true, -- enemy totems: a small icon, name and element-coloured bar
			totemWidth = 72,
			totemBar = 4,
			totemIcon = 16,
			totemName = 9,
			targetMark = true, -- gold glow and diamonds on your target
			threat = true, -- the glow behind the bar
			threatFill = true, -- threat recolours the health bar: about to pull gold, on you orange
			threatPulse = true, -- the orange breathes
			threatSolo = false, -- recolour when not in a group too (alone everything fighting you is on you)
			threatWarnRGB = { 0.95, 0.75, 0.15 },
			threatDangerRGB = { 1, 0.5, 0.08 },
			quest = true,
			raidIcon = true,
			softIcon = true, -- the game's soft-target icon, beside the level
			questieIcons = true, -- Questie's quest icons (sword: kill, bag: loot) moved onto the plate
			execute = true,
			executeAt = 20,
			executeTick = false, -- a faint line on the frame at the execute line
			trail = true,
			hitFlash = true,
			deathBurst = true,
			cast = true,
			castTarget = true, -- who the cast is at; "» YOU" in red when it's you
			interrupter = true,
			auras = true,
			auraSize = 16, -- your debuffs on enemies
			maxAuras = 4,
			otherAuras = true, -- everyone else's debuffs on enemies, after yours (smaller)
			otherAuraSize = 12,
			maxOtherAuras = 4,
			friendlyAuras = false, -- your buffs (heals over time, shields) over friendly names
			friendlyAuraSize = 14,
			maxFriendlyAuras = 4,
			pool = 20, -- aura containers built ahead (behind the loading screen)
		},

		portraits = {
			enabled = true,
			scale = 1.25, -- 1 = D3's own size
			player = false, -- your own portrait (no health bar: the globe is your health)
			pet = true,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- party frames: your party members (and their pets) under your portrait
		party = {
			style = "globes", -- globes | slab | lintel | slim | bracket | tablet | d3 | none (Blizzard's party frames, or another addon's)
			scale = 1.25, -- 1 = the art's own size (the portraits above default to 1.25 too)
			spacing = 0, -- added to the gap between members; negative squeezes them together
			stone = 1, -- the slab's stone opacity: down to 0.55 or so for the see-through look
			pets = true,
			petPos = "under", -- under (where the style hangs them) | before (right of the frame) | after (right of the auras) | free (own block)
			petScale = 1,
			petX = 0, -- nudges from that place (not free)
			petY = 0,
			petPlace = { moved = false, mx = 0, my = 0 }, -- the free block's position (its own mover)
			portraits = true, -- members' portraits; off, the frames lose the socket (or medallion, or ring) and get narrower
			petPortraits = true, -- the same for the pets' frames
			targetPortraits = true, -- the same for their targets' frames
			portrait3d = true, -- slab: the moving 3D bust in the socket when in view
			healthText = "percent", -- none | percent | current | missing
			healthColor = "class", -- class: players' health in their class colour | globe: your health globe's red
			targets = true, -- each member's target, beside their frame
			targetStyle = "same", -- same (the party style's small frame) | globes | slab | ring
			targetPos = "after", -- after (right of the auras) | before (right of the frame, auras move over) | free (own block)
			targetScale = 1, -- its size against the style's pet frame
			targetX = 0, -- nudges from its place (after / before)
			targetY = 0,
			targetPlace = { moved = false, mx = 0, my = 0 }, -- the free block's position (its own mover)
			healPrediction = true,
			debuffs = true,
			maxDebuffs = 4,
			buffs = true, -- your buffs on them (HoTs, shields)
			buffsFrom = "mine", -- mine: only yours | all: everyone's buffs on them
			surnames = true, -- first and last names (Forever characters have both)
			maxBuffs = 3,
			totemBuffs = true, -- a shaman's totem buffs after their own (Yours only; #57)
			dispelGlow = true, -- halo while a member has a debuff you can dispel
			dispelIcons = true, -- debuffs you can dispel first in the row, glowing in their colour (#57)
			threat = true,
			rangeFade = true,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- raid frames (Raid.lua): raids and battlegrounds only; 5-man groups keep the party frames
		raid = {
			enabled = true,
			style = "forged", -- forged | cells | slate
			size = {}, -- per look: { w, h }; missing = the look's own size
			scale = 1,
			spacing = 2, -- between members
			blockGap = 10, -- between blocks
			groupBy = "group", -- group | role | class | none (one block)
			allOrder = "group", -- one block's order: group | role | class | none
			sortBy = "index", -- inside a block: index (raid order) | name
			grow = "down", -- down: members run down, blocks side by side | across: members across, blocks stacked
			perLine = 5, -- members per column (or row) before the next
			groups = {}, -- [n] = false hides group n
			noRoleBlock = true, -- grouped by role: a block for players with no role set
			headers = true, -- block labels
			healthText = "missing", -- none | percent | current | missing
			hideFull = true, -- no health text at full health
			healthColor = "class", -- class | globe | dark
			nameColor = "class", -- class (when the fill isn't) | plain
			nameSize = 11,
			nameLength = 0, -- letters; 0 = as many as fit
			power = "healers", -- all | healers | none
			roleIcon = true,
			marks = true,
			targetGold = true,
			threat = true,
			rangeFade = true,
			healPrediction = true,
			debuffs = "all", -- all | dispellable | none
			maxDebuffs = 3,
			debuffSize = 0, -- 0 = from the frame's height
			dispelIcons = true,
			dispelGlow = true,
			watchOn = true,
			watch = {}, -- [1..4] = { spells = "Renew", color = { r, g, b } }
			subScale = 0.8, -- pets and tank targets against the members
			tanks = { enabled = true, targets = true, place = { moved = false, mx = 0, my = 0 } },
			pets = { enabled = false, place = { moved = false, mx = 0, my = 0 } },
			split = false, -- each block (group, role, class) on its own mover
			blocks = {}, -- [block key, e.g. Group3] = { moved, mx, my }
			-- sizes[5|10|15|20|25|40] = a raid size's own copy of these settings (Options > Raid > Settings for)
			moved = false,
			mx = 0,
			my = 0,
		},

		-- stance / form bar
		stance = {
			enabled = true,
			scale = 0.62,
			spacing = 4,
			perLine = 10,
			alpha = 1,
			mouseover = false,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- the vehicle exit / flight path stop button (ActionBar.lua)
		leaveButton = {
			size = 40,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- totem bar: one socket per element (earth, fire, water, air)
		totems = {
			enabled = true,
			mode = "bar", -- bar (cast, pick totems from a flyout) | tracker (totems that are down)
			scale = 0.8, -- of a main-bar socket; icons about 30 px at console scale 1
			spacing = 4,
			vertical = false,
			flyout = "up", -- up | down: the picker, in the free row
			attach = "none", -- none | health | resource: ring that globe's rim
			arcHealth = 84, -- degrees, 90 = top; leans a little right, away from the demon
			arcResource = 96, -- leans a little left, away from the angel
			ringGap = 0, -- px past where the pips sit (skulls touching the rim)
			alpha = 1,
			mouseover = false,
			moved = false,
			mx = 0,
			my = 0,
			chosen = {}, -- element -> rank 1 spell ID of the totem its socket casts
			slots = {}, -- element -> totem slot, learned from totems seen down
		},

		-- trinkets (Trinket.lua): sockets for your two trinkets and a menu of the ones in your bags
		trinkets = {
			enabled = true,
			scale = 0.8, -- of a main-bar socket
			spacing = 4,
			vertical = false,
			menu = "hover", -- hover | shift | off: what opens the menu over a socket
			menuDir = "up", -- up | down | left | right
			menuPerLine = 4,
			menuScale = 0.85, -- menu sockets, of a trinket socket
			notify = true, -- the socket flashes when its trinket is ready again
			notifyChat = false, -- and says so in chat
			alpha = 1,
			mouseover = false,
			moved = false,
			mx = 0,
			my = 0,
		},

		-- weapon swing timers (SwingTimer.lua): a bar per weapon, filling to the next auto attack
		-- What's new after an update (WhatsNew.lua); the version last shown is in global.newsSeen
		news = { enabled = true, scale = 1 },
		-- the alarm clock's window and sound (Alarm.lua); the alarms themselves are in global.alarms
		alarm = {
			enabled = true,
			scale = 1,
			lead = 5, -- minutes of heads-up before each alarm; 0 for none
			sound = "clock", -- Alarm.lua SOUNDS
			repeatSound = true, -- the sound repeats until dismissed (for two minutes at most)
			flash = true, -- flash the game's taskbar icon
			meetings = true, -- ring Outlook meetings synced by tools/outlook (SanctuaryUI_Calendar)
			calendar = true, -- show meetings and alarms on the game's calendar (AlarmCalendar.lua)
			moved = false,
			mx = 0,
			my = 0,
		},
		-- scrolling combat text (CombatText.lua)
		combatText = {
			enabled = true,
			outgoing = true, -- your hits on enemies: needs its combat log filter, set up with a reload
			dots = true, -- your damage over time ticks
			autos = true, -- your white swings and auto shots
			autosInGroup = true, -- in a group too (another player's hit can land in a swing's gap)
			misses = true, -- Dodge, Parry, Miss... on the enemy
			interrupts = true,
			heals = true, -- your heals on others, over their nameplate when it has one
			hitsAt = "plate", -- plate: over the enemy's nameplate | spot: the fixed (movable) spot
			topLimit = 0.85, -- numbers never climb above this share of the screen's height
			hideWorldNumbers = true, -- the setup turns off Blizzard's damage numbers over enemies
			critSigil = true, -- the red sigil behind a crit
			critStyle = "rise", -- rise: with the hit | pow: bursts in place | jiggle: shakes in place | hold: flies up above you
			critScale = 1,
			schoolColors = true, -- fire hits orange, frost blue... (physical keeps its kind's colour)
			icons = true, -- your last cast's icon beside a spell hit (a guess)
			incoming = true, -- damage on you, at the health globe
			incomingHeals = true,
			avoids = true, -- your dodges, parries and misses beside the globe
			procs = true, -- a skill lit by a proc, over the resource globe
			hideBlizzard = true, -- Blizzard's own scrolling text over your character goes invisible
			scale = 1,
			font = "d3sans", -- numbers
			wordFont = "exocet", -- Dodge, Parry, procs
			critPos = { moved = false, mx = 0, my = 0 },
			freePos = { moved = false, mx = 0, my = 0 }, -- the Your hits area's spot
			incomingPos = { moved = false, mx = 0, my = 0 },
			notifyPos = { moved = false, mx = 0, my = 0 },
			-- The three scroll areas: how text moves in each (style: see CombatText.STYLES).
			areas = {
				hits = { style = "spray", height = 95, duration = 1.1, align = "center", size = 1 },
				incoming = { style = "up", height = 70, duration = 1.3, align = "center", size = 1, place = "globe" }, -- globe | spot
				notify = { style = "up", height = 60, duration = 1.8, align = "center", size = 1, place = "globe" }, -- over the resource globe | spot
			},
			-- Each kind of text: colour, size (at text size 1), sound; on is for kinds without an older switch.
			events = {
				hit = { color = { 1, 1, 1 }, size = 26, sound = "none" },
				crit = { color = { 1, 0.78, 0.22 }, size = 34, sound = "none" },
				dot = { color = { 0.93, 0.88, 0.78 }, size = 20, sound = "none" },
				heal = { color = { 0.47, 1, 0.47 }, size = 24, sound = "none" },
				miss = { color = { 0.8, 0.78, 0.74 }, size = 18, sound = "none" },
				interrupt = { color = { 1, 0.6, 0.25 }, size = 18, sound = "none" },
				kill = { on = true, color = { 1, 0.42, 0.2 }, size = 20, sound = "none" }, -- a killing swing (the game sends no number)
				inDamage = { color = { 1, 0.27, 0.22 }, size = 24, sound = "none" },
				inCrit = { color = { 1, 0.2, 0.15 }, size = 30, sound = "none" },
				inHeal = { color = { 0.47, 1, 0.47 }, size = 24, sound = "none" },
				avoid = { color = { 0.8, 0.78, 0.74 }, size = 18, sound = "none" },
				proc = { color = { 1, 0.86, 0.45 }, size = 24, sound = "none" },
				buffGain = { on = true, color = { 0.55, 0.85, 1 }, size = 18, sound = "none" },
				buffFade = { on = false, color = { 0.6, 0.6, 0.6 }, size = 16, sound = "none" },
				debuffGain = { on = true, color = { 1, 0.5, 0.4 }, size = 18, sound = "none" },
				debuffFade = { on = false, color = { 0.6, 0.6, 0.6 }, size = 16, sound = "none" },
				power = { on = true, color = { 0.55, 0.7, 1 }, size = 18, sound = "none" },
				combat = { on = true, color = { 1, 0.85, 0.5 }, size = 20, sound = "none" },
				rep = { on = true, color = { 0.6, 0.6, 1 }, size = 18, sound = "none" },
				honor = { on = true, color = { 1, 0.6, 0.2 }, size = 18, sound = "none" },
				xp = { on = true, color = { 0.75, 0.55, 1 }, size = 18, sound = "none" },
				money = { on = true, color = { 1, 0.85, 0.3 }, size = 18, sound = "none" },
				loot = { on = true, color = { 1, 1, 1 }, size = 18, sound = "none" },
				skill = { on = true, color = { 0.45, 0.65, 1 }, size = 18, sound = "none" },
			},
			cvarBackup = {}, -- Blizzard CVars the setup changed, to put back
			setupAsked = false,
			pausedAsked = false, -- asked to switch the combat log back to Sanctuary (reset once it is)
			pauseTold = false, -- told in chat that a click on another combat log filter paused your hits
			updateAsked = false, -- the filter update (version 2: killing blows) was offered
		},
		-- threat rails, warnings and loose enemies (Threat.lua)
		threat = {
			enabled = true,
			show = "groupCombat", -- always | combat | group | groupCombat (in combat while in a group)
			style = "glass", -- the damage meter's styles: glass | shadow | plaque
			panelAlpha = 0.88,
			scale = 1,
			width = 460, -- rail length, in the art's pixels
			railHeight = 40,
			textScale = 1,
			rows = 5,
			font = "wow",
			titleFont = "d3",
			ranks = true, -- numbered studs, when the client lets the list be ranked
			pets = true, -- pets on the rails (and as holders of loose enemies)
			tank = "auto", -- auto (group role, Defensive Stance, bear forms, Righteous Fury) | tank | dps
			loose = true, -- as the tank: enemies that someone else holds, from nameplates
			looseRows = 3,
			warn = true,
			warnInstance = true, -- only in dungeons and raids
			warnHigh = true, -- not the tank: you passed the tank's threat
			warnAggro = true, -- not the tank: you pulled aggro
			warnLost = true, -- the tank: your target turned away from you
			warnLoose = false, -- the tank: a new loose enemy
			warnSound = false,
			warnScale = 1,
			warnPos = { moved = false, mx = 0, my = 0 },
			moved = false,
			mx = 0,
			my = 0,
		},
		swing = {
			enabled = true,
			mainHand = true,
			offHand = true,
			ranged = true,
			show = "combat", -- combat (once a weapon swings in a fight) | always | swinging
			scale = 1.25, -- 100% is the D3 bar's own size
			width = 296, -- art pixels; the D3 bar is 296
			spacing = 6,
			icons = true,
			time = true,
			rangeFade = true, -- dim a bar while the target is out of that weapon's reach
			resets = "", -- more skills that restart the main-hand swing (SwingTimer.lua RESETS): names or IDs, commas between
			moved = false,
			mx = 0,
			my = 0,
		},

		-- skill alerts (Alerts.lua, AlertData.lua): the alerts you build in Options > Skill alerts
		alerts = {
			enabled = true,
			list = {}, -- AlertData.lua describes an alert; each has a class (nil = any)
			seeded = {}, -- class -> true once its starting templates were added
			quietOnBar = true, -- not while a socket you can see is already lit for the skill
			flyout = true, -- the Forge's hammers plate in the console menu's flyout (needs a /reload)
			stanceHint = true, -- the stance to switch to, on the corner
			size = 64,
			names = true,
			time = true,
			moved = false,
			mx = 0,
			my = 0,
			-- where ground effects (sigil, shockwave, pillar, orbit) sit on your screen: your
			-- feet are feet / camera distance screen heights below the middle, sizes scale / distance
			-- against 15 yards; "Fit to me" in the Forge measures both (AlertFX.lua Ground)
			ground = { feet = 1.95, scale = 1 },
		},

		-- the minimap (Map.lua), what it marks (MapPins.lua) and the overlay map (MapOverlay.lua)
		map = {
			style = "parchment", -- parchment | globe | fade | blizzard (the game's own, untouched)
			size = 190, -- the map's side or width across
			scale = 1,
			opacity = 0.92,
			zone = true,
			clock = true,
			headerPlace = "style", -- style (above; below on the globe's plaque) | above | below
			headerAlign = "style", -- style (right on the parchment, else centred) | left | center | right
			headerScale = 1,
			drawer = true, -- gather other addons' minimap buttons into one socket
			-- with the drawer off: other addons' buttons round the map's edge (Map.lua LayoutRim)
			-- shown or not, and on mouseover, with the buttons below (buttons.show)
			rim = {
				scale = 1,
				distance = 0, -- in or out from the style's own line round the map
				gap = 2,
				start = 225, -- degrees, 0 east, counting anticlockwise: where the first unpinned button sits
				clockwise = true, -- the way the unpinned ones run from there
				pos = {}, -- button name -> degrees, for buttons dragged to a spot
			},
			-- the buttons: mail, tracking, the calendar and the drawer
			buttons = {
				show = "always", -- always | hover (while the mouse is on the map or on them) | never
				side = "below", -- below | above | left | right | free (anywhere, with its own mover)
				align = "style", -- style (to the right on the parchment, else centred) | start | center | end
				vertical = false, -- for "free": a column rather than a row
				size = 26,
				gap = 4,
				x = 0, -- nudges from its place by the map
				y = 0,
				mail = true,
				tracking = true,
				calendar = true,
				queue = true, -- the game's queue eye, while you are queued
				moved = false,
				mx = 0,
				my = 0,
			},
			markers = true, -- things off the map, on its rim
			markerYards = true,
			party = true,
			raidCount = 5, -- in a raid, only this many of the nearest members are marked; 0 for none
			pings = true, -- minimap pings: a ripple, and a rim marker when off the map
			difficulty = true, -- inside an instance, its difficulty and size beside the time
			rangeYards = 40, -- a group member's distance turns green within this; 0 for never
			quests = true,
			trail = true,
			trailLength = 300, -- yards
			deathView = true, -- dead: a cold wash over the map and a gold line to your corpse
			autoZoom = true,
			-- the zoom kept for each way of getting about, 0 (widest) to 5; -1: not chosen yet, so
			-- the zoom in use the first time is taken. The wheel rewrites the one in force.
			zoom = { mounted = 0, indoors = 4, city = 2, foot = -1 },
			moved = false,
			mx = 0,
			my = 0,
			overlay = {
				enabled = true,
				mode = "ink", -- ink (the zone's map art) | live (the real minimap, enlarged)
				look = "ghost", -- ghost (grey light over the world) | painted (the art as it is)
				hold = true, -- shown while the key is held; off: the key toggles it
				cityInk = true, -- live mode: in cities and buildings, draw the zone's map instead
				size = 0.8, -- of the screen's height
				reach = 700, -- yards across, for ink
				opacity = 0.55,
				names = true,
				tether = 100, -- a thread to group members this many yards away; 0 for none
				offsetY = 0,
			},
		},

		-- the ally ring (AllyRing.lua): your group around your character, with their distance
		allyRing = {
			enabled = true,
			show = "pvp", -- pvp (flagged, or in a battleground) | combat | group (whenever grouped)
			maxYards = 80, -- allies farther than this are left off
			radius = 230, -- where the farthest sit, in screen units
			inner = 70, -- where the nearest sit
			scale = 1,
			opacity = 0.9,
			offsetY = 0,
			circle = true, -- the dashed "within reach" circle
			target = true, -- a halo round the pip of the group member you have targeted
			names = false,
			totems = true, -- your own totems pinned where you dropped them (RingTotems.lua)
			totemReach = true, -- each totem's reach outlined in its element's colour
			shareTotems = true, -- tell the group where your totems are (hidden addon messages)
			groupTotems = true, -- show totems group members running SanctuaryUI told us about
			totemMarks = true, -- dots by each ally's pip for the totems that reach them (true distance)
			selfDot = true, -- a pip for you in the middle, with the covered marks
			iconSize = 1, -- pips, totem icons and their marks (Options: Size); `scale` is no longer used
			moved = false,
			mx = 0,
			my = 0,
		},

		-- damage meter (Meter.lua): the client's own tallies on forged rails
		meter = {
			enabled = true,
			style = "glass", -- glass (red glass header) | shadow (glass, dark panel behind) | plaque (red plate header)
			show = "always", -- always | combat | group
			view = "DamageDone", -- Meter.lua VIEWS key
			segment = "current", -- current | overall
			groupReset = "always", -- clear the game's tallies on joining or leaving a group: never | ask | always
			scale = 1, -- 100% is the mockup's size
			width = 560, -- rail length, in the art's pixels
			railHeight = 50, -- rail height, in the art's pixels
			textScale = 1, -- text size on the rails, on top of what the rail height gives
			font = "wow", -- names and numbers: d3 (Exocet) | wow (Friz Quadrata) | narrow (Arial Narrow); the meter's own, apart from any addon-wide font
			titleFont = "d3", -- the title strip: same choices
			analysisScale = 1, -- the analysis window (MeterAnalysis.lua), on top of its own base size
			-- its shape, in the art's pixels: size, and the widths of the fights and table panes
			analysis = { w = 2200, h = 1080, left = 360, mid = 1010 },
			history = true, -- save each fight per character (MeterHistory.lua)
			historyKeep = 50, -- how many, at most 250; the oldest go first
			-- the Run Report (RunReport.lua): one dungeon or raid visit, page by page
			runBanner = true, -- "Run complete" with a Report button at the top of the screen when a run ends
			runSound = true, -- a chime with it (apart from the meter's other sounds)
			runBannerScale = 1,
			runBannerPos = { moved = false, mx = 0, my = 0 },
			runScale = 1, -- the window, on top of its own base size
			runsKeep = 20, -- runs kept per character, at most 50
			runPos = { moved = false },
			-- the competitive side (MeterGlory.lua), all on your own screen
			glory = true,
			gloryLead = true, -- taking and losing the lead mid-fight
			gloryBanners = true, -- top damage, streaks and records when a fight ends
			glorySounds = false,
			gloryPlace = "auto", -- the line by the meter: auto (above, or below at the top of the screen) | above | below
			gloryStatues = true, -- the console statues' eyes while you lead
			gloryStreakRail = true, -- your rail turns molten on a streak of three
			gloryGroupOnly = true, -- lead changes only while in a group
			gloryAwards = false, -- awards in chat on leaving a dungeon or raid (the Run Report has them)
			gloryScale = 1, -- the banner
			rival = "", -- a player's name to keep a tally against
			rows = 5,
			panelAlpha = 0.88, -- the dark panel of "shadow"
			ranks = true, -- numbered studs left of the rails
			goldLeader = true, -- first place on a gold rail
			pinSelf = true, -- keep you on the last rail when the list runs past you
			verdict = true, -- where you placed, under the list after a fight
			names = "first", -- first | full | firstInitial (First L.) | initialLast (F. Last)
			headers = true, -- column headings under the title strip
			moved = false,
			mx = 0,
			my = 0,
		},

		-- fishing tools (Fishing.lua)
		fishing = {
			doubleClick = true, -- double right-click the water to cast
			autoLure = true, -- ...and with no lure on, put the best one on first
			autoLoot = true, -- take fishing loot (when the game's auto loot doesn't)
			panel = true, -- the session panel while you fish
			panelScale = 1,
			panelPos = { moved = false, mx = 0, my = 0 },
			extravaganza = true, -- the Tastyfish tracker on Sunday afternoons in Stranglethorn
			lureWarn = true, -- a warning a minute before the lure runs out
			fade = false, -- the console fades back while you fish
			fadeAlpha = 0.25,
			oneKey = true, -- while the line is out, the Fishing key hooks the bobber (interact key)
			combatWeapons = true, -- attacked with the pole on: your weapons back in your hands
			splash = false, -- sound effects up, music and ambience down while you fish
		},

		-- the angler's journal (FishingJournal.lua)
		journal = {
			scale = 1,
			point = "LEFT",
			x = 60,
			y = 0,
			moved = false,
			chapter = "now", -- the chapter it opens on
			diary = true, -- write diary entries from catches and milestones
			chat = false, -- and print each new entry in chat
			toast = true, -- and show it in D3's "new lore" pop-up
			toastSound = true, -- a page turn as it arrives
			toastScale = 1,
			toastTime = 7, -- seconds it rests before fading (long lines stay longer)
			toastPos = { moved = false, mx = 0, my = 0 }, -- its mover (ns.MakeMover)
			flyout = true, -- a fish plate in the console menu's flyout (needs a /reload)
			-- BookDock.lua: beside the game's Fishing window (its camp crafting)
			dock = true, -- open on Camp, docked to the window's right edge
			skin = true, -- dress the window in the book's stone, with a bobber header
			diaryFont = "d3script", -- the diary's hand
			pageFont = "d3serif", -- the guide's print
			textScale = 1,
		},
		-- the Cookbook (Cookbook.lua). Its page fonts, text size and the diary pop-up's look are the
		-- journal's above: the two books share them.
		cookbook = {
			scale = 1,
			point = "RIGHT",
			x = -110,
			y = 0,
			moved = false,
			chapter = "larder", -- the chapter it opens on
			diary = true, -- write diary entries from dishes, recipes and milestones
			chat = false, -- and print each new entry in chat
			toast = true, -- and show it in the diary pop-up
			flyout = true, -- a cauldron plate in the console menu's flyout (needs a /reload)
			-- BookDock.lua: beside the game's Cooking window
			dock = true, -- open on The Larder, docked to the window's right edge
			skin = true, -- dress the window in the book's stone, with an egg-in-a-pan header
		},
		-- Gear Upgrades (Gear*.lua): how items compare with what you wear. The weights, your own
		-- presets and the shopping list live in SanctuaryUIGear (synced field by field), not here.
		gear = {
			enabled = true,
			tooltip = true, -- the "Upgrade +4.2%" line on item tooltips
			tooltipDetail = "line", -- line | detail (detail: always the stat swing; else hold Shift)
			arrows = true, -- arrows on upgrade slots in the SanctuaryUI bag and bank windows
			arrowMin = 3, -- ... from this many percent
			questHelper = true, -- mark the best quest reward
			lootHelper = true, -- and the loot roll worth rolling on
			alts = true, -- "Also an upgrade for <alt>" on bind-on-equip items
			content = "raid", -- at 60: raid | dungeon weights
			playstyle = "guild", -- solo | guild | pug: loot share for "what to get first"
			goldPerHour = 0, -- 0: the data's estimate
			contribute = true, -- share anonymous gear data (sent only by the companion app)
			showFuture = false, -- list items above the level cap / not yet in the game
			showClassic = true, -- list sources known only from Classic data (marked)
			assumeEnchants = true,
			welcomed = false,
			shareNoticed = false, -- the one-time notice about sharing has been shown
			levelWindow = "now", -- now | ahead | range: which upgrades count (Plan.Window)
			levelAhead = 5, -- "ahead": this many levels above yours
			levelMin = 1, levelMax = 60, -- "range"
			sheet = { enabled = true, open = false, badges = true, docked = true, scale = 1, width = 500, x = 0, y = 0, moved = false },
			book = { scale = 1, point = "CENTER", x = 0, y = 0, moved = false, chapter = "next" },
		},
		-- Rock Bottom (Mining.lua), the miner's memoir. Its page fonts, text size and the diary
		-- pop-up's look are the journal's above: the books share them.
		mining = {
			scale = 1,
			point = "CENTER",
			x = 0,
			y = 0,
			moved = false,
			chapter = "seam", -- the chapter it opens on
			diary = true, -- write diary entries from veins, finds, smelting and milestones
			chat = false, -- and print each new entry in chat
			toast = true, -- and show it in the diary pop-up
			flyout = true, -- a pick plate in the console menu's flyout (needs a /reload)
			-- BookDock.lua: beside the game's Mining window
			dock = true, -- open on The Smelter, docked to the window's right edge
			skin = true, -- dress the window in the book's stone, with a forge header
			-- MiningMap.lua: vein pins
			pins = {
				world = true, -- on the world map: every spot on a zone's map, a count per zone on a continent
				minimap = true, -- on the minimap, within its reach
				show = "mine", -- mine (every vein you can mine; outgrown ones dimmed) | teach (only those that still teach you) | all
				finds = true, -- your own finds, ringed in gold
				worldSize = 14,
				miniSize = 12,
				near = "fade", -- fade | hide | full: pins this close, so the game's own Find Minerals dot shows
				nearYards = 90,
				hide = {}, -- vein key -> true: kinds you unticked, kept off both maps (your finds of them too)
			},
			-- MiningShare.lua: finds shared with other SanctuaryUI miners
			share = {
				group = true, -- tell your party or raid when you find a vein the maps don't have
				guild = true, -- and your guild
				hear = true, -- keep the finds they tell you
				show = true, -- and pin them on the maps
			},
		},

		-- bank window
		bank = {
			enabled = true,
			columns = 14,
			slotSize = 38,
			spacing = 3,
			dividers = true, -- one section per bank tab
			quality = true,
			bagSlots = true,
			scale = 1,
			point = "TOPLEFT",
			x = 40,
			y = -120,
		},

		-- pie menus (PieMenu.lua): rings of skills that open at the mouse while a key is held
		pie = {
			scale = 1,
			rings = {}, -- [1-6] = { name = "", slices = { { kind = "spell"|"item"|"macro", id = n, name = "" } } }
		},

		-- bag window
		bags = {
			enabled = true,
			columns = 10,
			slotSize = 38,
			spacing = 3,
			dividers = false, -- each bag on its own lines, with a divider between bags
			quality = true, -- D3 quality backgrounds
			autoSellJunk = false,
			spentQuest = true, -- grey out quest items whose quests are all done (QuestLeftovers.lua)
			altItems = true, -- item tooltips list your other characters' counts (Alts.lua)
			altGold = true, -- hovering the gold lists every character's gold (Alts.lua)
			bagSlots = true, -- backpack + bag slots in a line with the search box
			backpackPos = "top", -- top | bottom: where the backpack's slots sit in the grid
			slotRowPos = "top", -- top | bottom: the bag slots and search box, above or under the items
			showKeys = false, -- the key slots in the grid, toggled by the keyring socket
			scale = 1,
			point = "BOTTOMRIGHT",
			x = -60,
			y = 260,
		},
	},
	char = {
		-- Trinket.lua auto-swap: per trinket socket, on/off and the item IDs in priority order.
		trinkets = {
			{ auto = false, list = {} },
			{ auto = false, list = {} },
		},
		-- MeterHistory.lua: saved fights, personal bests, the streak and the rival's tally.
		meter = {},
		-- Mining.lua (Rock Bottom): this character's mining log and memoir.
		mining = {
			veins = {}, -- vein key -> times mined
			items = {}, -- itemID -> count looted from veins
			names = {}, -- itemID -> name, as looted
			quality = {}, -- itemID -> rarity, as looted
			zones = {}, -- zone -> times mined there
			smelted = {}, -- smelt spell -> bars made
			known = {}, -- smelt spell -> true, as the spellbook showed it
			trophies = {}, -- gems and other rare finds: { id, name, q, t, zone }, oldest first
			finds = {}, -- veins mined where the book had no spot: { key, map, x, y, t }, oldest first
			entries = {}, -- { t = time, day = n, text = "" }, oldest first
			days = {}, -- "YYYY-MM-DD" -> true, the days you mined
			dayCount = 0,
			total = 0,
		},
		-- Cookbook.lua: this character's kitchen log and diary.
		cooking = {
			cooked = {}, -- recipe spell -> dishes made
			names = {}, -- itemID -> dish name, as cooked
			known = {}, -- recipe spell -> true, as the spellbook showed it
			entries = {}, -- { t = time, day = n, text = "" }, oldest first
			days = {}, -- "YYYY-MM-DD" -> true, the days you cooked
			dayCount = 0,
			total = 0,
		},
		-- FishingJournal.lua: this character's catches and diary.
		fishing = {
			catches = {}, -- itemID -> count
			names = {}, -- itemID -> name, as looted
			quality = {}, -- itemID -> rarity, as looted
			zones = {}, -- zone -> itemID -> count
			entries = {}, -- { t = time, day = n, text = "" }, oldest first
			days = {}, -- "YYYY-MM-DD" -> true, the days you fished
			junkDays = {}, -- "zone|date" -> true: one junk line per zone a day
			trophies = {}, -- rare finds: { id, name, q (rarity), t, zone }, oldest first
			rareDays = {}, -- "itemID|date" -> true: one line a day for an uncommon find
			-- Field notes (tools/fishing_audit.py): zones[zone] = { catches, escapes, minCatch,
			-- maxCatch, minEscape, maxEscape } in effective skill; unknown[itemID] = { name, q, zones }
			field = { zones = {}, unknown = {} },
			dayCount = 0,
			total = 0,
		},
		-- the fishing outfit (Fishing.lua): outfit[slot] = itemID; normal[slot] = what the slot
		-- holds when you're not fishing (0: nothing); sound = Blizzard volumes to put back
		fishingGear = { outfit = {}, normal = {} },
	},
	global = {
		-- LibDBIcon keeps the minimap button's angle and visibility here, shared by all profiles.
		minimap = { hide = false },
		-- How long each buff lasts, by spell ID and name, learned while buffs are readable.
		-- Lets the skill glow time a buff cast in combat, when the client hides buffs.
		buffLengths = {},
		-- MiningShare.lua: veins other miners found where the maps had none, shared with every
		-- character: { vein key, map, x, y, t (first heard), n (miners who told us), who = { name = true } }
		miningHeard = {},
		-- Alarm.lua: the alarm clock's alarms, for every character on the account
		alarms = {},
		-- and the Outlook meetings it has rung, warned of or snoozed, by "start|subject"
		alarmMeetings = {},
		-- Alts.lua: each character's bags, bank and gold, by realm and name
		alts = {},
	},
}

-- Keys copied from the pre-profile flat SanctuaryUIDB.
local MIGRATE = { "point", "rel", "x", "y", "scale", "locked", "railMode", "numbers" }

-- Bring a profile saved by an older version up to date. Runs at login and whenever the
-- profile changes, so every profile gets it.
function ns.Migrate(p)
	-- auras used to be a plain on/off.
	if type(p.auras) ~= "table" then
		local auras = {}
		for k, v in pairs(ns.DEFAULTS.profile.auras) do
			auras[k] = v
		end
		auras.enabled = p.auras ~= false
		p.auras = auras
	end
	-- The target's health text used to be a percent on/off.
	if type(p.target) == "table" and p.target.percent ~= nil then
		-- (AceDB has already filled in the default, so "not set" looks like the default.)
		if p.target.percent == false and p.target.healthText == ns.DEFAULTS.profile.target.healthText then
			p.target.healthText = "none"
		end
		p.target.percent = nil
	end
	-- Target buffs and debuffs used to share one layout; the buffs start with a copy of it.
	if type(p.target) == "table" and not rawget(p.target, "buffSplit") then
		local copy = { auraPos = "buffPos", auraAlign = "buffAlign", auraGrow = "buffGrow", debuffSize = "buffSize", auraPerLine = "buffPerLine", auraSpacing = "buffSpacing", auraX = "buffX" }
		for from, to in pairs(copy) do
			local value = rawget(p.target, from)
			if value ~= nil and p.target[to] == ns.DEFAULTS.profile.target[to] then
				p.target[to] = value
			end
		end
		p.target.buffSplit = true
	end
	-- The console used to float 28 px up; it now sits on the screen edge by default.
	if p.y == 28 and p.point == "BOTTOM" and p.rel == "BOTTOM" and not p.movedConsole then
		p.y = 0
	end
end

function ns.InitDB()
	if ns.db then return ns.db end
	local old
	if type(SanctuaryUIDB) == "table" and not SanctuaryUIDB.profileKeys then
		old = SanctuaryUIDB
		SanctuaryUIDB = nil
	end
	-- auras used to be a plain on/off. AceDB replaces a false with its default table, turning
	-- them back on, so that has to be converted before AceDB sees it.
	if type(SanctuaryUIDB) == "table" and type(SanctuaryUIDB.profiles) == "table" then
		for _, saved in pairs(SanctuaryUIDB.profiles) do
			if type(saved) == "table" and saved.auras == false then saved.auras = { enabled = false } end
		end
	end
	local AceDB = LibStub("AceDB-3.0")
	ns.db = AceDB:New("SanctuaryUIDB", ns.DEFAULTS, true)
	if old then
		local p = ns.db.profile
		for _, key in ipairs(MIGRATE) do
			if old[key] ~= nil then
				p[key] = old[key]
			end
		end
		if type(old.rows) == "table" then
			for n = 2, 4 do
				if type(old.rows[n]) == "table" and old.rows[n].enabled ~= nil then
					p.rows[n].enabled = old.rows[n].enabled
				end
			end
		elseif old.showExtra ~= nil then
			p.rows[2].enabled = old.showExtra
		end
	end
	ns.Migrate(ns.db.profile)
	local function changed()
		ns.Migrate(ns.db.profile)
		ns.Refresh()
	end
	ns.db.RegisterCallback(ns, "OnProfileChanged", changed)
	ns.db.RegisterCallback(ns, "OnProfileCopied", changed)
	ns.db.RegisterCallback(ns, "OnProfileReset", changed)
	return ns.db
end

-- The focus frame: the target frame's settings, for the focus unit (TargetPlate.lua builds both),
-- a little smaller and with a shorter debuff row, and no target of target by default.
do
	local focus = {}
	for k, v in pairs(ns.DEFAULTS.profile.target) do focus[k] = v end
	focus.scale = 0.8
	focus.tot = false
	focus.maxDebuffs = 8
	focus.auraPerLine = 8
	ns.DEFAULTS.profile.focus = focus
end

function ns.DB()
	return (ns.db or ns.InitDB()).profile
end

-- Apply every setting. Secure frames (buttons, paging, visibility, layout) cannot change in
-- combat, so a refresh asked for in combat runs when combat ends.
function ns.Refresh()
	if not ns.Cluster then return end
	if InCombatLockdown() then
		if not ns.pendingRefresh then
			ns.Print("settings will apply when combat ends")
			ns.Log("refresh deferred by combat")
		end
		ns.pendingRefresh = true
		return
	end
	ns.pendingRefresh = nil
	ns.Log("refresh")
	local function Run(label, fn)
		if not fn then return end
		local ok, err = ns.Try("refresh " .. label, fn)
		if not ok then
			ns.Print(label .. " refresh failed: " .. tostring(err))
		end
	end
	Run("fonts", ns.Fonts and ns.Fonts.Apply)
	Run("position", ns.ApplyPosition)
	Run("blizzard", ns.Blizzard and ns.Blizzard.Hide)
	Run("buttons", ns.ActionBar and ns.ActionBar.ApplySettings)
	Run("active skills", ns.ActiveSkill and ns.ActiveSkill.ApplySettings)
	Run("proc highlight", ns.ProcGlow and ns.ProcGlow.ApplySettings)
	Run("layout", ns.Layout)
	Run("globes", ns.Globes and ns.Globes.ApplySettings)
	Run("globe auras", ns.GlobeAura and ns.GlobeAura.ApplySettings)
	Run("rail", ns.Experience and ns.Experience.Update)
	Run("cast rail", ns.CastRail and ns.CastRail.ApplySettings)
	Run("auras", ns.Auras and ns.Auras.ApplySettings)
	Run("target", ns.TargetPlate and ns.TargetPlate.ApplySettings)
	Run("focus", ns.FocusPlate and ns.FocusPlate.ApplySettings)
	Run("nameplates", ns.Plates and ns.Plates.ApplySettings)
	Run("portraits", ns.Portraits and ns.Portraits.ApplySettings)
	Run("party", ns.Party and ns.Party.ApplySettings)
	Run("raid", ns.Raid and ns.Raid.ApplySettings)
	Run("pollution", ns.Pollution and ns.Pollution.ApplySettings)
	Run("freeze", ns.Freeze and ns.Freeze.ApplySettings)
	Run("slashes", ns.Reckless and ns.Reckless.ApplySettings)
	Run("statue eyes", ns.StatueEyes and ns.StatueEyes.ApplySettings)
	Run("menu", ns.Menu and ns.Menu.ApplySettings)
	Run("bags", ns.Bags and ns.Bags.ApplySettings)
	Run("bank", ns.Bank and ns.Bank.ApplySettings)
	Run("gear upgrades", ns.Gear and ns.Gear.ApplySettings)
	Run("fishing journal", ns.Journal and ns.Journal.ApplySettings)
	Run("cookbook", ns.Cookbook and ns.Cookbook.ApplySettings)
	Run("rock bottom", ns.Mining and ns.Mining.ApplySettings)
	Run("rock bottom pins", ns.MiningMap and ns.MiningMap.ApplySettings)
	Run("book dock", ns.BookDock and ns.BookDock.ApplySettings)
	Run("fishing tools", ns.Fishing and ns.Fishing.ApplySettings)
	Run("stance", ns.Stance and ns.Stance.ApplySettings)
	Run("totems", ns.Totem and ns.Totem.ApplySettings)
	Run("trinkets", ns.Trinket and ns.Trinket.ApplySettings)
	Run("swing timer", ns.Swing and ns.Swing.ApplySettings)
	Run("skill alerts", ns.Alerts and ns.Alerts.ApplySettings)
	Run("damage meter", ns.Meter and ns.Meter.ApplySettings)
	Run("threat", ns.Threat and ns.Threat.ApplySettings)
	Run("combat text", ns.CombatText and ns.CombatText.ApplySettings)
	Run("what's new", ns.WhatsNew and ns.WhatsNew.ApplySettings)
	Run("alarm clock", ns.Alarm and ns.Alarm.ApplySettings)
	Run("alarm calendar", ns.AlarmCalendar and ns.AlarmCalendar.ApplySettings)
	Run("minimap", ns.Map and ns.Map.ApplySettings)
	Run("overlay map", ns.MapOverlay and ns.MapOverlay.ApplySettings)
	Run("ally ring", ns.AllyRing and ns.AllyRing.ApplySettings)
	Run("pie menus", ns.Pie and ns.Pie.ApplySettings)
	-- Last: buttons are sized by the layout and the stance and totem settings.
	Run("cooldown numbers", ns.ActionBar and ns.ActionBar.StyleCountdowns)
end
