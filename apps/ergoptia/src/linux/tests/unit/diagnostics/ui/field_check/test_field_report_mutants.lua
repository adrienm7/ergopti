--- tests/unit/diagnostics/ui/field_check/test_field_report_mutants.lua

--- ==============================================================================
--- MODULE: In-App Field Report Guards (Linux)
--- DESCRIPTION:
--- The guards of the report window that only a late, repeated or nested event
--- reaches, and the log line each refusal leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_report_world")

local with_report, make_world, finish =
	World.with_report, World.make_world, World.finish
local interrupted = World.interrupted

local function has(lines, wanted)
	for _, line in ipairs(lines) do
		if line == wanted then return true end
	end
	return false
end

--- A run over a fresh world, with the report module and its log lines.
local function started(change, body, doubles)
	with_report(doubles, function(Ui, lines)
		local world = make_world(change)
		Ui.run(world.services)
		body(Ui, world, lines)
	end)
end

--- Makes every stop end the run at once, as the real session does.
local function end_on_cancel(world)
	world.session.cancel_in_app = function(self)
		self.cancelled = self.cancelled + 1
		finish(world, true)
		return true
	end
end

helpers.describe("field report guards: the window messages", function()
	helpers.it("pushes nothing once its window was closed", function()
		started(nil, function(Ui, world)
			Ui.on_window_closed()
			world.observer.step_started(1, { id = "field_network" })
			helpers.assert_eq(world.js, {})
		end)
	end)

	helpers.it("sends nothing it cannot encode, and says so", function()
		local json = { encode = function() error("no encoding", 0) end }
		started(nil, function(_, world, lines)
			world.observer.step_started(1, { id = "field_network" })
			helpers.assert_eq(world.js, {})
			helpers.assert_eq(lines[#lines], "error: A field report window message could not be encoded: no encoding.")
		end, { ["core.text.engine.json"] = json })
	end)

	helpers.it("logs under its own module name", function()
		local names = {}
		local logger = setmetatable({}, { __index = function()
			return function(name) names[name] = true end
		end })
		started(nil, function() end, { ["core.logger.engine.shim"] = logger })
		helpers.assert_eq(names, { ["diagnostics.ui.field_check.field_report"] = true })
	end)

	helpers.it("logs the evidence line, each page action and each copy", function()
		started({ copy_answer = true }, function(Ui, world, lines)
			finish(world)
			local evidence
			for _, line in ipairs(lines) do
				if line:find("^evidence: Field report result: .*check=field_report") then evidence = true end
			end
			helpers.assert_true(evidence)
			Ui.on_message({ action = "copy" })
			helpers.assert_true(has(lines, "info: Field report window action: copy."))
			helpers.assert_eq(lines[#lines], "info: Report copy done.")
			world.copy_answer = false
			Ui.on_message({ action = "copy" })
			helpers.assert_eq(lines[#lines], "info: Report copy refused.")
		end)
	end)

	helpers.it("warns, without failing, for an action before the end", function()
		started(nil, function(Ui, _, lines)
			Ui.on_message({ action = "copy" })
			helpers.assert_eq(lines[#lines], "warn: Refused the field report action 'copy' before the end of the run.")
		end)
	end)

	helpers.it("answers a refused folder request at once", function()
		started({ open_refused = true }, function(Ui, world)
			finish(world)
			Ui.on_message({ action = "open_folder" })
			helpers.assert_eq(World.last_message(world), { type = "action", action = "open_folder", ok = false })
		end)
	end)

	helpers.it("forgets a finished run once its window is closed, by button or box", function()
		for _, close in ipairs({ function(Ui) Ui.on_message({ action = "close" }) end,
			function(Ui) Ui.on_window_closed() end }) do
			started({ copy_answer = true }, function(Ui, world)
				finish(world)
				close(Ui)
				helpers.assert_nil(Ui.on_message({ action = "copy" }))
				helpers.assert_eq(world.copies, {})
			end)
		end
	end)
end)

helpers.describe("field report guards: the end of a run", function()
	local dialog_double = { ["diagnostics.ui.field_check.window"] = { show_report = function(env)
		env.shown_reports = (env.shown_reports or 0) + 1
	end } }

	--- A windowless run ending with `dir`; returns through `body`.
	local function windowless(dir, body)
		with_report(dialog_double, function(Ui, lines)
			local world = make_world({ windowed = false, copy_answer = true })
			Ui.run(world.services)
			world.observer.finished({ request_id = "app-1", interrupted = true }, dir)
			body(Ui, world, lines)
		end)
	end

	helpers.it("warns, shows one report, reveals the folder and forgets the run", function()
		windowless("/fr", function(Ui, world, lines)
			helpers.assert_true(has(lines, "warn: The field report window is not open; the report opens in a dialog "
				.. "and its folder is revealed."))
			helpers.assert_eq(world.opened, { "/fr" })
			helpers.assert_true(not has(lines, "warn: The field report folder could not be revealed."))
			helpers.assert_nil(Ui.on_message({ action = "copy" }))
			finish(world)
			helpers.assert_eq(world.services.shown_reports, 1, "a repeated end shows nothing more")
		end)
	end)

	helpers.it("reveals no folder when the run has none", function()
		for _, dir in ipairs({ "", false }) do
			windowless(dir or nil, function(_, world)
				helpers.assert_eq(world.services.shown_reports, 1)
				helpers.assert_eq(world.opened, {})
			end)
		end
	end)

	helpers.it("shows no report after a confirmed stop that closed the window", function()
		with_report(dialog_double, function(Ui)
			local world = make_world({ answer = false, copy_answer = true })
			Ui.run(world.services)
			Ui.on_message({ action = "close" }, nil,
				{ close_owned_window = function() Ui.on_window_closed(); return true end })
			world.deferred[1]()
			finish(world, true)
			helpers.assert_nil(world.services.shown_reports)
			helpers.assert_nil(Ui.on_message({ action = "copy" }))
		end)
	end)

	helpers.it("shows the end in a window that reports it while it opens", function()
		with_report(dialog_double, function(Ui)
			local world = make_world()
			world.services.window.show = function()
				finish(world)
				return true
			end
			Ui.run(world.services)
			helpers.assert_nil(world.services.shown_reports)
			helpers.assert_eq(World.last_message(world).type, "done")
		end)
	end)

	helpers.it("cancels nothing once the run is finished", function()
		started(nil, function(Ui, world, lines)
			finish(world)
			Ui.on_message({ action = "cancel" })
			helpers.assert_eq(world.session.cancelled, 0)
			helpers.assert_true(not has(lines, "info: The person stopped the field report."))
		end)
	end)

	helpers.it("logs the person's stop", function()
		started(nil, function(Ui, _, lines)
			Ui.on_message({ action = "cancel" })
			helpers.assert_eq(lines[#lines], "info: The person stopped the field report.")
		end)
	end)
end)

helpers.describe("field report guards: the close questions", function()
	helpers.it("does not ask when the run ended first, and offers to continue or stop", function()
		started(nil, function(Ui, world)
			Ui.on_message({ action = "close" })
			finish(world)
			world.deferred[1]()
			helpers.assert_eq(world.dialogs, {})
		end)
		for _, ask in ipairs({ function(Ui) Ui.on_message({ action = "close" }) end,
			function(Ui) Ui.on_window_closed() end }) do
			started({ answer = true }, function(Ui, world)
				ask(Ui)
				world.deferred[1]()
				helpers.assert_eq({ world.dialogs[1][3], world.dialogs[1][4] },
					{ "[field_report.confirm_stop.continue]", "[field_report.confirm_stop.stop]" })
			end)
		end
	end)

	helpers.it("logs that the window opened again", function()
		started({ answer = true }, function(Ui, world, lines)
			Ui.on_window_closed()
			world.deferred[1]()
			helpers.assert_eq(lines[#lines], "info: Field report window opened again; the run goes on.")
		end)
	end)

	helpers.it("opens no window when the run ended during the question", function()
		started({ answer = true }, function(Ui, world)
			Ui.on_window_closed()
			world.services.dialog = function()
				finish(world)
				return true
			end
			world.deferred[1]()
			helpers.assert_eq(world.shown, 1)
		end)
	end)

	helpers.it("ignores a second close question once the run ended", function()
		started({ answer = true }, function(Ui, world)
			Ui.on_window_closed()
			Ui.on_window_closed()
			world.deferred[1]()
			finish(world)
			world.deferred[2]()
			helpers.assert_eq({ #world.dialogs, world.shown }, { 1, 2 })
		end)
	end)

	helpers.it("ignores an answer that arrives after the run ended in its window", function()
		started({ answer = true }, function(Ui, world)
			Ui.on_window_closed()
			Ui.on_window_closed()
			world.services.dialog = function()
				world.services.dialog = function() return true end
				world.deferred[1]()
				finish(world)
				return true
			end
			world.deferred[2]()
			helpers.assert_eq(world.shown, 2)
		end)
	end)
end)

helpers.describe("field report guards: refusals and reset", function()
	helpers.it("logs why a run does not start", function()
		started(nil, function(Ui, world, lines)
			Ui.run(world.services)
			helpers.assert_eq(lines[#lines], "warn: The field report refused: it is still running.")
		end)
		with_report(nil, function(Ui, lines)
			local world = make_world()
			world.services.session = function() return nil end
			Ui.run(world.services)
			helpers.assert_eq(lines[#lines], "error: The field report cannot run: the daemon has no field run session.")
			world.services.session = function() return world.session end
			world.session.submit_in_app = function() return nil, "stopped" end
			Ui.run(world.services)
			helpers.assert_eq(lines[#lines], "warn: The field report refused by the field run session: stopped.")
		end)
	end)

	helpers.it("logs a window that cannot open", function()
		with_report(nil, function(Ui, lines)
			local world = make_world({ windowed = false })
			end_on_cancel(world)
			world.services.defer = function() end
			Ui.run(world.services)
			helpers.assert_true(has(lines, "error: The field report window could not open; the run stops."))
		end)
	end)

	helpers.it("warns for nothing when the interrupted folder opens", function()
		with_report(nil, function(Ui, lines)
			local world = interrupted({ dir = "/d", reason = "r", kind = "odd" })
			world.answer = true
			Ui.show_interrupted_run(world.services)
			world.deferred[1]()
			helpers.assert_eq(world.opened, { "/d" })
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("has no run after a reset", function()
		started(nil, function(Ui)
			helpers.assert_true(Ui.is_running())
			Ui._reset()
			helpers.assert_true(not Ui.is_running())
		end)
	end)
end)
