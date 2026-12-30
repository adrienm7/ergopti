--- tests/unit/platform/system/adapters/vision/test_worker_requests.lua

--- ==============================================================================
--- MODULE: Screen Vision Worker Tests
--- DESCRIPTION:
--- One request is one private child of the launcher with a deadline, answered
--- exactly once; each way it can fail has its own reason and one error line.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")
local Vision = require("tests.support.platform.system_vision")

local FAILED = { "error " .. Vision.MODULE }
local UNAVAILABLE, UNREADABLE = "capture_unavailable", "ocr_failed"

--- Runs body after one recognition was asked of a worker.
local function with_request(changes, body)
	Vision.with_started(changes, function(service, state, reported)
		local callback, answers = Vision.collector()
		service.recognize_file("/tmp/a.png", { layout = "block" }, callback)
		body(state, answers, reported)
	end)
end

helpers.describe("vision worker: one request", function()
	helpers.it("is one private child of the launcher, with its identity and a deadline", function()
		with_request({}, function(state, answers, reported)
			local child = state.spawned[1]
			helpers.assert_eq(#state.spawned, 1, "one child")
			helpers.assert_eq({ child.executable, child.arguments, child.environment },
				{ Vision.WORKER, { "--screen-vision" }, { IDENTITY = "7" } }, "the launcher's headless worker")
			helpers.assert_eq(child.private, true, "its output stays out of the logs")
			helpers.assert_nil(child.on_chunk, "it answers in one piece")
			helpers.assert_eq(state.requests, { { op = "ocr", source = "/tmp/a.png", ocr = { layout = "block" } } }, "the request")
			helpers.assert_eq(state.starts, 1, "started once")
			helpers.assert_eq(state.deadline.delay, 10, "the registry's ten seconds")
			state.answer({ ok = true, words = { { text = "Allow" } } })
			helpers.assert_eq(answers, { { { { text = "Allow" } } } }, "its answer")
			helpers.assert_true(rawequal(state.cancelled[1], state.deadline), "the deadline is lifted")
			helpers.assert_eq(reported(), {}, "nothing to report")
		end)
	end)

	helpers.it("is answered once, whatever comes later", function()
		with_request({}, function(state, answers, reported)
			state.answer({ ok = true, words = {} })
			state.deadline.fire()
			state.answer({ ok = true, words = {} })
			helpers.assert_eq(#answers, 1, "one answer")
			helpers.assert_eq(state.terminated, 0, "a finished child is left alone")
			helpers.assert_eq(reported(), {}, "a late deadline is no incident")
		end)
	end)

	helpers.it("is stopped at its deadline", function()
		with_request({}, function(state, answers, reported)
			state.deadline.fire()
			helpers.assert_eq(answers, { { nil, "ocr_timeout" } }, "the caller is told")
			helpers.assert_eq(state.terminated, 1, "the child is stopped")
			helpers.assert_eq(reported(), FAILED, "the timeout is reported")
			state.answer("", 15)
			helpers.assert_eq(#answers, 1, "the stopped child's exit is no second answer")
		end)
	end)

	helpers.it("survives a caller that raises", function()
		Vision.with_started({}, function(service, state, reported)
			service.recognize_file("/tmp/a.png", {}, World.raises)
			state.answer({ ok = true, words = {} })
			local lines, text = reported()
			helpers.assert_eq(lines, FAILED, "the failure is reported")
			helpers.assert_contains(text, "native refusal", "with its reason")
		end)
	end)
end)

helpers.describe("vision worker: a child that fails", function()
	helpers.it("gives the reason of each unusable answer", function()
		local cases = {
			{ { ok = true }, 1, UNREADABLE, FAILED, "an exit with an error" }, { "", 0, UNREADABLE, FAILED, "no output" },
			{ "ready", 0, UNREADABLE, FAILED, "output that is no JSON" }, { "7", 0, UNREADABLE, FAILED, "a bare number" },
			{ { ok = false, reason = "capture_permission_missing" }, 0, "capture_permission_missing", {}, "a refusal" },
			{ { ok = false }, 0, UNREADABLE, {}, "a refusal without a reason" },
			{ { ok = false, reason = 7 }, 0, UNREADABLE, {}, "a reason that is a number" },
			{ { reason = "capture_failed" }, 0, "capture_failed", {}, "an answer that is not confirmed" },
		}
		for _, case in ipairs(cases) do
			with_request({}, function(state, answers, reported)
				state.answer(case[1], case[2])
				helpers.assert_eq(answers, { { nil, case[3] } }, case[5])
				helpers.assert_eq(reported(), case[4], case[5] .. ": reported lines")
				helpers.assert_eq(#state.cancelled, 1, case[5] .. ": the deadline is lifted")
			end)
		end
	end)

	helpers.it("is never started without its executable, and says why", function()
		local cases = {
			{ function() return nil, "no bundle" end, "no bundle" }, { function() return "", "empty path" end, "empty path" },
			{ function() return 7, "not a path" end, "not a path" }, { World.raises, "native refusal" },
		}
		for _, case in ipairs(cases) do
			with_request({ resolve = case[1] }, function(state, answers, reported)
				helpers.assert_eq(answers, { { nil, UNAVAILABLE } }, case[2])
				helpers.assert_eq(#state.spawned, 0, "no child")
				local lines, text = reported()
				helpers.assert_eq(lines, FAILED, "one error line")
				helpers.assert_contains(text, case[2], "with the reason")
			end)
		end
	end)

	helpers.it("is unavailable when it cannot be built, fed or started", function()
		for index, changes in ipairs({ { no_task = true }, { input_answer = false }, { start_answer = false } }) do
			with_request(changes, function(state, answers, reported)
				helpers.assert_eq(answers, { { nil, UNAVAILABLE } }, "the caller is told once")
				helpers.assert_eq(reported(), FAILED, "one error line")
				helpers.assert_eq(state.starts, index == 3 and 1 or 0, "only a fed child is started")
				helpers.assert_eq(#state.cancelled, index == 3 and 1 or 0, "no deadline is left behind")
			end)
		end
	end)
end)

helpers.describe("vision worker: an injected runner", function()
	helpers.it("replaces the child and answers once too", function()
		Vision.with_service({}, function(service, state)
			local asked
			service.init({ cache_dir = Vision.CACHE, runner = function(request, answer)
				asked = request
				answer({ ok = true, words = {} })
				answer(nil, "late")
			end })
			local callback, answers = Vision.collector()
			service.recognize_file("/tmp/a.png", {}, callback)
			helpers.assert_eq(asked.op, "ocr", "the runner receives the request")
			helpers.assert_eq(answers, { { {} } }, "one answer")
			helpers.assert_eq(#state.spawned, 0, "no child")
		end)
	end)
end)
