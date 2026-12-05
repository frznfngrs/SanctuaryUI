"""Draw the Gear Upgrades pane offline: the sheet harness's mock game, then render.py's drawer
(the addon's own art and fonts; overlapping text is reported).

    PYTHONPATH=<lupa + pillow> python tools/ui_preview/gear_sheet_render.py [out_dir]
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.argv = [sys.argv[0]] + sys.argv[1:]
import render  # noqa: E402  (its own Lua runtime, frames and drawer)
import lupa.lua51 as lupa  # noqa: E402

OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "shots")
os.makedirs(OUT, exist_ok=True)
src = open(os.path.join(HERE, "gear_sheet_harness.py")).read()
setup = src[:src.index('result = lua.execute(r"""')]
real = lupa.LuaRuntime
lupa.LuaRuntime = lambda **kw: render.lua  # the harness's mocks go into render.py's runtime
exec(compile(setup, "gear_sheet_harness setup", "exec"), {"__name__": "setup", "__file__": __file__})
lupa.LuaRuntime = real
render.lua.execute(r'''
local ns = SanctuaryUI
ns.Log = function(fmt, ...) io.write(string.format(fmt, ...), "\n") end
-- the real atlas, so the drawer can cut it
ns.Art.Require = function(slot) return slot == "gearLedger" and "Interface\\AddOns\\SanctuaryUI\\Art\\gear-ledger.png" or nil end
CharacterFrame = CreateFrame("Frame", "CharacterFrame")
function CharacterFrame:GetFrameStrata() return "MEDIUM" end
CharacterFrame.shown = true
PaperDollFrame = CreateFrame("Frame", "PaperDollFrame")
function PaperDollFrame:IsVisible() return true end
for _, n in pairs(ns.GearSheet.SLOT_BUTTON) do CreateFrame("Button", n) end
function C_Item.GetItemIconByID(id) return nil end
LEVEL = 51
ITEM(14849, { name = "Sunscale Helmet", loc = "INVTYPE_HEAD", sub = 4, stats = { ITEM_MOD_AGILITY_SHORT = 6, RESISTANCE0_NAME = 411, ITEM_MOD_STAMINA_SHORT = 12, ITEM_MOD_STRENGTH_SHORT = 16 } })
ITEM(2915, { name = "Taran Icebreaker", loc = "INVTYPE_2HWEAPON", class = 2, sub = 5, speed = 3.8, stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 49.7, ITEM_MOD_STAMINA_SHORT = 14 } })
WORN = { [1] = 14849, [16] = 2915 }
ns.Gear.Init() RunTimers()
local o = ns.Gear.Opt().sheet
o.docked, o.open = false, true
ns.GearSheet.Refresh()
local f = ns.GearPlan.frame
for i = 1, 5000 do if not (f and f.scripts.OnUpdate) then break end f.scripts.OnUpdate(f, 0.016) end
ns.GearSheet.Refresh()
-- the pane sizes itself to its rows
ns.GearSheet.Refresh()
''')
render.draw(os.path.join(OUT, "gear-pane.png"), "SanctuaryUIGearPanel", K=1.0)
print("wrote", os.path.join(OUT, "gear-pane.png"))
render.lua.execute(r'''
local ns = SanctuaryUI
local S = ns.GearSheet
local r = ns.GearPlan.results
for _, key in ipairs({ "FINGER1", "WRIST", "CHEST", "HEAD" }) do
	if r and r.slots[key] and #r.slots[key] > 1 then S.view = key break end
end
io.write("slot view: ", tostring(S.view), "\n")
S.Refresh()
''')
render.draw(os.path.join(OUT, "gear-pane-head.png"), "SanctuaryUIGearPanel", K=1.0)
render.lua.execute(r'''
local ns = SanctuaryUI
local S = ns.GearSheet
S.view = nil
local r = ns.GearPlan.results
local e = r and r.top and r.top[1]
if e then ns.GearPlan.Add(e) end
local e2 = r and r.top and r.top[2]
if e2 then ns.GearPlan.Add(e2) end
ns.Gear.Opt().sheet.filters.tab = "shop"
S.Refresh()
''')
render.draw(os.path.join(OUT, "gear-pane-shop.png"), "SanctuaryUIGearPanel", K=1.0)
print("wrote the head and shopping views")
