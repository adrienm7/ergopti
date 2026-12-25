--- tests/unit/ai/engine/prediction/selection/test_screen_answer_capture.lua

--- ==============================================================================
--- MODULE: Screen Answer Capture and Transcription (macOS)
--- DESCRIPTION:
--- From the screenshot to the transcription: what is sent to the local or
--- remote vision backend, which surface is closed or left to its successor,
--- and what the user sees when the reading fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Fixture = require("tests.support.ai.agt_screen_fixture")
local run, captured, logged, text_of = Fixture.run, Fixture.captured, Fixture.logged, Fixture.text_of

--- Asserts the last notice shown.
local function noticed(world, key)
	helpers.assert_eq(#world.notices, 1)
	helpers.assert_eq(world.notices[1].content, text_of(key))
end

helpers.describe("screen answer capture outcome", function()
	helpers.it("stays quiet when no region was drawn", function()
		Fixture.with(function(_, world)
			run(world)
			world.captures[1].done("cancelled")
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(world.opened, 0)
			logged(world, "info", "no region was selected")
		end)
	end)

	helpers.it("reports a screenshot that failed", function()
		Fixture.with(function(_, world)
			run(world)
			world.captures[1].done("failed", "no permission")
			noticed(world, "llm.vision.capture_failed")
			helpers.assert_eq(world.opened, 0)
			logged(world, "error", "could not be taken (no permission)")
		end)
	end)

	helpers.it("drops the screenshot of a superseded or reset reading", function()
		Fixture.with(function(Screen, world)
			run(world)
			run(world)
			world.captures[1].done("image", "OLD")
			helpers.assert_eq(world.opened, 0)
			logged(world, "info", "Screen reading capture dropped")
			Screen.reset()
			world.captures[2].done("image", "OLD")
			helpers.assert_eq(world.opened, 0)
			logged(world, "debug", "generation advanced to 3.")
		end)
	end)
end)

helpers.describe("screen answer session opening", function()
	helpers.it("asks the engine again once captured, and stops unless it answers true", function()
		for _, answer in ipairs({ false, "yes" }) do
			Fixture.with(function(_, world)
				run(world)
				world.admitted = answer
				world.captures[1].done("image", "PNG")
				helpers.assert_eq(world.labels[2], "Screen reading")
				helpers.assert_eq(world.opened, 0)
				helpers.assert_eq(#world.vision, 0)
			end)
		end
	end)

	helpers.it("stops when a newer reading started during that admission", function()
		Fixture.with(function(Screen, world)
			run(world)
			world.on_admit = function() Screen.reset() end
			world.captures[1].done("image", "PNG")
			helpers.assert_eq(world.opened, 0)
			logged(world, "info", "capture admission dropped")
		end)
	end)

	helpers.it("stops without the local reasoning setting", function()
		Fixture.with(function(_, world)
			world.thinking.ollama_think = nil
			captured(world)
			helpers.assert_eq(world.opened, 0)
			logged(world, "error", "ollama_think' is unavailable")
		end)
	end)

	helpers.it("stops when the tooltip cannot be opened", function()
		Fixture.with(function(_, world)
			world.can_open = false
			captured(world)
			helpers.assert_eq(world.open_label, "Screen reading")
			helpers.assert_eq(#world.vision, 0)
			logged(world, "warn", "tooltip could not be opened")
		end)
	end)

	helpers.it("closes the surface it opened when another request took over meanwhile", function()
		Fixture.with(function(_, world)
			world.on_open = function() world.revision = world.revision + 1 end
			captured(world)
			helpers.assert_eq(world.closed[1], 11)
			helpers.assert_eq(#world.vision, 0)
		end)
	end)
end)

helpers.describe("screen answer vision dispatch", function()
	helpers.it("posts the image to the local server with its model and reasoning setting", function()
		Fixture.with(function(Screen, world)
			captured(world, "local|llava:7b")
			local post, config = world.vision[1], Screen.config()
			helpers.assert_eq(post.kind, "local")
			helpers.assert_eq(post.body.model, "llava:7b")
			helpers.assert_eq(post.body.think, "think:llava:7b")
			helpers.assert_eq(post.body.options.num_predict, config.read_max_tokens)
			helpers.assert_eq(post.body.messages[1].content, config.read_prompt)
			helpers.assert_eq(post.body.messages[2].content, "Transcribe this screenshot.")
			helpers.assert_eq(post.body.messages[2].images[1], "PNGBASE64")
			helpers.assert_true(post.check())
		end)
	end)

	helpers.it("posts the image to the chosen provider with its default model", function()
		Fixture.with(function(Screen, world)
			world.thinking.ollama_think = nil
			captured(world, "openai")
			local post, config = world.vision[1], Screen.config()
			helpers.assert_eq(post.kind, "remote")
			helpers.assert_eq(post.provider, "openai")
			helpers.assert_eq(post.model, config.default_models.openai)
			helpers.assert_eq(post.body.messages[2].content[2].image_url.url,
				"data:" .. config.image_mime .. ";base64,PNGBASE64")
		end)
	end)

	for _, backend in ipairs({ { value = "local", table = "ollama", said = "local" },
		{ value = "openai", table = "remote", said = "remote" } }) do
		helpers.it("fails visibly without the " .. backend.said .. " backend", function()
			Fixture.with(function(_, world)
				run(world, backend.value)
				world[backend.table].request_vision = nil
				world.captures[1].done("image", "PNG")
				helpers.assert_eq(#world.vision, 0)
				noticed(world, "llm.vision.read_failed")
				helpers.assert_eq(world.closed[1], 11)
				logged(world, "warn", "the " .. backend.said .. " backend is unavailable")
			end)
		end)

		helpers.it("posts nothing to the " .. backend.said .. " backend once the AI refuses", function()
			Fixture.with(function(_, world)
				run(world, backend.value)
				world.on_admit = function(count) if count >= 3 then world.admitted = false end end
				world.captures[1].done("image", "PNG")
				helpers.assert_eq(#world.vision, 0)
				helpers.assert_eq(world.closed[1], 11)
			end)
		end)
	end

	helpers.it("posts nothing when another request takes over during the dispatch admission", function()
		Fixture.with(function(_, world)
			run(world)
			world.on_admit = function(count) if count == 3 then world.revision = 99 end end
			world.captures[1].done("image", "PNG")
			helpers.assert_eq(#world.vision, 0)
			helpers.assert_eq(world.closed[1], 11)
		end)
	end)

	helpers.it("tells the backend to stop once the surface belongs to another request", function()
		Fixture.with(function(_, world)
			captured(world)
			world.revision = 99
			helpers.assert_eq(world.vision[1].check(), false)
		end)
	end)
end)

helpers.describe("screen answer transcription failures", function()
	helpers.it("fails an answer without the screen block, giving its length only", function()
		Fixture.with(function(Screen, world)
			captured(world)
			world.vision[1].on_text("nothing")
			noticed(world, "llm.vision.read_failed")
			helpers.assert_eq(world.closed[1], 11)
			helpers.assert_eq(#world.chats, 0)
			logged(world, "warn", "holds no " .. Screen.config().screen_tag .. " block (7 char(s))")
		end)
	end)

	helpers.it("closes quietly on a cancelled request", function()
		Fixture.with(function(_, world)
			captured(world)
			world.vision[1].on_fail("cancelled")
			helpers.assert_eq(world.closed[1], 11)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(LogFixture.count(world.logs, "warn"), 0)
		end)
	end)

	helpers.it("reports a backend that gave no answer", function()
		Fixture.with(function(_, world)
			captured(world)
			world.vision[1].on_fail("timeout")
			noticed(world, "llm.vision.read_failed")
			logged(world, "warn", "the vision model gave no answer (timeout)")
			helpers.assert_eq(#world.offers, 0)
		end)
	end)
end)

helpers.describe("screen answer failed surface and missing model", function()
	helpers.it("shows nothing when the failed surface cannot be closed or was replaced at once", function()
		for _, setup in ipairs({
			function(world) world.close_refused = true end,
			function(world) world.on_close = function() world.revision = 99 end end,
		}) do
			Fixture.with(function(_, world)
				setup(world)
				captured(world)
				world.vision[1].on_fail("timeout")
				helpers.assert_eq(#world.closed, 1)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("leaves a successor's surface alone when a late failure or answer arrives", function()
		for _, late in ipairs({
			function(post) post.on_fail("timeout") end,
			function(post) post.on_text("SCREEN: old") end,
		}) do
			Fixture.with(function(_, world)
				captured(world)
				world.revision = 99
				late(world.vision[1])
				helpers.assert_eq(#world.closed, 0)
				helpers.assert_eq(#world.chats, 0)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("offers the missing local model, valid while nothing else happened", function()
		Fixture.with(function(Screen, world)
			captured(world, "local|llava:7b")
			world.vision[1].on_fail("model_missing", { model = "llava:7b" })
			helpers.assert_eq(world.closed[1], 11)
			helpers.assert_eq(#world.notices, 0, "the offer replaces the vague failure")
			helpers.assert_eq(world.offers[1].model, "llava:7b")
			logged(world, "warn", "does not hold model llava:7b")
			local current = world.offers[1].context.current
			helpers.assert_true(current())
			world.enabled = false
			helpers.assert_eq(current(), false)
			world.enabled = true
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return true end }
			helpers.assert_eq(current(), false, "a paused script takes no consent")
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return false end }
			helpers.assert_true(current())
			world.revision = 99
			helpers.assert_eq(current(), false)
			world.revision = 12
			Screen.reset()
			helpers.assert_eq(current(), false)
		end)
	end)

	helpers.it("offers nothing when the surface cannot be closed", function()
		Fixture.with(function(_, world)
			world.close_refused = true
			captured(world)
			world.vision[1].on_fail("model_missing", { model = "llava:7b" })
			helpers.assert_eq(#world.offers, 0)
		end)
	end)
end)
