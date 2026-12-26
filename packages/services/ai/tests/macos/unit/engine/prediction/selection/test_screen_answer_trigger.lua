--- tests/unit/ai/engine/prediction/selection/test_screen_answer_trigger.lua

--- ==============================================================================
--- MODULE: Screen Answer Trigger (macOS)
--- DESCRIPTION:
--- What ai/engine/prediction/screen_answer.lua checks before it captures
--- anything (arguments, vision.json, backend, model, screen), what it asks the
--- capture for, and each refusal's notice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agt_screen_fixture")
local json = require("core.text.engine.json")
local run, logged, text_of = Fixture.run, Fixture.logged, Fixture.text_of

--- Returns vision.json changed by `edit`.
local function config_with(edit)
	local config = json.decode(Fixture.real_config())
	edit(config)
	return json.encode(config)
end

--- Asserts the only notice shown.
local function noticed(world, key)
	helpers.assert_eq(#world.notices, 1)
	helpers.assert_eq(world.notices[1].content, text_of(key))
	helpers.assert_eq(world.notices[1].flags[1], true)
	helpers.assert_eq(world.notices[1].flags[2], true)
end

--- Asserts a call raises a message holding a fragment.
local function raises(fragment, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "expected an error holding " .. fragment)
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil, tostring(err))
end

helpers.describe("screen answer vision.json", function()
	helpers.it("is read on first use only", function()
		Fixture.with(function(Screen, world)
			helpers.assert_eq(world.file_reads, 0)
			helpers.assert_true(Screen.config() == Screen.config())
			helpers.assert_eq(world.file_reads, 1)
		end)
	end)

	helpers.it("raises when it is missing or not JSON", function()
		Fixture.with(function(Screen, world)
			world.config_text = false
			raises("vision.json is unreadable", Screen.config)
			world.config_text = "{ broken"
			raises("vision.json is not valid JSON: ", Screen.config)
		end)
	end)

	helpers.it("names the field of the wrong type", function()
		for kind, fields in pairs({
			string = { "screen_tag", "answer_tag", "image_mime", "read_prompt" },
			number = { "max_image_edge", "read_max_tokens", "answer_max_tokens" },
			table = { "default_models", "answers", "error_answers" },
		}) do
			for _, field in ipairs(fields) do
				Fixture.with(function(Screen, world)
					world.config_text = config_with(function(config) config[field] = true end)
					raises("field '" .. field .. "' must be a " .. kind, Screen.config)
				end)
			end
		end
	end)

	helpers.it("requires answers, each with an id and a prompt", function()
		for _, set in ipairs({ "answers", "error_answers" }) do
			Fixture.with(function(Screen, world)
				world.config_text = config_with(function(config) config[set] = json.array({}) end)
				raises("lists no answer in '" .. set .. "'", Screen.config)
			end)
			for _, entry in ipairs({ "text", { prompt = "p" }, { id = "i" } }) do
				Fixture.with(function(Screen, world)
					world.config_text = config_with(function(config) config[set][2] = entry end)
					raises(set .. " entry 2 needs an id and a prompt", Screen.config)
				end)
			end
		end
	end)
end)

