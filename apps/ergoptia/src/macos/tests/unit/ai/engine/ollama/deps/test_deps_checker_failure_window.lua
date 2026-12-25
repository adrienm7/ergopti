--- tests/unit/ai/engine/ollama/deps/test_deps_checker_failure_window.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Failure Window
--- DESCRIPTION:
--- How a failed bootstrap presents itself and settles: which window it may
--- write, what it publishes, when its callers hear the verdict, and what a
--- pause arriving inside any of these calls must stop.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Starts a bootstrap with one caller and hands over before it ends.
local function started(body, options)
	F.run(options, function(state, checker)
		local done, verdicts = F.completion()
		helpers.assert_true(checker.check_and_install_deps(done))
		body(state, state.tasks[1], checker, verdicts)
	end)
end

helpers.describe("Ollama checker failure window", function()
	helpers.it("opens the window on the error and tells the caller", function()
		started(function(state, task, checker, verdicts)
			task:complete(1, "", "it broke\n")
			helpers.assert_eq(F.writes(state), "show,set_error")
			helpers.assert_eq(F.ui(state, "show")[1].args[1], {
				kind = "ollama_install",
				title = "ollama.install_title",
				subtitle = "ollama.deps_failed",
			})
			helpers.assert_eq(F.ui(state, "set_error")[1].args[1], "it broke")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(state.callback_names, { "Ollama dependency on_complete" })
			helpers.assert_eq(checker.has_daemon_failed(), false)
			helpers.assert_eq(checker.get_daemon_state(), "pending")
		end)
	end)

	helpers.it("puts the error into the window its markers opened", function()
		started(function(state, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			task:complete(1, "", "it broke\n")
			helpers.assert_eq(F.writes(state), "show,set_detail,append_log,set_error")
		end)
	end)

	helpers.it("leaves another operation's window alone and still settles", function()
		started(function(state, task, checker, verdicts)
			task:complete(1, "", "it broke\n")
			helpers.assert_eq(F.writes(state), "")
			helpers.assert_eq(checker.get_failure_message(), "it broke")
			helpers.assert_eq(verdicts, { false })
		end, { ui_active = true, ui_session = 3 })
	end)

	helpers.it("opens nothing when the window cannot say whether it is busy", function()
		started(function(state, task)
			state.hooks.is_active = function() error("window gone") end
			task:complete(1, "", "it broke\n")
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("claims nothing when the window fails to open", function()
		started(function(state, task, checker, verdicts)
			state.hooks.show = function() error("no webview") end
			task:complete(1, "", "it broke\n")
			helpers.assert_eq(F.writes(state), "show")
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_state(), "failed")
		end)
	end)
end)

helpers.describe("Ollama checker failure callers", function()
	helpers.it("accepts a new check once the failure is delivered", function()
		started(function(state, task, checker)
			task:complete(1, "", "it broke\n")
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_eq(#state.tasks, 2)
		end)
	end)

	helpers.it("delivers every queued caller in the order they asked", function()
		F.run(nil, function(state, checker)
			local order = {}
			local function caller(name)
				return function(ok) order[#order + 1] = name .. "=" .. tostring(ok) end
			end
			helpers.assert_true(checker.check_and_install_deps(caller("first")))
			helpers.assert_true(checker.check_and_install_deps(caller("second")))
			helpers.assert_true(checker.check_and_install_deps(nil))
			helpers.assert_true(checker.check_and_install_deps("not a function"))
			helpers.assert_true(F.logged(state, "debug", "queued on_complete callback (2 total)"))
			state.tasks[1]:complete(1)
			helpers.assert_eq(order, { "first=false", "second=false" })
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	helpers.it("queues no non-function behind a running check", function()
		F.run(nil, function(state, checker)
			checker.check_and_install_deps(function() end)
			checker.check_and_install_deps("not a function")
			helpers.assert_true(F.logged(state, "debug", "queued on_complete callback (1 total)"))
		end)
	end)

	helpers.it("never hands a non-function to the completion port", function()
		F.run(nil, function(state, checker)
			helpers.assert_true(checker.check_and_install_deps("not a function"))
			state.tasks[1]:complete(1)
			helpers.assert_eq(state.callback_names, nil)
		end)
	end)
end)

--- Ends a bootstrap with a pause arriving inside one window call.
local function paused_inside(name, nth, body, options)
	started(function(state, task, checker, verdicts)
		local seen = 0
		state.hooks[name] = function()
			seen = seen + 1
			if seen == nth then state.paused = true end
		end
		task:complete(1, "", "it broke\n")
		body(state, checker, verdicts)
	end, options)
end

--- A pause inside the failure presentation publishes no verdict at all.
local function unpublished(checker, verdicts)
	helpers.assert_eq(checker.get_state(), "pending")
	helpers.assert_eq(checker.get_failure_message(), nil)
	helpers.assert_eq(verdicts, {})
end

helpers.describe("Ollama checker failure revoked by a pause", function()
	helpers.it("opens no window when paused inside the busy query", function()
		paused_inside("is_active", 1, function(state, checker, verdicts)
			helpers.assert_eq(F.writes(state), "")
			unpublished(checker, verdicts)
		end)
	end)

	for _, point in ipairs({ "show", "session_id" }) do
		helpers.it("writes no error when paused inside " .. point, function()
			paused_inside(point, 1, function(state, checker, verdicts)
				helpers.assert_eq(F.writes(state), "show")
				unpublished(checker, verdicts)
			end)
		end)
	end

	helpers.it("publishes no verdict when paused while ownership is checked", function()
		-- The first session query records the claim, the second checks it.
		paused_inside("session_id", 2, function(_, checker, verdicts)
			unpublished(checker, verdicts)
		end)
	end)

	helpers.it("keeps the verdict unpublished when paused inside the error write", function()
		paused_inside("set_error", 1, function(_, checker, verdicts)
			unpublished(checker, verdicts)
		end)
	end)

	helpers.it("stops delivering callers as soon as one of them pauses the script", function()
		F.run(nil, function(state, checker)
			local order = {}
			checker.check_and_install_deps(function()
				order[#order + 1] = "first"
				state.paused = true
			end)
			checker.check_and_install_deps(function() order[#order + 1] = "second" end)
			state.tasks[1]:complete(1, "", "it broke\n")
			helpers.assert_eq(order, { "first" })
		end)
	end)
end)
