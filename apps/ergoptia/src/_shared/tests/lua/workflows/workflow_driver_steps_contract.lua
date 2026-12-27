--- _shared/tests/lua/workflows/workflow_driver_steps_contract.lua

--- ==============================================================================
--- MODULE: Workflow Driver Steps Contract
--- DESCRIPTION:
--- Holds the macOS and Linux workflow modules to the same behavior, each
--- through its own service wiring: typing and the clipboard and their
--- refusals, action and shell steps, the front-app condition, waits, stopping,
--- the text read on screen and the wait for a target.
---
--- ROOT CAUSE ENCODED:
--- A step that fails must say so: a refused service once read as success
--- leaves the rest of a workflow typing into the wrong place.
--- ==============================================================================

local Json = require("core.text.engine.json")
local World = require("tests.lua.workflows.workflow_driver_world")

local M = {}

local function typed_after(step) return { step, { kind = "type_text", text = "never" } } end

local function timeouts() return require("shortcuts.engine.workflows.runner").registry_timeouts() end

--- Registers the typing and notice checks.
local function register_services(helpers, with)
	local STEPS = {
		{ kind = "send_keys", combo = "ctrl+a" }, { kind = "type_text", text = "hi" },
		{ kind = "clipboard_set", text = "c" }, { kind = "menu_command", item = "debug_menu/open_logs" },
		{ kind = "notify", text = "n" }, { kind = "clipboard_get", into = "got" },
		{ kind = "type_text", text = "{{got}}" },
	}
	local REFUSALS = { { "sends", 1 }, { "types", 2 }, { "copies", 3 }, { "menu_ran", 4, "menu_item_refused" },
		{ "notifies", 5 }, { "readable", 6 } }

	helpers.it("workflows: keys, text, clipboard, menu and notice reach their service", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, STEPS)
			helpers.assert_eq(world.sent, { "ctrl+a" })
			helpers.assert_eq(world.typed, { "hi", "clip" })
			helpers.assert_eq(world.copied, { "c" })
			helpers.assert_eq(world.menu, { "debug_menu/open_logs" })
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1].text, "n")
		end)
	end)

	helpers.it("workflows: a service that refuses stops the run and says so", function()
		for _, row in ipairs(REFUSALS) do
			local field, step = row[1], STEPS[row[2]]
			with(function(Workflows, world)
				world[field] = false
				World.run(helpers, world, Workflows, typed_after(step))
				if field == "notifies" then
					helpers.assert_true(World.logged(world, "warn: A workflow notice could not be shown."))
				else
					helpers.assert_eq(World.failure(world),
						{ path = "1", kind = step.kind, reason = row[3] or "step_failed" }, field)
				end
				helpers.assert_eq(#world.typed, field == "types" and 1 or 0, field)
			end)
		end
	end)

	helpers.it("workflows: an error notice is raised as an error, and a shown one is not reported lost", function()
		with(function(Workflows, world)
			helpers.assert_eq(Workflows.run({ id = "gone" }), false)
			helpers.assert_eq(world.notices[1].level, "error")
			helpers.assert_true(world.notices[1].text:find("workflows.notice.missing|gone", 1, true) == 1,
				world.notices[1].text)
			helpers.assert_true(not World.logged(world, "warn: A workflow notice could not be shown."))
		end)
	end)
end

--- Registers the action, shell and condition checks.
local function register_steps(helpers, with)
	helpers.it("workflows: an action step runs under the workflow's binding, or says why not", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, { { kind = "run_action", action = "plain" },
				{ kind = "run_action", action = "valued", parameter = "v" } })
			helpers.assert_eq(world.executed, { { action = "plain", binding = "workflow_step" },
				{ action = "valued", binding = "workflow_step" } })
			helpers.assert_eq(#world.notices, 0)
		end)
		for _, row in ipairs({ { action = "plain", executes = false }, { action = "valued", parameter = "bad" } }) do
			with(function(Workflows, world)
				world.executes = row.executes ~= false
				World.run(helpers, world, Workflows,
					{ { kind = "run_action", action = row.action, parameter = row.parameter } })
				helpers.assert_eq(World.failure(world).reason, "step_failed", row.action)
				helpers.assert_eq(#world.executed, row.executes == false and 1 or 0)
			end)
		end
	end)

	helpers.it("workflows: a shell step runs under env with its variables sorted", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, {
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

	helpers.it("workflows: the front app matches by part of its identifier, whatever the case", function()
		local function steps(app)
			return { { kind = "if", condition = { type = "app_front", app = app },
				["then"] = Json.array({ { kind = "type_text", text = "yes" } }),
				["else"] = Json.array({ { kind = "type_text", text = "no" } }) } }
		end
		for _, row in ipairs({ { "firefox", "yes" }, { "ORG.MOZILLA.FIREFOX", "yes" }, { "org.moz", "yes" },
			{ "chrome", "no" }, { "mozill.", "no" } }) do
			with(function(Workflows, world)
				World.run(helpers, world, Workflows, steps(row[1]))
				helpers.assert_eq(world.typed, { row[2] }, row[1])
			end)
		end
		-- A front window that names no application matches none, not even one letter
		-- or a name left empty by its variable.
		for _, app in ipairs({ "nil", "t", "{{empty}}" }) do
			with(function(Workflows, world)
				world.app_id = nil
				local flow = steps(app)
				table.insert(flow, 1, { kind = "set_variable", name = "empty", value = "" })
				World.run(helpers, world, Workflows, flow)
				helpers.assert_eq(world.typed, { "no" }, app)
			end)
		end
	end)
end

--- Registers the log tag check.
local function register_log(helpers, with)
	helpers.it("workflows: a driver's workflow module logs under its own name", function()
		with(function(Workflows, world)
			Workflows.init()
			helpers.assert_eq(world.tags, { "shortcuts.engine.workflows" })
		end)
	end)
end

--- Registers the wait, stop and screen checks.
local function register_stops(helpers, with, reader_options)
	helpers.it("workflows: a wait counts in seconds and Escape cancels its timers", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, { { kind = "wait", duration_ms = 2500 } })
			helpers.assert_eq({ world.timers[1].seconds, world.timers[2].seconds },
				{ (timeouts().step_timeout_ms + 2500) / 1000, 2.5 })
			helpers.assert_eq(Workflows.on_escape(), true)
			for _, timer in ipairs(world.timers) do helpers.assert_eq(timer.live, false) end
		end)
	end)

	helpers.it("workflows: stopping a shell step stops its program", function()
		with(function(Workflows, world)
			local stopped = 0
			local function stop() stopped = stopped + 1; error("already gone") end
			world.handle = { cancel = stop, terminate = stop }
			world.answers["/usr/bin/env"] = false
			World.run(helpers, world, Workflows, { { kind = "shell", command = "sleep 9" } })
			helpers.assert_eq(Workflows.abort_all(), 1)
			helpers.assert_eq(stopped, 1)
		end)
	end)

	helpers.it("workflows: an OCR step reads the window as a block of text in the user's language", function()
		with(function(Workflows, world)
			world.words = { { text = "Hello", line = 1 }, { text = "there", line = 2 } }
			World.run(helpers, world, Workflows,
				{ { kind = "ocr", mode = "window", into = "t" }, { kind = "type_text", text = "{{t}}" } })
			helpers.assert_eq(world.typed, { "Hello\nthere" })
			helpers.assert_eq(world.reads[1].options, reader_options("block"))
			helpers.assert_true(world.reads[1].image == world.image)
		end)
	end)
end

--- Registers the wait-for-a-target checks.
local function register_targets(helpers, with)
	local function wait_for(timeout_ms)
		return { kind = "wait_for", timeout_ms = timeout_ms, target = { type = "text", text = "OK" } }
	end

	helpers.it("workflows: waiting for a target looks again at the registry interval", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, { wait_for(100000), { kind = "type_text", text = "found" } })
			helpers.assert_eq(#world.reads, 1)
			local poll = world.timers[#world.timers]
			helpers.assert_eq(poll.seconds, timeouts().wait_for_poll_ms / 1000)
			world.text_hits = { { x = 1, y = 1, width = 2, height = 2 } }
			poll.fn()
			helpers.assert_eq(world.typed, { "found" })
		end)
	end)

	helpers.it("workflows: a wait for a target ends when stopped or when its time is up", function()
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, { wait_for(100000) })
			local poll = world.timers[#world.timers]
			Workflows.abort_all()
			helpers.assert_eq(poll.live, false)
		end)
		with(function(Workflows, world)
			World.run(helpers, world, Workflows, { wait_for(100) })
			helpers.assert_eq(World.failure(world).reason, "text_not_found")
		end)
	end)
end

--- Registers the checks both drivers share.
--- @param helpers table Driver test API.
--- @param with function World.driver(…) of the driver.
--- @param reader_options function layout -> the options its text reader gets.
function M.register(helpers, with, reader_options)
	helpers.describe("workflows: driver steps", function()
		register_services(helpers, with)
		register_steps(helpers, with)
		register_log(helpers, with)
		register_stops(helpers, with, reader_options)
		register_targets(helpers, with)
	end)
end

return M
