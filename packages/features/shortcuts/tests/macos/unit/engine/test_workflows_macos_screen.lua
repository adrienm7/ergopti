--- tests/unit/shortcuts/engine/test_workflows_macos_screen.lua

--- ==============================================================================
--- MODULE: User Workflow Screen Steps (macOS)
--- DESCRIPTION:
--- Runs the screen steps of stored workflows through the macOS module's own
--- wiring: how each area is captured, the files it keeps in the vision cache,
--- what the matcher and the text reader receive, where a found target is
--- clicked, and the reason a refused capture tells.
---
--- ROOT CAUSE ENCODED:
--- A screen step that loses the service's refusal reads as « not found », and
--- the user looks for the wrong fault.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.workflows.workflow_driver_world")

local with = World.driver("macos", helpers.shared)
local REGION = World.CACHE_DIR .. "/workflow_region_1.png"
local TEMPLATE = World.CACHE_DIR .. "/workflow_template_1.png"

require("tests.lua.workflows.workflow_driver_screen_contract").register(helpers, with, {
	reader_options = function(layout) return { layout = layout, languages = { "xx-XX" } } end,
	region_path = REGION,
	-- The PNG is written once as a private file of the vision cache.
	check_template = function(world, template)
		helpers.assert_eq(template.path, TEMPLATE)
		helpers.assert_eq(world.files[TEMPLATE]:sub(2, 4), "PNG")
		helpers.assert_nil(world.files[World.CACHE_DIR .. "/workflow_template_2.png"])
	end,
})

local function run(world, Workflows, steps, extra) World.run(helpers, world, Workflows, steps, extra) end

local function capture(mode) return { { kind = "capture", mode = mode, into = "shot" },
	{ kind = "type_text", text = "{{shot}}" } } end

--- Registers the capture checks.
local function register_captures()
	helpers.it("a window or the first screen is captured by the vision service", function()
		with(function(Workflows, world)
			run(world, Workflows, capture("window"))
			helpers.assert_eq(world.captured, 77)
			helpers.assert_eq(world.typed, { World.CACHE_DIR .. "/capture_1.png" })
		end)
		with(function(Workflows, world)
			run(world, Workflows, capture("full"))
			helpers.assert_eq(world.monitor, 1)
			helpers.assert_eq(world.regions, { { x = 100, y = 200, width = 1440, height = 900 } })
			helpers.assert_nil(world.captured)
		end)
	end)

	helpers.it("a drawn region is selected into a private file of the started service", function()
		with(function(Workflows, world)
			world.files[REGION] = "png"
			run(world, Workflows, capture("region"))
			helpers.assert_eq(World.commands(world), { "/usr/sbin/screencapture -i -x " .. REGION })
			helpers.assert_eq(world.services, 1)
			helpers.assert_eq(world.typed, { REGION })
			helpers.assert_eq(#world.regions, 0)
		end)
	end)

	helpers.it("a capture that fails tells that the screen could not be captured", function()
		local ROWS = {
			{ mode = "region" }, { mode = "region", program = { ok = false }, file = "png" },
			{ mode = "window", set = { window = false } },
			{ mode = "window", set = { image = false, capture_reason = "capture_refused" } },
			{ mode = "full", set = { image = false, capture_reason = "capture_permission_missing" },
				reason = "screen_permission_missing" },
		}
		for index, row in ipairs(ROWS) do
			with(function(Workflows, world)
				world.answers["/usr/sbin/screencapture"] = row.program
				world.files[REGION] = row.file
				for key, value in pairs(row.set or {}) do world[key] = value end
				run(world, Workflows, capture(row.mode))
				World.assert_capture_failure(helpers, world, row.reason or "screen_capture_refused", "row " .. index)
			end)
		end
	end)

end

--- Registers the target checks.
local function register_targets()
	local IMAGE = { kind = "click_target", target = { type = "image", image = "send" } }

	helpers.it("a template that cannot be written is told as an unreadable screen", function()
		with(function(Workflows, world)
			World.store(world, { IMAGE }, { images = { send = World.PNG } })
			world.write_refused = true
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(World.failure(world), { path = "1", kind = "click_target", reason = "screen_read_failed" })
			helpers.assert_eq(#world.matches, 0)
			helpers.assert_eq(world.services > 0, true)
		end)
	end)
end

--- Registers the check of the reason an unwritable template tells.
local function register_template()
	helpers.it("a template that cannot be written is told as the catalogue maps its reason", function()
		with(function(Workflows, world)
			local files = require("core.fs.adapters.file_system")
			Workflows.init({ file_system = { write = function(path, bytes)
				if path == TEMPLATE then return false, "disk full" end
				return files.write(path, bytes)
			end, read_with_status = function(path)
				local text, status = files.read_with_status(path)
				if path:find("steps.json", 1, true) then
					text = text:gsub('("template_unreadable"%s*:%s*)"screen_read_failed"', '%1"step_failed"')
				end
				return text, status
			end } })
			World.store(world, { { kind = "click_target", target = { type = "image", image = "send" } } },
				{ images = { send = World.PNG } })
			helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
			helpers.assert_eq(World.failure(world), { path = "1", kind = "click_target", reason = "step_failed" })
		end)
	end)
end

helpers.describe("workflow screen steps on macOS", function()
	register_captures()
	register_targets()
	register_template()
end)
