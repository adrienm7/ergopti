--- tests/unit/shortcuts/test_workflows_linux_steps.lua

--- ==============================================================================
--- MODULE: User Workflow Steps (Linux)
--- DESCRIPTION:
--- Runs stored workflows through the Linux module's own service wiring: the
--- steps both drivers share, then which program each step starts, the reason a
--- failed one tells, the pointer steps under Wayland and how the workflow file
--- is replaced.
---
--- ROOT CAUSE ENCODED:
--- A step that fails must say so: a refused tool once read as success leaves
--- the rest of a workflow typing into the wrong place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local shared = require("core.fs.engine.paths").shared
local World = require("tests.lua.workflows.workflow_driver_world")

local with = World.driver("linux", shared)

require("tests.lua.workflows.workflow_driver_steps_contract").register(helpers, with,
	function(layout) return { layout = layout, locale = "xx" } end)

local function run(world, Workflows, steps) World.run(helpers, world, Workflows, steps) end

--- Registers the program checks.
local function register_programs()
	helpers.it("opening, focusing and the pointer start their program with their arguments", function()
		with(function(Workflows, world)
			run(world, Workflows, {
				{ kind = "open", target_kind = "app", value = "gimp" },
				{ kind = "open", target_kind = "url", value = "https://x.invalid" },
				{ kind = "open", target_kind = "file", value = "/tmp/a b" },
				{ kind = "focus_app", app = "Firefox" }, { kind = "mouse_move", x = 7, y = 8 },
				{ kind = "mouse_click", x = 1, y = 2 }, { kind = "mouse_click", x = 3, y = 4, button = "middle", count = 3 },
			})
			helpers.assert_eq(World.commands(world), { "gtk-launch -- gimp", "xdg-open https://x.invalid",
				"xdg-open /tmp/a b", "wmctrl -x -a Firefox", "xdotool mousemove 7 8",
				"xdotool mousemove 1 2 click --repeat 1 1", "xdotool mousemove 3 4 click --repeat 3 2" })
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(Workflows.owner().is_running(), false)
		end)
	end)

	helpers.it("a program that fails, times out or cannot start stops the run with that reason", function()
		local ROWS = {
			{ "gtk-launch", { kind = "open", target_kind = "app", value = "a" } },
			{ "xdg-open", { kind = "open", target_kind = "url", value = "u" } },
			{ "wmctrl", { kind = "focus_app", app = "A" } }, { "xdotool", { kind = "mouse_move", x = 1, y = 1 } },
			{ "xdotool", { kind = "mouse_click", x = 1, y = 1 } }, { "/usr/bin/env", { kind = "shell", command = "true" } },
		}
		for _, row in ipairs(ROWS) do
			local program, step = row[1], row[2]
			with(function(Workflows, world)
				world.answers[program] = { ok = false }
				run(world, Workflows, { step, { kind = "type_text", text = "never" } })
				helpers.assert_eq(World.failure(world), { path = "1", kind = step.kind, reason = "step_failed" }, step.kind)
				-- Only a shell command carries its own time limit.
				world.answers[program] = { ok = false, timed_out = true }
				Workflows.run({ id = "wf_1" })
				helpers.assert_eq(World.failure(world).reason, step.kind == "shell" and "timeout" or "step_failed", step.kind)
				world.start_refused = true
				Workflows.run({ id = "wf_1" })
				helpers.assert_eq(World.failure(world).reason, "step_failed", step.kind)
				helpers.assert_true(World.logged(world, "error: " .. program
					.. " could not start for a workflow step: no such program."), table.concat(world.lines, "\n"))
				helpers.assert_eq(#world.typed, 0)
			end)
		end
	end)

	helpers.it("Wayland refuses the pointer and the focus steps, and says why in the log", function()
		for _, step in ipairs({ { kind = "focus_app", app = "A" }, { kind = "mouse_move", x = 1, y = 1 },
			{ kind = "mouse_click", x = 1, y = 1 } }) do
			with(function(Workflows, world)
				world.session = "wayland"
				run(world, Workflows, { step, { kind = "type_text", text = "never" } })
				helpers.assert_eq(World.failure(world), { path = "1", kind = step.kind, reason = "step_failed" }, step.kind)
				helpers.assert_eq(#world.runs + #world.typed, 0, step.kind)
				helpers.assert_true(World.logged(world,
					"warn: A pointer step needs X11: Wayland lets no client move the pointer."))
			end)
		end
	end)
end

--- Registers the notice, action and file checks.
local function register_files()
	helpers.it("a notify step is informative and an error notice private", function()
		with(function(Workflows, world)
			run(world, Workflows, { { kind = "notify", text = "n" } })
			helpers.assert_eq(world.notices[1].level, "info")
			Workflows.run({ id = "gone" })
			helpers.assert_eq(world.notices[2].private, true)
		end)
	end)

	helpers.it("an action this system cannot run is refused and named in the log", function()
		with(function(Workflows, world)
			run(world, Workflows, { { kind = "run_action", action = "unavailable" } })
			helpers.assert_eq(World.failure(world).reason, "step_failed")
			helpers.assert_eq(#world.executed, 0)
			helpers.assert_true(World.logged(world,
				"warn: A workflow step names 'unavailable', which this system cannot run."))
		end)
	end)

	helpers.it("a shell step is given the registry's shell time limit", function()
		with(function(Workflows, world)
			run(world, Workflows, { { kind = "shell", command = "c" } })
			helpers.assert_eq(world.runs[1].options.timeout_ms,
				require("shortcuts.engine.workflows.runner").registry_timeouts().shell_timeout_ms)
		end)
	end)

	helpers.it("saving replaces the workflow file through a temporary sibling", function()
		with(function(Workflows, world)
			local store, doc = World.save_renamed(helpers, world, Workflows)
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
end

--- Runs the module's initialization with the shared data tree replaced.
--- @param replacement function relative -> the path read instead.
--- @return boolean ok, string message, integer left_open
local function init_reading(replacement)
	local open_file = io.open
	local ok, message, left_open = nil, nil, 0
	with(function(Workflows)
		local real = package.loaded["core.fs.engine.paths"]
		package.loaded["core.fs.engine.paths"] = setmetatable({ shared = replacement }, { __index = real })
		package.loaded["shortcuts.engine.workflows"] = nil
		io.open = function(...)
			local file, reason = open_file(...)
			if not file then return file, reason end
			left_open = left_open + 1
			return { read = function(_, how) return file:read(how) end,
				close = function() left_open = left_open - 1; return file:close() end }
		end
		ok, message = pcall(require("shortcuts.engine.workflows").init)
		io.open = open_file
		package.loaded["core.fs.engine.paths"] = real
		package.loaded["shortcuts.engine.workflows"] = Workflows
		Workflows.stop()
	end)
	return ok, tostring(message), left_open
end

--- Registers the shared data checks.
local function register_data()
	helpers.it("every shared data file is closed once read", function()
		local ok, message, left_open = init_reading(shared)
		helpers.assert_eq(ok, true, message)
		helpers.assert_eq(left_open, 0)
	end)

	helpers.it("a shared data file that is missing or not JSON stops the initialization", function()
		local CATALOGUE = "shortcuts/data/workflows/steps.json"
		local ok, message = init_reading(function(relative) return "/nonexistent/" .. relative end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(message:find("workflows: cannot open /nonexistent/" .. CATALOGUE, 1, true) ~= nil, message)
		local broken = os.tmpname()
		local file = assert(io.open(broken, "wb")); file:write("not json"); file:close()
		ok, message = init_reading(function() return broken end)
		os.remove(broken)
		helpers.assert_eq(ok, false)
		helpers.assert_true(message:find("workflows: " .. broken .. " is not JSON", 1, true) ~= nil, message)
	end)
end

helpers.describe("workflow steps on Linux", function()
	register_programs()
	register_data()
	register_files()
end)
