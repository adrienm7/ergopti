--- tests/unit/keyboard/tap_hold/engine/two_keyboards_script.lua

--- ==============================================================================
--- MODULE: Scripted Key Streams On Several Keyboards (Linux)
--- DESCRIPTION:
--- Plays a written stream of key events through a tap-hold engine and writes what
--- the desktop gets beside each one, so a test reads as the hands' own story.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local M = {}

local KEYS = { caps = 58, lalt = 56, tab = 15, lctrl = 29, rctrl = 97, lshift = 42, win = 125, space = 57, dot = 52, enter = 28,
	A = 30, B = 48, K = 37, J = 36 }
local EDGES = { ["^"] = 0, v = 1, r = 2, ["?"] = 3 }
local MARKS = { [0] = "^", [1] = "v", [2] = "r" }
local OWNERS = setmetatable({}, { __index = function(owners, name) owners[name] = {}; return owners[name] end })

--- An engine whose layer makes A the left arrow.
--- @param keys table The configured keys.
--- @param over table|nil Options replaced.
function M.engine(keys, over)
	local options = { keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		nav_layer = { [KEYS.A] = { mods = {}, keys = { 105 } } },
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

--- The receipt of a keyboard's name: "a", "a2" for its next connection, "a!" for
--- another device under its name, "a?" for one no longer current, "-" for none.
function M.receipt(name, snapshot)
	local source, mark = name:match("^(%a)(.?)$")
	if not source then return nil end
	return { source = source, generation = mark == "2" and 2 or 1, source_owner = mark == "!" and {} or OWNERS[source],
		source_current = mark ~= "?", physical_down = snapshot }
end

--- What the desktop gets: "29v 30^", "pass" for the event itself, an action by
--- its name and binding, and "refused".
function M.spell(rows, tap, binding, journal)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do
		local text = row.tap and row.tap .. "<" .. tostring(row.binding) .. ">" or row.code .. MARKS[row.value]
		out[#out + 1] = text .. (row.physical and "*" or "") .. (row.owner and "@" .. row.owner or "")
	end
	if type(tap) == "table" then out[#out + 1] = "'" .. tap.type_text .. "'"
	elseif tap then out[#out + 1] = tap .. "<" .. tostring(binding) .. ">" end
	if journal and journal.refused then out[#out + 1] = "refused" end
	return table.concat(out, " ")
end

--- Plays each line, "keyboard key edge time = what the desktop gets" or
--- "tick time = ...", and checks every answer.
function M.plays(e, script)
	local lines = 0
	for line in script:gmatch("[^\n]+") do
		local event, answer = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
		if event then
			lines = lines + 1
			local name, key, edge, at = event:match("^(%S+) (%S+) (%S+) (%d+)$")
			local said
			if name then
				said = M.spell(e:process(assert(KEYS[key], key), assert(EDGES[edge], edge), tonumber(at), M.receipt(name)))
			else
				said = M.spell(e:tick(tonumber(event:match("^tick (%d+)$"))))
			end
			helpers.assert_eq(event .. " = " .. said, event .. " = " .. answer)
		end
	end
	helpers.assert_true(lines > 0, "the script has a line")
end

return M
