SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearTooltip = ns.GearTooltip or {}
local T = ns.GearTooltip

-- Gear Upgrades' tooltip line, on every item tooltip (bags, bank, loot, rolls, vendors, quest
-- rewards, the auction house, chat links, inspect): "Upgrade +4.2%  (Head: Barbaric Iron Helm)".
-- Shift adds the biggest stat swing in words, the overall gain, and a cap it reaches. Items with
-- an effect nobody rated get "(+?)"; items you can't use say so instead of a number.
--
-- Hooked through TooltipDataProcessor (no tooltip script hooks, so no taint). The comparison
-- is worked out out of combat and cached; in combat the line only shows what's cached.

local Score, G = ns.GearScore, ns.GearStats

T.count = 0

local COLOR = { up = "8fb878", down = "db866e", equal = "b3a78f", tan = "b3a78f", cream = "e8dcc0" }

local function C(hex, text)
	return "|cff" .. hex .. text .. "|r"
end

local function Skip(tooltip)
	local name = tooltip and tooltip.GetName and tooltip:GetName() or ""
	return name:find("ShoppingTooltip") ~= nil or tooltip.IsEmbedded
end

-- What it's compared with: "Head: Barbaric Iron Helm", "Ring 2: ...", "2H Axe + ..." style.
local function Against(result)
	local worn = result.wornItems or {}
	if #worn == 0 then
		local slot = G.SLOT[result.replaced[1] or ""]
		return slot and (slot.label .. ": empty") or "empty slot"
	end
	if #worn == 1 then
		-- the slot the worn item is in (a two-hander over an empty off hand names its own)
		local slot
		for _, key in ipairs(result.replaced) do
			if result.loadoutBefore == nil or result.loadoutBefore[key] == worn[1] then slot = G.SLOT[key] break end
		end
		return (slot and (slot.label .. ": ") or "") .. (worn[1].name or "?")
	end
	local names = {}
	for _, w in ipairs(worn) do names[#names + 1] = w.name or "?" end
	return table.concat(names, " + ")
end
T.Against = Against

-- The lines for an item link: a list of { text } (nothing for a non-gear item).
function T.Lines(link, where, shift)
	local Gear = ns.Gear
	local result, why = Gear.Compare(link, where)
	local opt = Gear.Opt()
	local out = {}
	if why == "cantuse" then
		out[1] = C(COLOR.tan, "Can't use")
		return out
	end
	if why == "worn" then
		-- what you wear: the best upgrade for its slot, when one is known
		local st = Gear.State()
		local r = ns.GearPlan and ns.GearPlan.results
		local slot
		for key, item in pairs(st and st.loadout or {}) do
			if item.link == link then slot = key end
		end
		local best
		for _, e in ipairs(slot and r and r.done and r.slots[slot] or {}) do
			if not e.future then best = e break end
		end
		if best then
			local o = best.option
			out[1] = C(COLOR.up, ("Best upgrade: %s %s"):format(best.item.name or "?", best.result.newSlot and "" or (Score.FormatGain(best.slotGain) or "")))
			if o and (o.line or o.source) then out[2] = C(COLOR.tan, o.line or ns.GearPlan.SourceLine(o.source)) end
		elseif shift then
			out[1] = C(COLOR.tan, "Worn now")
		end
		return out
	end
	if not result then return out end
	local g = result.slotGain
	local text
	if result.newSlot then
		text = result.delta > 0 and C(COLOR.up, "Upgrade: new slot") or C(COLOR.equal, "Fills an empty slot")
	elseif g then
		local dir = Score.Direction(g)
		local word = dir == "up" and "Upgrade " or dir == "down" and "Downgrade " or ""
		text = C(COLOR[dir], word .. Score.FormatGain(g))
	elseif result.overallGain then
		-- what it replaces is worth nothing to these weights: the overall gain says it instead
		local dir = Score.Direction(result.overallGain)
		text = C(COLOR[dir], (dir == "up" and "Upgrade " or dir == "down" and "Downgrade " or "") .. Score.FormatGain(result.overallGain) .. " overall")
	else
		text = C(COLOR.equal, result.delta > 0 and "Upgrade" or "No better")
	end
	if result.unrated then text = text .. C(COLOR.tan, " (+?)") end
	out[#out + 1] = text .. "  " .. C(COLOR.tan, "(" .. Against(result) .. ")")
	if shift or opt.tooltipDetail == "detail" then
		local swing = Gear.Swing(result, 3)
		local more = {}
		if swing then more[#more + 1] = swing end
		if result.overallGain then more[#more + 1] = Score.FormatGain(result.overallGain) .. " overall" end
		if #more > 0 then out[#out + 1] = C(COLOR.tan, table.concat(more, "  ·  ")) end
		local cap = Gear.ReachesCap(result)
		if cap then out[#out + 1] = C(COLOR.up, "Gets you to the " .. cap:lower():gsub(" %(.*%)", "")) end
		if result.unknown then out[#out + 1] = C(COLOR.tan, "Stats we don't weigh: " .. table.concat(result.unknown, ", ")) end
	end
	local item = result.item
	local info = ns.GearSources and SanctuaryUIGearData and ns.GearSources.Info(item.id)
	local mine = ns.GearSources and ns.GearSources.MySide()
	if info and info.side and mine and info.side ~= mine then
		out[#out + 1] = C(COLOR.tan, info.side == "H" and "Horde only" or "Alliance only")
	end
	if item.needsLevel then out[#out + 1] = C(COLOR.tan, ("Usable at level %d"):format(item.needsLevel)) end
	if item.needsRep then out[#out + 1] = C(COLOR.tan, ("Needs %s %s"):format(item.needsRep.standing, item.needsRep.faction)) end
	if item.needsRank then out[#out + 1] = C(COLOR.tan, "Needs a PvP rank") end
	if item.needsSkill then out[#out + 1] = C(COLOR.tan, ("Needs %s %d"):format(item.needsSkill.name, item.needsSkill.rank)) end
	local st = Gear.State()
	local apW = st and st.preset and st.preset.stats and st.preset.stats.ATTACK_POWER
	if apW and apW > 0 and not (st.preset.effectValues or {})["i" .. tostring(item.id)] then
		for _, e in ipairs(item.effects or {}) do
			local ap = not e.scoreable and not (e.spellId and (st.preset.effectValues or {})[tostring(e.spellId)]) and Score.ProcAttackPower(e, st.ctx)
			if ap then out[#out + 1] = C(COLOR.tan, ("Damage proc counted as ~%d attack power"):format(ap + 0.5)) end
		end
	end
	if result.unrated then
		out[#out + 1] = C(COLOR.tan, "Has an effect we can't score" .. (shift and ": /sug rate <item> <worth>" or ""))
	end
	if opt.alts then
		local alts = Gear.AltUpgrades(link, result.item)
		for i, a in ipairs(alts) do
			if i > 2 then break end
			out[#out + 1] = C(COLOR.cream, ("Also an upgrade for %s (%s)"):format(a.name, a.newSlot and "new slot" or Score.FormatGain(a.gain)))
		end
	end
	return out
end

local function OnItem(tooltip, data)
	if not (ns.Gear and ns.Gear.Enabled() and ns.Gear.Opt().tooltip) then return end
	if Skip(tooltip) then return end
	local link
	if tooltip.GetItem then
		local ok, _, l = pcall(tooltip.GetItem, tooltip)
		if ok and l and not ns.Secret(l) then link = l end
	end
	if not link and data and data.hyperlink and not ns.Secret(data.hyperlink) then link = data.hyperlink end
	if not link or not link:find("item:%d+") then return end
	local ok, lines = pcall(T.Lines, link, nil, IsShiftKeyDown())
	if not ok or not lines or #lines == 0 then return end
	for _, text in ipairs(lines) do tooltip:AddLine(text, 1, 1, 1, true) end
	T.count = T.count + 1
end

function T.Init()
	if T.hooked then return end
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		ns.Log("gear: no TooltipDataProcessor; tooltip lines off")
		return
	end
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		local ok, err = pcall(OnItem, tooltip, data)
		if not ok then ns.Log("gear tooltip: %s", tostring(err)) end
	end)
	T.hooked = true
end
