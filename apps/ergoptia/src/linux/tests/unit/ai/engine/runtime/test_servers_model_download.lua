--- tests/unit/ai/engine/runtime/test_servers_model_download.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Refusal, Progress And Teardown Tests
--- DESCRIPTION:
--- Drives the pull owner over the scripted transport and progress window: the
--- shared error classes it refuses, the exact progress it draws, the window's
--- own callbacks, malformed transports, and the cancellation presentation whose
--- window answers wrongly at each step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.model_download_fixture")
local Json = require("core.text.engine.json")

local SUBJECT = "ai.engine.local_servers.model_download"
local ORIGIN = "http://127.0.0.1:11434"
local MIB = 1024 * 1024

local function text(key) return require("core.i18n.engine.i18n").get(key) end

--- Runs one scenario over a fresh module whose window answers through hooks and
--- whose log lines are recorded.
--- @param scenario function Receives (Download, world).
local function run(scenario)
	local world = { logs = {} }
	Fixture.replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...)
			world.logs[#world.logs + 1] = { level = level, text = select("#", ...) > 0 and message:format(...) or message }
		end
	end }))
	--- Counts the log lines of one level holding a text.
	function world.logged(level, fragment)
		local count = 0
		for _, entry in ipairs(world.logs) do
			if entry.level == level and entry.text:find(fragment, 1, true) then count = count + 1 end
		end
		return count
	end
	local ok, err = xpcall(function()
		local shown
		_, world.transport, world.window, shown = Fixture.load()
		world.shown = shown
		local bridge = package.loaded["updater.ui.download_window.bridge"]
		for _, name in ipairs({ "session_id", "complete", "retire", "show", "update" }) do
			local original = bridge[name]
			bridge[name] = function(...)
				if world[name] then return world[name](original, ...) end
				return original(...)
			end
		end
		-- The module captures three window functions as it loads: load it over the hooks.
		package.loaded[SUBJECT] = nil
		local Download = require(SUBJECT)
		--- Starts the ordinary pull.
		function world.start(on_done, admission, on_retired)
			return Download.start(ORIGIN, "qwen:2b", "Qwen 2B", on_done, admission, on_retired)
		end
		--- Streams one frame of the latest pull.
		function world.frame(value)
			local start = world.transport.starts[#world.transport.starts]
			start.on_chunk((type(value) == "string" and value or Json.encode(value)) .. "\n")
		end
		--- Ends the latest pull.
		function world.done(result) world.transport.starts[#world.transport.starts].on_done(result) end
		scenario(Download, world)
	end, debug.traceback)
	Fixture.restore()
	if not ok then error(err, 0) end
end

helpers.describe("Ollama pull error classes: the shared file", function()
	--- Runs one scenario over a scripted shared file.
	local function with_file(answer, scenario)
		run(function(Download, world)
			local reads, name = 0, "ai/data/ollama_pull_errors.json"
			local Paths, Writer = require("core.fs.engine.paths"), require("core.text.engine.toml_codec.writer")
			Fixture.replace("core.fs.engine.paths", setmetatable({ shared = function(relative)
				if relative ~= name then return Paths.shared(relative) end
				return not answer.no_path and "/shared/" .. name or nil
			end }, { __index = Paths }))
			Fixture.replace("core.text.engine.toml_codec.writer", setmetatable({ read_classified = function(path)
				if path ~= "/shared/" .. name then return Writer.read_classified(path) end
				reads = reads + 1
				return answer.data, answer.status or "ok"
			end }, { __index = Writer }))
			scenario(Download, world, function() return reads end)
		end)
	end

	helpers.it("an unreadable or invalid file refuses the pull before any window, naming why", function()
		local function shape(classes, retries) return Json.encode({ classes = classes, digest_mismatch_retries = retries }) end
		local good = { { "a", "b" } }
		local cases = {
			{ no_path = true, reason = "ollama_pull_errors_unreadable" },
			{ status = "missing", data = shape(good, 1), reason = "ollama_pull_errors_unreadable" },
			{ data = nil, reason = "ollama_pull_errors_unreadable" },
		}
		for _, data in ipairs({ "{", "3", '{"digest_mismatch_retries":1}', '{"classes":[],"digest_mismatch_retries":1}',
			shape(good, nil), shape(good, "1"), shape(good, -1), shape(good, 1.5),
			shape({ "x" }, 1), shape({ { 1, "b" } }, 1), shape({ { "", "b" } }, 1), shape({ { "a", 2 } }, 1),
			shape({ { "a", "" } }, 1), shape({ { "A", "b" } }, 1), shape({ { "a", "b" }, { "a" } }, 1) }) do
			cases[#cases + 1] = { data = data, reason = "ollama_pull_errors_invalid" }
		end
		for index, case in ipairs(cases) do
			with_file(case, function(Download, world)
				helpers.assert_eq(world.start(), false, "case " .. index)
				helpers.assert_eq(world.logged("error", case.reason), 1, "case " .. index)
				helpers.assert_nil(world.shown(), "no window opened")
				helpers.assert_eq(Download.is_active(), false)
				local ok, err = pcall(Download.error_class, "a")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, case.reason)
			end)
		end
	end)

	helpers.it("a valid file is read once, matched in order and without case", function()
		with_file({ data = Json.encode({ classes = { { "disk full", "first" }, { "disk", "second" } },
			digest_mismatch_retries = 0 }) }, function(Download, _, reads)
			helpers.assert_eq(Download.error_class("The DISK Full"), "first")
			helpers.assert_eq(Download.error_class("a disk"), "second")
			helpers.assert_eq(Download.error_class("network"), "other")
			helpers.assert_nil(Download.error_class(nil))
			helpers.assert_eq(reads(), 1)
		end)
	end)

	helpers.it("the digest retries of the file bound the pulls, zero included", function()
		for _, retries in ipairs({ 0, 2 }) do
			with_file({ data = Json.encode({ classes = { { "digest", "digest_mismatch" } },
				digest_mismatch_retries = retries }) }, function(_, world)
				helpers.assert_eq(world.start(), true)
				for _ = 0, retries do
					helpers.assert_eq(#world.window.completions, 0)
					world.frame({ error = "digest" })
					world.done({ ok = true })
				end
				helpers.assert_eq(#world.transport.starts, retries + 1)
				helpers.assert_eq(world.window.completions[1][2], false)
				helpers.assert_eq(world.window.completions[1][3], text("ollama.digest_mismatch"):format("qwen:2b"))
			end)
		end
	end)
end)

helpers.describe("Ollama pull admission", function()
	helpers.it("a pull without an origin, a valid tag, a label or proper callbacks opens nothing", function()
		run(function(Download, world)
			for index, arguments in ipairs({
				{ n = 6, nil, "qwen:2b", "Q" }, { n = 6, "", "qwen:2b", "Q" }, { n = 6, ORIGIN, "", "Q" },
				{ n = 6, ORIGIN, "qwen:2b", nil }, { n = 6, ORIGIN, "qwen:2b", "" },
				{ n = 6, ORIGIN, "qwen:2b", "Q", nil, nil, true },
			}) do
				helpers.assert_eq(Download.start(unpack(arguments, 1, 6)), false, "case " .. index)
			end
			helpers.assert_nil(world.shown())
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(Download.cancel(), true, "nothing is owned")
			helpers.assert_eq(Download.shutdown(), true)
		end)
	end)

	helpers.it("the window and the request carry the pull's exact identity", function()
		run(function(Download, world)
			local started, acquired = world.start()
			helpers.assert_eq(started, true)
			helpers.assert_eq(acquired, true)
			helpers.assert_eq(world.shown().kind, "ollama_model")
			helpers.assert_eq(world.shown().label, "Qwen 2B")
			local sent = world.transport.starts[1]
			helpers.assert_eq(Json.decode(sent.body), { name = "qwen:2b", stream = true })
			helpers.assert_eq(sent.headers, { ["Content-Type"] = "application/json" })
			helpers.assert_eq(sent.opts.owner, "ollama_model_pull")
			helpers.assert_eq(sent.opts.authorized(), true)
			world.transport.owned_http.settled = false
			helpers.assert_eq(Download.cancel(), false)
			helpers.assert_eq(sent.opts.authorized(), false)
		end)
	end)

	helpers.it("a second click focuses the running pull and another model is refused", function()
		run(function(Download, world)
			world.start()
			local handled, acquired = world.start()
			helpers.assert_eq(handled, true)
			helpers.assert_eq(acquired, false)
			helpers.assert_eq(Download.start(ORIGIN, "other:2b", "Other"), false)
			helpers.assert_eq(#world.transport.starts, 1)
			world.transport.owned_http.settled = false
			Download.cancel()
			helpers.assert_eq(world.start(), false, "a cancelled pull is no longer the one to focus")
		end)
	end)

	helpers.it("a pull asked while its window or its transport is being built is refused", function()
		run(function(_, world)
			local during = {}
			world.window.during_show = function() during[#during + 1] = { world.start() } end
			world.transport.owned_http.during_create = function() during[#during + 1] = { world.start() } end
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(during, { { false }, { false } })
			helpers.assert_eq(#world.transport.starts, 1)
		end)
	end)

	helpers.it("a finished pull still closing its transport refuses the next one", function()
		run(function(Download, world)
			world.transport.owned_http.settled = false
			world.start()
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(world.start(), false)
			world.transport.owned_http.operations[1]:acknowledge()
			world.transport.owned_http.settled = nil
			helpers.assert_eq(world.start(), true)
		end)
	end)

	helpers.it("a window that does not open leaves nothing owned, one that raises stays unknown", function()
		run(function(Download, world)
			world.show = function() return nil end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(Download.is_active(), false)
			helpers.assert_eq(Download.shutdown(), true)
			world.show = nil
			helpers.assert_eq(world.start(), true)
		end)
		run(function(Download, world)
			world.show = function() error("no display") end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(Download.cancel(), false)
			helpers.assert_eq(#world.transport.starts, 0)
		end)
	end)

	helpers.it("a consent that is no function, raises or answers another value sends nothing", function()
		for _, admission in ipairs({ true, function() error("gone") end, function() return 1 end }) do
			run(function(Download, world)
				helpers.assert_eq(world.start(nil, admission), false)
				helpers.assert_eq(#world.transport.starts, 0)
				helpers.assert_eq(Download.is_active(), false)
				helpers.assert_eq(world.window.retired_session, 11)
			end)
		end
	end)

	helpers.it("an origin or a body that cannot be sent fails visibly without a request", function()
		run(function(Download, world)
			local done = {}
			helpers.assert_eq(Download.start("ftp://elsewhere", "qwen:2b", "Q", function(...) done[#done + 1] = { ... } end), false)
			helpers.assert_eq(world.window.completions[1], { 11, false, text("menu.llm.download_failed") })
			helpers.assert_eq(done, { { false, "qwen:2b" } })
			helpers.assert_eq(#world.transport.starts, 0)
		end)
		for _, encode in ipairs({ function() error("encode") end, function() return nil end }) do
			run(function(_, world)
				local original = Json.encode
				local subject_json = require("core.text.engine.json")
				subject_json.encode = encode
				local ok, started = pcall(world.start)
				subject_json.encode = original
				helpers.assert_eq(ok and started, false)
				helpers.assert_eq(world.window.completions[1][3], text("menu.llm.download_failed"))
				helpers.assert_eq(#world.transport.starts, 0)
			end)
		end
	end)
end)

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

	helpers.it("a cancellation from the drawn frame stops the rest of its chunk", function()
		run(function(Download, world)
			world.update = function(original, ...) Download.cancel(); return original(...) end
			world.start()
			world.transport.starts[1].on_chunk('{"completed":1,"total":4}\n{"completed":2,"total":4}\n')
			helpers.assert_eq(#world.window.updates, 1)
		end)
	end)

	helpers.it("a consent withdrawn between the frame and its drawing draws nothing", function()
		run(function(Download, world)
			local allowed, told = 99, {}
			Download.set_progress_listener(function(...) told[#told + 1] = { ... } end)
			world.start(nil, function() allowed = allowed - 1; return allowed >= 0 end)
			allowed = 1
			world.frame({ completed = 1, total = 4 })
			helpers.assert_eq(#world.window.updates, 0)
			helpers.assert_eq(#told, 0)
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

helpers.describe("Ollama pull repeats", function()
	helpers.it("a digest retry waits for the first transport's close, then starts from nothing", function()
		run(function(_, world)
			world.transport.owned_http.settled = false
			world.start()
			world.frame({ completed = 80, total = 100 })
			world.frame({ status = "success" })
			world.frame(string.rep("x", MIB + 1))
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 1, "the first transport still closes")
			local first = world.transport.owned_http.operations[1]
			first:acknowledge()
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.logged("warn", "pulled once more"), 1)
			world.frame({ completed = 10, total = 100 })
			helpers.assert_eq(world.window.updates[#world.window.updates][2], 10, "the layers start again")
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], true, "the first pull's losses are forgotten")
			world.transport.owned_http.operations[2]:acknowledge()
			helpers.assert_eq(#world.transport.starts, 2, "one retry, dispatched once")
		end)
	end)

	helpers.it("the first pull's success line does not serve the digest retry", function()
		run(function(_, world)
			world.start()
			world.frame({ status = "success" })
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 2)
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[1][2], false)
		end)
	end)

	helpers.it("callbacks of the first pull are ignored once the retry runs", function()
		run(function(_, world)
			world.start()
			world.frame({ error = "digest mismatch" })
			local first = world.transport.starts[1]
			first.on_done({ ok = true })
			first.on_chunk('{"completed":1,"total":4}\n{"status":"success"}\n')
			first.on_done({ ok = true })
			helpers.assert_eq(#world.window.updates, 0)
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_eq(#world.transport.starts, 2)
		end)
	end)

	helpers.it("the window's retry pulls afresh, with a new digest allowance", function()
		run(function(Download, world)
			world.start()
			world.frame({ completed = 80, total = 100 })
			world.frame({ status = "success" })
			world.frame(string.rep("x", MIB + 1))
			for _ = 1, 2 do
				world.frame({ error = "digest mismatch" })
				world.done({ ok = true })
			end
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.shown().can_retry(), true)
			helpers.assert_eq(world.shown().on_retry(), true)
			helpers.assert_eq(#world.transport.starts, 3)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(world.shown().can_retry(), false, "the retry runs")
			world.frame({ error = "digest mismatch" })
			world.done({ ok = true })
			helpers.assert_eq(#world.transport.starts, 4, "the allowance is the new pull's")
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(world.window.completions[2][2], true)
		end)
	end)

	helpers.it("a retry needs the closed transport, the same window and the consent", function()
		run(function(Download, world)
			local allowed = true
			world.transport.owned_http.settled = false
			world.start(nil, function() if allowed == "raise" then error("gone") end; return allowed end)
			helpers.assert_eq(Download.retry(), false, "the pull runs")
			world.done({ ok = false })
			helpers.assert_eq(Download.retry(), false, "its transport still closes")
			world.transport.owned_http.operations[1]:acknowledge()
			world.transport.owned_http.settled = nil
			for _, session in ipairs({ 12, false }) do
				world.window.session = session or nil
				helpers.assert_eq(Download.retry(), false)
				helpers.assert_eq(world.shown().can_retry(), false)
				helpers.assert_eq(world.shown().is_current(), false)
			end
			world.window.session = 11
			for _, answer in ipairs({ false, "raise", 1 }) do
				allowed = answer
				helpers.assert_eq(Download.retry(), false)
				helpers.assert_eq(world.shown().can_retry(), false)
				helpers.assert_eq(world.shown().is_current(), false)
				helpers.assert_eq(world.shown().classify_failure(), false)
			end
			allowed = true
			helpers.assert_eq(Download.retry({}), false, "another request's callback")
			helpers.assert_eq(world.shown().is_current(), true)
			helpers.assert_eq(world.shown().classify_failure(), true)
			helpers.assert_eq(world.shown().can_retry(), true)
			helpers.assert_eq(#world.transport.starts, 1)
			helpers.assert_eq(Download.retry(), true)
			helpers.assert_eq(#world.transport.starts, 2)
		end)
	end)

	helpers.it("a consent that replaced the window or the pull refuses the retry it was asked for", function()
		run(function(_, world)
			local during
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function() world.window.session = 12 end
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(#world.transport.starts, 1)
		end)
		run(function(Download, world)
			local during
			world.start(nil, function() if during then during() end; return true end)
			world.done({ ok = false })
			during = function() during = nil; Download.cancel() end
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(#world.transport.starts, 1)
			helpers.assert_eq(Download.cancel(), true, "nothing is left to cancel")
		end)
	end)

	helpers.it("the callbacks of a replaced window act on nothing", function()
		run(function(Download, world)
			world.start()
			world.done({ ok = false })
			local first = world.shown()
			helpers.assert_eq(Download.start(ORIGIN, "other:2b", "Other"), true)
			helpers.assert_eq(first.on_cancel(), false)
			helpers.assert_eq(first.is_current(), false)
			helpers.assert_eq(first.can_retry(), false)
			helpers.assert_eq(first.classify_failure(), false)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(world.shown().is_current(), true)
			world.done({ ok = false })
			helpers.assert_eq(first.on_retry(), false)
			helpers.assert_eq(first.can_retry(), false)
			helpers.assert_eq(#world.transport.starts, 2)
			helpers.assert_eq(world.shown().on_cancel(), true)
			helpers.assert_eq(world.shown().can_retry(), false)
		end)
	end)
end)

helpers.describe("Ollama pull transports", function()
	helpers.it("a transport without its capabilities keeps the slot and is never called retired", function()
		local function noop() return true end
		local whole = { started = true, cancel = noop, is_settled = noop, on_settled = noop }
		local builds = { function() return nil end, function() return "operation" end }
		for name in pairs(whole) do
			builds[#builds + 1] = function()
				local operation = {}
				for key, value in pairs(whole) do operation[key] = value end
				operation[name] = nil
				return operation
			end
		end
		for index, build in ipairs(builds) do
			run(function(Download, world)
				package.loaded["core.network.adapters.http_client"].post_stream_owned = build
				helpers.assert_eq(world.start(), false, "case " .. index)
				helpers.assert_eq(Download.is_active(), true)
				helpers.assert_eq(Download.cancel(), false, "case " .. index)
				helpers.assert_eq(world.start(), false)
			end)
		end
	end)

	helpers.it("a refused transport fails the pull visibly and leaves the retry", function()
		run(function(_, world)
			local http = package.loaded["core.network.adapters.http_client"]
			local original = http.post_stream_owned
			http.post_stream_owned = function(...)
				local operation = original(...)
				operation.started = false
				operation:acknowledge()
				return operation
			end
			local started, acquired = world.start()
			helpers.assert_eq(started, false)
			helpers.assert_eq(acquired, false)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.window.completions[1][3], text("menu.llm.download_failed"))
			http.post_stream_owned = original
			helpers.assert_eq(world.shown().on_retry(), true)
		end)
	end)

	helpers.it("a transport that cannot confirm its close stays owned", function()
		for _, observe in ipairs({ function() error("lost") end, function() return 1 end }) do
			run(function(Download, world)
				local http = package.loaded["core.network.adapters.http_client"]
				http.post_stream_owned = function()
					return { started = true, cancel = function() return true end, is_settled = observe, on_settled = function() return true end }
				end
				helpers.assert_eq(world.start(), true)
				helpers.assert_eq(Download.cancel(), false)
				helpers.assert_eq(Download.is_active(), true)
			end)
		end
		run(function(Download, world)
			local http = package.loaded["core.network.adapters.http_client"]
			http.post_stream_owned = function()
				return { started = true, cancel = function() error("kill") end, is_settled = function() return true end,
					on_settled = function() return true end }
			end
			world.start()
			helpers.assert_eq(Download.cancel(), false, "a cancellation that raised is not acknowledged")
			helpers.assert_eq(Download.is_active(), true)
		end)
	end)

	helpers.it("a consent withdrawn while the transport closes retires the finished pull", function()
		run(function(Download, world)
			local allowed, retired = true, 0
			world.transport.owned_http.settled = false
			world.start(nil, function() return allowed end, function() retired = retired + 1 end)
			world.done({ ok = false })
			allowed = false
			world.transport.owned_http.operations[1]:acknowledge()
			helpers.assert_eq(retired, 1)
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(#world.window.completions, 1, "its failure was already shown")
			helpers.assert_eq(Download.retry(), false)
		end)
	end)

	helpers.it("a raising retirement callback is reported and the slot is free", function()
		run(function(Download, world)
			world.start(nil, nil, function() error("holder gone") end)
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_eq(world.logged("error", "holder gone"), 1)
			helpers.assert_eq(world.logged("info", "cancelled for 'qwen:2b'"), 1)
			helpers.assert_eq(world.start(nil, nil, function() end), true)
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_eq(world.logged("error", "retirement"), 1)
		end)
	end)

	helpers.it("a pull started by the retirement callback is not reported as cancelled away", function()
		run(function(Download, world)
			world.start(nil, nil, function() Download.start(ORIGIN, "other:2b", "Other") end)
			helpers.assert_eq(Download.cancel(), false)
			helpers.assert_eq(Download.is_active(), true)
		end)
	end)
end)

helpers.describe("Ollama pull window teardown", function()
	--- Answers the window's session from a scripted list, then as the window does.
	local function sessions(world, answers)
		world.session_id = function(original)
			if #answers == 0 then return original() end
			local answer = table.remove(answers, 1)
			if answer == "raise" then error("window gone") end
			if answer == "nil" then return nil end
			return answer
		end
	end

	helpers.it("a plain cancellation leaves the window to its owner", function()
		run(function(Download, world)
			world.start()
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_nil(world.window.retire_calls)
			helpers.assert_eq(#world.window.completions, 0)
		end)
	end)

	helpers.it("a session read that fails or answers no serial keeps the pull at every step", function()
		for _, bad in ipairs({ "raise", "x", 0, -1, 1.5 }) do
			for step = 1, 4 do
				run(function(Download, world)
					world.start()
					local answers = {}
					for index = 1, step - 1 do answers[index] = 11 end
					answers[step] = bad
					sessions(world, answers)
					helpers.assert_eq(Download.shutdown(), false, tostring(bad) .. " at step " .. step)
					helpers.assert_eq(Download.is_active(), true)
					helpers.assert_eq(#world.window.completions, step > 2 and 1 or 0)
					helpers.assert_eq(world.window.retire_calls, step > 3 and 1 or nil)
					helpers.assert_eq(Download.shutdown(), true, "a later healthy read ends it")
					-- A completion whose session could not be read back may be shown again.
					if step ~= 3 then helpers.assert_eq(#world.window.completions, 1, "the cancellation is shown once") end
					helpers.assert_eq(world.window.retired_session, 11)
				end)
			end
		end
	end)

	helpers.it("a window that vanished meanwhile needs no more presentation", function()
		run(function(Download, world)
			world.start()
			sessions(world, { "nil" })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_nil(world.window.retire_calls)
		end)
		run(function(Download, world)
			world.start()
			sessions(world, { 11, 11, "nil" })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_nil(world.window.retire_calls)
		end)
		for _, gone in ipairs({ "nil", 12 }) do
			run(function(Download, world)
				world.start()
				world.window.retire_refused = true
				sessions(world, { 11, 11, 11, gone })
				helpers.assert_eq(Download.shutdown(), true, "the refused window is gone anyway")
				helpers.assert_eq(world.window.retire_calls, 1)
			end)
		end
	end)

	helpers.it("a raising completion or retirement is no acknowledgement while the window lives", function()
		for _, name in ipairs({ "complete", "retire" }) do
			run(function(Download, world)
				world.start()
				world[name] = function() error("window " .. name) end
				helpers.assert_eq(Download.shutdown(), false)
				helpers.assert_eq(Download.is_active(), true)
				world[name] = nil
				helpers.assert_eq(Download.shutdown(), true)
				helpers.assert_eq(world.window.retired_session, 11)
			end)
		end
	end)

	helpers.it("a teardown re-entered from the window is refused, then the outer one ends", function()
		for _, name in ipairs({ "complete", "retire" }) do
			run(function(Download, world)
				world.start()
				local nested = {}
				world[name] = function(original, ...)
					nested[#nested + 1] = Download.shutdown()
					return original(...)
				end
				helpers.assert_eq(Download.shutdown(), true)
				helpers.assert_eq(nested, { false })
				helpers.assert_eq(world.window.retire_calls, 1)
			end)
		end
	end)

	helpers.it("a failed pull already shown is only retired", function()
		run(function(Download, world)
			world.start()
			world.done({ ok = false })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(world.window.retire_calls, 1)
		end)
	end)
end)
