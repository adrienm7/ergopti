--- tests/unit/diagnostics/ui/field_check/test_field_report_progress_behaviour.lua

--- ==============================================================================
--- MODULE: Field Report Window Progress Behaviour (macOS)
--- DESCRIPTION:
--- The exact contract of diagnostics/ui/field_check/field_report_progress.lua
--- beyond test_field_report_progress.lua: its refusals, when a message is
--- pushed, what a strict true means, and each log line of the run's end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Progress = require("diagnostics.ui.field_check.field_report_progress")

local RUN = { steps = { { id = "a" }, { id = "b" } }, not_run = { { step = "c", reason = "r" } } }
local SUMMARY = { passed = true, interrupted = false, counts = { pass = 2 }, dir = "/d", request_id = "app-1",
	not_run = {}, entries = {} }

--- A controller over recording ports; nothing is bound yet.
local function fixture(overrides)
	local world = { pushed = {}, cancels = 0, asked = {}, reopens = 0, raised = {}, logs = {}, closed = 0,
		cancel_answer = true, events = {} }
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "success" }) do
		logger[level] = function(tag, message, ...)
			world.logs[#world.logs + 1] = level .. "|" .. tag .. "|" .. string.format(message, ...)
		end
	end
	local opts = {
		open_key = "k",
		title_of = function() return nil end,
		cancel = function()
			world.cancels = world.cancels + 1
			world.events[#world.events + 1] = "cancel"
			return world.cancel_answer
		end,
		confirm_stop = function(done) world.asked[#world.asked + 1] = done end,
		reopen = function()
			world.reopens = world.reopens + 1
			if world.reopen_error then error(world.reopen_error, 0) end
			return world.reopen_answer
		end,
		raise = function(step) world.raised[#world.raised + 1] = step.id end,
		effects = {
			open_folder = function(_, done) done(world.effect_answer) end,
			copy = function() return world.effect_answer end,
			issue = function(_, _, done) done(world.effect_answer) end,
		},
		logger = logger, log = "tag",
	}
	for key, value in pairs(overrides or {}) do opts[key] = value end
	local progress = Progress.new(opts)
	world.window = {
		push = function(message) world.pushed[#world.pushed + 1] = message; return true end,
		close = function() world.closed = world.closed + 1; world.events[#world.events + 1] = "close" end,
	}
	return progress, world, opts
end

--- A controller with its run attached, its window bound and its page ready.
local function ready(overrides)
	local progress, world = fixture(overrides)
	progress.attach(RUN)
	progress.bind(world.window)
	progress.on_ready()
	return progress, world
end

local function has_log(world, line)
	for _, entry in ipairs(world.logs) do
		if entry == line then return true end
	end
	return false
end

helpers.describe("field report progress: construction and messages", function()
	local cases = {
		{ "open_folder", "field report window: no effect open_folder" },
		{ "copy", "field report window: no effect copy" },
		{ "issue", "field report window: no effect issue" },
	}
	for _, case in ipairs(cases) do
		helpers.it("refuses a missing effect " .. case[1], function()
			local effects = { open_folder = print, copy = print, issue = print }
			effects[case[1]] = nil
			local ok, err = pcall(fixture, { effects = effects })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), case[2])
		end)
	end

	for _, case in ipairs({ { "cancel", "needs cancel and title_of" }, { "title_of", "needs cancel and title_of" },
		{ "confirm_stop", "needs confirm_stop and reopen" }, { "reopen", "needs confirm_stop and reopen" } }) do
		helpers.it("refuses a missing " .. case[1], function()
			local ok, err = pcall(fixture, { [case[1]] = false })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), case[2])
		end)
	end

	helpers.it("refuses an init message without its open-folder label", function()
		for _, key in ipairs({ "", 3 }) do
			local ok, err = pcall(Progress.init_message, RUN, {}, function() return nil end, key)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "no open-folder label")
		end
	end)

	helpers.it("builds each message exactly", function()
		helpers.assert_eq(Progress.init_message({ steps = { { id = "a" } } }, { a = "fail" },
			function(step) return "T " .. step.id end, "k"),
			{ type = "init", open_key = "k", steps = { { id = "a", title = "T a", state = "fail" } } })
		helpers.assert_eq(Progress.step_message("a", "pass"), { type = "step", id = "a", state = "pass" })
		helpers.assert_eq(Progress.action_message("copy", "yes"), { type = "action", action = "copy", ok = false })
		helpers.assert_eq(Progress.action_message("copy", true), { type = "action", action = "copy", ok = true })
		local summary = { passed = "yes", interrupted = true, counts = { pass = 1 }, dir = "/d" }
		local done = Progress.done_message(summary, nil, "/d/report.json")
		helpers.assert_eq(done, { type = "done", passed = false, interrupted = true, counts = { pass = 1 },
			folder = "/d", report_file = "/d/report.json", details = {} })
		done.counts.pass = 9
		helpers.assert_eq(summary.counts.pass, 1, "the message owns its counts")
	end)

	helpers.it("accepts exactly the five actions", function()
		helpers.assert_eq(Progress.ACTIONS, { cancel = true, close = true, open_folder = true, copy = true, issue = true })
	end)
end)

helpers.describe("field report progress: the window", function()
	helpers.it("keeps one run and one window", function()
		local progress, world = fixture()
		progress.attach(RUN)
		progress.bind(world.window)
		local attached, attach_error = pcall(progress.attach, RUN)
		local bound, bind_error = pcall(progress.bind, world.window)
		helpers.assert_eq(attached, false)
		helpers.assert_contains(tostring(attach_error), "a run is already attached")
		helpers.assert_eq(bound, false)
		helpers.assert_contains(tostring(bind_error), "a window is already bound")
	end)

	helpers.it("stays silent when the page is ready before any run", function()
		local progress, world = fixture()
		progress.bind(world.window)
		progress.on_ready()
		progress.attach(RUN)
		progress.recorded("a", "pass")
		helpers.assert_eq(#world.pushed, 0, "a ready without a run does not count")
	end)

	helpers.it("pushes a step's start to a ready page and raises only with a window", function()
		local progress, world = fixture()
		progress.attach(RUN)
		progress.started(RUN.steps[1])
		helpers.assert_eq(#world.raised, 0, "no window to raise yet")
		progress.bind(world.window)
		progress.started(RUN.steps[2])
		helpers.assert_eq(world.raised, { "b" })
		helpers.assert_eq(#world.pushed, 0, "the page is not ready")
		progress.on_ready()
		progress.started(RUN.steps[1])
		helpers.assert_eq(world.pushed[2], { type = "step", id = "a", state = "running" })
	end)

	helpers.it("works without a raise option", function()
		local progress, world = ready({ raise = false })
		progress.started(RUN.steps[1])
		helpers.assert_eq(world.pushed[2], { type = "step", id = "a", state = "running" })
	end)

	helpers.it("needs a new ready after a detach or a close", function()
		for _, drop in ipairs({ "detach", "on_closed", "lost" }) do
			local progress, world = ready()
			progress[drop]("why")
			local before = #world.pushed
			progress.bind(world.window)
			progress.recorded("a", "pass")
			helpers.assert_eq(#world.pushed, before, drop)
		end
	end)

	helpers.it("logs the close box and asks once per closed window", function()
		local progress, world = ready()
		progress.on_closed()
		helpers.assert_true(has_log(world, "info|tag|Field report window closed."))
		helpers.assert_eq(#world.asked, 1)
		world.asked[1](false)
		progress.bind(world.window)
		progress.on_closed()
		helpers.assert_eq(#world.asked, 2, "an answered question can be asked again")
	end)
end)

helpers.describe("field report progress: the window (continued)", function()

	helpers.it("says the window opened again, and stops the run when reopening does not answer true", function()
		for _, case in ipairs({ { answer = true }, { answer = "yes" }, { raises = "gone" } }) do
			local progress, world = ready()
			world.reopen_answer, world.reopen_error = case.answer, case.raises
			progress.on_closed()
			world.asked[1](false)
			if case.answer == true then
				helpers.assert_eq(world.cancels, 0)
				helpers.assert_true(has_log(world, "info|tag|Field report window opened again; the run goes on."))
			else
				helpers.assert_eq(world.cancels, 1)
				helpers.assert_true(has_log(world, "error|tag|The field report window could not open again ("
					.. tostring(case.raises or case.answer) .. "); the run stops."))
			end
		end
	end)

	helpers.it("stops only on a true answer, cancelling before the window closes", function()
		local progress, world = ready()
		progress.on_action("close")
		world.asked[1]("stop")
		helpers.assert_eq(world.cancels, 0)
		helpers.assert_true(has_log(world, "info|tag|The person kept the field report run going."))
		progress.on_action("close")
		world.asked[2](true)
		helpers.assert_eq(world.events, { "cancel", "close" })
		helpers.assert_true(has_log(world, "info|tag|The person stopped the field report run from its window."))
		local before = #world.pushed
		progress.recorded("a", "pass")
		helpers.assert_eq(#world.pushed, before, "the stopped window takes no push")
	end)

	helpers.it("stops a run whose window is already gone without closing anything", function()
		local progress, world = ready()
		progress.on_closed()
		world.asked[1](true)
		helpers.assert_eq(world.events, { "cancel" })
	end)

	helpers.it("warns when the run could not be cancelled", function()
		local progress, world = ready()
		world.cancel_answer = "no"
		progress.on_action("cancel")
		helpers.assert_true(has_log(world,
			"warn|tag|The field report run could not be cancelled: it is not going on."))
		progress.lost("gone")
		for _, entry in ipairs(world.logs) do
			helpers.assert_nil(entry:find("its window is gone", 1, true))
		end
	end)

	helpers.it("says nothing about a lost window when no run goes on", function()
		local progress, world = fixture()
		progress.lost("x")
		helpers.assert_eq(world.logs, {})
	end)

	helpers.it("leaves the window of a run that ended while the person was asked", function()
		local progress, world = ready()
		progress.on_action("close")
		progress.finished(SUMMARY, "text")
		world.asked[1](true)
		helpers.assert_eq(world.closed, 0)
		for _, entry in ipairs(world.logs) do
			helpers.assert_nil(entry:find("stopped the field report", 1, true))
		end
	end)
end)

helpers.describe("field report progress: the window (continued again)", function()

	helpers.it("forgets the page of the window it stopped", function()
		local progress, world = ready()
		progress.on_action("close")
		world.asked[1](true)
		local before = #world.pushed
		progress.bind(world.window)
		progress.recorded("a", "pass")
		helpers.assert_eq(#world.pushed, before)
	end)

	helpers.it("says why a lost window stopped the run", function()
		local progress, world = ready()
		progress.lost("vanished")
		helpers.assert_true(has_log(world, "warn|tag|The field report run stopped: its window is gone (vanished)."))
	end)

	helpers.it("cancels nothing before a run or after its end", function()
		local progress, world = fixture()
		progress.on_action("cancel")
		progress.lost("x")
		progress.attach(RUN)
		progress.finished(SUMMARY, "text")
		progress.on_action("cancel")
		progress.lost("x")
		helpers.assert_eq(world.cancels, 0)
	end)
end)

helpers.describe("field report progress: action outcomes", function()
	for _, name in ipairs({ "open_folder", "copy", "issue" }) do
		helpers.it("answers " .. name .. " with the effect's outcome", function()
			local progress, world = ready()
			progress.finished(SUMMARY, "text")
			world.effect_answer = true
			progress.on_action(name)
			helpers.assert_eq(world.pushed[#world.pushed], { type = "action", action = name, ok = true })
			world.effect_answer = false
			progress.on_action(name)
			helpers.assert_eq(world.pushed[#world.pushed], { type = "action", action = name, ok = false })
			helpers.assert_true(has_log(world, "info|tag|Field report window action: " .. name .. "."))
		end)

		helpers.it("fails " .. name .. " before the run ended, with its reason", function()
			local progress, world = ready()
			world.effect_answer = true
			progress.on_action(name)
			helpers.assert_eq(world.pushed[#world.pushed], { type = "action", action = name, ok = false })
			local reason = name == "open_folder" and "the run has no results folder yet" or "the run has no report yet"
			local found = false
			for _, entry in ipairs(world.logs) do
				if entry:find("error|tag|The field report window action '" .. name .. "' failed:", 1, true)
					and entry:find(reason, 1, true) then found = true end
			end
			helpers.assert_true(found)
		end)
	end

	helpers.it("refuses an empty results folder", function()
		local progress, world = ready()
		progress.finished({ passed = true, counts = {}, dir = "", not_run = {}, entries = {} }, "text")
		world.effect_answer = true
		progress.on_action("open_folder")
		helpers.assert_eq(world.pushed[#world.pushed].ok, false)
	end)

	helpers.it("logs the outcome of the issue form and of the copy", function()
		local progress, world = ready()
		progress.finished(SUMMARY, "text")
		world.effect_answer = true
		progress.on_action("issue")
		progress.on_action("copy")
		world.effect_answer = false
		progress.on_action("issue")
		progress.on_action("copy")
		helpers.assert_true(has_log(world, "success|tag|Field report issue form opened."))
		helpers.assert_true(has_log(world, "error|tag|The field report issue form could not be opened."))
		helpers.assert_true(has_log(world, "info|tag|Field report copy done."))
		helpers.assert_true(has_log(world, "info|tag|Field report copy refused."))
	end)

	helpers.it("refuses a message that names no action", function()
		local progress, world = ready()
		for _, name in ipairs({ "reload", 1, { "copy" } }) do progress.on_action(name) end
		progress.on_action(nil)
		helpers.assert_eq(#world.pushed, 1, "only the init message")
		local refused = 0
		for _, entry in ipairs(world.logs) do
			if entry == "warn|tag|Refused a field report window message that is not one of its actions." then
				refused = refused + 1
			end
		end
		helpers.assert_eq(refused, 4)
	end)

	helpers.it("closes a finished run's window once, and the answer of an old question changes nothing", function()
		local progress, world = ready()
		progress.finished(SUMMARY, "text")
		progress.on_action("close")
		helpers.assert_eq(world.closed, 1)
		helpers.assert_eq(#world.asked, 0)
		progress.on_action("close")
		helpers.assert_eq(world.closed, 1)
	end)
end)
