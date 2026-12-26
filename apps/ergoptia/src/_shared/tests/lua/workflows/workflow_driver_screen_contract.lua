--- _shared/tests/lua/workflows/workflow_driver_screen_contract.lua

--- ==============================================================================
--- MODULE: Workflow Driver Screen Contract
--- DESCRIPTION:
--- Holds the macOS and Linux workflow modules to the same screen targets, each
--- through its own service wiring: the text read in a drawn region, a text
--- target and an image target clicked where they show.
---
--- ROOT CAUSE ENCODED:
--- The same target must be clicked at the same point on both drivers, and an
--- embedded image prepared once, not at every look.
--- ==============================================================================

local World = require("tests.lua.workflows.workflow_driver_world")

local M = {}

--- Registers the screen checks both drivers share.
--- @param helpers table Driver test API.
--- @param with function World.driver(…) of the driver.
--- @param driver table {
---   reader_options = function(layout) -> the options its text reader gets,
---   region_path = string the file of the first drawn region,
---   check_template = function(world, template): how the driver prepared the image }
function M.register(helpers, with, driver)
	local function run(world, Workflows, steps, extra) World.run(helpers, world, Workflows, steps, extra) end

	helpers.describe("workflows: driver screen targets", function()
		helpers.it("workflows: an OCR step of a drawn region reads its file", function()
			with(function(Workflows, world)
				world.files[driver.region_path] = "png"
				world.words = { { text = "Hello", line = 1 } }
				run(world, Workflows, { { kind = "ocr", mode = "region", into = "t" }, { kind = "type_text", text = "{{t}}" } })
				helpers.assert_eq(world.typed, { "Hello" })
				helpers.assert_eq(world.reads[1].path, driver.region_path)
				helpers.assert_eq(world.reads[1].options, driver.reader_options("block"))
			end)
		end)

		helpers.it("workflows: a text target is read sparsely, matched within its distance, clicked once", function()
			with(function(Workflows, world)
				world.text_hits = { { x = 2, y = 4, width = 6, height = 8 } }
				run(world, Workflows, { { kind = "click_target", button = "right", target = { type = "text", text = "OK" } } })
				helpers.assert_eq(world.reads[1].options, driver.reader_options("sparse"))
				helpers.assert_true(world.searches[1].words == world.words)
				helpers.assert_eq(world.searches[1].targets,
					{ { id = "workflow_text", variants = { "OK" }, max_distance = 1 } })
				helpers.assert_eq(World.clicks(world), { { 105, 58, "right", 1 } })
			end)
		end)

		helpers.it("workflows: an image target is prepared once and matched at its threshold", function()
			with(function(Workflows, world)
				local step = { kind = "click_target", target = { type = "image", image = "send" } }
				world.hits = { { x = 10, y = 10, width = 4, height = 4 } }
				run(world, Workflows, { step, step }, { images = { send = World.PNG } })
				helpers.assert_eq(#world.matches, 2)
				local template, options = world.matches[2].templates[1], world.matches[1].options
				driver.check_template(world, template)
				helpers.assert_eq(template.threshold, 0.92)
				helpers.assert_eq({ options.threshold, options.coarse_candidates }, { 0.92, 8 })
				helpers.assert_eq(World.clicks(world), { { 112, 62, "left", 1 }, { 112, 62, "left", 1 } })
			end)
		end)
	end)
end

return M
