--- tests/unit/hotstrings/engine/expander/test_rest_a_followup.lua

--- ==============================================================================
--- MODULE: What follows a committed hotstring (Linux)
--- DESCRIPTION:
--- The action of an entry runs on the next turn and says why when it cannot,
--- the follow-up refuses to run without its engine and result, and the output
--- keys refuse to load on a build that names no Left arrow.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local ActionRunner = require("hotstrings.engine.expander.action_runner")
local CommitFollowup = require("hotstrings.engine.expander.commit_followup")

--- Runs one action entry, on the spot, against recording gestures.
--- @param spec string|nil The parameter kind the gestures declare for it.
--- @param answer boolean What the gestures answer the execution.
--- @return table executed
--- @return table warnings
--- @return table tags
local function run_action(spec, answer)
	local executed = {}
	local deps = {
		after = function(fn) fn() end,
		gestures = {
			execute_action = function(action, origin)
				executed[#executed + 1] = action .. "/" .. origin
				return answer
			end,
			get_action_parameter_spec = function() return spec end,
		},
	}
	local result = { action = "select_all" }
	local lines = Seams.logs(function() ActionRunner.run(result, deps) end)
	local tags = Seams.tags(function() ActionRunner.run(result, deps) end)
	return executed, Seams.level(lines, "warn"), tags
end

helpers.describe("the action of a committed entry (linux-action-runner)", function()
	helpers.it("runs it for the hotstring and says nothing", function()
		local executed, warnings, tags = run_action(nil, true)
		helpers.assert_eq(executed[1], "select_all/hotstring")
		helpers.assert_eq(warnings, {})
		helpers.assert_eq(tags, {})
	end)

	helpers.it("never runs an action that needs a value, and says so", function()
		local executed, warnings, tags = run_action("url", true)
		helpers.assert_eq(executed, {})
		helpers.assert_eq(warnings, { "The action 'select_all' of a hotstring did not run: parameterised_action." })
		helpers.assert_eq(tags, { "hotstrings.engine.expander.action_runner" })
	end)

	helpers.it("reports an execution the gestures refused", function()
		local _, warnings = run_action(nil, false)
		helpers.assert_eq(warnings, { "The action 'select_all' of a hotstring did not run: refused." })
	end)
end)

helpers.describe("the follow-up of a commit (linux-commit-followup)", function()
	helpers.it("refuses a missing engine or result, blaming the caller's line", function()
		local engine = { reset = function() end, apply_expansion = function() end }
		for _, case in ipairs({ { nil, { final_result = false } }, { engine, nil }, { engine, "done" } }) do
			local line
			local ok, problem = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				CommitFollowup.apply(case[1], case[2])
			end)
			helpers.assert_true(not ok)
			helpers.assert_contains(problem, "test_rest_a_followup.lua:" .. line .. ":")
			helpers.assert_contains(problem, "commit_followup.apply needs the engine and the committed result")
		end
	end)
end)

helpers.describe("the output keys without a Left arrow (linux-output-keys)", function()
	helpers.it("refuses to load", function()
		local name = "hotstrings.engine.expander.output_keys"
		local previous = package.loaded[name]
		local ok, problem = pcall(helpers.load_module_with_dependency, name,
			"platform.input.evdev_codes", { CONTROL_NAME_OF = { [1] = "escape" } })
		package.loaded[name] = previous
		helpers.assert_true(not ok)
		helpers.assert_contains(tostring(problem), "platform.input.evdev_codes names no Left arrow")
	end)
end)

return helpers
