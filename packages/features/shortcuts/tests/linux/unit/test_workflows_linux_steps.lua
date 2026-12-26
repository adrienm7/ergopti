--- tests/unit/shortcuts/test_workflows_linux_steps.lua

--- ==============================================================================
--- MODULE: User Workflow Steps (Linux)
--- DESCRIPTION:
--- Runs stored workflows through the Linux module's own service wiring: which
--- program each step starts and with what, the reason a refused step tells,
--- the pointer steps under Wayland, what stopping a step stops, and how the
--- workflow file is replaced.
---
--- ROOT CAUSE ENCODED:
--- A step that fails must say so: a refused tool once read as success leaves
--- the rest of a workflow typing into the wrong place.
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

helpers.describe("workflow steps on Linux", function()
	helpers.it("opening, focusing and the pointer start their program with their arguments", function()
		World.with(nil, function(Workflows, world)
			run(world, Workflows, {
				{ kind = "open", target_kind = "app", value = "gimp" },
				{ kind = "open", target_kind = "url", value = "https://x.invalid" },
				{ kind = "open", target_kind = "file", value = "/tmp/a b" },
				{ kind = "focus_app", app = "Firefox" }, { kind = "mouse_move", x = 7, y = 8 },
				{ kind = "mouse_click", x = 1, y = 2 }, { kind = "mouse_click", x = 3, y = 4, button = "middle", count = 3 },
			})
			local commands = {}
			for index, entry in ipairs(world.runs) do commands[index] = command(entry) end
			helpers.assert_eq(commands, { "gtk-launch -- gimp", "xdg-open https://x.invalid", "xdg-open /tmp/a b",
				"wmctrl -x -a Firefox", "xdotool mousemove 7 8", "xdotool mousemove 1 2 click --repeat 1 1",
				"xdotool mousemove 3 4 click --repeat 3 2" })
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(Workflows.owner().is_running(), false)
		end)
	end)

	helpers.it("a program that fails, times out or cannot start stops the run with that reason", function()
		local steps = {
			{ kind = "open", target_kind = "app", value = "a" }, { kind = "open", target_kind = "url", value = "u" },
			{ kind = "focus_app", app = "A" }, { kind = "mouse_move", x = 1, y = 1 }, { kind = "mouse_click", x = 1, y = 1 },
			{ kind = "shell", command = "true" },
		}
		local programs = { "gtk-launch", "xdg-open", "wmctrl", "xdotool", "xdotool", "/usr/bin/env" }
		for index, step in ipairs(steps) do
			World.with(nil, function(Workflows, world)
				world.answers[programs[index]] = { ok = false }
				run(world, Workflows, { step, { kind = "type_text", text = "never" } })
				helpers.assert_eq(World.failure(world), { path = "1", kind = step.kind, reason = "step_failed" }, step.kind)
				helpers.assert_eq(#world.typed, 0)
				-- Only a shell command carries its own time limit.
				world.answers[programs[index]] = { ok = false, timed_out = true }
				Workflows.run({ id = "wf_1" })
				helpers.assert_eq(World.failure(world).reason, step.kind == "shell" and "timeout" or "step_failed", step.kind)
				world.spawn_refusal = "no such program"
				Workflows.run({ id = "wf_1" })
				helpers.assert_eq(World.failure(world).reason, "step_failed", step.kind)
				helpers.assert_true(logged(world, "error: " .. programs[index]
					.. " could not start for a workflow step: no such program."), table.concat(world.lines, "\n"))
				helpers.assert_eq(#world.typed, 0)
			end)
		end
	end)

	helpers.it("Wayland refuses the pointer and the focus steps, and says why in the log", function()
		for _, step in ipairs({ { kind = "focus_app", app = "A" }, { kind = "mouse_move", x = 1, y = 1 },
			{ kind = "mouse_click", x = 1, y = 1 } }) do
			World.with("wayland", function(Workflows, world)
				run(world, Workflows, { step, { kind = "type_text", text = "never" } })
				helpers.assert_eq(World.failure(world), { path = "1", kind = step.kind, reason = "step_failed" }, step.kind)
				helpers.assert_eq(#world.runs + #world.typed, 0, step.kind)
				helpers.assert_true(logged(world, "warn: A pointer step needs X11: Wayland lets no client move the pointer."))
			end)
		end
	end)

	helpers.it("typing, keys and the clipboard go to their daemon owner, and each refusal is told", function()
		local steps = {
			{ kind = "send_keys", combo = "ctrl+a" }, { kind = "type_text", text = "hi" },
			{ kind = "clipboard_set", text = "c" }, { kind = "menu_command", item = "debug_menu/open_logs" },
			{ kind = "notify", text = "n" }, { kind = "clipboard_get", into = "got" },
			{ kind = "type_text", text = "{{got}}" },
		}
		World.with(nil, function(Workflows, world)
			run(world, Workflows, steps)
			helpers.assert_eq(world.sent, { { combo = "ctrl+a" } })
			helpers.assert_eq(world.typed, { "hi", "clip" })
			helpers.assert_eq(world.copied, { "c" })
			helpers.assert_eq(world.menu, { "debug_menu/open_logs" })
			helpers.assert_eq(world.notices, { { text = "n", options = { level = "info" } } })
		end)
		for index, field in ipairs({ "sends", "types", "copies", "menu_ran", "notifies", "clipboard_readable" }) do
			World.with(nil, function(Workflows, world)
				world[field] = false
				run(world, Workflows, { steps[index], { kind = "type_text", text = "never" } })
				if field ~= "notifies" then
					helpers.assert_eq(World.failure(world), { path = "1", kind = steps[index].kind,
						reason = field == "menu_ran" and "menu_item_refused" or "step_failed" }, field)
				else
					helpers.assert_true(logged(world, "warn: A workflow notice could not be shown."))
				end
				helpers.assert_eq(#world.typed, field == "types" and 1 or 0, field)
			end)
		end
	end)

	helpers.it("an error notice is private, and a shown one is not reported as lost", function()
		World.with(nil, function(Workflows, world)
			helpers.assert_eq(Workflows.run({ id = "gone" }), false)
			helpers.assert_eq(world.notices[1].options, { level = "error", private = true })
			helpers.assert_true(world.notices[1].text:find("workflows.notice.missing|gone", 1, true) == 1,
				world.notices[1].text)
			helpers.assert_true(not logged(world, "warn: A workflow notice could not be shown."))
		end)
	end)

	helpers.it("an action step runs through the gesture executor under the workflow's binding", function()
		World.with(nil, function(Workflows, world)
			run(world, Workflows, { { kind = "run_action", action = "plain" },
				{ kind = "run_action", action = "valued", parameter = "v" } })
			helpers.assert_eq(world.executed, { { action = "plain", binding = "workflow_step" },
				{ action = "valued", binding = "workflow_step" } })
			helpers.assert_eq(#world.notices, 0)
		end)
		for _, row in ipairs({ { action = "unavailable" }, { action = "failing" }, { action = "valued", parameter = "bad" } }) do
			World.with(nil, function(Workflows, world)
				run(world, Workflows, { { kind = "run_action", action = row.action, parameter = row.parameter } })
				helpers.assert_eq(World.failure(world).reason, "step_failed", row.action)
				helpers.assert_eq(logged(world, "warn: A workflow step names 'unavailable', which this system cannot run."),
					row.action == "unavailable")
			end)
		end
	end)

	helpers.it("a shell step runs under env with sorted variables, its deadline, and its output trimmed", function()
		World.with(nil, function(Workflows, world)
			run(world, Workflows, {
				{ kind = "set_variable", name = "b", value = "2" }, { kind = "set_variable", name = "a", value = "1" },
				{ kind = "shell", command = "c", into = "out" }, { kind = "type_text", text = "[{{out}}]" },
				{ kind = "shell", command = "d" },
			})
			helpers.assert_eq(world.runs[1].program, "/usr/bin/env")
			helpers.assert_eq(world.runs[1].args, { "ERGOPTI_VAR_a=1", "ERGOPTI_VAR_b=2", "/bin/sh", "-c", "c" })
			local timeouts = require("shortcuts.engine.workflows.runner").registry_timeouts()
			helpers.assert_eq(world.runs[1].options.timeout_ms, timeouts.shell_timeout_ms)
			helpers.assert_eq(world.typed, { "[hello]" })
			world.answers["/usr/bin/env"] = { ok = true }
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(world.typed[2], "[]")
		end)
	end)

	helpers.it("the front window matches an app by part of its identifier, whatever the case", function()
		local steps = function(app)
			return { { kind = "if", condition = { type = "app_front", app = app },
				["then"] = Json.array({ { kind = "type_text", text = "yes" } }),
				["else"] = Json.array({ { kind = "type_text", text = "no" } }) } }
		end
		for _, row in ipairs({ { "firefox", "yes" }, { "ORG.MOZILLA.FIREFOX", "yes" }, { "chrome", "no" } }) do
			World.with(nil, function(Workflows, world)
				run(world, Workflows, steps(row[1]))
				helpers.assert_eq(world.typed, { row[2] }, row[1])
			end)
		end
		World.with(nil, function(Workflows, world)
			world.app_id = nil
			run(world, Workflows, steps("nil"))
			helpers.assert_eq(world.typed, { "no" })
		end)
	end)

	helpers.it("a wait counts in seconds and Escape cancels its timers", function()
		World.with(nil, function(Workflows, world)
			run(world, Workflows, { { kind = "wait", duration_ms = 2500 } })
			local seconds = {}
			for index, timer in ipairs(world.timers) do seconds[index] = timer.seconds end
			local timeouts = require("shortcuts.engine.workflows.runner").registry_timeouts()
			helpers.assert_eq(seconds, { (timeouts.step_timeout_ms + 2500) / 1000, 2.5 })
			helpers.assert_eq(Workflows.on_escape(), true)
			for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.live, false) end
		end)
	end)

	helpers.it("stopping a shell step stops its program", function()
		World.with(nil, function(Workflows, world)
			local cancelled = 0
			world.handle = { cancel = function() cancelled = cancelled + 1; error("already gone") end }
			world.answers["/usr/bin/env"] = false
			run(world, Workflows, { { kind = "shell", command = "sleep 9" } })
			helpers.assert_eq(Workflows.abort_all(), 1)
			helpers.assert_eq(cancelled, 1)
		end)
	end)

	helpers.it("saving replaces the workflow file through a temporary sibling", function()
		World.with(nil, function(Workflows, world)
			World.store(world, {})
			local before = world.files[World.WORKFLOWS_PATH]
			local doc = Json.decode_lossless(before)
			doc.workflows[1].name = "Renamed"
			local store = Workflows.owner().store
			helpers.assert_eq(store.save(doc), true)
			helpers.assert_eq(Workflows.choices()[1].label, "Renamed")
			helpers.assert_nil(world.files[World.WORKFLOWS_PATH .. ".tmp"])
			local saved = world.files[World.WORKFLOWS_PATH]
			doc.workflows[1].name = "Lost"
			for _, row in ipairs({ { "write_refused", "cannot write " .. World.WORKFLOWS_PATH .. ".tmp" },
				{ "rename_refused", "rename refused" } }) do
				world[row[1]] = true
				local ok, message = pcall(store.save, doc)
				world[row[1]] = false
				helpers.assert_eq(ok, false, row[1])
				helpers.assert_true(tostring(message):find(row[2], 1, true) ~= nil, tostring(message))
				helpers.assert_eq(world.files[World.WORKFLOWS_PATH], saved, row[1])
			end
		end)
	end)
end)
