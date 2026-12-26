--- tests/unit/shortcuts/actions/test_script_actions_refusals.lua

--- ==============================================================================
--- MODULE: Script Lifecycle Refusals And Notices Tests (Linux)
--- DESCRIPTION:
--- The notice a pause or a resume shows, what a failing listener or notice
--- leaves behind, and the wiring a controller refuses to be built from.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs `body` with a fresh module whose log lines are recorded.
local function with_module(body)
	local saved = package.loaded["core.logger.engine.shim"]
	local logs = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "error" }) do
		logger[level] = function(tag, message, detail, more)
			assert(tag == "ScriptActions", "a log line names its owner: " .. tostring(tag))
			logs[#logs + 1] = level .. ": " .. string.format(message, detail, more)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	local ok, err = pcall(function()
		body(helpers.fresh_module("shortcuts.engine.script_actions"), logs)
	end)
	package.loaded["core.logger.engine.shim"] = saved
	if not ok then error(err, 0) end
end

local function callbacks(extra)
	local opts = { reset = function() end, reload = function() end, quit = function() end }
	for name, value in pairs(extra or {}) do opts[name] = value end
	return opts
end

helpers.describe("script lifecycle notices and refusals", function()

	helpers.it("script-actions: a pause warns and a resume confirms", function()
		with_module(function(ScriptActions, logs)
			helpers.assert_eq(ScriptActions.PAUSE_NOTICES, {
				[true] = { key = "script_control.paused", level = "warning" },
				[false] = { key = "script_control.resumed", level = "success" },
			})
			local notices = {}
			local controller = ScriptActions.new(callbacks({
				notify = function(key, level) notices[#notices + 1] = { key, level } end,
			}))
			helpers.assert_eq(controller.toggle_pause(), true)
			helpers.assert_eq(controller.toggle_pause(), true)
			helpers.assert_eq(notices, {
				{ "script_control.paused", "warning" }, { "script_control.resumed", "success" },
			})
			helpers.assert_eq(logs, { "info: Script automation paused.", "info: Script automation resumed." })
		end)
	end)

	helpers.it("script-actions: each transition retires earlier claims", function()
		with_module(function(ScriptActions)
			local controller = ScriptActions.new(callbacks())
			helpers.assert_eq(controller.pause_epoch(), 0)
			controller.toggle_pause()
			helpers.assert_eq(controller.pause_epoch(), 1)
			controller.toggle_pause()
			helpers.assert_eq(controller.pause_epoch(), 2)
			local other = ScriptActions.new(callbacks())
			helpers.assert_eq(other.pause_epoch(), 0, "each controller counts its own")
			helpers.assert_eq(other.is_paused(), false)
		end)
	end)

	helpers.it("script-actions: a listener that fails is logged and nothing is announced", function()
		for _, case in ipairs({
			{ listener = function() error("boom", 0) end, detail = "boom" },
			{ listener = function() return false end, detail = "nil" },
		}) do
			with_module(function(ScriptActions, logs)
				local notices = 0
				local controller = ScriptActions.new(callbacks({
					on_pause_change = case.listener, notify = function() notices = notices + 1 end,
				}))
				local result = controller.toggle_pause()
				helpers.assert_eq(result, false)
				helpers.assert_eq(controller.is_paused(), true, "the driver stays paused")
				helpers.assert_eq(notices, 0)
				helpers.assert_eq(#logs, 2)
				helpers.assert_contains(logs[2], "error: Pause change listener failed: ")
				if case.detail == "boom" then helpers.assert_contains(logs[2], "boom") end
			end)
		end
		with_module(function(ScriptActions, logs)
			local controller = ScriptActions.new(callbacks({ on_pause_change = function() return nil end }))
			helpers.assert_eq(controller.toggle_pause(), true, "a listener that answers nothing succeeded")
			helpers.assert_eq(#logs, 1)
		end)
	end)

end)

helpers.describe("script lifecycle wiring refusals", function()

	helpers.it("script-actions: a failing notice is logged with its key and the pause stands", function()
		with_module(function(ScriptActions, logs)
			local controller = ScriptActions.new(callbacks({ notify = function() error("no daemon", 0) end }))
			helpers.assert_eq(controller.toggle_pause(), true)
			helpers.assert_eq(controller.is_paused(), true)
			helpers.assert_eq(logs[2], "error: Pause notice 'script_control.paused' failed: no daemon.")
		end)
	end)

	helpers.it("script-actions: incomplete or mistyped wiring is refused", function()
		with_module(function(ScriptActions)
			local function refusal(opts)
				local ok, err = pcall(ScriptActions.new, opts)
				helpers.assert_eq(ok, false)
				return err
			end
			helpers.assert_contains(refusal(nil), "script actions options must be a table")
			helpers.assert_contains(refusal("x"), "script actions options must be a table")
			for _, name in ipairs({ "reset", "reload", "quit" }) do
				local opts = callbacks()
				opts[name] = nil
				helpers.assert_contains(refusal(opts), "script actions requires a " .. name .. " callback")
				opts[name] = true
				helpers.assert_contains(refusal(opts), "script actions requires a " .. name .. " callback")
			end
			for _, name in ipairs({ "hide_preview", "hide_prediction", "cancel_prediction", "on_pause_change", "notify" }) do
				helpers.assert_contains(refusal(callbacks({ [name] = 4 })),
					"script actions " .. name .. " callback must be a function")
			end
		end)
	end)

	helpers.it("script-actions: the script family and the actions a pause lets through", function()
		with_module(function(ScriptActions)
			helpers.assert_eq(ScriptActions.is_script_action("script_"), true)
			helpers.assert_eq(ScriptActions.is_script_action("not_script_quit"), false)
			helpers.assert_eq(ScriptActions.is_script_action(nil), false)
			helpers.assert_eq(ScriptActions.is_script_action(3), false)
			local paused = require("shortcuts.engine.script_chords").catalogue().paused_actions
			helpers.assert_eq(ScriptActions.runs_while_paused("script_pause_toggle"), true)
			helpers.assert_eq(ScriptActions.runs_while_paused("select_line"), false)
			helpers.assert_eq(ScriptActions.runs_while_paused(nil), false)
			helpers.assert_eq(ScriptActions.runs_while_paused(true), false)
			for id in pairs(paused) do helpers.assert_eq(ScriptActions.runs_while_paused(id), true, id) end
		end)
	end)

end)
