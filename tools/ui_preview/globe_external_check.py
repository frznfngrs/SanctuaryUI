"""Offline check that an alert's globe look reaches GlobeAura.lua (ns.GlobeAura.SetExternal):
the real WatchEffects/Watch/GlobeAura Lua in lupa against wow.lua, two stand-in globes. An
external Fury on the health globe must take a surge instance, light it, and let go when off;
Watch.lua's own effects must not see it.
Run: PYTHONPATH=~/.cache/sanctuary-preview-py ~/.venv/bin/python tools/ui_preview/globe_external_check.py
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.argv = [sys.argv[0], os.path.join(HERE, "shots")]
src = open(os.path.join(HERE, "render.py")).read()
exec(compile(src[:src.index("def errors():")], "render.py", "exec"))
lua.execute(r'''
local ns = SanctuaryUI
local proto = getmetatable(UIParent)
local old = proto.__index
local extra = {
	CreateMaskTexture = function(self) return self:CreateTexture() end,
	GetParent = function(self) return self.parent end,
	IsShown = function(self) return self.shown end,
	GetAlpha = function(self) return self.alpha or 1 end,
	RegisterUnitEvent = function(self, e) self.ev[e] = true end,
	SetMinMaxValues = function() end, SetValue = function(self, v) self.value = v end,
}
proto.__index = function(t, k) if extra[k] then return extra[k] end return old(t, k) end
ns.DB = function() return PROFILE end
ns.db.global = {}
ns.Fonts.Set = function(fs, role, size) fs:SetFont(role, size) end
ns.Cluster = UIParent
ns.HealthGlobe = CreateFrame("Frame", nil, UIParent) ns.HealthGlobe:SetSize(200, 200)
ns.ResourceGlobe = CreateFrame("Frame", nil, UIParent) ns.ResourceGlobe:SetSize(200, 200)
ns.Globes = { IsSplit = function() return false end }
function UnitPowerType() return 1 end
function UnitClass() return "Warrior", "WARRIOR" end
MANA = 0
function UnitGetTotalAbsorbs() return 0 end
function debugprofilestop() return os.clock() * 1000 end
ns.Metrics = function() return { scale = 1 } end
ns.LEVEL = { aura = 0, globe = 1, liquid = 2, clip = 3, pool = 4, shade = 5, surface = 6, glass = 7, console = 10 }
''')
for f in ("WatchEffects", "Watch", "GlobeAura"):
    load(f"{SRC}/{f}.lua")
lua.execute(r'''
local ns = SanctuaryUI
local G = ns.GlobeAura
G.Init()
FAILS = {}
local function CHECK(ok, what) io.write((ok and "ok   " or "FAIL ") .. what .. "\n") if not ok then FAILS[#FAILS + 1] = what end end
local nWatch = #ns.Watch.EFFECTS
local fury = { key = "alert:a1:1", look = "radiate", choice = "fury", globe = "health", tint = "blood", strength = 1 }
CHECK(G.LookOf(fury) == "surge", "an alert's Fury reads as a surge look: " .. tostring(G.LookOf(fury)))
G.SetExternal(fury, true, 6)
CHECK(#ns.Watch.EFFECTS == nWatch, "Watch.lua's own list never sees it")
CHECK(fury.st and fury.st.up and fury.st.expires, "it carries its own state, with an end for the last seconds' blink")
CHECK(G.externals[1] == fury, "it is listed among the externals")
local view = G.Inspect()
CHECK(view.health.surge.key == "alert:a1:1", "the health globe's surge instance has taken it: " .. tostring(view.health.surge.key))
CHECK(view.resource.surge.key == nil, "and the resource globe has not")
-- The instance: GlobeAura keeps globes local; Step must run without error with it lit.
local ok, err = pcall(G.Step)
CHECK(ok, "a frame of drawing runs with it lit: " .. tostring(err))
local storm = { key = "alert:a1:2", look = "radiate", storm = true, globe = "power", tint = "storm", strength = 1 }
G.SetExternal(storm, true, nil)
ok, err = pcall(G.Step)
CHECK(ok and G.LookOf(storm) == "radiate", "Storm on the resource globe runs too: " .. tostring(err))
local rime = { key = "alert:a1:3", look = "radiate", choice = "rime", globe = "health", tint = "frost", strength = 1 }
G.SetExternal(rime, true, 3)
ok, err = pcall(G.Step)
CHECK(ok and G.LookOf(rime) == "shell", "Rime (a shield look) runs, unguarded by absorbs: " .. tostring(err))
view = G.Inspect()
CHECK(view.resource.radiate.key == "alert:a1:2" and view.health.shell.key == "alert:a1:3", "Storm took the resource globe's radiance, Rime the health globe's shell")
G.SetExternal(fury, false)
CHECK(fury.st.up == false, "off again")
CHECK(G.Inspect().health.surge.key == nil, "and the health globe's surge let go of it")
ok, err = pcall(G.Step)
CHECK(ok, "and drawing carries on: " .. tostring(err))
G.DropExternal(fury) G.DropExternal(storm) G.DropExternal(rime)
CHECK(#G.externals == 0, "dropped, the list is empty")
ok, err = pcall(G.ApplySettings)
CHECK(ok, "settings apply with none left: " .. tostring(err))
''')
f = lua.eval("FAILS")
e = lua.eval("ERRORS")
print("GLOBE EXTERNAL:", "all passed" if len(f) == 0 else f"{len(f)} failed", "| mock errors:", [e[i] for i in range(1, len(e) + 1)][:5])
