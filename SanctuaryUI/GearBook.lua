SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearBook = ns.GearBook or {}
local GB = ns.GearBook

-- The Upgrades book (/sug): Gear Upgrades' window, a book like the Angler's journal and the
-- Cookbook (Book.lua). Chapters: Next up (the ranked "get this first" list), Slots (each slot's
-- upgrades and where they come from), Shopping list (by where to go, with "tonight"), Alts,
-- Weights (pick, or order the stats yourself), Sync & data.

local Book = ns.Book
if not Book or not Book.New then return end

local G, Score, P, Plan = ns.GearStats, ns.GearScore, ns.GearPresets, ns.GearPlan
local INK, RED, MUTED, GREEN, AMBER, GOLD = Book.INK, Book.RED, Book.MUTED, Book.GREEN, Book.AMBER, Book.GOLD
local DOWN = { 0.55, 0.20, 0.10 }

GB.CHAPTERS = {
	{ key = "next", title = "Next up", tip = "The upgrades worth getting first: biggest gain for the least time, with where to go." },
	{ key = "slots", title = "Slots", tip = "Every slot: what you wear and the best upgrades for it, with every source." },
	{ key = "shopping", title = "Shopping list", tip = "What you've picked, grouped by where to go, and which dungeon covers most tonight." },
	{ key = "alts", title = "Alts", tip = "Your other characters, and items you own that would be upgrades for them." },
	{ key = "weights", title = "Weights", tip = "What matters most to you: pick a preset, or put the stats in your own order." },
	{ key = "sync", title = "Sync & data", tip = "The data's age, the companion app, the portal, conflicts and Undo, sharing." },
}

local function Opt()
	return ns.DB().gear.book
end

local spec = {
	key = "gear",
	frameName = "SanctuaryUIUpgradesBook",
	title = "Upgrades",
	art = "upgrades",
	header = { art = "bookHeaders", y = 480, h = 72, close = { x = 562, y = 8, w = 30, h = 30 } },
	opt = Opt,
	chapters = GB.CHAPTERS,
	home = "next",
	place = { "CENTER", 0, 0 },
	words = {
		search = "Search the book",
		nothing = "Nothing by \"%s\".",
		scope = "Search looks at item names, places and sources on every page.",
		wet = "This page tore: ",
		empty = "Nothing here yet.",
	},
	build = {},
}

local book = Book.New(spec)
GB.book = book
local B = book.B

local function Gear() return ns.Gear end

local function SpecName()
	local key = ns.GearChar.SpecKey()
	local class = ns.GearChar.Class() or ""
	local tree = key and key:match(":(.+)$")
	local cls = class:sub(1, 1) .. class:sub(2):lower()
	if tree and tree ~= class then return tree:sub(1, 1) .. tree:sub(2):lower() .. " " .. cls end
	return cls
end

local function GainText(e)
	if e.result.newSlot then return "new slot" end
	return (Score.FormatGain(e.slotGain) or "upgrade") .. (e.overallGain and ("  (" .. Score.FormatGain(e.overallGain) .. " overall)") or "")
end

local TIER_WORD = { now = "Now", soon = "Soon", later = "Later" }
local TIER_COLOR = { now = GREEN, soon = AMBER, later = MUTED }

local function Card(e, compact)
	local o = e.option
	local tier = o and o.tier or "later"
	B.row({ e.item.name or ("item " .. e.id), GainText(e) }, { 0.62, 0.38 }, { item = e.id, colors = { INK, GREEN }, pad = 2 })
	local src = o and o.source and Plan.SourceLine(o.source) or "Where it comes from isn't known yet."
	B.row({ "", src }, { 0.04, 0.96 }, { cont = true, colors = { MUTED, MUTED }, pad = 2 })
	if not compact then
		local chip = TIER_WORD[tier] .. (o and o.label and ("  ·  " .. o.label) or "")
		if o and o.confidence == "guess" then chip = chip .. "  ·  Guess" end
		if e.from == "data" then chip = chip .. "  ·  stats from data" end
		B.row({ "", chip }, { 0.04, 0.96 }, { cont = true, colors = { MUTED, TIER_COLOR[tier] }, pad = 2 })
		B.row({ "", e.why or "" }, { 0.04, 0.96 }, { cont = true, colors = { MUTED, MUTED }, pad = 2 })
		B.row({ "", "+ Add to shopping list" }, { 0.04, 0.96 }, {
			cont = true, colors = { MUTED, RED },
			tip = "Puts it on your shopping list, grouped by where to go.",
			onClick = function()
				Plan.Add(e)
				Gear().Say("%s is on your shopping list.", e.item.name or "it")
				book.Refresh()
			end,
		})
	end
	B.gap(4)
