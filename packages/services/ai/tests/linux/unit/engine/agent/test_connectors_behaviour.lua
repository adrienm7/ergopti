--- tests/unit/ai/engine/agent/test_connectors_behaviour.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors Default Boundaries (Linux)
--- DESCRIPTION:
--- Drives the connectors through their real default boundaries, with only the
--- operating system faked (shell runner, environment, random source, process
--- backend), and checks each refusal: what is reported to the caller and what
--- stays on disk.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("ai.engine.agent.agent")
local Shell = require("core.process.adapters.shell_runner")
local World = require("tests.support.ai.agent_connectors_world")

local TOOLS_DIR = World.TOOLS_DIR
local REMINDER = World.REMINDER
local MAIL = World.MAIL
local TOOL = World.TOOL
local config = World.config
local patched = World.patched
local new_operation = World.new_operation
local with_connectors = World.with_connectors
local fakes = World.fakes





-- =====================================
-- =====================================
-- ======= 1/ Default boundaries =======
-- =====================================
-- =====================================

--- Runs one reminder through the shipped private_dir with a scripted mktemp.
--- @param env table Environment variables the connector may read.
--- @param answer function answer(command) -> ok, output
--- @return table seen { commands, options, written, outcomes, accepted }
local function reminder_in_env(env, answer)
	local seen = { commands = {}, options = {}, written = {} }
	local getenv = os.getenv
	patched({
		{ os, "getenv", function(name)
			if name == "XDG_RUNTIME_DIR" or name == "TMPDIR" then return env[name] end
			return getenv(name)
		end },
		{ Shell, "exec_checked", function(command, options)
			seen.commands[#seen.commands + 1] = command
			seen.options[#seen.options + 1] = options
			return answer(command)
		end },
	}, function()
		local deps = fakes()
		deps.private_dir = nil
		deps.write_file = function(path) seen.written[#seen.written + 1] = path; return true end
		with_connectors(deps, function(Connectors, outcomes, done)
			seen.accepted = Connectors.run(config(), REMINDER, done)
			seen.outcomes = outcomes
		end)
	end)
	return seen
end

helpers.describe("agent connectors: the private calendar folder", function()
	for _, case in ipairs({
		{ name = "the runtime folder first", env = { XDG_RUNTIME_DIR = "/run/u", TMPDIR = "/var/t" }, base = "/run/u" },
		{ name = "TMPDIR without a runtime folder", env = { TMPDIR = "/var/t" }, base = "/var/t" },
		{ name = "TMPDIR when the runtime folder is empty", env = { XDG_RUNTIME_DIR = "", TMPDIR = "/var/t" }, base = "/var/t" },
		{ name = "/tmp without either", env = {}, base = "/tmp" },
		{ name = "/tmp when both are empty", env = { XDG_RUNTIME_DIR = "", TMPDIR = "" }, base = "/tmp" },
	}) do
		helpers.it("creates it with mktemp -d under " .. case.name, function()
			local seen = reminder_in_env(case.env, function() return true, case.base .. "/ergopti-agent.AB\n" end)
			helpers.assert_eq(seen.commands, { helpers.program("mktemp") .. " -d "
				.. Shell.quote(case.base .. "/ergopti-agent.XXXXXXXX") })
			helpers.assert_eq(seen.options[1], { output_dir = case.base })
			helpers.assert_eq(seen.written, { case.base .. "/ergopti-agent.AB/task.ics" })
		end)
	end

	for _, case in ipairs({
		{ name = "a failed mktemp that still printed", ok = false, output = "/tmp/half\n" },
		{ name = "a missing output", ok = true, output = nil },
		{ name = "an empty output", ok = true, output = "" },
		{ name = "a lone newline", ok = true, output = "\n" },
	}) do
		helpers.it("writes nothing after " .. case.name, function()
			local seen = reminder_in_env({}, function() return case.ok, case.output end)
			helpers.assert_eq(seen.accepted, false)
			helpers.assert_eq(seen.written, {})
			helpers.assert_eq(seen.outcomes, { { ok = false, reason = "no private directory could be created" } })
		end)
	end
end)

--- Runs one reminder through the shipped random_hex over a scripted device.
local function reminder_with_random(device)
	local open, seen = io.open, { closed = 0, asked = {} }
	patched({ { io, "open", function(path, mode)
		if path ~= "/dev/urandom" then return open(path, mode) end
		seen.mode = mode
		if not device then return nil, "refused" end
		return {
			read = function(_, count) seen.asked[#seen.asked + 1] = count; return device(count) end,
			close = function() seen.closed = seen.closed + 1; return true end,
		}
	end } }, function()
		local deps, world = fakes()
		deps.random_hex = nil
		with_connectors(deps, function(Connectors, outcomes, done)
			seen.accepted = Connectors.run(config(), REMINDER, done)
			seen.written, seen.outcomes = world.written, outcomes
		end)
	end)
	return seen
end

helpers.describe("agent connectors: the calendar identifier", function()
	helpers.it("is sixteen kernel bytes in two hexadecimal digits each", function()
		local bytes = string.char(0, 1, 10, 255, 16, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13)
		local seen = reminder_with_random(function(count) return bytes:sub(1, count) end)
		helpers.assert_eq(seen.mode, "rb")
		helpers.assert_eq(seen.asked, { 16 })
		helpers.assert_eq(seen.closed, 1)
		helpers.assert_eq(seen.written[1].content, Agent.ics(config(), REMINDER,
			"00010aff100203040506070809" .. "0b0c0d@ergopti", "20261001T000000Z"))
	end)

	for _, case in ipairs({
		{ name = "an unavailable device", device = false },
		{ name = "a short read", device = function() return "abc" end },
		{ name = "no bytes", device = function() return nil end },
	}) do
		helpers.it("is refused after " .. case.name, function()
			local seen = reminder_with_random(case.device or nil)
			helpers.assert_eq(seen.accepted, false)
			helpers.assert_eq(seen.written, {})
			helpers.assert_eq(seen.outcomes, { { ok = false, reason = "no random identifier could be drawn" } })
		end)
	end
end)

helpers.describe("agent connectors: the calendar stamp", function()
	helpers.it("asks for the current time in UTC, in the iCalendar basic form", function()
		local date, formats = os.date, {}
		patched({ { os, "date", function(format, ...)
			if type(format) == "string" and format:find("%Y%m%d", 1, true) then
				formats[#formats + 1] = format
				return "20261224T101112Z"
			end
			return date(format, ...)
		end } }, function()
			local deps, world = fakes()
			deps.utc_stamp = nil
			with_connectors(deps, function(Connectors, _, done)
				Connectors.run(config(), REMINDER, done)
			end)
			helpers.assert_eq(formats, { "!%Y%m%dT%H%M%SZ" })
			helpers.assert_contains(world.written[1].content, "DTSTAMP:20261224T101112Z")
		end)
	end)
end)

--- Runs body with a real private folder which the shipped writer fills.
local function with_real_folder(body)
	local uv = require("luv")
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-connectors-XXXXXX"))
	local ok, why = xpcall(function() body(dir, uv) end, debug.traceback)
	os.remove(dir .. "/task.ics")
	os.remove(dir)
	if not ok then error(why, 0) end
end

helpers.describe("agent connectors: the shipped calendar writer", function()
	helpers.it("writes the exact bytes, then removes its own file and folder once read", function()
		with_real_folder(function(dir, uv)
			local deps, world = fakes({ private_dir = function() return dir end })
			deps.write_file, deps.remove = nil, nil
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_true(Connectors.run(config(), REMINDER, done))
				local file = assert(io.open(dir .. "/task.ics", "rb"))
				local content = file:read("*a"); file:close()
				helpers.assert_eq(content, Agent.ics(config(), REMINDER, "00ff@ergopti", "20261001T000000Z"))
				world.runs[1].operation.answer({ ok = true, code = 0 })
				helpers.assert_eq(outcomes, { { ok = true } })
				helpers.assert_eq(Connectors.cleanup(), true)
				helpers.assert_nil(uv.fs_stat(dir), "the file and its folder are gone")
			end)
		end)
	end)

	helpers.it("refuses a file whose staged image no longer matches", function()
		with_real_folder(function(dir)
			local Writer = require("core.fs.engine.regular_file_writer")
			local open = Writer.open
			patched({ { Writer, "open", function(...)
				local stream, detail, errno, remove = open(...)
				return stream, detail, errno, remove, function() return false end
			end } }, function()
				local deps, world = fakes({ private_dir = function() return dir end })
				deps.write_file, deps.remove = nil, nil
				with_connectors(deps, function(Connectors, _, done)
					helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
					helpers.assert_eq(#world.runs, 0)
				end)
			end)
		end)
	end)

	helpers.it("keeps a file which replaced its own, and forgets one already gone", function()
		for _, replaced in ipairs({ true, false }) do
			with_real_folder(function(dir, uv)
				local deps, world = fakes({ private_dir = function() return dir end })
				deps.write_file, deps.remove = nil, nil
				with_connectors(deps, function(Connectors, _, done)
					Connectors.run(config(), REMINDER, done)
					world.runs[1].operation.answer({ ok = true, code = 0 })
					if replaced then
						local other = assert(io.open(dir .. "/other", "wb")); other:write("successor"); other:close()
						assert(uv.fs_rename(dir .. "/other", dir .. "/task.ics"))
						helpers.assert_eq(Connectors.cleanup(), false)
						helpers.assert_not_nil(uv.fs_stat(dir .. "/task.ics"), "a successor is never deleted")
					else
						assert(uv.fs_unlink(dir .. "/task.ics"))
						helpers.assert_eq(Connectors.cleanup(), true)
						helpers.assert_nil(uv.fs_stat(dir))
					end
				end)
			end)
		end
	end)

	helpers.it("deletes no file when the shipped writer raised before owning it", function()
		local Writer = require("core.fs.engine.regular_file_writer")
		local removed = {}
		patched({ { Writer, "open", function() error("admission broke", 0) end } }, function()
			local deps = fakes({ remove = function(path) removed[#removed + 1] = path; return true end })
			deps.write_file = nil
			with_connectors(deps, function(Connectors, _, done)
				helpers.assert_eq(pcall(Connectors.run, config(), REMINDER, done), false)
			end)
		end)
		helpers.assert_eq(removed, { "/owned/private" })
	end)
end)

helpers.describe("agent connectors: the shipped calendar writer: refused creation", function()
	helpers.it("never deletes a file it could not create", function()
		with_real_folder(function(dir, uv)
			local existing = assert(io.open(dir .. "/task.ics", "wb"))
			existing:write("someone else's"); existing:close()
			local removed = {}
			local deps = fakes({ private_dir = function() return dir end,
				remove = function(path) removed[#removed + 1] = path; return true end })
			deps.write_file = nil
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
				helpers.assert_eq(outcomes, { { ok = false, reason = "the calendar file could not be written" } })
				helpers.assert_eq(removed, { dir }, "only the folder is released")
				local kept = assert(io.open(dir .. "/task.ics", "rb"))
				helpers.assert_eq(kept:read("*a"), "someone else's")
				kept:close()
			end)
		end)
	end)
end)

--- Runs one mail through the shipped desktop launcher.
helpers.describe("agent connectors: the shipped launchers", function()
	helpers.it("hands the desktop program, its arguments and a 30 s deadline to the runner", function()
		local seen
		patched({ { Shell, "run_async", function(executable, args, options, callback)
			seen = { executable = executable, args = args, options = options, callback = callback }
			return { started = true }
		end } }, function()
			local deps = fakes()
			deps.run = nil
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_true(Connectors.run(config(), MAIL, done))
				helpers.assert_eq(seen.executable, "xdg-email")
				helpers.assert_eq(seen.args, { "--utf8", "--body", "Bonjour" }, "no subject, no --subject")
				helpers.assert_eq(seen.options, { timeout_ms = 30000 })
				seen.callback({ ok = true, code = 0 })
				helpers.assert_eq(outcomes, { { ok = true } })
			end)
		end)
	end)
end)

--- Runs one tool through the shipped process backend boundary.
--- @param native table Fake luv.
--- @param answer table|nil Result the fake owned process reports at close.
local function owned_tool(native, answer)
	local seen = { starts = {} }
	local loaded_luv, loaded_owned = package.loaded["luv"], package.loaded["core.process.adapters.owned_process"]
	package.loaded["luv"] = native
	package.loaded["core.process.adapters.owned_process"] = { start = function(executable, args, options, callback)
		seen.starts[#seen.starts + 1] = { executable = executable, args = args, options = options }
		local operation = new_operation(callback)
		seen.operation = operation
		return operation
	end }
	local ok, why = xpcall(function()
		local deps = fakes()
		deps.run_tool = nil
		with_connectors(deps, function(Connectors, outcomes, done)
			seen.accepted = Connectors.run(config(), TOOL, done)
			seen.outcomes = outcomes
			if answer then seen.operation.answer(answer); seen.operation.close() end
		end)
	end, debug.traceback)
	package.loaded["luv"], package.loaded["core.process.adapters.owned_process"] = loaded_luv, loaded_owned
	if not ok then error(why, 0) end
	return seen
end

helpers.describe("agent connectors: the shipped tool backend", function()
	for _, case in ipairs({
		{ name = "a success", answer = { ok = true, exit_code = 0 }, outcome = { ok = true } },
		{ name = "a non-zero exit", answer = { ok = false, exit_code = 3 },
			outcome = { ok = false, reason = "the tool failed: exit code 3" } },
		{ name = "a named failure", answer = { ok = false, exit_code = 9, error = "deadline" },
			outcome = { ok = false, reason = "the tool failed: deadline" } },
	}) do
		helpers.it("reports " .. case.name .. " of the owned process", function()
			local seen = owned_tool({ update_time = function() end }, case.answer)
			helpers.assert_true(seen.accepted)
			helpers.assert_eq(seen.starts[1].executable, TOOLS_DIR .. "/tool")
			helpers.assert_eq(seen.outcomes, { case.outcome })
		end)
	end

	for _, case in ipairs({
		{ name = "a clock without update_time", native = {}, reason = "native clock unavailable" },
		{ name = "a refused clock refresh", native = { update_time = function() error("refused") end },
			reason = "native clock refresh refused" },
	}) do
		helpers.it("starts no process with " .. case.name, function()
			local seen = owned_tool(case.native)
			helpers.assert_eq(seen.accepted, false)
			helpers.assert_eq(#seen.starts, 0)
			helpers.assert_eq(seen.outcomes, { { ok = false, reason = "the tool could not start: " .. case.reason } })
		end)
	end
end)
