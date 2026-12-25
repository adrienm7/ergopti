--- tests/unit/ai/engine/runtime/servers/test_servers_pull_admission.lua

--- ==============================================================================
--- MODULE: Ollama Pull Admission Tests
--- DESCRIPTION:
--- Proves which pulls are refused before a window or a request exists, and the
--- shared error classes a refusal names.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.model_download_fixture")
local Json = require("core.text.engine.json")
local World = require("tests.support.ai.engine.runtime.model_pull_world")
local run = World.run
local text = World.text
local ORIGIN = World.ORIGIN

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

helpers.describe("Ollama pull error classes: the shared file", function()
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
				helpers.assert_eq(world.logged("error", "(" .. case.reason .. ")"), 1, "case " .. index)
				helpers.assert_nil(world.shown(), "no window opened")
				helpers.assert_eq(Download.is_active(), false)
				local ok, err = pcall(Download.error_class, "a")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "unavailable: " .. case.reason)
			end)
		end
	end)

	helpers.it("a valid file is read once, matched in order and without case", function()
		with_file({ data = Json.encode({ classes = { { "disk full", "first" }, { "disk", "second" }, { "50% (x)", "literal" } },
			digest_mismatch_retries = 0 }) }, function(Download, _, reads)
			helpers.assert_eq(Download.error_class("The DISK Full"), "first")
			helpers.assert_eq(Download.error_class("a disk"), "second")
			helpers.assert_eq(Download.error_class("at 50% (X) of it"), "literal", "a marker is no pattern")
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
end)

helpers.describe("Ollama pull admission (2)", function()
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
			helpers.assert_eq(world.logged("info", "cancelled"), 0, "there was no pull to cancel")
			world.show = nil
			helpers.assert_eq(world.start(), true)
		end)
		run(function(Download, world)
			world.show = function() error("no display") end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(Download.is_active(), true)
			helpers.assert_eq(world.start(), false, "an unknown window is not the one to focus")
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
