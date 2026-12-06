-- Run from the repo root: lua5.1 tools/gear_strings_test.lua [write]
-- !SUG1! strings across the two codecs: the real LibDeflate (here) and the portal's TypeScript
-- (sanctuary-gear packages/strings). "write" makes tools/gear_vectors/lua_strings.json for the
-- TS side to decode; without it, this decodes tools/gear_vectors/ts_strings.json (made by the TS
-- side) and checks the payloads.
SanctuaryUI = nil
dofile("tools/wow_format_guard.lua")
LibStub = nil
strmatch = string.match
assert(loadfile("SanctuaryUI/libs/LibStub/LibStub.lua"))()
assert(loadfile("SanctuaryUI/libs/LibDeflate/LibDeflate.lua"))()
local function Load(path) assert(loadfile(path))("SanctuaryUI", {}) end
time = os.time
Load("SanctuaryUI/GearStats.lua")
Load("SanctuaryUI/GearJSON.lua")
Load("SanctuaryUI/GearSync.lua")
local ns = SanctuaryUI
local J, S = ns.GearJSON, ns.GearSync

local PAYLOADS = {
	{ v = 1, kind = "preset", preset = { name = "Fury", class = "WARRIOR", stats = { STRENGTH = 1, HIT_RATING = 0.7682, MAINHAND_DPS = 5.7227 }, caps = J.Array({}) } },
	{ v = 1, kind = "preset", preset = { name = "Ünïcödé \"quotes\" \\ and\nlines", stats = { SPELL_POWER = 1 } } },
	{ v = 1, kind = "shopping", entries = J.Array({ { itemId = 12640, state = "want" }, { itemId = 11815, state = "got" } }) },
	{ v = 1, kind = "empty" },
	{ v = 2, kind = "future" },
}

if arg[1] == "write" then
	local out = {}
	for i, p in ipairs(PAYLOADS) do out[i] = { payload = p, string = S.Encode(p) } end
	local f = assert(io.open("tools/gear_vectors/lua_strings.json", "wb"))
	f:write(J.Encode({ version = 1, strings = out }))
	f:close()
	print("wrote tools/gear_vectors/lua_strings.json")
	return
end

local pass, fail = 0, 0
local function ok(c, m) if c then pass = pass + 1 else fail = fail + 1 print("FAIL " .. m) end end
-- round trip here
for i, p in ipairs(PAYLOADS) do
	local s = S.Encode(p)
	local back, err = S.Decode(s)
	if p.v == 1 then ok(back and J.Encode(back) == J.Encode(p), "lua round trip " .. i .. " " .. tostring(err)) else ok(not back and err == "made by a newer version", "newer version refused") end
end
ok(S.Decode("hello") == nil, "plain text refused")
ok(S.Decode("!SUG1!@@@") == nil, "bad alphabet refused")
-- strings the TypeScript side made
local fh = io.open("tools/gear_vectors/ts_strings.json", "rb")
if fh then
	local data = J.Decode(fh:read("*a"))
	fh:close()
	for i, v in ipairs(data.strings) do
		local back, err = S.Decode(v.string)
		if v.payload.v == 1 then
			ok(back and J.Encode(back) == J.Encode(v.payload), "ts string " .. i .. " decodes in Lua: " .. tostring(err))
		else
			ok(back == nil, "ts newer-version string refused")
		end
	end
else
	print("note: no ts_strings.json yet (run the TS test first)")
end
print(("gear strings: %d passed, %d failed"):format(pass, fail))
if fail > 0 then os.exit(1) end
