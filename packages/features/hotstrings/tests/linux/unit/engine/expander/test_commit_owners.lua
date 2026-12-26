--- tests/unit/hotstrings/engine/expander/test_commit_owners.lua

--- ==============================================================================
--- MODULE: What runs once an expansion is written (Linux)
--- DESCRIPTION:
--- What the engine keeps after each kind of committed result, the action of an
--- action entry run on the next timer turn through the daemon's own owners, the
--- expansion delay widened for a modified keystroke, and how an output is read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Followup = require("hotstrings.engine.expander.commit_followup")
local Delay = require("hotstrings.engine.expansion_delay")
local Timings = require("core.timing.engine.timings")
local OutputTokens = require("hotstrings.engine.output_tokens")

--- Runs body with some modules replaced in the loader, restored afterwards.
local function with_modules(doubles, body)
	local saved = {}
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	local ok, problem = pcall(body)
	for name in pairs(doubles) do package.loaded[name] = saved[name] end
	if not ok then error(problem, 0) end
end

local function engine_double()
	local calls, held = {}, nil
	local engine = {
		reset = function(_, keep, magic, context, caret)
			calls[#calls + 1] = table.concat({ "reset", tostring(keep), tostring(magic), tostring(context),
				tostring(caret) }, ":")
		end,
		apply_expansion = function() calls[#calls + 1] = "apply" end,
		current_buffer = function() return "btw " end,
		forget_final_output = function(_, forget) calls[#calls + 1] = "forget"; held = forget end,
	}
	return engine, calls, function() held() end
end

helpers.describe("the follow-up of a committed expansion (linux-commit-followup)", function()
	helpers.it("needs both the engine and the result", function()
		helpers.assert_true(not pcall(function() Followup.apply(nil, {}) end))
		helpers.assert_true(not pcall(function() Followup.apply({}, nil) end))
	end)

	helpers.it("forgets the text behind the caret after keys or a template", function()
		for _, result in ipairs({ { has_key_tokens = true }, { template = true } }) do
			local engine, calls = engine_double()
			helpers.assert_true(Followup.apply(engine, result) == false)
			helpers.assert_eq(table.concat(calls, ","), "reset:false:nil:nil:gone")
		end
	end)

	helpers.it("mirrors a final result, keeps an open quotation and then drops the word", function()
		local held = {}
		with_modules({ ["hotstrings.engine.dynamic.typography.layer"] =
			{ hold = function(text) held[#held + 1] = text end } }, function()
			local engine, calls, forget = engine_double()
			helpers.assert_true(Followup.apply(engine, { final_result = true }) == false)
			helpers.assert_eq(table.concat(calls, ","), "apply,forget")
			helpers.assert_eq(table.concat(held), "btw ")
			forget()
			helpers.assert_eq(calls[3], "reset:nil:nil:keep:here")
			Followup.apply(engine, { final_result = true, is_private = true })
			helpers.assert_eq(#held, 1, "a private replacement is not kept by the typography")
		end)
	end)

	helpers.it("runs an action entry through the daemon's runner when none is given", function()
		local ran = {}
		with_modules({ ["core.events.timer_scheduler"] = { after = function(delay, fn)
			helpers.assert_eq(delay, 0)
			fn()
		end }, ["gestures.engine.manager"] = {
			execute_action = function(action, binding) ran[#ran + 1] = action .. "@" .. binding; return true end,
			get_action_parameter_spec = function() return nil end,
		} }, function()
			local engine, calls = engine_double()
			helpers.assert_true(Followup.apply(engine, { action = "select_all" }))
			helpers.assert_eq(table.concat(calls), "reset:false:nil:nil:gone")
		end)
		helpers.assert_eq(table.concat(ran), "select_all@hotstring")
	end)

	helpers.it("runs a workflow through the workflow owner and warns when it is refused", function()
		local ran, warned, parameter = {}, {}, nil
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, format, ...) warned[#warned + 1] = format:format(...) end
		with_modules({ ["core.logger.engine.shim"] = logger,
			["shortcuts.engine.workflows"] = { run = function(p) parameter = p; return false end } }, function()
			local Runner = helpers.fresh_module("hotstrings.engine.expander.action_runner")
			Runner.run({ action = "run_workflow", workflow = "wf_a" }, {
				after = function(fn) fn() end,
				gestures = { execute_action = function() ran[#ran + 1] = "gesture" end,
					get_action_parameter_spec = function() return nil end },
			})
		end)
		helpers.assert_eq(parameter.id, "wf_a")
		helpers.assert_eq(#ran, 0)
		helpers.assert_eq(#warned, 1)
		helpers.assert_contains(warned[1], "run_workflow")
	end)
end)

helpers.describe("the expansion delay of a match (linux-delay-gate)", function()
	local factor = Timings.count("hotstrings", "complex_key_delay_multiplier")

	local function allows(gap_ms, complex, group)
		return Delay.allows({ expander_gap_ms = gap_ms, elapsed_ms = gap_ms }, 0.5, 1, complex, false, group)
	end

	helpers.it("widens the delay for a modified expander, never for an autocorrection", function()
		local beyond = 500 + 250
		helpers.assert_true(factor > 1.5, "the fixture's gap must lie inside the widened delay")
		helpers.assert_true(allows(beyond, false) == false)
		helpers.assert_true(allows(beyond, true, "personal") == true)
		helpers.assert_true(allows(beyond, true, "autocorrection") == false)
		helpers.assert_true(allows(100, false) == true)
	end)
end)

helpers.describe("the reading of an output (linux-output-tokens)", function()
	helpers.it("keeps a plain output as text and an empty one as nothing", function()
		local plain = OutputTokens.parse("by the way")
		helpers.assert_eq(plain.tokens[1].value, "by the way")
		helpers.assert_eq(plain.tokens[1].kind, "text")
		helpers.assert_eq(plain.text, "by the way")
		helpers.assert_true(plain.has_keys == false)
		helpers.assert_eq(#OutputTokens.parse("").tokens, 0)
	end)

	helpers.it("gives the loader the characters, or the output as written when it presses keys", function()
		local text, keys = OutputTokens.resolve("a{{}b")
		helpers.assert_true(keys == false)
		helpers.assert_eq(text, "a{b")
		local written, pressed = OutputTokens.resolve("a{Enter}")
		helpers.assert_true(pressed == true)
		helpers.assert_eq(written, "a{Enter}")
	end)
end)
