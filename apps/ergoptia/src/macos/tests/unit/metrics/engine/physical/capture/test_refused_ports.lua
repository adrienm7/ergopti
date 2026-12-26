--- tests/unit/metrics/engine/physical/capture/test_refused_ports.lua

--- What the capture owner refuses before any native work, and what it says about
--- an identity task, a clock or a start that did not deliver.
local helpers = require("tests.helpers")
local with_capture = require("tests.support.layouts.physical_capture_fixture").run

--- Initializes the owner and starts one session.
local function start(capture, controls)
	helpers.assert_eq(capture.init(controls.dependencies), true)
	return capture.start(controls.options)
end

--- Makes every spawned task complete successfully and settle as soon as it starts.
local function answer_at_once(controls, observed)
	controls.on_spawn = function(task)
		if #observed.tasks > 2 then return end
		function task.start()
			task.started, task.state = true, "running"
			local identity = #observed.tasks == 1
			if identity then task.done(0) else task.done(0, "clock\n", "") end
			if task.settle then task.settle() end
			return true
		end
	end
end

helpers.describe("physical capture owner admission of its inputs", function()
	helpers.it("refuses a batch or frame limit that is not a positive whole number", function()
		for _, name in ipairs({ "batch_limit", "frame_limit" }) do
			for _, value in ipairs({ 0, -1, 1.5, "8" }) do
				with_capture(function(capture, observed, controls)
					capture.init(controls.dependencies)
					controls.options[name] = value
					local ok, failure = pcall(capture.start, controls.options)
					helpers.assert_eq(ok, false, name .. " " .. tostring(value))
					helpers.assert_true(tostring(failure):find(name, 1, true) ~= nil, tostring(failure))
					helpers.assert_eq(#observed.spawns, 0)
					helpers.assert_eq(controls.mode.credit_source(), "legacy")
				end)
			end
		end
	end)

	helpers.it("refuses a media capability missing any of its ports", function()
		for _, missing in ipairs({ "resolve", "is_known", "emit", "emit_release" }) do
			with_capture(function(capture, _, controls)
				local media = { resolve = print, is_known = print, emit = print, emit_release = print }
				media[missing] = nil
				controls.dependencies.media = media
				local ok, failure = pcall(capture.init, controls.dependencies)
				helpers.assert_eq(ok, false, missing)
				helpers.assert_true(tostring(failure):find(missing, 1, true) ~= nil, tostring(failure))
				helpers.assert_eq(capture.status().state, "uninitialized")
			end)
		end
	end)

	helpers.it("answers a start whose native tasks finish synchronously", function()
		with_capture(function(capture, observed, controls)
			answer_at_once(controls, observed)
			helpers.assert_eq(start(capture, controls), true)
			helpers.assert_eq(capture.status().state, "opening")
		end)
	end)
end)

helpers.describe("physical capture refused accounting selection", function()
	helpers.it("does not announce a stopped session when nothing was stopped", function()
		with_capture(function(capture, observed, controls)
			local messages = {}
			require("core.logger.engine.logger").success = function(_, message) messages[#messages + 1] = message end
			capture.init(controls.dependencies)
			controls.mode.select_stream = function() return false end
			helpers.assert_eq(capture.start(controls.options), false)
			helpers.assert_eq(#observed.spawns, 0)
			helpers.assert_eq(capture.status().state, "idle")
			for _, message in ipairs(messages) do
				helpers.assert_true(message:find("session stopped", 1, true) == nil, message)
			end
			helpers.assert_eq(#messages, 1, "only the initialization succeeded")
		end)
	end)
end)

helpers.describe("physical capture identity and clock refusals", function()
	helpers.it("names an identity task that settled without any verdict", function()
		with_capture(function(capture, observed, controls)
			start(capture, controls)
			observed.tasks[1].settle()
			helpers.assert_eq(capture.status().reason, "identity_verification_incomplete")
		end)
	end)

	helpers.it("terminates a clock task that refused to start", function()
		with_capture(function(capture, observed, controls)
			controls.on_spawn = function(task)
				if #observed.tasks == 2 then function task.start() return false end end
			end
			start(capture, controls)
			controls.verified()
			helpers.assert_eq(capture.status().reason, "clock_start_refused")
			helpers.assert_eq(observed.tasks[2].stops, 1)
		end)
	end)

	helpers.it("refuses a clock receipt longer than the accepted size even if it parses", function()
		with_capture(function(capture, observed, controls)
			local long = string.rep(" ", 1025)
			controls.frames[long] = controls.frames.clock
			start(capture, controls)
			controls.verified()
			observed.tasks[2].done(0, long, "")
			observed.tasks[2].settle()
			helpers.assert_eq(capture.status().reason, "invalid_clock")
			helpers.assert_eq(#observed.tasks, 2)
		end)
	end)

	helpers.it("publishes no failure for a start that raises after being stopped", function()
		with_capture(function(capture, observed, controls)
			local verdicts = 0
			controls.dependencies.on_verdict = function() verdicts = verdicts + 1; return true end
			controls.on_spawn = function(task)
				function task.start() capture.stop(); error("start interrupted") end
			end
			start(capture, controls)
			helpers.assert_eq(verdicts, 0)
			helpers.assert_eq(observed.errors, {})
			local state = capture.status().state
			helpers.assert_true(state == "stopping" or state == "stopped", state)
		end)
	end)

	helpers.it("waits for its verdict observer before a stop asked from inside it commits", function()
		with_capture(function(capture, observed, controls)
			local inside
			controls.dependencies.on_verdict = function()
				inside = { capture.stop() }
				inside.state = capture.status().state
				return true
			end
			start(capture, controls)
			observed.tasks[1].done(1)
			observed.tasks[1].settle()
			helpers.assert_eq(inside, { false, "pending", state = "stopping" })
			helpers.assert_eq(capture.status().state, "stopped")
		end)
	end)
end)
