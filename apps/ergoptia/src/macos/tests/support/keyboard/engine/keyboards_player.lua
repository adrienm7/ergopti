--- tests/support/keyboard/engine/keyboards_player.lua

--- ==============================================================================
--- MODULE: Keyboards Player (test support)
--- DESCRIPTION:
--- Plays keys that come from several keyboards through the rules the macOS
--- generator builds, in the pinned Karabiner model.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")

M.TOKEN = "0123456789abcdef0123456789abcdef"

helpers.with_fresh_modules({ "keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	M.Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
end)

--- An engine running these rules under its lease.
--- @param rules table
--- @return table engine
function M.engine(rules)
	return Model.new(rules, { variables = { [M.Generator.mode_variable_name(M.TOKEN)] = 1 } })
end

--- Plays { at, "down"|"up", key, keyboard } and returns the keys an
--- application reads, with their flags.
function M.play(engine, events)
	local before, now = #engine:emissions(), events[1][1]
	for _, event in ipairs(events) do
		engine:advance(event[1] - now)
		now, engine.device = event[1], event[4]
		engine[event[2]](engine, event[3], event[2] == "up" or nil)
	end
	engine:advance(2000)
	local out = {}
	for index, event in ipairs(engine:emissions()) do
		if index > before and event.key_code and event.phase ~= "release" and (event.key_code:match("^[%da-z]$") or event.key_code:match("^return") or event.key_code:match("^delete")) then
			local flags = {}
			for flag in pairs(event.flags) do flags[#flags + 1] = flag end
			table.sort(flags)
			out[#out + 1] = event.key_code .. (#flags > 0 and "+" .. table.concat(flags, "+") or "")
		end
	end
	return table.concat(out, " ")
end

return M