helpers.describe("screen answer refusals before a capture", function()
	helpers.it("rejects an unknown mode or answer set", function()
		Fixture.with(function(Screen, world)
			raises("mode must be", Screen.run, "local", "window", nil, Screen.ANSWERS_SCREEN)
			raises("answers must be", Screen.run, "local", Screen.MODE_FULL, nil, "replies")
			helpers.assert_eq(#world.labels, 0)
		end)
	end)

	helpers.it("captures nothing when the engine refuses", function()
		Fixture.with(function(_, world)
			world.admitted = false
			helpers.assert_eq(run(world), false)
			helpers.assert_eq(world.labels[1], "Screen reading")
			helpers.assert_eq(#world.captures, 0)
			world.engine.admit_answer_request = nil
			helpers.assert_eq(run(world), false)
			logged(world, "error", "'ai.engine.prediction.engine.admit_answer_request' is unavailable")
		end)
	end)

	helpers.it("refuses an invalid parameter", function()
		Fixture.with(function(_, world)
			helpers.assert_eq(run(world, "Not A Backend"), false)
			logged(world, "warn", "invalid vision parameter 'Not A Backend' (invalid backend id)")
			helpers.assert_eq(#world.captures, 0)
		end)
	end)

	helpers.it("says a backend without a default model needs one", function()
		Fixture.with(function(_, world)
			helpers.assert_eq(run(world, "unknown_cloud"), false)
			noticed(world, "llm.vision.no_model")
			logged(world, "info", "backend 'unknown_cloud' has no default vision model")
			helpers.assert_eq(#world.captures, 0)
		end)
	end)
end)

helpers.describe("screen answer backend, screen and capture refusals", function()
	helpers.it("refuses a provider that cannot take an image", function()
		Fixture.with(function(_, world)
			world.provider_ready = false
			helpers.assert_eq(run(world, "openai"), false)
			helpers.assert_eq(world.asked_provider, "openai")
			noticed(world, "llm.vision.read_failed")
			logged(world, "warn", "provider 'openai' cannot take a vision request (no_key)")
			helpers.assert_eq(#world.captures, 0)
		end)
	end)

	helpers.it("refuses a remote backend that offers no provider status", function()
		Fixture.with(function(_, world)
			world.remote.vision_provider_status = nil
			helpers.assert_eq(run(world, "openai"), false)
			noticed(world, "llm.vision.read_failed")
			logged(world, "error", "vision_provider_status' is unavailable")
		end)
	end)

	helpers.it("captures a drawn region, or the pointer's whole screen in whole pixels", function()
		Fixture.with(function(Screen, world)
			helpers.assert_eq(run(world), true)
			helpers.assert_eq(table.concat(world.captures[1].flags, " "), "-i")
			helpers.assert_eq(world.captures[1].parent, "tap_5")
			helpers.assert_eq(world.captures[1].max_edge, Screen.config().max_image_edge)
			helpers.assert_eq(Screen.run("local", Screen.MODE_FULL, nil, Screen.ANSWERS_SCREEN), true)
			helpers.assert_eq(table.concat(world.captures[2].flags, " "), "-R 1,2,1440,900")
			logged(world, "info", "Screen reading 1 started (region, answers, backend 'local', model "
				.. Screen.config().default_models["local"] .. ").")
			logged(world, "info", "Screen reading 2 started (full, answers, ")
		end)
	end)

	helpers.it("refuses a screen it cannot measure", function()
		Fixture.with(function(Screen, world)
			world.frame = nil
			helpers.assert_eq(Screen.run("local", Screen.MODE_FULL, nil, Screen.ANSWERS_SCREEN), false)
			noticed(world, "llm.vision.capture_failed")
			logged(world, "error", "screen under the pointer cannot be read")
			helpers.assert_eq(#world.captures, 0)
		end)
	end)

	helpers.it("reports a screenshot that could not start, or no capture at all", function()
		Fixture.with(function(_, world)
			world.capture_accepted = false
			helpers.assert_eq(run(world), false)
			noticed(world, "llm.vision.capture_failed")
			logged(world, "warn", "screenshot could not start")
			world.capture.capture_image = nil
			helpers.assert_eq(run(world), false)
			logged(world, "error", "capture_image' is unavailable")
			helpers.assert_eq(#world.notices, 1)
		end)
	end)

	helpers.it("warns when a notice cannot be shown", function()
		for _, breakage in ipairs({
			function(world) world.tooltip_result = false end,
			function(world) world.tooltip.show = function() error("no canvas") end end,
			function(world) world.tooltip.show = nil end,
		}) do
			Fixture.with(function(_, world)
				breakage(world)
				run(world, "unknown_cloud")
				logged(world, "warn", "Screen reading notice 'llm.vision.no_model' was not shown")
			end)
		end
	end)
end)
