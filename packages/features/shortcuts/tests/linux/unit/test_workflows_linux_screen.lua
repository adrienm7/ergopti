--- tests/unit/shortcuts/test_workflows_linux_screen.lua

--- ==============================================================================
--- MODULE: User Workflow Screen Steps (Linux)
--- DESCRIPTION:
--- Runs the screen steps of stored workflows through the Linux module's own
--- wiring: how each area is captured, where its file goes, what the matcher
--- and the text reader receive, where a found target is clicked, and the
--- reason a refused capture tells.
---
--- ROOT CAUSE ENCODED:
--- A screen step that loses the service's refusal reads as « not found », and
--- the user looks for the wrong fault.
--- ==============================================================================

local helpers = require("tests.helpers")
local shared = require("core.fs.engine.paths").shared
local World = require("tests.lua.workflows.workflow_driver_world")

local with = World.driver("linux", shared)
local DIR = World.CACHE_DIR .. "/workflows"

require("tests.lua.workflows.workflow_driver_screen_contract").register(helpers, with, {
	reader_options = function(layout) return { layout = layout, locale = "xx" } end,
	region_path = DIR .. "/region_1.png",
	-- The PNG is decoded to the matcher's gray once, within the pixel limit.
	check_template = function(world, template)
		helpers.assert_eq(#world.decodes, 1)
		helpers.assert_eq(world.decodes[1].pixels_max, 4194304)
		helpers.assert_eq(world.decodes[1].bytes:sub(2, 4), "PNG")
		helpers.assert_eq(template.image.width, 3)
	end,
})

local function run(world, Workflows, steps, extra) World.run(helpers, world, Workflows, steps, extra) end

local function timeouts() return require("shortcuts.engine.workflows.runner").registry_timeouts() end

local function capture(mode) return { { kind = "capture", mode = mode, into = "shot" },
	{ kind = "type_text", text = "{{shot}}" } } end

--- Registers the capture checks.
local function register_captures()
	helpers.it("a window or screen capture is written as a private file in the cache", function()
		with(function(Workflows, world)
			local steps = capture("window")
			steps[3] = { kind = "capture", mode = "full", into = "other" }
			steps[4] = { kind = "type_text", text = "{{other}}" }
			run(world, Workflows, steps)
			helpers.assert_eq(world.typed, { DIR .. "/capture_1.png", DIR .. "/capture_2.png" })
			helpers.assert_eq(world.files[DIR .. "/capture_1.png"], "PNGBYTES")
			helpers.assert_eq({ world.captured, world.screens }, { 77, 1 })
			helpers.assert_true(world.encoded == world.image)
			helpers.assert_eq(World.commands(world)[1], "mkdir -p " .. DIR)
			helpers.assert_eq(world.runs[1].options.timeout_ms, timeouts().step_timeout_ms)
			helpers.assert_eq(world.caches, { "workflows" })
		end)
	end)

	helpers.it("a drawn region is captured into its own file, numbered each time", function()
		with(function(Workflows, world)
			local steps = capture("region")
			steps[3], steps[4] = { kind = "capture", mode = "region", into = "b" }, { kind = "type_text", text = "{{b}}" }
			run(world, Workflows, steps)
			helpers.assert_eq(world.typed, { DIR .. "/region_1.png", DIR .. "/region_2.png" })
			helpers.assert_eq(World.commands(world)[2], "/bin/sh -c draw '" .. DIR .. "/region_1.png'")
			helpers.assert_eq(world.runs[2].options.timeout_ms, timeouts().screen_step_timeout_ms)
			helpers.assert_eq(world.screens, 0)
			helpers.assert_nil(world.captured)
		end)
	end)

	helpers.it("a capture that fails anywhere tells that the screen could not be captured", function()
		local ROWS = {
			{ mode = "region", program = "mkdir" }, { mode = "region", program = "/bin/sh" },
			{ mode = "window", program = "mkdir" }, { mode = "window", set = { write_refused = true } },
			{ mode = "window", set = { window = false } },
			{ mode = "window", set = { image = false, capture_reason = "capture_refused" } },
			{ mode = "full", set = { image = false, capture_reason = "capture_refused" } },
			{ mode = "full", set = { image = false, capture_reason = "capture_permission_missing" },
				reason = "screen_permission_missing" },
			{ mode = "window", set = { encode_reason = "ocr_engine_missing" }, reason = "ocr_unavailable" },
		}
		for index, row in ipairs(ROWS) do
			with(function(Workflows, world)
				if row.program then world.answers[row.program] = { ok = false } end
				for key, value in pairs(row.set or {}) do world[key] = value end
				run(world, Workflows, capture(row.mode))
				World.assert_capture_failure(helpers, world, row.reason or "screen_capture_refused", "row " .. index)
				if row.program == "mkdir" and row.mode == "region" then helpers.assert_eq(#world.runs, 1) end
				if row.program or row.set.window == false then
					helpers.assert_nil(world.files[DIR .. "/capture_1.png"], "row " .. index)
				end
			end)
		end
	end)

end

--- Registers the target checks.
local function register_targets()
	local IMAGE = { kind = "click_target", target = { type = "image", image = "send" } }

	helpers.it("a picture the reader refuses is told as an unreadable screen", function()
		with(function(Workflows, world)
			world.decode_reason = "template_unreadable"
			run(world, Workflows, { IMAGE }, { images = { send = World.PNG } })
			helpers.assert_eq(World.failure(world), { path = "1", kind = "click_target", reason = "screen_read_failed" })
			helpers.assert_eq(#world.matches, 0)
		end)
	end)
end

helpers.describe("workflow screen steps on Linux", function()
	register_captures()
	register_targets()
end)
