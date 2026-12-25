--- tests/unit/diagnostics/engine/reports/test_crash_reporter_mutants.lua

--- ==============================================================================
--- MODULE: Crash Reporter Admission (Linux)
--- DESCRIPTION:
--- Each owner a dump depends on is checked before it is used and again before
--- every effect, the fixed refusal reaches stderr, and a protected call's stack
--- trace points at the code that raised.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")
local Json = require("core.text.engine.json")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local SINK = "core.logger.engine.sink"
local WRITER = "core.fs.engine.regular_file_writer"

--- A dump world whose owners `script` may replace before the reporter loads.
local function with_reporter(script, body)
	local logger, lines = Tagged.new()
	logger.session_issues = function() return {} end
	logger.ring_buffer_snapshot = function() return {} end
	local world = { lines = lines, parts = {}, stderr = {}, resolved = 0, captured = 0, listed = 0,
		deleted = {}, sent = 0, listing = {}, live = true, commands = {} }
	world.sink = {
		capture_redactor = function()
			world.captured = world.captured + 1
			return function(text) return text end, function() return world.live end
		end,
		crash_reports_dir = function()
			world.resolved = world.resolved + 1
			return "/logs/crash"
		end,
	}
	world.writer = { open = function()
		return {
			write = function(_, text) world.parts[#world.parts + 1] = text; return true end,
			close = function() return true end,
		}, nil, nil, nil, function() return true end
	end }
	local doubles = {
		["core.logger.engine.shim"] = logger,
		["core.process.engine.system_commands"] = { path = function(name) return name end },
		["core.fs.engine.native_directory"] = { entries = function()
			world.listed = world.listed + 1
			return world.listing
		end },
		["core.fs.adapters.file_system"] = { delete = function(path)
			world.deleted[#world.deleted + 1] = path
			return true
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["platform.system.notifier"] = { send = function()
			world.sent = world.sent + 1
			if world.on_notice then world.on_notice() end
		end },
	}
	script(world)
	doubles[SINK], doubles[WRITER] = world.sink, world.writer
	Doubles.with(doubles, { MODULE }, function()
		local real_execute, real_stderr = os.execute, io.stderr
		os.execute = function(command) world.commands[#world.commands + 1] = command; return true end
		io.stderr = { write = function(_, text) world.stderr[#world.stderr + 1] = text end }
		local ok, err = pcall(body, require(MODULE), world)
		os.execute, io.stderr = real_execute, real_stderr
		if not ok then error(err, 0) end
	end)
end

--- Dumps once in a scripted world; returns the answer and the world.
local function dump(script)
	local answer, seen
	with_reporter(script or function() end, function(Reporter, world)
		answer, seen = Reporter.dump("engine", "boom"), world
	end)
	return answer, seen
end

local function none() end

helpers.describe("crash reporter owners", function()
	helpers.it("refuses a sink that is no table", function()
		local answer = dump(function(world) world.sink = true end)
		helpers.assert_eq(answer, false)
	end)

	helpers.it("asks a sink with no folder resolver for nothing and says so on stderr", function()
		local answer, world = dump(function(w) w.sink.crash_reports_dir = nil end)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(world.captured, 0)
		helpers.assert_eq(world.stderr,
			{ "[crash_reporter] Crash dump refused; privacy or output acknowledgement unavailable.\n" })
	end)

	helpers.it("resolves no folder for a redactor or a currency check that is missing", function()
		for _, pair in ipairs({ { false, true }, { true, false } }) do
			local answer, world = dump(function(w)
				w.sink.capture_redactor = function()
					return pair[1] and function(text) return text end or nil, pair[2] and function() return true end or nil
				end
			end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(world.resolved, 0)
		end
	end)

	helpers.it("refuses a writer that is no table", function()
		local answer = dump(function(w) w.writer = true end)
		helpers.assert_eq(answer, false)
	end)

	for _, case in ipairs({
		{ "the sink module", function() package.loaded[SINK] = {} end },
		{ "the redactor capture", function(w) w.sink.capture_redactor = function() end end },
		{ "the folder resolver", function(w) w.sink.crash_reports_dir = function() end end },
	}) do
		helpers.it("refuses once " .. case[1] .. " was replaced", function()
			local answer, world = dump(function(w)
				local resolve = function()
					case[2](w)
					return "/logs/crash"
				end
				w.sink.crash_reports_dir = resolve
			end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(#world.commands, 0)
		end)
	end

	for name, resolve in pairs({
		["a resolver that raises"] = function() error("no folder", 0) end,
		["a folder that is no text"] = function() return 5 end,
		["an empty folder"] = function() return "" end,
	}) do
		helpers.it("creates nothing for " .. name, function()
			local answer, world = dump(function(w) w.sink.crash_reports_dir = resolve end)
			helpers.assert_eq(answer, false)
			helpers.assert_eq(#world.commands, 0)
		end)
	end
end)

helpers.describe("crash reporter effects", function()
	helpers.it("writes nothing when the admission ended while the file opened", function()
		local answer, world = dump(function(w)
			local open = w.writer.open
			w.writer.open = function(...)
				w.live = false
				return open(...)
			end
		end)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(#world.parts, 0)
	end)

	helpers.it("refuses an image check that is no function", function()
		local answer = dump(function(w)
			w.writer.open = function()
				local check = setmetatable({}, { __call = function() return true end })
				return { write = function() return true end, close = function() return true end }, nil, nil, nil, check
			end
		end)
		helpers.assert_eq(answer, false)
	end)

	helpers.it("leaves retention alone when the admission ended with the notice", function()
		local answer, world = dump(function(w) w.on_notice = function() w.live = false end end)
		helpers.assert_eq(answer, true)
		helpers.assert_eq(world.listed, 0)
	end)

	helpers.it("never deletes a folder named like a report", function()
		local CrashReport = require("diagnostics.engine.reports.crash_report")
		local answer, world = dump(function(w)
			for index = 1, CrashReport.MAX_REPORTS + 1 do
				w.listing[index] = { name = string.format("2026-10-24T10-00-%02dZ.json", index), kind = "directory" }
			end
		end)
		helpers.assert_eq(answer, true)
		helpers.assert_eq(world.deleted, {})
	end)

	helpers.it("logs under the reporter's own tag", function()
		local _, world = dump(none)
		helpers.assert_contains(world.lines[1], "error|diagnostics.crash_reporter|Crash report written: ")
	end)
end)

helpers.describe("crash reporter protected stack", function()
	--- Protects `fn` and returns the report's stack trace.
	local function protected(fn)
		local trace
		with_reporter(none, function(Reporter, world)
			Reporter.protect("m", fn)
			trace = Json.decode(world.parts[1]).stack_trace
		end)
		return trace
	end

	helpers.it("names the line of a runtime error inside the protected function", function()
		local line
		local trace = protected(function()
			local missing = nil
			line = debug.getinfo(1, "l").currentline + 1
			return missing.field
		end)
		local frames = trace:match("stack traceback:(.*)$")
		helpers.assert_contains(frames, "test_crash_reporter_mutants.lua:" .. line .. ":")
	end)

	helpers.it("takes the caller's stack when the handler could not describe the error", function()
		local line, described = nil, false
		local unprintable = setmetatable({}, { __tostring = function()
			if described then return "unprintable" end
			described = true
			error("no text", 0)
		end })
		local trace
		with_reporter(none, function(Reporter, world)
			local function caller()
				line = debug.getinfo(1, "l").currentline + 1
				Reporter.protect("m", function() error(unprintable) end)
				return true
			end
			caller()
			trace = Json.decode(world.parts[1]).stack_trace
		end)
		local first = trace:match("^crash\nstack traceback:\n%s*([^\n]+)")
		helpers.assert_true(first ~= nil, trace)
		helpers.assert_contains(first, "test_crash_reporter_mutants.lua:" .. line .. ":")
	end)
end)
