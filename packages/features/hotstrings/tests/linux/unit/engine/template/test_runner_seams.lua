--- tests/unit/hotstrings/engine/template/test_runner_seams.lua

--- ==============================================================================
--- MODULE: Template Runner Over The Real Sinks (Linux)
--- DESCRIPTION:
--- A template fired with no test seam types through the driver's own owners:
--- the injector, the notifier, the sound player, the browser opener, the
--- workflows, the timer, the clock, the random source and the counters file.
--- Each owner is a recorder; the case checks what reaches it and what the
--- runner answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Paths = require("core.fs.engine.paths")
local TemplateEntry = require("hotstrings.engine.template.entry")
local OsRandom = require("core.crypto.engine.os_random")
local SystemCommands = require("core.process.engine.system_commands")

local DESTINATION = { tag = "destination" }

--- A matcher result carrying the compiled template.
local function result_for(output, more)
	more = more or {}
	local engine = TemplateEntry.shared_engine(Paths.shared, require("core.fs.engine.file_head").read)
	local admitted, refusal = TemplateEntry.admit(engine,
		{ template = true, output = output, alternatives = more.alternatives, pick = more.pick },
		{ os = "linux", executor = true })
	assert(admitted, "the example must compile: " .. tostring(refusal and refusal.reason))
	return { template = admitted.template, backspace_count = 4, replay_terminator = more.terminator }
end

--- The driver owners a template reaches, recording what they receive.
--- @param world table Gets `calls`, `timers`, and the switches of each owner.
local function owners(world)
	local calls = {}
	world.calls, world.timers = calls, {}
	local function record(name, ...) calls[#calls + 1] = { name, ... } end
	local handles = 0
	return {
		["hotstrings.engine.injector"] = {
			inject_template = function(erase, atoms, publication)
				record("inject", erase, atoms, publication)
				return { ok = world.refuse ~= true, error = world.refuse and "focus" or nil }
			end,
			caret_steps = function(text) return #text + 10 end,
		},
		["clipboard.adapters.clipboard"] = { read_checked = function() return false, "" end },
		["layouts.adapters.keyboard_layout"] = { shortcut_keycode = function(_, us_code) return us_code end },
		["platform.system.notifier"] = { send = function(text, options) record("notice", text, options.level) end },
		["core.process.adapters.shell_runner"] = {
			has_command = function(name) record("has", name); return world.missing ~= name end,
			run = function(command) record("run", command); return world.run_answer ~= false end,
			quote = function(text) return "<" .. text .. ">" end,
		},
		["shortcuts.engine.workflows"] = { run = function(spec)
			record("workflow", spec.id)
			return world.workflow_ok, world.workflow_reason
		end },
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn)
				handles = handles + 1
				world.timers[handles] = { seconds = seconds, fn = fn, handle = "h" .. handles }
				return "h" .. handles
			end,
			cancel = function(handle) record("cancel", handle) end,
		},
		["settings.engine.paths"] = { config = function(name) record("config", name); return world.counters end },
		["core.i18n.engine.i18n"] = { get = function(key) return key .. " [%1]" end },
		["core.i18n.engine.locale"] = { current_locale = function() return "fr" end },
		["core.logger.engine.monotonic"] = { now_ms = function() record("now"); return 0 end },
	}
end

