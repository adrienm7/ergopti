--- tests/unit/platform/system/adapters/vision/test_service_lifecycle.lua

--- ==============================================================================
--- MODULE: Screen Vision Lifecycle Tests
--- DESCRIPTION:
--- The service starts once on a private folder it can use, sweeps what an
--- earlier run left there, keeps a bounded number of captures and refuses every
--- call while it is stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")
local Vision = require("tests.support.platform.system_vision")

local MODULE = Vision.MODULE
local STARTED = { "start " .. MODULE, "success " .. MODULE }
local IMAGE = { ok = true, width = 1, height = 1, scale = 1, frame = { x = 0, y = 0, width = 1, height = 1 } }

--- Takes one capture and answers its private path.
local function capture(service, state)
	local callback, answers = Vision.collector()
	service.capture_window(9, callback)
	state.answer(IMAGE)
	return answers[1][1].source
end

helpers.describe("vision service: starting", function()
	helpers.it("prepares its folder and reports the start", function()
		Vision.with_service({}, function(service, state, reported)
			helpers.assert_eq(service.init({ cache_dir = Vision.CACHE }), true, "started")
			helpers.assert_eq(state.ensured, Vision.CACHE .. "/", "the folder itself is created")
			helpers.assert_eq(state.listed, Vision.CACHE, "then swept")
			helpers.assert_eq(reported(), STARTED, "a start and its success, nothing swept")
		end)
	end)

	helpers.it("says what a start lacks, and can be started again", function()
		local cases = {
			{ {}, nil, "needs its private cache folder" }, { {}, {}, "needs its private cache folder" },
			{ {}, { cache_dir = "" }, "needs its private cache folder" }, { {}, { cache_dir = 7 }, "needs its private cache folder" },
			{ { ensure_answer = false }, { cache_dir = "/a" }, "cache folder cannot be created" },
			{ { fold = false }, { cache_dir = "/a" }, "text_fold.json is not valid JSON" },
			{ { fold = "{" }, { cache_dir = "/a" }, "text_fold.json is not valid JSON" },
		}
		for index = 1, #cases do
			local case = cases[index]
			Vision.with_service(case[1], function(service, state)
				local ok, message = pcall(service.init, case[2])
				helpers.assert_eq(ok, false, case[3])
				helpers.assert_contains(message, case[3], "the reason")
				state.ensure_answer, state.fold = true, '{"fold":{}}'
				helpers.assert_eq(service.init({ cache_dir = "/a" }), true, "a refused start leaves nothing behind")
				local again, second = pcall(service.init, { cache_dir = "/a" })
				helpers.assert_eq(again, false, "one start only")
				helpers.assert_contains(second, "already initialised", "the reason")
			end)
		end
	end)

	helpers.it("binds the folding table to the text targets", function()
		Vision.with_service({ fold = '{"fold":{"é":"e"}}' }, function(service)
			service.init({ cache_dir = Vision.CACHE })
			local words = { { text = "été", x = 1, y = 2, width = 3, height = 4, confidence = 1, line = "1" } }
			local hits = service.find_text(words, { { id = "summer", variants = { "ete" }, max_distance = 0 } })
			helpers.assert_eq(#hits, 1, "an accent is no difference")
			helpers.assert_eq(hits[1].id, "summer", "the target that was found")
		end)
	end)

	helpers.it("reports the sweep of a single capture too", function()
		Vision.with_service({ entries = { "capture-1700000000-3.png" } }, function(service, _, reported)
			service.init({ cache_dir = Vision.CACHE })
			helpers.assert_eq(reported(), { "start " .. MODULE, "info " .. MODULE, "success " .. MODULE })
		end)
	end)

	helpers.it("refreshes what works for a caller that waits for nothing", function()
		Vision.with_service({}, function(service, state, reported)
			service.init({ cache_dir = Vision.CACHE })
			service.refresh_availability()
			state.answer({ ok = true, capture = { ok = true }, ocr = { ok = false, reason = "no_ocr" } })
			helpers.assert_eq(service.availability().capture, { ok = true })
			helpers.assert_eq(service.availability().ocr, { ok = false, reason = "no_ocr" })
			for _, line in ipairs(reported()) do helpers.assert_eq(line:match("^error"), nil, "nobody is called for it") end
		end)
	end)

	helpers.it("deletes the captures of an earlier run and nothing else", function()
		local entries = { "capture-1700000000-3.png", "capture-1700000000-41.png", "capture-1700000000-5.png", "capture-x-3.png",
			"template.png", "capture-1-2.png.bak", "my-capture-1-2.png", "." }
		Vision.with_service({ entries = entries, undeletable = "/cache/vision/capture-1700000000-5.png" },
			function(service, state, reported)
				service.init({ cache_dir = Vision.CACHE })
				helpers.assert_eq(state.deleted, { "/cache/vision/" .. entries[1], "/cache/vision/" .. entries[2],
					"/cache/vision/" .. entries[3] }, "the captures alone")
				local lines, text = reported()
				helpers.assert_eq(lines, { "start " .. MODULE, "info " .. MODULE, "success " .. MODULE }, "the sweep is reported")
				helpers.assert_contains(text, "2 stale", "with the number really deleted")
			end)
	end)
end)

helpers.describe("vision service: stopped", function()
	local CALLS = { "refresh_availability", "availability", "new_capture_path", "capture_window", "capture_region", "match",
		"recognize_text", "recognize_file", "scan_window", "import_image", "find_text" }

	helpers.it("refuses every call before it starts and after it stops", function()
		Vision.with_service({}, function(service, state)
			local function assert_refused(moment)
				for _, name in ipairs(CALLS) do
					local ok, message = pcall(service[name])
					helpers.assert_eq(ok, false, name .. " " .. moment)
					helpers.assert_contains(message, "not initialised", name .. " says why")
				end
				helpers.assert_eq(#state.spawned, 0, "no child " .. moment)
			end
			assert_refused("before the start")
			service.init({ cache_dir = Vision.CACHE })
			service.stop()
			assert_refused("after the stop")
		end)
	end)

	helpers.it("stops once, and forgets what it knew", function()
		Vision.with_service({}, function(service, state, reported)
			service.stop()
			helpers.assert_eq(reported(), {}, "nothing to stop")
			service.init({ cache_dir = Vision.CACHE, runner = function(_, answer)
				answer({ ok = true, capture = { ok = true }, ocr = { ok = true } })
			end })
			service.refresh_availability()
			helpers.assert_eq(service.availability().ocr.ok, true, "known while it runs")
			reported()
			service.stop()
			helpers.assert_eq(reported(), { "info " .. MODULE }, "the stop is reported")
			service.init({ cache_dir = Vision.CACHE })
			helpers.assert_eq(service.availability().ocr.ok, false, "unknown after a new start")
			service.refresh_availability()
			helpers.assert_eq(#state.spawned, 1, "the injected runner is gone too")
		end)
	end)
end)

helpers.describe("vision service: the captures it keeps", function()
	helpers.it("names each capture apart, in the folder it sweeps", function()
		Vision.with_started({}, function(service, state)
			local first, second = service.new_capture_path(), capture(service, state)
			helpers.assert_true(first:match("^/cache/vision/capture%-%d+%-1%.png$") ~= nil, "the first capture: " .. first)
			helpers.assert_true(second:match("^/cache/vision/capture%-%d+%-2%.png$") ~= nil, "the second capture: " .. second)
		end)
	end)

	helpers.it("deletes the oldest capture past the limit, never the caller's own", function()
		Vision.with_started({}, function(service, state)
			local own, taken = service.new_capture_path(), {}
			for index = 1, World.real_timings().count("screen_vision", "capture_keep_requests") do
				taken[index] = capture(service, state)
			end
			helpers.assert_eq(state.deleted, {}, "the limit itself is kept")
			capture(service, state)
			helpers.assert_eq(state.deleted, { taken[1] }, "one more takes the oldest away")
			helpers.assert_true(taken[1] ~= own, "the caller's file is the caller's")
		end)
	end)

	helpers.it("deletes what is left at a stop, once", function()
		Vision.with_started({}, function(service, state)
			local kept = { capture(service, state), capture(service, state) }
			service.stop()
			helpers.assert_eq(state.deleted, kept, "both captures")
			service.init({ cache_dir = Vision.CACHE })
			service.stop()
			helpers.assert_eq(state.deleted, kept, "nothing of the earlier run is deleted again")
		end)
	end)

	helpers.it("keeps no file for a refused capture", function()
		Vision.with_started({}, function(service, state)
			for _, name in ipairs({ "capture_window", "capture_region" }) do
				local callback, answers = Vision.collector()
				service[name]({}, callback)
				state.answer({ ok = false, reason = "capture_failed" })
				helpers.assert_eq(answers, { { nil, "capture_failed" } }, name .. " is refused")
			end
			service.stop()
			helpers.assert_eq(state.deleted, {}, "there is no file to delete")
		end)
	end)
end)