end

-- Start (or restart) the ranking job when it's missing or the gear changed.
local function EnsurePlan()
	if InCombatLockdown() then return end
	if Plan.Stale() or not Plan.results then
		Plan.Start(function() if book.Shown() then book.Refresh() end end)
	end
end

local function NoData(reason)
	B.p("Where items come from needs the SanctuaryUI Gear Data addon.", MUTED)
	B.note("Install it in WowUp with Install from URL: https://github.com/frznfngrs/SanctuaryUI-GearData . The companion app also keeps it up to date. Tooltips work without it.")
	if reason and reason ~= "missing" then B.note("(It didn't load: " .. tostring(reason) .. ".)") end
end

spec.build.next = function()
	local st = Gear().State()
	if not st then B.p("Your gear hasn't loaded yet. Open this again in a moment.") return end
	B.p(("You're a %s, level %d. Weights: %s%s."):format(SpecName(), ns.GearChar.Level(), st.name or "?", st.auto and " (picked for your talents)" or ""))
	B.row({ "Change what matters", "" }, { 1, 0 }, { colors = { RED }, tip = "Pick other weights, or put the stats in your own order.", onClick = function() book.Select("weights") end })
	local data, why = ns.GearSources.Load()
	if not data then NoData(why) return end
	EnsurePlan()
	local r = Plan.results
	if not r or not r.done then
		B.p(("Working it out... %d%%"):format(math.floor(((r and r.progress) or 0) * 100)), MUTED)
		C_Timer.After(0.5, function() if book.Shown() and book.chapter == "next" then book.Refresh() end end)
		return
	end
	local tonight = Plan.Tonight(r.top, 10)
	if tonight[1] and tonight[1].covers > 0 then
		B.h("Tonight")
		B.p(("Run %s: it covers %d of your top 10."):format(tonight[1].title, tonight[1].covers), GOLD)
		if tonight[2] then B.note(("Or %s (%d)."):format(tonight[2].title, tonight[2].covers)) end
	end
	local mode = Plan.mode or "value"
	local label = { value = "Best value", biggest = "Biggest upgrade", easiest = "Easiest first" }
	local nextMode = { value = "biggest", biggest = "easiest", easiest = "value" }
	B.h("Get these first")
	B.row({ "Sorted by: " .. label[mode], "change" }, { 0.8, 0.2 }, { colors = { MUTED, RED }, tip = "Best value, biggest upgrade, or easiest first.",
		onClick = function()
			Plan.mode = nextMode[mode]
			Plan.Sort(Plan.results.top, Plan.mode)
			book.Refresh()
		end })
	if #r.top == 0 then
		B.p("No upgrades found for your level. Either you're well geared, or the weights don't fit how you play.")
	end
	for i, e in ipairs(r.top) do
		if i > 5 then break end
		Card(e)
	end
	if (r.unknown or 0) > 0 then
		B.note(("%d items aren't scored yet: the game is loading their stats. Open this page again in a minute."):format(r.unknown))
	end
end

spec.build.slots = function()
	local st = Gear().State()
	if not st then return end
	local data, why = ns.GearSources.Load()
	if data then EnsurePlan() end
	local r = Plan.results
	for _, s in ipairs(G.SLOTS) do
		B.h(s.label, nil, "slot" .. s.key)
		local worn = st.loadout[s.key]
		if worn then
			local v = Score.ItemValue(worn, st.preset, s.key, st.ctx)
			B.row({ worn.name, ("worn · scores %.1f"):format(v) }, { 0.62, 0.38 }, { item = worn.id, colors = { INK, MUTED } })
		else
			B.row({ "Empty", "" }, { 0.62, 0.38 }, { colors = { MUTED, MUTED } })
		end
		if not data then
			if s.order == 1 then NoData(why) end
		elseif r and r.done then
			local list = r.slots[s.key] or {}
			local shown = 0
			for _, e in ipairs(list) do
				if not e.future or Gear().Opt().showFuture then
					shown = shown + 1
					if shown > 4 then break end
					Card(e, true)
				end
			end
			if shown == 0 then B.note("No upgrade for this slot at your level.") end
		end
	end
	if data and not (r and r.done) then B.note("Working it out...") end
