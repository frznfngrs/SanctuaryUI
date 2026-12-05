-- WoW's string.format stores %d/%i/%x/%o/%c arguments in a 32-bit int and errors past it
-- ("integer overflow attempting to store ..."); desktop Lua 5.1 doesn't. Tests and mocks load
-- this so they fail the same way the game does. (Found 2026-12-05: millisecond clocks with %d.)
local real = string.format
local function guarded(fmt, ...)
	local i, n = 1, 0
	local args = { ... }
	while true do
		local s, e, spec = tostring(fmt):find("%%[-+ #0]*%d*%.?%d*([%a%%])", i)
		if not s then break end
		if spec ~= "%" then
			n = n + 1
			if spec == "d" or spec == "i" or spec == "x" or spec == "X" or spec == "o" or spec == "c" or spec == "u" then
				local v = args[n]
				if type(v) == "number" and (v > 2147483647 or v < -2147483648) then
					error("integer overflow attempting to store " .. real("%.0f", v), 2)
				end
			end
		end
		i = e + 1
	end
	return real(fmt, ...)
end
string.format = guarded
if format then format = guarded end
