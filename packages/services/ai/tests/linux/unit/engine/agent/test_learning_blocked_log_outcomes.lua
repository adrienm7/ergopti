--- tests/unit/ai/engine/agent/test_learning_blocked_log_outcomes.lua

--- ==============================================================================
--- MODULE: Agent Learning, Files That Resist
--- DESCRIPTION:
--- A read, a set-aside or a save the system refuses half way is named in the
--- log, and the learning file the user had stays as it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local CorruptAside = require("core.fs.engine.corrupt_aside")
local Reader = require("core.fs.engine.regular_file_reader")
local Writer = require("core.fs.engine.regular_file_writer")
local World = require("tests.support.ai.agent_connectors_world")

local MODULE, LOGGER = "ai.engine.agent.learning", "core.logger.engine.shim"
local TAG = " ai.engine.agent.learning The agent's learning "
local SOURCE = '{"version":1,"apps":{"Mail":{"used":7,"thresholds":{"calendar":0.2}}}}'

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs body(learning, record, lines, path) over a private learning file.
local function with_learning(source, body)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb")); file:write(source); file:close()
	local saved, lines = { package.loaded[MODULE], package.loaded[LOGGER] }, {}
	package.loaded[LOGGER] = require("tests.support.ai.recording_logger").new(lines)
	package.loaded[MODULE] = nil
	local ok, why = xpcall(function()
		local learning = require(MODULE)
		learning._reset_for_test({ path = path, scheduler = {
			after = function() return { armed = true } end, cancel = function() return true end } })
		local config = assert(Json.decode(read(helpers.driver_root() .. "/../_shared/ai/data/agent.json")))
		body(learning, function() return learning.record(config, "Mail", "calendar", true) end, lines, path)
	end, debug.traceback)
	package.loaded[MODULE], package.loaded[LOGGER] = saved[1], saved[2]
	for _, suffix in ipairs({ "", ".corrupt", ".tmp" }) do os.remove(path .. suffix) end
	if not ok then error(why, 0) end
end

--- A file handle whose reads, writes and close answer as told.
local function handle(answers)
	return {
		read = function() return answers.text end,
		write = function() return answers.written end,
		close = function() return answers.closed end,
	}
end

helpers.describe("Agent learning: a refused read", function()
	helpers.it("is named, and blocks every change", function()
		with_learning(SOURCE, function(learning, record, lines, path)
			World.patched({ { Reader, "open_source", function() return handle({ text = SOURCE, closed = false }) end } },
				function() record() end)
			helpers.assert_eq(lines, { "error" .. TAG .. "read or close was refused; mutations are blocked." })
			helpers.assert_eq(learning.flush(), false)
			helpers.assert_eq(read(path), SOURCE)
		end)
	end)

	helpers.it("of a damaged file which cannot be set aside blocks every change", function()
		with_learning("not json", function(learning, record, lines, path)
			World.patched({ { CorruptAside, "preserve", function() return nil, "EACCES" end } }, function()
				record()
				helpers.assert_eq(lines, { "error" .. TAG .. "source could not be preserved; mutations are blocked." })
				helpers.assert_eq(learning.flush(), false)
			end)
			helpers.assert_eq(read(path), "not json")
		end)
	end)
end)

helpers.describe("Agent learning: a refused save", function()
	for _, case in ipairs({
		{ name = "a write", answers = { written = nil, closed = true }, current = true,
			line = "error" .. TAG .. "write or close was refused." },
		{ name = "a close", answers = { written = true, closed = false }, current = true,
			line = "error" .. TAG .. "write or close was refused." },
		{ name = "a changed staging file", answers = { written = true, closed = true }, current = false,
			line = "warn" .. TAG .. "source or staging file changed; save refused." },
	}) do
		helpers.it("names " .. case.name .. ", removes its staging file and keeps the saved one", function()
			with_learning(SOURCE, function(learning, record, lines, path)
				record()
				local removals = 0
				World.patched({ { Writer, "open", function()
					return handle(case.answers), nil, nil, function() removals = removals + 1; return true end,
						function() return case.current end
				end } }, function() helpers.assert_eq(learning.flush(), false) end)
				helpers.assert_eq(lines[#lines], case.line)
				helpers.assert_eq(removals, 1)
				helpers.assert_eq(read(path), SOURCE)
			end)
		end)
	end
end)
