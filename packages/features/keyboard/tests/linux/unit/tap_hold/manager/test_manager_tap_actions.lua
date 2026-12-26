--- tests/unit/keyboard/tap_hold/manager/test_manager_tap_actions.lua

--- ==============================================================================
--- MODULE: What A Tap Runs (Linux)
--- DESCRIPTION:
--- The manager hands the hook the one function every tap action goes through.
--- It runs the action once while the engine that asked for it is still in force,
--- and says why when it runs nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.input_owner_fixture")
local Logger = require("core.logger.engine.shim")

local LOG = "tap_hold.engine.manager"

--- Runs `body` with the function the manager gave the hook, what it injected,
--- what it was told and what it logged.
local function running(options, body)
	local run = {}
	local injector = package.loaded["hotstrings.engine.injector"]
	package.loaded["hotstrings.engine.injector"] = { inject = function(backspaces, text)
		run.injected[#run.injected + 1] = { backspaces, text }
		if run.answer then return run.answer() end
		return { ok = true }
	end }
	local session = { clipboard = options.clipboard, copies_once = options.copies_once }
	session.before_manager = function(s)
		local install = s.hook.set_remapper
		s.hook.set_remapper = function(engine, on_tap)
			if on_tap then run.tap = on_tap end
			return install(engine, on_tap)
		end
	end
	session.on_generic_action = function() if run.execute then return run.execute() end return true end
	run.injected, run.said = {}, {}
	local kept = {}
	for _, level in ipairs({ "error", "debug" }) do
		kept[level] = Logger[level]
		Logger[level] = function(tag, fmt, ...)
			if tag == LOG then run.said[#run.said + 1] = level .. " " .. string.format(fmt, ...) end
		end
	end
	local ok, err = pcall(Fixture.with_manager_session, session, function(s)
		run.said = {}
		body(s, run)
	end)
	for level, method in pairs(kept) do Logger[level] = method end
	package.loaded["hotstrings.engine.injector"] = injector
	if not ok then error(err, 0) end
end

local function action_cases()
	helpers.it("runs a catalogue action once, under the key that was tapped", function()
		running({}, function(s, run)
			helpers.assert_eq(run.tap("paste"), true)
			helpers.assert_eq(run.tap("paste", "tap_hold__tab"), true)
			helpers.assert_eq(s.actions, { { "paste", "tap_hold" }, { "paste", "tap_hold__tab" } })
			helpers.assert_eq(run.said, { "debug Tap action 'paste'.", "debug Tap action 'paste'." })
		end)
	end)

	helpers.it("leaves the one-shot Shift to the hook", function()
		running({}, function(s, run)
			helpers.assert_eq(run.tap("one_shot_shift"), "one_shot_shift")
			helpers.assert_eq({ s.actions, run.said }, { {}, {} })
		end)
	end)

	helpers.it("types a one-shot result through the injector and says when it could not", function()
		running({}, function(s, run)
			helpers.assert_eq(run.tap({ type_text = "Æ" }), true)
			helpers.assert_eq(run.injected, { { 0, "Æ" } })
			helpers.assert_eq(run.said, {})
			run.answer = function() return { ok = false, error = "no device" } end
			helpers.assert_eq(run.tap({ type_text = "Æ" }), false)
			run.answer = function() error("gone", 0) end
			helpers.assert_eq(run.tap({ type_text = "Æ" }), false)
			run.answer = function() return "nothing" end
			helpers.assert_eq(run.tap({ type_text = "Æ" }), false)
			local head = "error The one-shot Shift could not type its result: "
			helpers.assert_eq(run.said, { head .. "no device.", head .. "gone.", head .. "nothing." })
			helpers.assert_eq(s.actions, {})
		end)
	end)

	helpers.it("says what an action answered, or that it failed", function()
		running({}, function(_, run)
			run.execute = function() return false end
			helpers.assert_eq(run.tap("paste"), false)
			run.execute = function() return nil end
			helpers.assert_eq(run.tap("paste"), true)
			run.said = {}
			run.execute = function() error("boom", 0) end
			helpers.assert_eq(run.tap("paste"), false)
			helpers.assert_eq(run.said[#run.said], "error Tap action 'paste' failed: boom.")
		end)
	end)
end

local function refusal_cases()
	helpers.it("runs nothing once paused or switched off", function()
		running({}, function(s, run)
			s.manager.set_paused(true)
			helpers.assert_eq(run.tap("paste"), false)
			s.manager.set_paused(false)
			helpers.assert_eq(run.tap("paste"), true)
			s.manager.set_enabled(false)
			helpers.assert_eq(run.tap("paste"), false)
			helpers.assert_eq(#s.actions, 1)
		end)
	end)

	helpers.it("holds back an AI action while the AI is off", function()
		running({}, function(s, run)
			local Ai = require("shortcuts.engine.ai_actions")
			local blocked = Ai.blocked
			Ai.blocked = function(action) return action == "ai_fix" end
			local ok, answer = pcall(run.tap, "ai_fix")
			Ai.blocked = blocked
			helpers.assert_eq({ ok, answer }, { true, false })
			helpers.assert_eq(run.said, { "debug Tap action 'ai_fix' held back: the AI is off." })
			helpers.assert_eq(s.actions, {})
		end)
	end)

	helpers.it("runs nothing when the pause lands while the action is announced", function()
		running({}, function(s, run)
			local debug = Logger.debug
			Logger.debug = function(tag, ...)
				debug(tag, ...)
				if tag == LOG then s.manager.set_paused(true) end
			end
			local ok, answer = pcall(run.tap, "paste")
			Logger.debug = debug
			helpers.assert_eq({ ok, answer }, { true, false })
			helpers.assert_eq(s.actions, {})
		end)
	end)

	helpers.it("sends a terminal's copy once, and a copy of a dry clipboard once too", function()
		for _, once in ipairs({ true, false }) do
			running({ copies_once = function() return once end,
				clipboard = { change_counter = function() return nil end } }, function(s, run)
				helpers.assert_eq(run.tap("copy"), true)
				helpers.assert_eq(s.actions, { { "copy", "tap_hold" } })
				s.manager.observe_copy_activity()
			end)
		end
	end)
end

helpers.describe("tap-hold manager: what a tap runs (manager-tap-actions)", action_cases)
helpers.describe("tap-hold manager: what a tap does not run (manager-tap-actions)", refusal_cases)
