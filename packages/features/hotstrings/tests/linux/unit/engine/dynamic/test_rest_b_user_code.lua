--- tests/unit/hotstrings/engine/dynamic/test_rest_b_user_code.lua

--- ==============================================================================
--- MODULE: Programmable Hotstrings Over A Moment Already Passed (Linux)
--- DESCRIPTION:
--- When the input owner said the moment of a request had passed before its rule
--- ran, the rule is not run and nothing it did not return is committed, even if
--- the owner answers otherwise a moment later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local MODULE = "hotstrings.engine.dynamic.user_code"
local SOURCE = [[return function()
	return { { id = "one", suffix = "@a", preview = "p", callback = function() return "typed" end } }
end]]

--- Runs `body(module, timers)` with a fresh module over a source and a held timer.
local function with_binding(body)
	local timers = {}
	local previous = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local ok, failure = pcall(Seams.with_modules, {
		["core.fs.adapters.file_system"] = { read_with_status = function() return SOURCE, "ok" end },
		["core.events.timer_scheduler"] = {
			after = function(_, fn) timers[#timers + 1] = fn; return { armed = true } end,
			cancel = function() return true end,
		},
		["settings.engine.paths"] = { get_config_dir = function() return "/cfg" end },
	}, function() body(require(MODULE), timers) end)
	package.loaded[MODULE] = previous
	if not ok then error(failure, 0) end
end

helpers.describe("programmable hotstrings over a passed moment", function()
	helpers.it("commits no text for a rule the owner had already refused", function()
		with_binding(function(module, timers)
			local answers, committed = { false }, {}
			local function yes() return true end
			helpers.assert_eq(module.start({
				capture = function() return {} end,
				current = function()
					if #answers > 0 then return table.remove(answers) end
					return true
				end,
				publication_current = yes,
				publication_cached = yes,
				commit = function(result) committed[#committed + 1] = result; return true end,
			}), true)
			helpers.assert_eq((module.set_enabled(true)), true)
			helpers.assert_eq(module.request("@a"), true)
			timers[1]()
			helpers.assert_eq(committed, { false })
		end)
	end)
end)

return helpers
