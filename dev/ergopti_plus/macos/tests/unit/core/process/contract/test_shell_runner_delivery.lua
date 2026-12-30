--- tests/unit/core/process/contract/test_shell_runner_delivery.lua

--- ==============================================================================
--- MODULE: Spawned Program Delivery
--- DESCRIPTION:
--- What a caller receives of a spawned program: its chunks, its end and its exit
--- line, also when they come before the start is decided, twice, or too large.
---
--- WHY:
--- A chunk delivered after a stop writes into a request the user cancelled, and an
--- end that never comes leaves the feature waiting for good.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.shell_runner_world")

local boom = World.boom
local EXIT = "debug Process 'x' exited (status=%s, %d ms, 0 similar run(s) since the last line)."

--- The texts of each chunk delivered so far.
local function delivered(f)
	local texts = {}
	for index, chunk in ipairs(f.chunks) do texts[index] = chunk[1] end
	return texts
end

helpers.describe("shell runner: the end a caller receives", function()
	helpers.it("is whole, once, with its duration", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, f.on_done)
			f.now = 3e6
			handle.start()
			f.now = 10e6
			f.exit(3, "out", nil)
			f.exit(0, "again", "")
			helpers.assert_eq({ f.done, f.phases }, { { { 3, "out", n = 3 } }, { { "process.x", 7.0 } } })
			helpers.assert_eq(f.log(), { EXIT:format("3", 7), "warn Ignoring a completion callback for '/bin/x', already settled." })
		end)
	end)

	helpers.it("waits for the decision of a start it came in, and has no duration then", function()
		World.with(function(runner, f)
			local meanwhile
			f.on.start = function() f.now = 9e6; f.exit(0, "out", nil); meanwhile = #f.done; return true end
			helpers.assert_eq({ runner.spawn("/bin/x", {}, f.on_done).start(), meanwhile }, { true, 0 })
			helpers.assert_eq({ f.done, f.log() }, { { { 0, "out", n = 3 } }, { EXIT:format("0", 0) } })
		end)
	end)

	helpers.it("needs no callback, and stays silent for a private program", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, "text", nil, nil, true)
			handle.start()
			f.exit(0, "out", "")
			helpers.assert_eq({ handle.isSettled(), f.log(), f.phases }, { true, {}, {} })
			f.exit(0, "out", "")
			helpers.assert_eq(f.log(), { "error Private user program native operation refused." })
		end)
	end)

	helpers.it("is replaced by a refusal when the output is above the limit", function()
		local limit = World.OUTPUT_LIMIT
		for _, case in ipairs({ { limit - 1, 1, true }, { limit, 0, true }, { limit, 1, false }, { 0, limit + 1, false }, { limit + 1, 0, false } }) do
			World.with(function(runner, f)
				runner.spawn("/bin/x", {}, f.on_done).start()
				local out, err = string.rep("o", case[1]), string.rep("e", case[2])
				f.exit(0, out, err)
				helpers.assert_eq(f.done[1], case[3] and { 0, out, err, n = 3 } or { -1, "", "ShellRunner output limit exceeded.", n = 3 })
				helpers.assert_eq(f.log()[2], not case[3] and "error spawn(): captured output for '/bin/x' exceeded the " .. limit
					.. "-byte limit (" .. limit + 1 .. " bytes); consumer delivery was refused." or nil)
			end)
		end
		World.with(function(runner, f)
			runner.spawn("/bin/x", {}, f.on_done, f.on_chunk).start()
			f.exit(0, string.rep("o", limit + 1), "")
			helpers.assert_eq({ f.done[1][1], #f.log() }, { 0, 1 })
		end)
	end)
end)

helpers.describe("shell runner: a callback that raises", function()
	--- Runs a body with a crash reporter in place.
	local function with_reporter(reporter, body)
		local old = _G.ergopti_report_crash
		_G.ergopti_report_crash = reporter
		local ok, err = xpcall(body, debug.traceback)
		_G.ergopti_report_crash = old
		if not ok then error(err, 0) end
	end

	helpers.it("is logged, then reported from a later turn", function()
		local reports = {}
		with_reporter(function(context) reports[#reports + 1] = context:match("^[^\n]*"); boom() end, function()
			World.with(function(runner, f)
				runner.spawn("/bin/x", {}, boom, boom).start()
				helpers.assert_eq(f.write("a", ""), true)
				helpers.assert_eq(f.write("b", ""), true)
				f.exit(0, "", "")
				helpers.assert_eq(f.log(), { "error on_chunk callback threw for '/bin/x': boom", "error on_chunk callback threw for '/bin/x': boom",
					EXIT:format("0", 0), "error on_done callback threw for '/bin/x': boom" })
				helpers.assert_eq({ #reports, #f.deferred }, { 0, 3 })
				for _, deferred in ipairs(f.deferred) do
					helpers.assert_eq({ deferred[1], deferred[2] }, { 0, "shell_runner.crash_report" })
					deferred.work()
				end
				helpers.assert_eq(reports, { "shell_runner.on_chunk: boom", "shell_runner.on_chunk: boom", "shell_runner.on_done: boom" })
			end)
		end)
	end)

	helpers.it("is reported neither for a private program nor without a reporter", function()
		for _, case in ipairs({ { boom, true }, { nil, false }, { "text", false } }) do
			with_reporter(case[1], function()
				World.with(function(runner, f)
					runner.spawn("/bin/x", {}, boom, nil, nil, case[2]).start()
					f.exit(0, "", "")
					helpers.assert_eq(#f.deferred, 0)
				end)
			end)
		end
	end)
end)

helpers.describe("shell runner: the chunks a caller receives", function()
	helpers.it("are whole, with the answer of the caller", function()
		World.with(function(runner, f)
			helpers.assert_eq(runner.spawn("/bin/x", {}, nil, f.on_chunk).start(), true)
			helpers.assert_eq({ f.made.streaming, f.write("a", "e") }, { true, true })
			f.answer = function() return nil end
			helpers.assert_eq(f.write("b", nil), nil)
			f.answer = function() return false end
			helpers.assert_eq(f.write("c", nil), false)
			helpers.assert_eq({ f.write("late", nil), f.took() }, { true, { "start" } })
			helpers.assert_eq(f.chunks, { { "a", "e", n = 2 }, { "b", n = 2 }, { "c", n = 2 } })
		end)
	end)

	helpers.it("stop with the program, and never come before its start", function()
		World.with(function(runner, f)
			local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
			helpers.assert_eq({ f.write("early", ""), #f.chunks }, { true, 0 })
			handle.start()
			f.exit(0, "", "")
			helpers.assert_eq({ f.write("late", ""), #f.chunks }, { true, 0 })
		end)
	end)

	helpers.it("written inside the start follow its decision, in order and before the end", function()
		World.with(function(runner, f)
			local meanwhile
			f.on.start = function()
				meanwhile = { f.write("a", nil), f.write("", ""), #f.chunks }
				f.exit(0, "", "")
				f.write("after the end", "")
				return true
			end
			f.answer = function() return #f.done == 0 end
			local handle = runner.spawn("/bin/x", {}, f.on_done, f.on_chunk)
			helpers.assert_eq({ handle.start(), meanwhile }, { true, { true, true, 0 } })
			helpers.assert_eq({ f.chunks, #f.done, f.took() }, { { { "a", n = 2 }, { "", "", n = 2 } }, 1, { "start" } })
		end)
	end)

	helpers.it("written inside the start are dropped when it is refused or when the caller stops", function()
		for _, case in ipairs({ { false, true, {} }, { true, false, { "a" } }, { true, nil, { "a", "b" } } }) do
			World.with(function(runner, f)
				f.on.start = function() f.write("a", ""); f.write("b", ""); return case[1] end
				f.answer = function() return case[2] end
				local handle = runner.spawn("/bin/x", {}, nil, f.on_chunk)
				helpers.assert_eq({ handle.start(), delivered(f) }, { case[1], case[3] })
				local calls = f.took()
				helpers.assert_eq(calls[#calls], case[2] == nil and "start" or "terminate")
			end)
		end
	end)
end)

helpers.describe("shell runner: the chunks of a protocol", function()
	helpers.it("are those of its own task, even after its end", function()
		World.with(function(runner, f)
			runner.spawn("/bin/x", {}, f.on_done, f.on_chunk, nil, nil, true).start()
			helpers.assert_eq({ f.write_as({}, "foreign", ""), f.write("held", "") }, { true, true })
			f.exit(0, "", "")
			helpers.assert_eq({ f.write("retired", ""), delivered(f) }, { true, { "held", "retired" } })
		end)
		World.with(function(runner, f)
			runner.spawn("/bin/x", {}, nil, f.on_chunk).start()
			f.write_as(nil, "any", "")
			helpers.assert_eq(delivered(f), { "any" })
		end)
	end)

	--- Writes chunks inside the start of a protocol and answers what was delivered.
	local function started_with(chunks, budget)
		local texts
		World.with(function(runner, f)
			f.on.start = function()
				for _, chunk in ipairs(chunks) do helpers.assert_eq(f.write(chunk[1], chunk[2]), true) end
				return true
			end
			runner.spawn("/bin/x", {}, nil, f.on_chunk, nil, nil, true, budget).start()
			texts = delivered(f)
			if texts[1] == "V1 INVALID\n" then helpers.assert_eq(f.chunks, { { "V1 INVALID\n", "", n = 2 } }) end
		end)
		return texts
	end

	helpers.it("written inside the start fit the frame, or one invalid line replaces them", function()
		local invalid = { "V1 INVALID\n" }
		for _, case in ipairs({
			{ { { "ab", "" }, { "", "" }, { nil, nil }, { "c", "d" } }, { "ab", "c" } }, { { { "abc", "de" } }, invalid },
			{ { { "abcd", nil } }, { "abcd" } }, { { { "abcd", "" }, { "", "e" } }, invalid },
			{ { { "abcde", "" }, { "f", "" }, { "g", "" } }, invalid }, { { { nil, "e" } }, {} },
		}) do
			helpers.assert_eq(started_with(case[1]), case[2])
		end
	end)

	helpers.it("written inside the start follow a larger budget, but not in more pieces", function()
		local pieces = {}
		for index = 1, World.FRAME_LIMIT do pieces[index] = { "abcde", "" } end
		helpers.assert_eq(#started_with(pieces, 512), World.FRAME_LIMIT)
		pieces[#pieces + 1] = { "a", "" }
		helpers.assert_eq(started_with(pieces, 512), { "V1 INVALID\n" })
		pieces[#pieces + 1] = { "b", "" }
		helpers.assert_eq(started_with(pieces, 512), { "V1 INVALID\n" })
		helpers.assert_eq(started_with({ { string.rep("a", 512), "" } }, 512), { string.rep("a", 512) })
		helpers.assert_eq(started_with({ { string.rep("a", 512), "b" } }, 512), { "V1 INVALID\n" })
	end)
end)

return true
