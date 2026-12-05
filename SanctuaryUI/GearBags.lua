SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearBags = ns.GearBags or {}
local GBags = ns.GearBags

-- Gear Upgrades' arrows on SanctuaryUI's own bag and bank windows (InventoryWindow.lua's
-- W.onSlot): a small green arrow in the corner of an item that's an upgrade of at least
-- Options > Gear upgrades > "Arrows from" percent. Blizzard's bag frames are never touched.
-- The comparison is GearScore's cached one; nothing new is worked out in combat.

local ATLAS = "bags-greenarrow"
local FALLBACK = "Interface\\Buttons\\UI-MicroStream-Green" -- a green arrow, pointing down: turned up

local function HasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
end

local function Arrow(button)
	local a = button.sanctuaryUpgrade
	if a then return a end
	a = button:CreateTexture(nil, "OVERLAY", nil, 7)
	a:SetSize(14, 14)
	a:SetPoint("TOPLEFT", 1, -1)
	if HasAtlas(ATLAS) then
		a:SetAtlas(ATLAS)
	else
		a:SetTexture(FALLBACK)
		a:SetTexCoord(0, 1, 1, 0) -- flipped to point up
	end
	a:Hide()
	button.sanctuaryUpgrade = a
	return a
end

local function OnSlot(button, info)
	local Gear = ns.Gear
	local opt = Gear and Gear.sv and Gear.Opt()
	local show = false
	if opt and opt.enabled and opt.arrows and info and info.hyperlink and not ns.Secret(info.hyperlink) then
		local result = Gear.Compare(info.hyperlink, { bag = button.BagID, slot = button.SlotID })
		if result and result.delta > 0 then
			local g = result.slotGain or result.overallGain
			show = result.newSlot or (g and g * 100 >= (opt.arrowMin or 3)) or false
		end
	end
	if show then
		Arrow(button):Show()
	elseif button.sanctuaryUpgrade then
		button.sanctuaryUpgrade:Hide()
	end
end

function GBags.Init()
	if ns.InvWindow then ns.InvWindow.onSlot = OnSlot end
end

-- Redraw the windows (weights or gear changed).
function GBags.ApplySettings()
	if ns.Bags and ns.Bags.Update then pcall(ns.Bags.Update) end
	if ns.Bank and ns.Bank.win and ns.Bank.win.Update then pcall(ns.Bank.win.Update, ns.Bank.win) end
end
