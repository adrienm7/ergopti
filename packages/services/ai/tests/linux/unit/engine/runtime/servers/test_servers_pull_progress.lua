--- tests/unit/ai/engine/runtime/servers/test_servers_pull_progress.lua

--- ==============================================================================
--- MODULE: Ollama Pull Progress Tests
--- DESCRIPTION:
--- Proves what the window and the percentage observer receive from a streamed pull,
--- and which frames are refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.model_pull_world")
local run = World.run
local text = World.text
local ORIGIN = World.ORIGIN
local MIB = World.MIB

--- Starts a pull whose consent holds for a set number of further questions.
local function limited(world)
	local left = 99
	world.start(nil, function() left = left - 1; return left >= 0 end)
	return function(count) left = count end
end

helpers.describe("Ollama pull progress", function()
	helpers.it("each drawn frame names the session, percentage, wording, status and whole bytes", function()
		run(function(_, world)
			world.start()
			world.frame({ status = "pulling", digest = "a", completed = 50.5, total = 200 })
			world.frame({ status = 4 })
			world.frame({ digest = "b", completed = 0, total = 0.9 })
			helpers.assert_eq(world.window.updates[1], { 11, 25.25, text("ollama.downloading"), "pulling", { done = 50, total = 200 } })
			helpers.assert_eq(#world.window.updates, 3)
			helpers.assert_eq(select("#", unpack(world.window.updates[2])) >= 3, true)
			helpers.assert_nil(world.window.updates[2][2])
			helpers.assert_eq(world.window.updates[2][3], text("ollama.downloading"))
			helpers.assert_nil(world.window.updates[2][4], "a status that is no text is not shown")
			helpers.assert_nil(world.window.updates[2][5])
			helpers.assert_eq(world.window.updates[3][2], 25.25, "a new layer never takes the bar back")
			helpers.assert_eq(world.window.updates[3][5], { done = 50, total = 200 })
		end)
	end)

	helpers.it("counters outside their range draw no percentage", function()
		run(function(_, world)
			world.start()
			local frames = { { completed = -1, total = 10 }, { completed = 1, total = 0 }, { completed = 1 }, { total = 10 },
				'{"completed":1,"total":1e999}', '{"completed":1e999,"total":10}' }
			for _, frame in ipairs(frames) do world.frame(frame) end
			for index = 1, #frames do helpers.assert_nil(world.window.updates[index][2], "frame " .. index) end
			world.frame({ completed = 0, total = 1 })
			helpers.assert_eq(world.window.updates[#frames + 1][2], 0)
			world.frame({ completed = 30, total = 10 })
			helpers.assert_eq(world.window.updates[#frames + 2][2], 100, "a layer never counts more than its size")
			helpers.assert_eq(world.window.updates[#frames + 2][5], { done = 10, total = 10 })
		end)
	end)

	helpers.it("frames without a digest share one layer and never collide with a digest", function()
		run(function(_, world)
			world.start()
			world.frame({ completed = 10, total = 100 })
			world.frame({ digest = 7, completed = 40, total = 100 })
			helpers.assert_eq(world.window.updates[2][2], 40)
			world.frame({ digest = "a", completed = 100, total = 100 })
			helpers.assert_eq(world.window.updates[3][2], 70)
		end)
	end)

	helpers.it("malformed frames are reported and skipped, blank ones are silent", function()
		run(function(_, world)
			world.start()
			world.frame("")
			world.frame("\r")
			helpers.assert_eq(world.logged("warn", "malformed"), 0)
			world.frame("{")
			world.frame("3")
			helpers.assert_eq(world.logged("warn", "malformed"), 2)
			helpers.assert_eq(#world.window.updates, 0)
			world.transport.starts[1].on_chunk(7)
			world.frame('{"error":"","status":"success"}\n{"error":3}')
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1], { 11, true, text("download_window.done_success") })
		end)
	end)
end)

helpers.describe("Ollama pull progress (2)", function()
	helpers.it("a success line, the transport and a clean stream are all required", function()
		local cases = {
			{ frame = { status = "pulling" }, result = { ok = true } },
			{ frame = { status = "success" }, result = { ok = false } },
			{ frame = { status = "success" }, result = "done" },
			{ frame = '{"status":"success"}\n{"error":"boom"}', result = { ok = true } },
			{ frame = '{"status":"success"}\n' .. string.rep("x", MIB + 1), result = { ok = true } },
		}
		for index, case in ipairs(cases) do
			run(function(_, world)
				local done = {}
				world.start(function(...) done[#done + 1] = { ... } end)
				world.frame(case.frame)
				world.done(case.result)
				helpers.assert_eq(done, { { false, "qwen:2b" } }, "case " .. index)
				helpers.assert_eq(world.window.completions[1][3], text("menu.llm.download_failed"))
			end)
		end
	end)

	helpers.it("only a refused transport hands its own receipt to the window", function()
		run(function(_, world)
			world.start()
			world.done({ ok = false, failure_receipt = { code = 7 } })
			helpers.assert_eq(world.window.completions[1][4], { code = 7 })
		end)
		run(function(_, world)
			world.start()
			world.done({ ok = true, failure_receipt = { code = 7 } })
			helpers.assert_eq(world.window.completions[1][2], false, "no success line")
			helpers.assert_nil(world.window.completions[1][4])
		end)
	end)

	helpers.it("a last line without its newline still counts, at its exact bound", function()
		run(function(_, world)
			world.start()
			world.transport.starts[1].on_chunk('{"status":"success"}')
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], true)
		end)
		run(function(_, world)
			world.start()
			local line = '{"status":"success"}'
			world.transport.starts[1].on_chunk(line .. string.rep(" ", MIB - #line))
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], true, "one MiB is admitted")
			helpers.assert_eq(world.logged("warn", "oversized"), 0)
		end)
	end)

	helpers.it("oversized frames are reported once however many there are", function()
		run(function(_, world)
			world.start()
			for _ = 1, 2 do world.frame(string.rep("x", MIB + 2)) end
			helpers.assert_eq(world.logged("warn", "oversized"), 1)
			world.transport.starts[1].on_chunk(string.rep("x", MIB) .. "\r")
			world.done({ ok = true })
			helpers.assert_eq(world.logged("warn", "oversized"), 1)
		end)
		run(function(_, world)
			world.start()
			world.transport.starts[1].on_chunk(string.rep("x", MIB) .. "\r")
			world.done({ ok = true })
			helpers.assert_eq(world.logged("warn", "oversized"), 1)
		end)
	end)
end)

helpers.describe("Ollama pull progress (3)", function()
	helpers.it("an oversized last line hides a possible error, and is reported once per pull", function()
		run(function(_, world)
			world.start()
			world.frame({ status = "success" })
			world.transport.starts[1].on_chunk(string.rep("x", MIB) .. "\r")
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], false)
		end)
		run(function(_, world)
			world.start()
			world.frame({ error = "digest mismatch" })
			world.transport.starts[1].on_chunk(string.rep("x", MIB) .. "\r")
			world.done({ ok = true })
			world.frame(string.rep("x", MIB + 2))
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.logged("warn", "oversized"), 1)
		end)
	end)

	helpers.it("an oversized frame is dropped to its newline, with what preceded it", function()
		run(function(_, world)
			world.start()
			local stream = world.transport.starts[1].on_chunk
			stream("begun")
			stream(string.rep("x", MIB))
			stream('{"completed":1,"total":4}\n')
			helpers.assert_eq(#world.window.updates, 0, "still the oversized frame")
			world.frame({ completed = 2, total = 4 })
			helpers.assert_eq(#world.window.updates, 1)
			helpers.assert_eq(world.window.updates[1][2], 50)
			helpers.assert_eq(world.logged("warn", "malformed"), 0)
		end)
	end)

	helpers.it("a newline or a carriage return may arrive alone", function()
		run(function(_, world)
			world.start()
			local stream, line = world.transport.starts[1].on_chunk, '{"status":"success"}'
			stream('{"completed":1,"total":4}')
			stream("\n")
			stream(line .. string.rep(" ", MIB - #line))
			stream("\r")
			stream("\n")
			helpers.assert_eq(world.window.updates[1][2], 25)
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], true)
			helpers.assert_eq(world.logged("warn", ""), 0)
		end)
	end)

	helpers.it("a cancellation from the drawn frame stops the rest of its chunk", function()
		run(function(Download, world)
			world.transport.owned_http.settled = false
			world.update = function(original, ...) Download.cancel(); return original(...) end
			world.start()
			world.transport.starts[1].on_chunk('{"completed":1,"total":4}\n{\n{"completed":2,"total":4}\n')
			helpers.assert_eq(#world.window.updates, 1)
			helpers.assert_eq(world.logged("warn", "malformed"), 0, "the rest is not even read")
		end)
	end)
end)

helpers.describe("Ollama pull progress (4)", function()
	helpers.it("a consent withdrawn at any moment of a frame draws nothing", function()
		-- The transport asks first, then the chunk, then the frame about to be drawn.
		for count = 0, 3 do
			run(function(Download, world)
				local told = {}
				Download.set_progress_listener(function(...) told[#told + 1] = { ... } end)
				limited(world)(count)
				world.frame({ completed = 1, total = 4 })
				helpers.assert_eq(#world.window.updates, count == 3 and 1 or 0)
				helpers.assert_eq(#told, count == 3 and 1 or 0)
			end)
		end
	end)

	helpers.it("a stream or an ending refused by its consent is not read", function()
		run(function(_, world)
			limited(world)(1)
			world.frame("{")
			helpers.assert_eq(world.logged("warn", "malformed"), 0)
		end)
		run(function(_, world)
			local allow = limited(world)
			world.transport.starts[1].on_chunk("{")
			world.transport.owned_http.settled = false
			allow(1)
			world.done({ ok = true })
			helpers.assert_eq(world.logged("warn", "malformed"), 0)
			helpers.assert_eq(#world.window.completions, 0)
		end)
	end)

	helpers.it("a consent withdrawn as the pull ends cancels it instead of publishing", function()
		run(function(Download, world)
			local allow = limited(world)
			world.transport.owned_http.settled = false
			allow(2)
			world.done({ ok = false })
			helpers.assert_eq(#world.window.completions, 0, "its transport still closes")
			helpers.assert_eq(Download.is_active(), true)
			world.transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(world.window.completions[1][3], text("ollama.download_cancelled"))
		end)
	end)
end)

helpers.describe("Ollama pull percentage observer", function()
	helpers.it("only a function or nil may observe, and nil stops the reports", function()
		run(function(Download, world)
			helpers.assert_eq(pcall(Download.set_progress_listener, true), false)
			local told = 0
			Download.set_progress_listener(function() told = told + 1 end)
			world.start()
			world.frame({ completed = 1, total = 4 })
			Download.set_progress_listener(nil)
			world.frame({ completed = 2, total = 4 })
			helpers.assert_eq(told, 1)
			helpers.assert_eq(#world.window.updates, 2)
		end)
	end)

	helpers.it("each pull tells its own end, even after another ended the same way", function()
		run(function(Download, world)
			local told = {}
			Download.set_progress_listener(function(tag, percent) told[#told + 1] = tag .. "=" .. tostring(percent) end)
			world.start()
			world.done({ ok = false })
			Download.start(ORIGIN, "other:2b", "Other")
			world.done({ ok = false })
			helpers.assert_eq(told, { "qwen:2b=nil", "other:2b=nil" })
		end)
	end)

	helpers.it("a raising observer or completion callback is reported and the pull still ends", function()
		run(function(Download, world)
			Download.set_progress_listener(function() error("page closed") end)
			world.start(function() error("menu gone") end)
			world.frame({ completed = 1, total = 4 })
			helpers.assert_eq(#world.window.updates, 1)
			helpers.assert_eq(world.logged("error", "page closed"), 1)
			world.done({ ok = false })
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.logged("error", "menu gone"), 1)
			helpers.assert_eq(Download.is_active(), false)
		end)
		run(function(Download, world)
			Download.set_progress_listener(function() end)
			world.start(function() end)
			world.done({ ok = false })
			helpers.assert_eq(world.logged("error", "raised"), 0)
		end)
	end)

	helpers.it("a consent the completion window withdrew silences the completion callback", function()
		run(function(_, world)
			local allowed, done = true, 0
			world.window.during_complete = function() allowed = false end
			world.start(function() done = done + 1 end, function() return allowed end)
			world.done({ ok = false })
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(done, 0)
		end)
	end)
end)
