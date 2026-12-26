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
local World = require("tests.support.workflows_world")

-- A PNG header, as a workflow embeds it (only its bytes matter here).
local PNG = "iVBORw0KGgoAAAA="
local REGION = World.CACHE_DIR .. "/workflow_region_1.png"

local function run(world, Workflows, steps, extra)
	World.store(world, steps, extra)
	helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
end

local function timeouts() return require("shortcuts.engine.workflows.runner").registry_timeouts() end

local function capture(mode) return { { kind = "capture", mode = mode, into = "shot" },
	{ kind = "type_text", text = "{{shot}}" } } end

helpers.describe("workflow screen steps on macOS", function()
	helpers.it("a window or the first screen is captured by the vision service", function()
		World.with(function(Workflows, world)
			run(world, Workflows, capture("window"))
			helpers.assert_eq(world.captured, 77)
			helpers.assert_eq(world.typed, { World.CACHE_DIR .. "/capture_1.png" })
		end)
		World.with(function(Workflows, world)
			run(world, Workflows, capture("full"))
			helpers.assert_eq(world.monitor, 1)
			helpers.assert_eq(world.regions, { { x = 100, y = 200, width = 1440, height = 900 } })
			helpers.assert_nil(world.captured)
		end)
	end)

	helpers.it("a drawn region is selected into a private file of the started service", function()
		World.with(function(Workflows, world)
			world.files[REGION] = "png"
			run(world, Workflows, capture("region"))
			helpers.assert_eq(world.runs[1].program, "/usr/sbin/screencapture")
			helpers.assert_eq(world.runs[1].args, { "-i", "-x", REGION })
			helpers.assert_eq(world.services, 1)
			helpers.assert_eq(world.typed, { REGION })
			helpers.assert_eq(#world.regions, 0)
		end)
	end)

	helpers.it("a capture that fails tells that the screen could not be captured", function()
		local ROWS = {
			{ mode = "region" }, { mode = "region", program = { ok = false }, file = "png" },
			{ mode = "window", set = { window = false }, reason = "screen_capture_refused" },
			{ mode = "window", set = { image = false, capture_reason = "capture_refused" } },
			{ mode = "full", set = { image = false, capture_reason = "capture_permission_missing" },
				reason = "screen_permission_missing" },
		}
		for index, row in ipairs(ROWS) do
			World.with(function(Workflows, world)
				world.answers["/usr/sbin/screencapture"] = row.program
				world.files[REGION] = row.file
				for key, value in pairs(row.set or {}) do world[key] = value end
				run(world, Workflows, capture(row.mode))
				helpers.assert_eq(World.failure(world), { path = "1", kind = "capture",
					reason = row.reason or "screen_capture_refused" }, "row " .. index)
				helpers.assert_eq(#world.typed, 0, "row " .. index)
			end)
		end
	end)

	helpers.it("an OCR step reads the capture as a block of text in the user's languages", function()
		for _, mode in ipairs({ "window", "region" }) do
			World.with(function(Workflows, world)
				world.files[REGION] = "png"
				world.words = { { text = "Hello", line = 1 }, { text = "there", line = 2 } }
				run(world, Workflows, { { kind = "ocr", mode = mode, into = "t" }, { kind = "type_text", text = "{{t}}" } })
				helpers.assert_eq(world.typed, { "Hello\nthere" })
				helpers.assert_eq(world.reads[1].options, { layout = "block", languages = { "xx-XX" } })
				if mode == "window" then
					helpers.assert_true(world.reads[1].image == world.image)
				else
					helpers.assert_eq(world.reads[1].path, REGION)
				end
			end)
		end
	end)

	helpers.it("a text target is read sparsely, matched within its distance, and clicked once", function()
		World.with(function(Workflows, world)
			world.text_hits = { { x = 2, y = 4, width = 6, height = 8 } }
			run(world, Workflows, { { kind = "click_target", button = "right", target = { type = "text", text = "OK" } } })
			helpers.assert_eq(world.reads[1].options, { layout = "sparse", languages = { "xx-XX" } })
			helpers.assert_true(world.searches[1].words == world.words)
			helpers.assert_eq(world.searches[1].targets,
				{ { id = "workflow_text", variants = { "OK" }, max_distance = 1 } })
			helpers.assert_eq(world.clicks, { { 12, 24, "right", 1 } })
		end)
	end)

	helpers.it("an image target is written once as a private file and matched at its threshold", function()
		World.with(function(Workflows, world)
			world.hits = { { x = 40, y = 20, width = 8, height = 8 } }
			local step = { kind = "click_target", target = { type = "image", image = "send" } }
			run(world, Workflows, { step, step }, { images = { send = PNG } })
			local path = World.CACHE_DIR .. "/workflow_template_1.png"
			helpers.assert_eq(world.files[path]:sub(2, 4), "PNG")
			helpers.assert_nil(world.files[World.CACHE_DIR .. "/workflow_template_2.png"])
			helpers.assert_eq(#world.matches, 2)
			local template = world.matches[2].templates[1]
			helpers.assert_eq(template.path, path)
			helpers.assert_eq(template.threshold, 0.92)
			helpers.assert_eq(world.matches[1].options.threshold, 0.92)
			helpers.assert_eq(world.matches[1].options.coarse_candidates, 8)
			helpers.assert_eq(world.clicks, { { 32, 32, "left", 1 }, { 32, 32, "left", 1 } })
		end)
	end)

	helpers.it("a template that cannot be written is told as an unreadable screen", function()
		World.with(function(Workflows, world)
			World.store(world, { { kind = "click_target", target = { type = "image", image = "send" } } },
				{ images = { send = PNG } })
			world.write_refused = true
			Workflows.run({ id = "wf_1" })
			helpers.assert_eq(World.failure(world), { path = "1", kind = "click_target", reason = "screen_read_failed" })
			helpers.assert_eq(#world.matches, 0)
			helpers.assert_eq(world.services > 0, true)
		end)
	end)

	helpers.it("waiting for a target looks again at the registry interval until its time is up", function()
		World.with(function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100000, target = { type = "text", text = "OK" } },
				{ kind = "type_text", text = "found" } })
			local poll = world.timers[#world.timers]
			helpers.assert_eq(poll.seconds, timeouts().wait_for_poll_ms / 1000)
			world.text_hits = { { x = 1, y = 1, width = 2, height = 2 } }
			poll.fn()
			helpers.assert_eq(world.typed, { "found" })
		end)
		World.with(function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100000, target = { type = "text", text = "OK" } } })
			local poll = world.timers[#world.timers]
			Workflows.abort_all()
			helpers.assert_eq(poll.live, false)
		end)
		World.with(function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100, target = { type = "text", text = "OK" } } })
			helpers.assert_eq(World.failure(world).reason, "text_not_found")
		end)
	end)
end)
