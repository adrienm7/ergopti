--- tests/unit/shortcuts/engine/test_workflows_macos_steps.lua

--- ==============================================================================
--- MODULE: User Workflow Steps (macOS)
--- DESCRIPTION:
--- Runs stored workflows through the macOS module's own service wiring: the
--- steps both drivers share, then the system opener, the pointer services and
--- the files the module reads and writes.
---
--- ROOT CAUSE ENCODED:
--- A step that fails must say so: a refused service once read as success
--- leaves the rest of a workflow typing into the wrong place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local World = require("tests.lua.workflows.workflow_driver_world")

local with = World.driver("macos", helpers.shared)

require("tests.lua.workflows.workflow_driver_steps_contract").register(helpers, with,
	function(layout) return { layout = layout, languages = { "xx-XX" } } end)

local function run(world, Workflows, steps) World.run(helpers, world, Workflows, steps) end

--- Registers the opener and pointer checks.
local function register_programs()
	helpers.it("opening and focusing go through the system opener", function()
		with(function(Workflows, world)
			run(world, Workflows, {
				{ kind = "open", target_kind = "app", value = "Safari" },
				{ kind = "open", target_kind = "url", value = "https://x.invalid" },
				{ kind = "open", target_kind = "file", value = "/tmp/a b" }, { kind = "focus_app", app = "Notes" },
			})
			helpers.assert_eq(World.commands(world), { "/usr/bin/open -a Safari", "/usr/bin/open https://x.invalid",
				"/usr/bin/open /tmp/a b", "/usr/bin/open -a Notes" })
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(Workflows.owner().is_running(), false)
		end)
	end)

	helpers.it("a program that fails or cannot start stops the run", function()
		for _, step in ipairs({ { kind = "open", target_kind = "url", value = "u" }, { kind = "focus_app", app = "A" },
			{ kind = "shell", command = "true" } }) do
			for _, start_refused in ipairs({ false, true }) do
				with(function(Workflows, world)
					world.answers["/usr/bin/open"] = { ok = false, stdout = "boom" }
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

	helpers.it("the pointer moves and clicks through its services, and a refusal stops the run", function()
		local STEPS = { { kind = "mouse_move", x = 7, y = 8 }, { kind = "mouse_click", x = 1, y = 2 } }
		with(function(Workflows, world)
			run(world, Workflows, STEPS)
			helpers.assert_eq(world.moves, { { 7, 8 } })
			helpers.assert_eq(World.clicks(world), { { 1, 2, "left", 1 } })
			helpers.assert_eq(#world.notices, 0)
		end)
		for index, field in ipairs({ "moves_ok", "clicks_ok" }) do
			with(function(Workflows, world)
				world[field] = false
				run(world, Workflows, { STEPS[index], { kind = "type_text", text = "never" } })
				helpers.assert_eq(World.failure(world),
					{ path = "1", kind = STEPS[index].kind, reason = "step_failed" }, field)
				helpers.assert_eq(#world.typed, 0)
			end)
		end
	end)
end

--- Registers the stop checks of the programs a step starts.
local function register_stops()
	helpers.it("stopping a step whose program gave no handle, or one without a terminate, is harmless", function()
		for _, row in ipairs({ {}, { handle = {} } }) do
			with(function(Workflows, world)
				world.answers["/usr/bin/env"] = false
				world.handle = row.handle
				run(world, Workflows, { { kind = "shell", command = "sleep 9" } })
				helpers.assert_eq(Workflows.owner().is_running(), true)
				helpers.assert_eq(Workflows.abort_all(), 1)
			end)
		end
	end)

	helpers.it("a program that did not start is never terminated", function()
		with(function(Workflows, world)
			local terminated = 0
			local handle = { terminate = function() terminated = terminated + 1 end }
			Workflows.init({ shell = { run = function() return false, handle end } })
			run(world, Workflows, { { kind = "shell", command = "true" } })
			Workflows.abort_all()
			helpers.assert_eq(terminated, 0)
		end)
	end)
end

--- Registers the clipboard check.
local function register_clipboard()
	helpers.it("a clipboard that holds no text fails the step instead of storing a value", function()
		with(function(Workflows, world)
			world.clipboard = false
			run(world, Workflows, { { kind = "clipboard_get", into = "c" }, { kind = "type_text", text = "{{c}}" } })
			helpers.assert_eq(World.failure(world), { path = "1", kind = "clipboard_get", reason = "step_failed" })
			helpers.assert_eq(#world.typed, 0)
		end)
	end)
end

--- Registers the file checks.
local function register_files()
	helpers.it("the workflow file is written where the settings keep it, and a refused write is raised", function()
		with(function(Workflows, world)
			local store, doc = World.save_renamed(helpers, world, Workflows)
			world.write_refused = true
			local ok, message = pcall(store.save, doc)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("cannot write " .. World.WORKFLOWS_PATH .. ": disk full", 1, true)
				~= nil, tostring(message))
		end)
	end)

	helpers.it("a shared data file that is missing or not JSON stops the initialization", function()
		for _, row in ipairs({ { field = "shared_unreadable", value = true, says = "workflows: cannot read _shared/shortcuts" },
			{ field = "shared_text", value = "not json", says = "workflows: _shared/shortcuts/data/workflows/steps.json is not JSON" } }) do
			with(function(Workflows, world)
				world[row.field] = row.value
				local ok, message = pcall(Workflows.init)
				helpers.assert_eq(ok, false, row.field)
				helpers.assert_true(tostring(message):find(row.says, 1, true) ~= nil, tostring(message))
				helpers.assert_true(tostring(message):find("shortcuts/data/workflows/steps.json", 1, true) ~= nil,
					tostring(message))
			end)
		end
	end)
end

helpers.describe("workflow steps on macOS", function()
	register_programs()
	register_stops()
	register_clipboard()
	register_files()
end)
