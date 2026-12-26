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
local World = require("tests.support.workflows_world")

local DIR = World.CACHE_DIR .. "/workflows"
-- A 3 x 5 PNG, as a workflow embeds it (only its bytes matter here).
local PNG = "iVBORw0KGgoAAAA="

local function run(world, Workflows, steps, extra)
	World.store(world, steps, extra)
	helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
end

local function timeouts() return require("shortcuts.engine.workflows.runner").registry_timeouts() end

local function capture(mode) return { { kind = "capture", mode = mode, into = "shot" },
	{ kind = "type_text", text = "{{shot}}" } } end

helpers.describe("workflow screen steps on Linux", function()
	helpers.it("a window or screen capture is written as a private file in the cache", function()
		World.with(nil, function(Workflows, world)
			local steps = capture("window")
			steps[3] = { kind = "capture", mode = "full", into = "other" }
			steps[4] = { kind = "type_text", text = "{{other}}" }
			run(world, Workflows, steps)
			helpers.assert_eq(world.typed, { DIR .. "/capture_1.png", DIR .. "/capture_2.png" })
			helpers.assert_eq(world.files[DIR .. "/capture_1.png"], "PNGBYTES")
			helpers.assert_eq(world.captured, "0x2a")
			helpers.assert_eq(world.screens, 1)
			helpers.assert_true(world.encoded == world.image)
			helpers.assert_eq(world.runs[1].program, "mkdir")
			helpers.assert_eq(world.runs[1].args, { "-p", DIR })
			helpers.assert_eq(world.runs[1].options.timeout_ms, timeouts().step_timeout_ms)
			helpers.assert_eq(world.caches, { "workflows" })
		end)
	end)

	helpers.it("a drawn region is captured into its own file, numbered each time", function()
		World.with(nil, function(Workflows, world)
			local steps = capture("region")
			steps[3], steps[4] = { kind = "capture", mode = "region", into = "b" }, { kind = "type_text", text = "{{b}}" }
			run(world, Workflows, steps)
			helpers.assert_eq(world.typed, { DIR .. "/region_1.png", DIR .. "/region_2.png" })
			helpers.assert_eq(world.runs[2].program, "/bin/sh")
			helpers.assert_eq(world.runs[2].args, { "-c", "draw '" .. DIR .. "/region_1.png'" })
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
			World.with(nil, function(Workflows, world)
				if row.program then world.answers[row.program] = { ok = false } end
				for key, value in pairs(row.set or {}) do world[key] = value end
				run(world, Workflows, capture(row.mode))
				helpers.assert_eq(World.failure(world), { path = "1", kind = "capture",
					reason = row.reason or "screen_capture_refused" }, "row " .. index)
				helpers.assert_eq(#world.typed, 0, "row " .. index)
				if row.program == "mkdir" and row.mode == "region" then helpers.assert_eq(#world.runs, 1) end
				if row.program or row.set.window == false then
					helpers.assert_nil(world.files[DIR .. "/capture_1.png"], "row " .. index)
				end
			end)
		end
	end)

	helpers.it("an OCR step reads the capture as a block of text in the user's language", function()
		for _, mode in ipairs({ "window", "region" }) do
			World.with(nil, function(Workflows, world)
				world.words = { { text = "Hello", line = 1 }, { text = "there", line = 2 } }
				run(world, Workflows, { { kind = "ocr", mode = mode, into = "t" }, { kind = "type_text", text = "{{t}}" } })
				helpers.assert_eq(world.typed, { "Hello\nthere" })
				helpers.assert_eq(world.reads[1].options, { layout = "block", locale = "xx" })
				if mode == "window" then
					helpers.assert_true(world.reads[1].image == world.image)
				else
					helpers.assert_eq(world.reads[1].path, DIR .. "/region_1.png")
				end
			end)
		end
	end)

	helpers.it("a text target is read sparsely, matched within its distance, and clicked once", function()
		World.with(nil, function(Workflows, world)
			world.text_hits = { { x = 2, y = 4, width = 6, height = 8 } }
			run(world, Workflows, { { kind = "click_target", button = "right", target = { type = "text", text = "OK" } } })
			helpers.assert_eq(world.reads[1].options, { layout = "sparse", locale = "xx" })
			helpers.assert_true(world.searches[1].words == world.words)
			helpers.assert_eq(world.searches[1].targets,
				{ { id = "workflow_text", variants = { "OK" }, max_distance = 1 } })
			local click = world.runs[#world.runs]
			helpers.assert_eq(click.program, "xdotool")
			helpers.assert_eq(table.concat(click.args, " "), "mousemove 105 58 click --repeat 1 3")
		end)
	end)

	helpers.it("an image target is decoded once within the pixel limit and matched at its threshold", function()
		World.with(nil, function(Workflows, world)
			world.hits = { { x = 10, y = 10, width = 4, height = 4 } }
			local step = { kind = "click_target", target = { type = "image", image = "send" } }
			run(world, Workflows, { step, step }, { images = { send = PNG } })
			helpers.assert_eq(#world.decodes, 1)
			helpers.assert_eq(world.decodes[1].pixels_max, 4194304)
			helpers.assert_eq(world.decodes[1].bytes:sub(2, 4), "PNG")
			helpers.assert_eq(#world.matches, 2)
			local template = world.matches[1].templates[1]
			helpers.assert_eq(template.image.width, 3)
			helpers.assert_eq(template.threshold, 0.92)
			helpers.assert_eq(world.matches[1].options.threshold, 0.92)
			helpers.assert_eq(world.matches[1].options.coarse_candidates, 8)
			helpers.assert_eq(table.concat(world.runs[#world.runs].args, " "), "mousemove 112 62 click --repeat 1 1")
		end)
	end)

	helpers.it("a picture the reader refuses is told as an unreadable screen", function()
		World.with(nil, function(Workflows, world)
			world.decode_reason = "template_unreadable"
			run(world, Workflows, { { kind = "click_target", target = { type = "image", image = "send" } } },
				{ images = { send = PNG } })
			helpers.assert_eq(World.failure(world), { path = "1", kind = "click_target", reason = "screen_read_failed" })
			helpers.assert_eq(#world.matches, 0)
		end)
	end)

	helpers.it("waiting for a target looks again at the registry interval until its time is up", function()
		World.with(nil, function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100000, target = { type = "text", text = "OK" } },
				{ kind = "type_text", text = "found" } })
			helpers.assert_eq(#world.reads, 1)
			local poll = world.timers[#world.timers]
			helpers.assert_eq(poll.seconds, timeouts().wait_for_poll_ms / 1000)
			world.text_hits = { { x = 1, y = 1, width = 2, height = 2 } }
			poll.fn()
			helpers.assert_eq(world.typed, { "found" })
		end)
		World.with(nil, function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100000, target = { type = "text", text = "OK" } } })
			local poll = world.timers[#world.timers]
			Workflows.abort_all()
			helpers.assert_eq(poll.live, false)
		end)
		World.with(nil, function(Workflows, world)
			run(world, Workflows, { { kind = "wait_for", timeout_ms = 100, target = { type = "text", text = "OK" } } })
			helpers.assert_eq(World.failure(world).reason, "text_not_found")
		end)
	end)
end)