--- The calls of one owner.
local function calls_of(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then found[#found + 1] = { unpack(call, 2) } end
	end
	return found
end

--- Runs `body(Runner, world)` with a fresh runner over the recording owners.
local function with_runner(body)
	local world = { counters = os.tmpname() }
	os.remove(world.counters)
	local previous = package.loaded["hotstrings.engine.template.runner"]
	package.loaded["hotstrings.engine.template.runner"] = nil
	local ok, failure = pcall(Seams.with_modules, owners(world), function()
		body(require("hotstrings.engine.template.runner"), world)
	end)
	package.loaded["hotstrings.engine.template.runner"] = previous
	os.remove(world.counters)
	if not ok then error(failure, 0) end
end

helpers.describe("template runner over the real sinks (hotstring-templates)", function()
	helpers.it("types, commits the counter and logs the run (hotstring-templates)", function()
		with_runner(function(Runner, world)
			local outcome
			local lines = Seams.logs(function() outcome = Runner.fire(result_for("{counter:n}{cursor}!"), DESTINATION) end)
			helpers.assert_eq(outcome, { ok = true })
			local inject = calls_of(world, "inject")[1]
			helpers.assert_eq(inject[1], 4)
			helpers.assert_eq(inject[2][#inject[2]], { left = 11 }, "the injector counts the caret steps")
			helpers.assert_eq(inject[3], DESTINATION)
			helpers.assert_eq(calls_of(world, "config"), { { "template_counters.json" } })
			helpers.assert_true(io.open(world.counters, "rb") ~= nil, "the counter is committed")
			local count = #inject[2]
			helpers.assert_true(count > 0)
			local traced, done = Seams.level(lines, "trace"), Seams.level(lines, "done")
			helpers.assert_eq(traced[1]:find("Running a template of ", 1, true), 1)
			helpers.assert_eq(done[#done]:find("Running a template of ", 1, true), 1)
			helpers.assert_contains(done[#done], "operation(s) done.")
		end)
	end)

	helpers.it("logs under its own name (hotstring-templates)", function()
		with_runner(function(Runner)
			local tags = Seams.tags(function() Runner.fire(result_for("x"), nil, { notify = function() end }) end)
			helpers.assert_eq(tags, { "hotstrings.engine.template.runner" })
		end)
	end)

	helpers.it("says the output stopped and commits nothing (hotstring-templates)", function()
		with_runner(function(Runner, world)
			world.refuse = true
			local outcome
			local lines = Seams.logs(function() outcome = Runner.fire(result_for("{counter:n}"), DESTINATION) end)
			helpers.assert_eq(outcome, { ok = false, error = "focus" })
			helpers.assert_eq(io.open(world.counters, "rb"), nil)
			local errors = Seams.level(lines, "error")
			helpers.assert_eq(errors[#errors], "The template stopped before its end (focus); no counter was committed.")
			helpers.assert_eq(Seams.level(lines, "done"), {})
		end)
	end)

	helpers.it("warns through the desktop notice in a secure field (hotstring-templates)", function()
		with_runner(function(Runner, world)
			local outcome
			local lines = Seams.logs(function() outcome = Runner.fire(result_for("x"), nil) end)
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "A template hotstring was not expanded: secure_field (variable -)." })
			helpers.assert_eq(outcome, { ok = false, refused = true, reason = "secure_field" })
			helpers.assert_eq(calls_of(world, "notice"), { { "hotstring_template.refusal.secure_field []", "warning" } })
		end)
	end)

	helpers.it("names the variable of a refusal in the notice and the warning (hotstring-templates)", function()
		with_runner(function(Runner, world)
			local outcome
			local lines = Seams.logs(function()
				outcome = Runner.fire(result_for("{clipboard}"), DESTINATION)
			end)
			helpers.assert_eq(outcome.reason, "provider_unavailable")
			local notice = calls_of(world, "notice")[1]
			helpers.assert_eq(notice[1], "hotstring_template.refusal.provider_unavailable [" .. outcome.name .. "]")
			helpers.assert_eq(Seams.level(lines, "warn"), {
				"A template hotstring was not expanded: provider_unavailable (variable " .. outcome.name .. ")." })
			helpers.assert_true(#calls_of(world, "now") > 0, "the deadline is counted on the monotonic clock")
		end)
	end)

	helpers.it("refuses anything that is no template result (hotstring-templates)", function()
		with_runner(function(Runner)
			for _, value in ipairs({ "x", {} }) do
				local ok, failure = pcall(Runner.fire, value, DESTINATION)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(failure, ": fire needs a template result")
			end
		end)
	end)
end)

helpers.describe("template runner desktop operations and waits (hotstring-templates)", function()
	helpers.it("shows a notice, rings, opens and runs through the desktop (hotstring-templates)", function()
		with_runner(function(Runner, world)
			world.workflow_ok = true
			local outcome
			local result = result_for("{key:ctrl+a}{notify:hi}{beep}{open:https://e.org/}{workflow:wf}")
			local lines = Seams.logs(function() outcome = Runner.fire(result, DESTINATION) end)
			helpers.assert_eq(outcome, { ok = true })
			helpers.assert_eq(Seams.level(lines, "warn"), {})
			helpers.assert_eq(calls_of(world, "inject")[1][2][1], { chord = { mods = { 29 }, key = 30 } })
			helpers.assert_eq(calls_of(world, "notice"), { { "hi", "info" } })
			helpers.assert_eq(calls_of(world, "has"), { { "canberra-gtk-play" }, { "xdg-open" } })
			helpers.assert_eq(calls_of(world, "run"), {
				{ SystemCommands.path("canberra-gtk-play") .. " -i bell >/dev/null 2>&1 &" },
				{ SystemCommands.path("xdg-open") .. " <https://e.org/> >/dev/null 2>&1 &" },
			})
			helpers.assert_eq(calls_of(world, "workflow"), { { "wf" } })
		end)
	end)

	helpers.it("skips a beep with no sound player and keeps typing (hotstring-templates)", function()
		with_runner(function(Runner, world)
			world.missing = "canberra-gtk-play"
			local outcome
			local lines = Seams.logs(function() outcome = Runner.fire(result_for("{beep}a"), DESTINATION) end)
			helpers.assert_eq(outcome, { ok = true })
			helpers.assert_eq(calls_of(world, "run"), {})
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "canberra-gtk-play is unavailable — a template beep is skipped." })
		end)
	end)

	helpers.it("fails the template when the address cannot be opened (hotstring-templates)", function()
		for _, case in ipairs({ { missing = "xdg-open" }, { run_answer = false } }) do
			with_runner(function(Runner, world)
				world.missing, world.run_answer = case.missing, case.run_answer
				local outcome
				local lines = Seams.logs(function() outcome = Runner.fire(result_for("{open:https://e.org/}"), DESTINATION) end)
				helpers.assert_eq(outcome, { ok = false, error = "the address could not be opened" })
				helpers.assert_eq(#calls_of(world, "run"), case.missing and 0 or 1)
				if case.missing then
					helpers.assert_eq(Seams.level(lines, "error")[1],
						"xdg-open is unavailable — a template address cannot be opened.")
				end
			end)
		end
	end)

	helpers.it("fails the template and says why when a workflow does not run (hotstring-templates)", function()
		with_runner(function(Runner, world)
			world.workflow_ok, world.workflow_reason = false, "disabled"
			local outcome
			local lines = Seams.logs(function() outcome = Runner.fire(result_for("{workflow:wf}"), DESTINATION) end)
			helpers.assert_eq(outcome, { ok = false, error = "the workflow did not run" })
			helpers.assert_eq(Seams.level(lines, "warn"), { "The workflow of a template did not run: disabled." })
		end)
	end)

	helpers.it("waits on the daemon's timer and cancels only what still waits (hotstring-templates)", function()
		with_runner(function(Runner, world)
			Runner.fire(result_for("a{wait:250}b"), DESTINATION)
			helpers.assert_eq(world.timers[1].seconds, 0.25)
			world.timers[1].fn()
			helpers.assert_eq(calls_of(world, "inject")[2][2], { { text = "b" } })
			Runner.cancel_all()
			helpers.assert_eq(calls_of(world, "cancel"), {}, "an ended wait is not canceled")
			Runner.fire(result_for("c{wait:100}d"), DESTINATION)
			Runner.fire(result_for("e"), DESTINATION)
			helpers.assert_eq(calls_of(world, "cancel"), { { "h2" } }, "a newer expansion cancels the wait")
			Runner.cancel_all()
			helpers.assert_eq(#calls_of(world, "cancel"), 1, "a canceled wait is forgotten")
		end)
	end)
end)
