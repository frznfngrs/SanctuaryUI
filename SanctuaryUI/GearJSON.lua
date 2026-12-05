SanctuaryUI = SanctuaryUI or {}
local ns = SanctuaryUI
ns.GearJSON = ns.GearJSON or {}
local J = ns.GearJSON

-- A small JSON codec for Gear Upgrades' share strings (!SUG1!), which the portal and the
-- companion read too, and for the scoring tests' golden vectors. Plain Lua 5.1, no WoW API.
--
-- Decode is for untrusted text: depth and size are capped, and it only ever builds tables,
-- strings, numbers and booleans (JSON null becomes nil). Encode writes a table as an array
-- when it has t[1] (or is marked J.Array), else as an object with sorted keys, so the same
-- data always gives the same string.

local MAX_DEPTH = 32
J.MAX_LEN = 2 * 1024 * 1024

local ARRAY_MT = { __jsonArray = true }
function J.Array(t)
	return setmetatable(t or {}, ARRAY_MT)
end

local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function EncodeString(s)
	return '"' .. s:gsub('[%c"\\]', function(c)
		return escapes[c] or ("\\u%04x"):format(c:byte())
	end) .. '"'
end

local function IsArray(t)
	if getmetatable(t) == ARRAY_MT then return true end
	if t[1] == nil then return false end
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n == #t
end

local function EncodeNumber(n)
	if n ~= n or n == math.huge or n == -math.huge then return "null" end
	if n == math.floor(n) and math.abs(n) < 1e15 then return ("%.0f"):format(n) end -- (not %d: 32-bit in WoW)
	return ("%.17g"):format(n)
end

local function Encode(v, depth, out)
	local t = type(v)
	if t == "nil" then
		out[#out + 1] = "null"
	elseif t == "boolean" then
		out[#out + 1] = v and "true" or "false"
	elseif t == "number" then
		out[#out + 1] = EncodeNumber(v)
	elseif t == "string" then
		out[#out + 1] = EncodeString(v)
	elseif t == "table" then
		if depth > MAX_DEPTH then error("json: too deep") end
		if IsArray(v) then
			out[#out + 1] = "["
			for i = 1, #v do
				if i > 1 then out[#out + 1] = "," end
				Encode(v[i], depth + 1, out)
			end
			out[#out + 1] = "]"
		else
			local keys = {}
			for k in pairs(v) do
				local kt = type(k)
				if kt == "string" or kt == "number" then keys[#keys + 1] = k end
			end
			table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
			out[#out + 1] = "{"
			for i, k in ipairs(keys) do
				if i > 1 then out[#out + 1] = "," end
				out[#out + 1] = EncodeString(tostring(k))
				out[#out + 1] = ":"
				Encode(v[k], depth + 1, out)
			end
			out[#out + 1] = "}"
		end
	else
		error("json: can't encode " .. t)
	end
end

function J.Encode(v)
	local out = {}
	Encode(v, 0, out)
	return table.concat(out)
end

-- Decoding -----------------------------------------------------------------

local function Fail(msg, pos)
	error(("json: %s at %d"):format(msg, pos), 0)
end

local function SkipWs(s, i)
	return s:find("[^ \t\r\n]", i) or (#s + 1)
end

local Value

local function Utf8(cp)
	if cp < 0x80 then return string.char(cp) end
	if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
	if cp < 0x10000 then
		return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
	end
	return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local function String(s, i)
	local out, j = {}, i + 1
	while true do
		local a, b = s:find('["\\]', j)
		if not a then Fail("unterminated string", i) end
		out[#out + 1] = s:sub(j, a - 1)
		if s:sub(a, a) == '"' then return table.concat(out), a + 1 end
		local c = s:sub(a + 1, a + 1)
		local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
		if map[c] then
			out[#out + 1] = map[c]
			j = a + 2
		elseif c == "u" then
			local hex = s:sub(a + 2, a + 5)
			if not hex:match("^%x%x%x%x$") then Fail("bad \\u escape", a) end
			local cp = tonumber(hex, 16)
			j = a + 6
			if cp >= 0xD800 and cp <= 0xDBFF and s:sub(j, j + 1) == "\\u" then
				local lo = tonumber(s:sub(j + 2, j + 5), 16)
				if lo and lo >= 0xDC00 and lo <= 0xDFFF then
					cp = 0x10000 + (cp - 0xD800) * 0x400 + (lo - 0xDC00)
					j = j + 6
				end
			end
			out[#out + 1] = Utf8(cp)
		else
			Fail("bad escape", a)
		end
	end
end

function Value(s, i, depth)
	if depth > MAX_DEPTH then Fail("too deep", i) end
	i = SkipWs(s, i)
	local c = s:sub(i, i)
	if c == "{" then
		local t = {}
		i = SkipWs(s, i + 1)
		if s:sub(i, i) == "}" then return t, i + 1 end
		while true do
			i = SkipWs(s, i)
			if s:sub(i, i) ~= '"' then Fail("expected key", i) end
			local k
			k, i = String(s, i)
			i = SkipWs(s, i)
			if s:sub(i, i) ~= ":" then Fail("expected :", i) end
			local v
			v, i = Value(s, i + 1, depth + 1)
			t[k] = v
			i = SkipWs(s, i)
			local d = s:sub(i, i)
			if d == "}" then return t, i + 1 end
			if d ~= "," then Fail("expected , or }", i) end
			i = i + 1
		end
	elseif c == "[" then
		local t = J.Array({})
		local n = 0
		i = SkipWs(s, i + 1)
		if s:sub(i, i) == "]" then return t, i + 1 end
		while true do
			local v
			v, i = Value(s, i, depth + 1)
			n = n + 1
			t[n] = v
			i = SkipWs(s, i)
			local d = s:sub(i, i)
			if d == "]" then return t, i + 1 end
			if d ~= "," then Fail("expected , or ]", i) end
			i = i + 1
		end
	elseif c == '"' then
		return String(s, i)
	elseif s:sub(i, i + 3) == "true" then
		return true, i + 4
	elseif s:sub(i, i + 4) == "false" then
		return false, i + 5
	elseif s:sub(i, i + 3) == "null" then
		return nil, i + 4
	else
		local num = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", i)
		if not num or num == "" or num == "-" then Fail("unexpected character", i) end
		local n = tonumber(num)
		if not n then Fail("bad number", i) end
		return n, i + #num
	end
end

-- Returns the value, or nil and an error message.
function J.Decode(s)
	if type(s) ~= "string" then return nil, "json: not a string" end
	if #s > J.MAX_LEN then return nil, "json: too long" end
	local ok, v, i = pcall(Value, s, 1, 0)
	if not ok then return nil, v end
	i = SkipWs(s, i)
	if i <= #s then return nil, ("json: trailing text at %d"):format(i) end
	return v
end