end

spec.build.shopping = function()
	local sv = Gear().SV()
	if not sv then return end
	local data, why = ns.GearSources.Load()
	if not data then NoData(why) end
	local ticked = Plan.AutoTick()
	if ticked > 0 then B.note(("%d ticked off: they're in your bags now."):format(ticked)) end
	local groups = Plan.Shopping()
	if #groups == 0 then
		B.p("Nothing on your list. Add upgrades from Next up or Slots.")
		return
	end
	local r = Plan.results
	if r and r.done then
		local tonight = Plan.Tonight(r.top, 10)
		if tonight[1] and tonight[1].covers > 0 then
			B.p(("Tonight: run %s (covers %d of your top 10)."):format(tonight[1].title, tonight[1].covers), GOLD)
		end
	end
	local gold = 0
	for _, g in ipairs(groups) do
		B.h(("%s - %d item%s"):format(g.title, #g.entries, #g.entries == 1 and "" or "s"))
		for _, it in ipairs(g.entries) do
			local v = it.value
			local got = v.state == "got"
			local best = Plan.Best(v.gain or 0, it.sources, { playstyle = Gear().Opt().playstyle })
			if best and best.source and best.source.kind == "vendor" and not got then gold = gold + (best.gold or 0) end
			B.row({ (got and "[x] " or "[ ] ") .. (v.name or ("item " .. v.itemId)), got and "got it" or (best and best.label or "") }, { 0.7, 0.3 }, {
				item = v.itemId, colors = { got and MUTED or INK, got and GREEN or MUTED }, dim = got,
				tip = "Click: tick or untick. Shift-click: take it off the list.",
				onClick = function()
					if IsShiftKeyDown() then Plan.SetState(it.entryId, "skipped") else Plan.SetState(it.entryId, got and "want" or "got") end
					book.Refresh()
				end,
			})
			if best and best.source and not got then B.row({ "", Plan.SourceLine(best.source) }, { 0.04, 0.96 }, { cont = true, colors = { MUTED, MUTED } }) end
		end
		if g.key:find("^craft") then
			B.note("Reagents are listed on the portal's shopping list; in game, the Cookbook-style reagent roll-up is coming.")
		end
	end
	if gold > 0 then
		local money = GetMoney and GetMoney()
		B.kv("Gold needed", Plan.Money(gold) .. ((money and not ns.Secret(money)) and ("  (you have " .. Plan.Money(money) .. ")") or ""))
	end
end

spec.build.alts = function()
	local sv = Gear().SV()
	if not sv then return end
	local me = ns.GearChar.Id(sv)
	local any = false
	-- items this character owns that upgrade the others
	local mine = sv.chars[me]
	local forAlt = {}
	for _, list in ipairs({ mine and mine.bags or {}, mine and mine.bank or {} }) do
		for _, stack in ipairs(list) do
			local rec = stack.link and ns.GearItems.Get(stack.link)
			if rec then
				for _, a in ipairs(Gear().AltUpgrades(stack.link, rec)) do
					forAlt[a.name] = forAlt[a.name] or {}
					table.insert(forAlt[a.name], { rec = rec, gain = a.gain, newSlot = a.newSlot })
				end
			end
		end
	end
	for id, snap in pairs(sv.chars) do
		if id ~= me then
			any = true
			local class = snap.class and (snap.class:sub(1, 1) .. snap.class:sub(2):lower()) or "?"
			local tree = snap.specKey and snap.specKey:match(":(.+)$")
			B.h(snap.name or "?")
			B.kv("Level", ("%s %s%s"):format(tostring(snap.level or "?"), (tree and tree ~= snap.class) and (tree:sub(1, 1) .. tree:sub(2):lower() .. " ") or "", class))
			B.kv("Seen", snap.takenAt and date("%d %b %H:%M", snap.takenAt) or "?")
			for _, x in ipairs(forAlt[snap.name or ""] or {}) do
				B.row({ x.rec.name, x.newSlot and "new slot" or (Score.FormatGain(x.gain) or "") }, { 0.7, 0.3 }, { item = x.rec.id, colors = { INK, GREEN },
					tip = "In this character's bags or bank: mail it over." })
			end
		end
	end
	if not any then
		B.p("Log in on your other characters once and they show up here, with anything you own that would suit them.")
	end
	if not (mine and mine.bank) then B.note("Open your bank once so its items count too.") end
end

-- Weights: pick, or order the stats. Ordering makes your own copy ("... (mine)").
local function EditableCopy()
	local G2 = Gear()
	local p, auto = G2.Preset()
	if not p then return end
	if not p.builtIn and p.id and p.id:find("^user:") then return p end
	local copy = P.Fork(p, "user:" .. ns.GearChar.NewId(), (p.name or "Weights") .. " (mine)")
	copy.class = ns.GearChar.Class()
	ns.GearSync.SavePreset(G2.SV(), copy)
	G2.Choose(copy.id)
	return copy
end

local function Reorder(list, ties, from, to)
	local key = table.remove(list, from)
	table.insert(list, to, key)
end

spec.build.weights = function()
	local G2 = Gear()
	local st = G2.State()
	local p, auto = G2.Preset()
	if not (st and p) then B.p("Weights load after a restart of the game.") return end
	B.p(("Weights: %s%s."):format(p.name, auto and " (picked for your talents)" or ""))
	if p.source and p.source.name then B.note("From: " .. p.source.name .. (p.updatedAt and (", " .. p.updatedAt) or "") .. ".") end
	local gaps = Score.CapGaps(st.loadout, st.preset, st.ctx)
	for _, cap in ipairs(st.preset.caps or {}) do
		local gap = gaps[cap.stat]
		if gap then
			local label = G.BY_KEY[cap.stat] and G.BY_KEY[cap.stat].label or cap.stat
			B.p(gap > 0 and ("%s: you're %d short of the cap."):format(label, math.ceil(gap)) or ("%s: capped%s."):format(label, gap < 0 and (" (" .. math.floor(-gap) .. " over)") or ""), gap > 0 and AMBER or GREEN)
		end
	end
	B.h("What matters most, in order")
	B.note("Click a stat to move it up; Shift-click moves it down; Ctrl-click makes it about equal to the one above. Your first change makes your own copy.")
	local stats = st.preset.stats or {}
	local list = P.Priority(stats)
	for i, key in ipairs(list) do
		local info = G.BY_KEY[key]
		B.row({ ("%d. %s"):format(i, info and info.label or key), P.Num4(stats[key]) }, { 0.75, 0.25 }, {
			colors = { INK, MUTED },
			tip = "Click: up. Shift-click: down. Ctrl-click: about equal to the stat above.",
			onClick = function()
				local mine = EditableCopy()
				if not mine then return end
				local order = P.Priority(mine.stats)
				local at
				for j, k in ipairs(order) do if k == key then at = j end end
				if not at then return end
				local ties = {}
				if IsControlKeyDown() and at > 1 then
					mine.stats[key] = mine.stats[order[at - 1]]
				else
					if IsShiftKeyDown() then
						if at < #order then Reorder(order, ties, at, at + 1) end
					elseif at > 1 then
						Reorder(order, ties, at, at - 1)
					end
					local top = mine.stats[order[1]] or 1
					local new = P.WeightsFromPriority(order, nil, math.max(top, mine.stats[key] or 0))
					for k, v in pairs(new) do mine.stats[k] = v end
				end
				ns.GearSync.SavePreset(G2.SV(), mine)
				G2.Invalidate()
				book.Refresh()
			end,
		})
	end
	B.h("Pick weights")
	B.row({ (auto and "> " or "") .. "Pick for my talents", "" }, { 1, 0 }, { colors = { auto and GREEN or RED }, onClick = function() G2.Choose("auto") book.Refresh() end })
	for _, preset in ipairs(P.ForClass(ns.GearChar.Class(), G2.UserPresets())) do
		local current = not auto and preset.id == p.id
		B.row({ (current and "> " or "") .. preset.name, preset.builtIn and (preset.content == "leveling" and "levelling" or preset.content or "") or "yours" }, { 0.75, 0.25 }, {
			colors = { current and GREEN or INK, MUTED }, tip = preset.description,
			onClick = function() G2.Choose(preset.id) book.Refresh() end,
		})
	end
	B.note("Numbers, caps, effect ratings, import and export: Options > Inventory > Gear upgrades, or the portal at sanctuary.umacorp.org.")
end

spec.build.sync = function()
	local G2 = Gear()
	local sv = G2.SV()
	if not sv then return end
	local meta = ns.GearSources.Meta()
	B.h("Data")
	if meta then
		B.kv("Build", tostring(meta.build))
		B.kv("Made", tostring(meta.generatedAt))
		local c = meta.classes and meta.classes[ns.GearChar.Class() or ""]
		if c then B.kv("Items", ("%d for your class"):format(c.items)) end
		B.note(meta.credits or "")
	else
		NoData("missing")
	end
	B.h("Companion and portal")
	local inbox = SanctuaryUIGearInbox
	B.kv("Companion", type(inbox) == "table" and inbox.generatedAt and ("wrote " .. date("%d %b %H:%M", inbox.generatedAt)) or "not seen on this PC")
	B.kv("From the web", ("rev %d%s"):format(sv.sync.appliedRev or 0, sv.sync.lastInboxAt and (", " .. date("%d %b %H:%M", sv.sync.lastInboxAt)) or ""))
	B.kv("To send", sv.outbox.pending and "changes waiting (saved on /reload or logout)" or "nothing")
	B.note("The SanctuaryUI Gear companion app syncs your weights and shopping list with sanctuary.umacorp.org; web changes arrive on your next /reload.")
	B.h("Conflicts")
	if #sv.sync.conflicts == 0 then B.note("None.") end
	for i, c in ipairs(sv.sync.conflicts) do
		if i > 10 then break end
		local label = ns.GearSync.PathLabel(c.path)
		B.row({ ("%s: %s won"):format(label, c.from == "web" and "the web" or "this game"), c.undone and "undone" or "Undo" }, { 0.75, 0.25 }, {
			colors = { INK, c.undone and MUTED or RED },
			tip = c.undone and nil or "Put back the value that lost.",
			onClick = (not c.undone) and function() ns.GearSync.Undo(sv, i) G2.Invalidate() book.Refresh() end or nil,
		})
	end
	B.h("Sharing")
	B.p(G2.Opt().contribute and "You share anonymous gear data (what drops where, prices, item stats; no names, chat or gold). Only the companion sends it." or "You don't share gear data.", MUTED)
	B.row({ G2.Opt().contribute and "Stop sharing" or "Share anonymous gear data", "" }, { 1, 0 }, { colors = { RED }, onClick = function()
		G2.Opt().contribute = not G2.Opt().contribute
		book.Refresh()
	end })
	B.kv("Waiting in the file", ("%d observations"):format(#sv.obs))
end

-- A string to copy, shown on its own page-sized pop-up (export).
function GB.ShowText(title, text)
	if not GB.textFrame then
		local f = CreateFrame("Frame", "SanctuaryUIUpgradesText", UIParent, "BackdropTemplate")
		f:SetSize(460, 160)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		if f.SetBackdrop then
			f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
			f:SetBackdropColor(0.08, 0.06, 0.05, 0.95)
		end
		f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		f.title:SetPoint("TOPLEFT", 12, -10)
		local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 12, -30)
		scroll:SetPoint("BOTTOMRIGHT", -30, 36)
		local box = CreateFrame("EditBox", nil, scroll)
		box:SetMultiLine(true)
		box:SetFontObject(ChatFontNormal)
		box:SetWidth(400)
		box:SetAutoFocus(false)
		box:SetScript("OnEscapePressed", function() f:Hide() end)
		scroll:SetScrollChild(box)
		f.box = box
		local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		close:SetSize(80, 22)
		close:SetPoint("BOTTOMRIGHT", -10, 8)
		close:SetText(CLOSE or "Close")
		close:SetScript("OnClick", function() f:Hide() end)
		f:EnableMouse(true)
		GB.textFrame = f
	end
	local f = GB.textFrame
	f.title:SetText(title)
	f.box:SetText(text or "")
	f:Show()
	f.box:SetFocus()
	f.box:HighlightText()
end

function GB.Toggle(key) book.Toggle(key) end
function GB.Open(key) book.Open(key) end
function GB.ApplySettings() book.ApplySettings() end

local started
function GB.Start()
	if started then return end
	started = true
	book.Start()
	ns.Gear.onChange = function()
		if book.Shown() and (book.chapter == "slots" or book.chapter == "next") then
			C_Timer.After(0.6, function() if book.Shown() then book.Refresh() end end)
		end
	end
end
