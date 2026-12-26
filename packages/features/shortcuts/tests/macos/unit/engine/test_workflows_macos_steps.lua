--- tests/unit/shortcuts/engine/test_workflows_macos_steps.lua

--- ==============================================================================
--- MODULE: User Workflow Steps (macOS)
--- DESCRIPTION:
--- Runs stored workflows through the macOS module's own service wiring: what
--- each step asks of its service, the reason a refused step tells, what
--- stopping a step stops, and the files the module reads and writes.
---
--- ROOT CAUSE ENCODED:
--- A step that fails must say so: a refused service once read as success
--- leaves the rest of a workflow typing into the wrong place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.support.workflows_world")

local function run(world, Workflows, steps, extra)
	World.store(world, steps, extra)
	helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
end

local function command(entry) return entry.program .. " " .. table.concat(entry.args, " ") end

local function logged(world, wanted)
	for _, line in ipairs(world.lines) do if line == wanted then return true end end
	return false
end

helpers.describe("workflow steps on macOS", function()
	helpers.it("opening and focusing go through the system opener", function()
		World.with(function(Workflows, world)
			run(world, Workflows, {
				{ kind = "open", target_kind = "app", value = "Safari" },
				{ kind = "open", target_kind = "url", value = "https://x.invalid" },
				{ kind = "open", target_kind = "file", value = "/tmp/a b" }, { kind = "focus_app", app = "Notes" },
			})
			local commands = {}
			for index, entry in ipairs(world.runs) do commands[index] = command(entry) end
			helpers.assert_eq(commands, { "/usr/bin/open -a Safari", "/usr/bin/open https://x.invalid",
				"/usr/bin/open /tmp/a b", "/usr/bin/open -a Notes" })
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(Workflows.owner().is_running(), false)
		end)
	end)

	helpers.it("a program that fails or cannot start stops the run", function()
		for _, step in ipairs({ { kind = "open", target_kind = "url", value = "u" }, { kind = "focus_app", app = "A" },
			{ kind = "shell", command = "true" } }) do
			for _, start_refused in ipairs({ false, true }) do
				World.with(function(Workflows, world)
					world.answers["/usr/bin/open"] = { ok = false, out = "boom" }
					world.answers["/usr/bin/env"] = { ok = false }
					world.start_refused = start_refused
					run(world, Workflows, { step, { kind = "type_text", text = "never" } })
					helpers.assert_eq(World.failure(world), { path = "1", kind = step.kind, reason = "step_failed" }, step.kind)
					helpers.assert_eq(#world.typed, 0)
					helpers.assert_eq(Workflows.owner().is_running(), false)
				end)
			end
		end
	end)

	helpers.it("keys, text, clipboard, pointer, menu and notice reach their service", function()
		local steps = {
			{ kind = "send_keys", combo = "ctrl+a" }, { kind = "type_text", text = "hi" },
			{ kind = "clipboard_set", text = "c" }, { kind = "mouse_move", x = 7, y = 8 },
			{ kind = "mouse_click", x = 1, y = 2 }, { kind = "menu_command", item = "debug_menu/open_logs" },
			{ kind = "notify", text = "n" }, { kind = "clipboard_get", into = "got" },
			{ kind = "type_text", text = "{{got}}" },
		}
		World.with(function(Workflows, world)
			run(world, Workflows, steps)
			helpers.assert_eq(world.sent, { { "send_shortcut", "ctrl+a" } })
			helpers.assert_eq(world.typed, { "hi", "clip" })
			helpers.assert_eq(world.copied, { "c" })
			helpers.assert_eq(world.moves, { { 7, 8 } })
			helpers.assert_eq(world.clicks, { { 1, 2, "left", 1 } })
			helpers.assert_eq(world.menu, { "debug_menu/open_logs" })
			helpers.assert_eq(world.notices, { { text = "n" } })
		end)
		local REFUSALS = {
			{ field = "sends", step = 1 }, { field = "types", step = 2 }, { field = "copies", step = 3 },
			{ field = "moves_ok", step = 4 }, { field = "clicks_ok", step = 5 },
			{ field = "menu_ran", step = 6, reason = "menu_item_refused" }, { field = "notifies", step = 7 },
			{ field = "clipboard", step = 8 },
		}
		for _, row in ipairs(REFUSALS) do
			World.with(function(Workflows, world)
				world[row.field] = false
				run(world, Workflows, { steps[row.step], { kind = "type_text", text = "never" } })
				if row.field == "notifies" then
					helpers.assert_true(logged(world, "warn: A workflow notice could not be shown."))
				else
					helpers.assert_eq(World.failure(world),
						{ path = "1", kind = steps[row.step].kind, reason = row.reason or "step_failed" }, row.field)
				end
				helpers.assert_eq(#world.typed, row.field == "types" and 1 or 0, row.field)
			end)
		end
	end)

	helpers.it("an error notice is raised as an error, and a shown one is not reported as lost", function()
		World.with(function(Workflows, world)
			helpers.assert_eq(Workflows.run({ id = "gone" }), false)
			helpers.assert_eq(world.notices[1].level, "error")
			helpers.assert_true(world.notices[1].text:find("workflows.notice.missing|gone", 1, true) == 1,
				world.notices[1].text)
			helpers.assert_true(not logged(world, "warn: A workflow notice could not be shown."))
		end)
	end)

	helpers.it("an action step runs through the gesture registry under the workflow's binding", function()
		World.with(function(Workflows, world)
			run(world, Workflows, { { kind = "run_action", action = "plain" },
				{ kind = "run_action", action = "valued", parameter = "v" } })
			helpers.assert_eq(world.executed, { { action = "plain", binding = "workflow_step" },
				{ action = "valued", binding = "workflow_step" } })
			helpers.assert_eq(#world.notices, 0)
		end)
		for _, row in ipairs({ { action = "plain", executes = false }, { action = "valued", parameter = "bad" } }) do
			World.with(function(Workflows, world)
				world.executes = row.executes
				run(world, Workflows, { { kind = "run_action", action = row.action, parameter = row.parameter } })
				helpers.assert_eq(World.failure(world).reason, "step_failed", row.action)
				helpers.assert_eq(#world.executed, row.executes == false and 1 or 0)
			end)
		end
	end)

	helpers.it("a shell step runs under env with sorted variables and keeps its whole output", function()
		World.with(function(Workflows, world)
			run(world, Workflows, {
				{ kind = "set_variable", name = "b", value = "2" }, { kind = "set_variable", name = "a", value = "1" },
				{ kind = "shell", command = "c", into = "out" }, { kind = "type_text", text = "[{{out}}]" },
			})
			helpers.assert_eq(world.runs[1].program, "/usr/bin/env")
			helpers.assert_eq(world.runs[1].args, { "ERGOPTI_VAR_a=1", "ERGOPTI_VAR_b=2", "/bin/sh", "-c", "c" })
			helpers.assert_eq(world.typed, { "[hello]" })
			world.answers["/usr/bin/env"] = { ok = true }
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(world.typed[2], "[]")
		end)
	end)

	helpers.it("the front app matches by part of its identifier, whatever the case", function()
		local steps = function(app)
			return { { kind = "if", condition = { type = "app_front", app = app },
				["then"] = Json.array({ { kind = "type_text", text = "yes" } }),
				["else"] = Json.array({ { kind = "type_text", text = "no" } }) } }
		end
		for _, row in ipairs({ { "safari", "yes" }, { "COM.APPLE.SAFARI", "yes" }, { "chrome", "no" } }) do
			World.with(function(Workflows, world)
				run(world, Workflows, steps(row[1]))
				helpers.assert_eq(world.typed, { row[2] }, row[1])
			end)
		end
		World.with(function(Workflows, world)
			world.front = nil
			run(world, Workflows, steps("nil"))
			helpers.assert_eq(world.typed, { "no" })
		end)
	end)

	helpers.it("a wait counts in seconds and Escape cancels its timers", function()
		World.with(function(Workflows, world)
			run(world, Workflows, { { kind = "wait", duration_ms = 2500 } })
			local timeouts = require("shortcuts.engine.workflows.runner").registry_timeouts()
			helpers.assert_eq({ world.timers[1].seconds, world.timers[2].seconds },
				{ (timeouts.step_timeout_ms + 2500) / 1000, 2.5 })
			helpers.assert_eq(Workflows.on_escape(), true)
			for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.live, false) end
		end)
	end)

	helpers.it("stopping a shell step terminates its program", function()
		World.with(function(Workflows, world)
			local terminated = 0
			world.handle = { terminate = function() terminated = terminated + 1; error("already gone") end }
			world.answers["/usr/bin/env"] = false
			run(world, Workflows, { { kind = "shell", command = "sleep 9" } })
			helpers.assert_eq(Workflows.abort_all(), 1)
			helpers.assert_eq(terminated, 1)
		end)
	end)

	helpers.it("the workflow file is written where the settings keep it, and a refused write is raised", function()
		World.with(function(Workflows, world)
			World.store(world, {})
			local doc = Json.decode_lossless(world.files[World.WORKFLOWS_PATH])
			doc.workflows[1].name = "Renamed"
			local store = Workflows.owner().store
			helpers.assert_eq(store.save(doc), true)
			helpers.assert_eq(Workflows.choices()[1].label, "Renamed")
			world.write_refused = true
			local ok, message = pcall(store.save, doc)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("cannot write " .. World.WORKFLOWS_PATH .. ": disk full", 1, true)
				~= nil, tostring(message))
		end)
	end)

	helpers.it("a shared data file that is missing or not JSON stops the initialization", function()
		for _, row in ipairs({ { field = "shared_unreadable", value = true, says = "cannot read _shared/" },
			{ field = "shared_text", value = "not json", says = " is not JSON" } }) do
			World.with(function(Workflows, world)
				world[row.field] = row.value
				local ok, message = pcall(Workflows.init)
				helpers.assert_eq(ok, false, row.field)
				helpers.assert_true(tostring(message):find(row.says, 1, true) ~= nil, tostring(message))
				helpers.assert_true(tostring(message):find("shortcuts/data/workflows/steps.json", 1, true) ~= nil,
					tostring(message))
			end)
		end
	end)
end)
