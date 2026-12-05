SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearSync = ns.GearSync or {}
local S = ns.GearSync

-- Gear Upgrades' saved state and its sync (spec section 12). One account-wide saved variable,
-- SanctuaryUIGear, holds the settings worth syncing, your own presets, the shopping list and
-- each character's chosen preset, every value a field { v = value, c = clock } with a hybrid
-- logical clock, so an edit made in game and one made on the portal merge field by field.
--
-- The game writes SanctuaryUIGear on logout and /reload; the companion app reads it from WTF
-- and never writes it. Changes from the portal come back the other way in Inbox.lua inside the
-- SanctuaryUI_GearData addon (SanctuaryUIGearInbox), which is merged here at login and /reload.
-- Without the companion, !SUG1! strings carry the same data by copy and paste.
--
-- The merge, the clocks and the strings use no WoW API beyond time(), so the tests run them in
-- plain Lua (tools/gear_sync_test.lua).

local J = ns.GearJSON

S.SCHEMA = 1
S.PREFIX = "!SUG1!"
S.MAX_CONFLICTS = 50
S.CONFLICT_DAYS = 30

-- Clock -------------------------------------------------------------------------------------

S.Now = function() return math.floor(time() * 1000) end -- tests replace it

-- "ms(13)-counter(4)-device": compares as a string. (%013.0f: WoW's %d is 32-bit, and
-- milliseconds since 1970 aren't.)
function S.Clock(ms, n, device)
	return ("%013.0f-%04d-%s"):format(ms, n, device or "-")
end

function S.ParseClock(c)
	if type(c) ~= "string" then return end
	local ms, n, dev = c:match("^(%d+)%-(%d+)%-(.*)$")
	if not ms then return end
	return tonumber(ms), tonumber(n), dev
end

-- A new clock for a local edit, later than anything this device has stamped or seen.
function S.Stamp(sv)
	local clock = sv.clock
	local now = S.Now()
	if now > clock.ms then
		clock.ms, clock.n = now, 0
	else
		clock.n = clock.n + 1
	end
	return S.Clock(clock.ms, clock.n, sv.deviceId)
end

-- Seeing a remote clock moves ours past it (so our next edit is later).
function S.Observe(sv, c)
	local ms, n = S.ParseClock(c)
	if not ms then return end
	local clock = sv.clock
	if ms > clock.ms or (ms == clock.ms and n > clock.n) then clock.ms, clock.n = ms, n end
end

local function Later(a, b)
	return (a or "") > (b or "")
end
S.Later = Later

-- The saved variable -------------------------------------------------------------------------

local function NewDevice()
	local t = {}
	for i = 1, 12 do t[i] = ("%x"):format(math.random(0, 15)) end
	return table.concat(t)
end

-- Make sure the saved variable has every part (after a first login or an old schema).
function S.Init(sv)
	sv = type(sv) == "table" and sv or {}
	sv.schema = S.SCHEMA
	sv.deviceId = type(sv.deviceId) == "string" and sv.deviceId or NewDevice()
	sv.clock = type(sv.clock) == "table" and sv.clock or { ms = 0, n = 0 }
	sv.sync = type(sv.sync) == "table" and sv.sync or {}
	sv.sync.appliedRev = sv.sync.appliedRev or 0
	sv.sync.conflicts = sv.sync.conflicts or {}
	for _, k in ipairs({ "settings", "presets", "shopping", "activePreset", "chars", "charIndex", "obs" }) do
		if type(sv[k]) ~= "table" then sv[k] = {} end
	end
	sv.obsSeq = sv.obsSeq or 0
	sv.outbox = sv.outbox or { pending = false, since = 0 }
	return sv
end

local function Touch(sv)
	sv.outbox.pending = true
	if not sv.outbox.since or sv.outbox.since == 0 then sv.outbox.since = time() end
end

-- Write a field: t[key] = { v = value, c = new clock }. value nil deletes (a tombstone).
function S.Put(sv, t, key, value)
	local f = { v = value, c = S.Stamp(sv) }
	if value == nil then f.del = true end
	t[key] = f
	Touch(sv)
	return f
end

function S.Value(f)
	if type(f) ~= "table" or f.del then return end
	return f.v
end

-- Settings by path ("arrowMin", "playstyle.group").
function S.Setting(sv, path, default)
	local v = S.Value(sv.settings[path])
	if v == nil then return default end
	return v
end

function S.SetSetting(sv, path, value)
	return S.Put(sv, sv.settings, path, value)
end

-- User presets ------------------------------------------------------------------------------
-- Stored field by field: meta (name, class, ...), each stat weight, caps, weapon, options, each
-- effect and set bonus rating. Materialised into a plain preset table for GearScore.

local META_KEYS = { "name", "description", "class", "classId", "specKey", "variant", "role", "content", "levelMin", "levelMax", "base", "source", "visibility" }

function S.SavePreset(sv, p)
	local rec = sv.presets[p.id] or { stats = {}, effectValues = {}, setBonusValues = {} }
	rec.stats, rec.effectValues, rec.setBonusValues = rec.stats or {}, rec.effectValues or {}, rec.setBonusValues or {}
	rec.del = nil
	local meta = {}
	for _, k in ipairs(META_KEYS) do meta[k] = p[k] end
	S.Put(sv, rec, "meta", meta)
	for key, w in pairs(p.stats or {}) do
		if S.Value(rec.stats[key]) ~= w then S.Put(sv, rec.stats, key, w) end
	end
	for key in pairs(rec.stats) do
		if (p.stats or {})[key] == nil and S.Value(rec.stats[key]) ~= nil then S.Put(sv, rec.stats, key, nil) end
	end
	S.Put(sv, rec, "caps", p.caps or {})
	S.Put(sv, rec, "weapon", p.weapon or {})
	S.Put(sv, rec, "options", p.options or {})
	for _, part in ipairs({ "effectValues", "setBonusValues" }) do
		for key, v in pairs(p[part] or {}) do
			if S.Value(rec[part][key]) ~= v then S.Put(sv, rec[part], key, v) end
		end
		for key in pairs(rec[part]) do
			if (p[part] or {})[key] == nil and S.Value(rec[part][key]) ~= nil then S.Put(sv, rec[part], key, nil) end
		end
	end
	sv.presets[p.id] = rec
	return rec
end

function S.DeletePreset(sv, id)
	local rec = sv.presets[id]
	if not rec then return end
	rec.del = S.Stamp(sv)
	Touch(sv)
end

local function Plainify(t)
	local out = {}
	for k, f in pairs(t or {}) do
		local v = S.Value(f)
		if v ~= nil then out[k] = v end
	end
	return out
end

function S.Preset(sv, id)
	local rec = sv.presets[id]
	if not rec or rec.del then return end
	local meta = S.Value(rec.meta)
	if not meta then return end
	local p = { id = id, builtIn = false }
	for _, k in ipairs(META_KEYS) do p[k] = meta[k] end
	p.stats = Plainify(rec.stats)
	p.caps = S.Value(rec.caps) or {}
	p.weapon = S.Value(rec.weapon) or {}
	p.options = S.Value(rec.options) or {}
	p.effectValues = Plainify(rec.effectValues)
	p.setBonusValues = Plainify(rec.setBonusValues)
	return p
end

function S.Presets(sv)
	local out = {}
	for id in pairs(sv.presets) do
		local p = S.Preset(sv, id)
		if p then out[id] = p end
	end
	return out
end

-- Inbox merge -------------------------------------------------------------------------------

-- Merge one remote field into t[key]. baseline: the newest clock of the last inbox applied;
-- a field changed on both sides after it, to different values, is a conflict (later wins, the
-- loser is logged). Returns "applied", "kept" or nil (no change).
local function Same(a, b)
	if type(a) ~= type(b) then return false end
	if type(a) ~= "table" then return a == b end
	return J.Encode(a) == J.Encode(b)
end

local function MergeField(sv, t, key, remote, baseline, path, report)
	if type(remote) ~= "table" or type(remote.c) ~= "string" then return end
	S.Observe(sv, remote.c)
	local mine = t[key]
	if type(mine) ~= "table" or not mine.c then
		t[key] = { v = remote.v, c = remote.c, del = remote.del }
		report.applied[#report.applied + 1] = path
		return "applied"
	end
	if mine.c == remote.c then return end
	local valuesDiffer = not (Same(mine.v, remote.v) and (mine.del and true or false) == (remote.del and true or false))
	if Later(remote.c, mine.c) then
		if valuesDiffer and Later(mine.c, baseline) and Later(remote.c, baseline) then
			report.conflicts[#report.conflicts + 1] = { path = path, lost = { v = mine.v, c = mine.c, del = mine.del }, won = { v = remote.v, c = remote.c, del = remote.del }, from = "web" }
		end
		t[key] = { v = remote.v, c = remote.c, del = remote.del }
		if valuesDiffer then report.applied[#report.applied + 1] = path end
		return "applied"
	end
	if valuesDiffer and Later(mine.c, baseline) and Later(remote.c, baseline) then
		report.conflicts[#report.conflicts + 1] = { path = path, lost = { v = remote.v, c = remote.c, del = remote.del }, won = { v = mine.v, c = mine.c, del = mine.del }, from = "game" }
	end
	return "kept"
end

local function MergeMap(sv, t, remoteMap, baseline, prefix, report)
	for key, remote in pairs(type(remoteMap) == "table" and remoteMap or {}) do
		if type(key) == "string" then MergeField(sv, t, key, remote, baseline, prefix .. key, report) end
	end
end

local function MaxClock(state)
	local best = ""
	local function Walk(t, depth)
		if type(t) ~= "table" or depth > 6 then return end
		if type(t.c) == "string" and Later(t.c, best) then best = t.c end
		if type(t.del) == "string" and Later(t.del, best) then best = t.del end
		for _, v in pairs(t) do
			if type(v) == "table" then Walk(v, depth + 1) end
		end
	end
	Walk(state, 0)
	return best
end

-- Apply an inbox ({ schema, rev, generatedAt, state = SyncState }). Returns a report
-- { applied = { path, ... }, conflicts = { ... }, skipped = reason }.
function S.ApplyInbox(sv, inbox)
	local report = { applied = {}, conflicts = {} }
	if type(inbox) ~= "table" or type(inbox.state) ~= "table" then report.skipped = "none" return report end
	if (tonumber(inbox.schema) or 0) > S.SCHEMA or inbox.needsUpdate then report.skipped = "newer" return report end
	local rev = tonumber(inbox.rev) or 0
	if rev <= (sv.sync.appliedRev or 0) then report.skipped = "seen" return report end
	local state = inbox.state
	local baseline = sv.sync.baseline or ""
	MergeMap(sv, sv.settings, state.settings, baseline, "settings.", report)
	MergeMap(sv, sv.shopping, state.shopping, baseline, "shopping.", report)
	MergeMap(sv, sv.activePreset, state.activePreset, baseline, "activePreset.", report)
	for id, rp in pairs(type(state.presets) == "table" and state.presets or {}) do
		if type(id) == "string" and type(rp) == "table" then
			local rec = sv.presets[id] or { stats = {}, effectValues = {}, setBonusValues = {} }
			sv.presets[id] = rec
			local pre = "presets." .. id .. "."
			for _, part in ipairs({ "meta", "caps", "weapon", "options" }) do
				if rp[part] then MergeField(sv, rec, part, rp[part], baseline, pre .. part, report) end
			end
			for _, part in ipairs({ "stats", "effectValues", "setBonusValues" }) do
				rec[part] = rec[part] or {}
				MergeMap(sv, rec[part], rp[part], baseline, pre .. part .. ".", report)
			end
			if type(rp.del) == "string" and Later(rp.del, rec.del) then
				rec.del = rp.del
				report.applied[#report.applied + 1] = pre .. "deleted"
			end
			-- an edit later than the delete brings the preset back (the server leaves such a
			-- delete out; a delete kept here would hide the preset again)
			if rec.del then
				local newest = MaxClock({ rec.meta, rec.caps, rec.weapon, rec.options, rec.stats, rec.effectValues, rec.setBonusValues })
				if Later(newest, rec.del) then rec.del = nil end
			end
		end
	end
	for _, c in ipairs(report.conflicts) do
		c.at = time()
		table.insert(sv.sync.conflicts, 1, c)
	end
	S.TrimConflicts(sv)
	sv.sync.appliedRev = rev
	sv.sync.lastInboxAt = tonumber(inbox.generatedAt) or time()
	local top = MaxClock(state)
	if Later(top, sv.sync.baseline) then sv.sync.baseline = top end
	return report
end

function S.TrimConflicts(sv)
	local list = sv.sync.conflicts
	local cutoff = time() - S.CONFLICT_DAYS * 86400
	for i = #list, 1, -1 do
		if i > S.MAX_CONFLICTS or (list[i].at or 0) < cutoff then table.remove(list, i) end
	end
end

-- Find the table and key a path names ("presets.<id>.stats.HIT_RATING").
local function Resolve(sv, path)
	local area, rest = path:match("^(%a+)%.(.+)$")
	if area == "settings" or area == "shopping" or area == "activePreset" then return sv[area], rest end
	if area == "presets" then
		local id, part, key = rest:match("^(.+)%.(stats)%.([^.]+)$")
		if not id then id, part, key = rest:match("^(.+)%.(effectValues)%.([^.]+)$") end
		if not id then id, part, key = rest:match("^(.+)%.(setBonusValues)%.([^.]+)$") end
		if id then
			local rec = sv.presets[id]
			return rec and rec[part], key
		end
		id, part = rest:match("^(.+)%.([^.]+)$")
		return id and sv.presets[id], part
	end
end

-- Undo a conflict: the value that lost is written again, with a new clock, so it wins
-- everywhere on the next sync.
function S.Undo(sv, index)
	local c = sv.sync.conflicts[index]
	if not c or c.undone then return false end
	local t, key = Resolve(sv, c.path)
	if not t then return false end
	S.Put(sv, t, key, c.lost.del and nil or c.lost.v)
	c.undone = true
	return true
end

-- A short, readable name for a changed path, for "applied 3 changes from the web (...)".
function S.PathLabel(path)
	local stat = path:match("%.stats%.([%u_%d]+)$")
	if stat then
		local s = ns.GearStats and ns.GearStats.BY_KEY[stat]
		return (s and s.label or stat) .. " weight"
	end
	if path:find("^shopping%.") then return "shopping list" end
	if path:find("^activePreset%.") then return "chosen weights" end
	local setting = path:match("^settings%.(.+)$")
	if setting then return setting end
	if path:find("%.meta$") then return "preset details" end
	return path
end

-- Strings -----------------------------------------------------------------------------------

local function Deflate()
	return LibStub and LibStub("LibDeflate", true)
end

function S.Encode(payload)
	local L = Deflate()
	if not L then return nil, "LibDeflate is missing" end
	local json = J.Encode(payload)
	return S.PREFIX .. L:EncodeForPrint(L:CompressDeflate(json, { level = 9 }))
end

-- Returns the payload table, or nil and a reason.
function S.Decode(text)
	if type(text) ~= "string" then return nil, "nothing pasted" end
	text = text:gsub("^%s+", ""):gsub("%s+$", "")
	if #text > J.MAX_LEN then return nil, "too long" end
	if text:sub(1, #S.PREFIX) ~= S.PREFIX then return nil, "not a Gear Upgrades string (they start with " .. S.PREFIX .. ")" end
	local L = Deflate()
	if not L then return nil, "LibDeflate is missing" end
	local packed = L:DecodeForPrint(text:sub(#S.PREFIX + 1))
	if not packed then return nil, "the string is damaged" end
	local json = L:DecompressDeflate(packed)
	if not json then return nil, "the string is damaged" end
	local payload, err = J.Decode(json)
	if type(payload) ~= "table" then return nil, err or "the string is damaged" end
	if payload.v ~= 1 then return nil, "made by a newer version" end
	return payload
end

-- Untrusted presets: keep known fields of the right types, clamp numbers, drop the rest.
local function Num(v, lo, hi)
	v = tonumber(v)
	if not v or v ~= v then return end
	if v < lo then v = lo elseif v > hi then v = hi end
	return v
end

local function Str(v, max)
	if type(v) ~= "string" then return end
	v = v:gsub("[%c|]", "")
	if #v > max then v = v:sub(1, max) end
	return v
end

local function NumMap(t, keyPattern)
	local out = {}
	if type(t) ~= "table" then return out end
	local n = 0
	for k, v in pairs(t) do
		if type(k) == "string" and #k <= 40 and k:match(keyPattern) then
			local x = Num(v, -1e6, 1e6)
			if x then out[k] = x n = n + 1 end
		end
		if n >= 200 then break end
	end
	return out
end

local CONTENT = { raid = true, dungeon = true, leveling = true, pvp = true }
local ROLE = { dps = true, tank = true, heal = true }

function S.CleanPreset(p)
	if type(p) ~= "table" then return end
	local out = {
		name = Str(p.name, 80) or "Imported weights",
		description = Str(p.description, 200),
		class = (Str(p.class, 16) or ""):match("^%u+$"),
		specKey = (Str(p.specKey, 40) or ""):match("^[%u:]+$"),
		content = CONTENT[p.content] and p.content or nil,
		role = ROLE[p.role] and p.role or nil,
		levelMin = Num(p.levelMin, 1, 80), levelMax = Num(p.levelMax, 1, 80),
		stats = NumMap(p.stats, "^[%u%d_]+$"),
		effectValues = NumMap(p.effectValues, "^i?%d+$"),
		setBonusValues = NumMap(p.setBonusValues, "^%d+:%d+$"),
		caps = {}, weapon = {}, options = {},
	}
	for i, cap in ipairs(type(p.caps) == "table" and p.caps or {}) do
		if i > 10 then break end
		if type(cap) == "table" and type(cap.stat) == "string" and cap.stat:match("^[%u%d_]+$") then
			local c = { stat = cap.stat, targetPercent = Num(cap.targetPercent, 0, 100), targetRating = Num(cap.targetRating, 0, 10000),
				over = Num(cap.over, 0, 1) or 0, label = Str(cap.label, 80) }
			if cap.nonGearPercent == "auto" then c.nonGearPercent = "auto" else c.nonGearPercent = Num(cap.nonGearPercent, 0, 100) end
			if c.targetPercent or c.targetRating then out.caps[#out.caps + 1] = c end
		end
	end
	if type(p.options) == "table" then
		for _, k in ipairs({ "assumeEnchants", "twoHandedOk", "dualWieldOk" }) do
			if type(p.options[k]) == "boolean" then out.options[k] = p.options[k] end
		end
	end
	return out
end

-- An export string for one preset.
function S.ExportPreset(p)
	local clean = S.CleanPreset(p)
	clean.id = nil
	return S.Encode({ v = 1, kind = "preset", preset = clean, from = p.id })
end
