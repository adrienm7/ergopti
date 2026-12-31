--- tests/unit/core/logger/test_sink_edges.lua

--- ==============================================================================
--- MODULE: Logger Sink Edges
--- DESCRIPTION:
--- The corners of the sink: registry values read once, a registry that loads as
--- nothing, refusals that happen with nothing missed, what an uninstall forgets,
--- and an install the core itself refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")
local AppDirs = require("core.fs._generated.app_dirs")

local MAIN, ERRORS = World.MAIN, World.ERRORS
local TIMINGS = "core.timing.engine.timings"

--- An expired daily log entry.
--- @return table entry
local function expired_entry()
	return { name = AppDirs.files.unified_prefix .. "2000-01-01" .. AppDirs.files.extension, kind = "file" }
end

--- Makes the timing registry load as nothing while the case runs.
--- @param body function
local function without_registry(body)
	local loaded, preload = package.loaded[TIMINGS], package.preload[TIMINGS]
	package.loaded[TIMINGS] = nil
	package.preload[TIMINGS] = function() return false end
	local ok, err = pcall(body)
	package.loaded[TIMINGS], package.preload[TIMINGS] = loaded, preload
	if not ok then error(err, 0) end
end

helpers.describe("linux-logger-sink-registry", function()
	helpers.it("the retention period and the retry interval are read once", function()
		World.run(function(Sink, W)
			W.entries = { expired_entry() }
			World.install(Sink, W)
			W.days, W.day = nil, "2030-03-16"
			W.logger.emit(World.line("next day"), "info")
			helpers.assert_eq(#W.removed, 2, "the rollover sweeps with the period read at install")
		end)
		World.run(function(Sink, W)
			World.install(Sink, W)
			W.fail[MAIN] = "write"
			W.logger.emit(World.line("refused"), "info")
			W.fail[MAIN] = nil
			W.logger.emit(World.line("reads the interval"), "info")
			W.interval, W.clock = 100000, W.clock + 500
			W.logger.emit(World.line("back"), "info")
			helpers.assert_eq(#W.on(MAIN), 2)
		end)
	end)

	helpers.it("a one millisecond interval is a readable one", function()
		World.run(function(Sink, W)
			W.interval = 1
			World.install(Sink, W)
			W.fail[MAIN] = "write"
			W.logger.emit(World.line("refused"), "info")
			W.fail[MAIN], W.clock = nil, W.clock + 1
			W.logger.emit(World.line("back"), "info")
			helpers.assert_eq(#W.on(MAIN), 2)
		end)
	end)

	helpers.it("a registry that loads as nothing keeps dated logs and leaves refusals retired", function()
		World.run(function(Sink, W)
			without_registry(function()
				package.loaded[TIMINGS] = nil
				W.entries = { expired_entry() }
				helpers.assert_eq(World.install(Sink, W), true)
				helpers.assert_eq(#W.removed, 0)
				W.fail[MAIN] = "write"
				W.logger.emit(World.line("refused"), "info")
				W.fail[MAIN], W.clock = nil, W.clock + 1000000
				W.logger.emit(World.line("later"), "info")
				helpers.assert_eq(#W.on(MAIN), 1)
			end)
		end)
	end)
end)

helpers.describe("linux-logger-sink-nothing-missed", function()
	helpers.it("a mirror reopened before any error line starts without a count", function()
		World.run(function(Sink, W)
			W.refuse[ERRORS] = true
			World.install(Sink, W)
			W.refuse[ERRORS], W.clock = nil, W.clock + 500
			W.logger.emit(World.line("first", "ERROR"), "error")
			helpers.assert_eq(W.text(ERRORS), World.line("first", "ERROR") .. "\n")
		end)
	end)

	helpers.it("a mirror still refused at its first retry is not reported a second time", function()
		World.run(function(Sink, W)
			W.refuse[ERRORS] = true
			World.install(Sink, W)
			W.clock = W.clock + 500
			W.logger.emit(World.line("first", "ERROR"), "error")
			helpers.assert_eq(#W.stderr, 1)
		end)
	end)

	helpers.it("a mirror refused in a new folder waits a whole interval from that move", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			W.logs_dir = "/moved/logs"
			local mirror = World.errors_file(W.logs_dir)
			W.refuse[mirror], W.clock = true, W.clock + 100000
			helpers.assert_eq(Sink.repoint(), true)
			local function tries()
				local count = 0
				for _, open in ipairs(W.opens) do if open.path == mirror then count = count + 1 end end
				return count
			end
			W.logger.emit(World.line("first", "ERROR"), "error")
			helpers.assert_eq(tries(), 1, "the move's own try")
			W.clock = W.clock + W.interval
			W.logger.emit(World.line("second", "ERROR"), "error")
			helpers.assert_eq(tries(), 2)
		end)
	end)

	helpers.it("a main file refused at a rollover waits a whole interval before one retry", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local tomorrow = World.main_file(World.DIR, "2030-03-16")
			W.day, W.refuse[tomorrow] = "2030-03-16", true
			W.logger.emit(World.line("one"), "info")
			W.refuse[tomorrow] = nil
			W.clock = W.clock + 499
			W.logger.emit(World.line("two"), "info")
			helpers.assert_eq(#W.on(tomorrow), 0, "no retry inside the interval")
			W.clock = W.clock + 1
			W.logger.emit(World.line("three"), "info")
			helpers.assert_contains(W.text(tomorrow), "2 lines were not written")
		end)
	end)
end)

helpers.describe("linux-logger-sink-forgets", function()
	helpers.it("an uninstall forgets the missed lines and the followed directory", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			Sink.follow_config_dir("/srv/Old Folder")
			W.fail[MAIN] = "write"
			W.logger.emit(World.line("refused"), "info")
			Sink.uninstall(W.logger)
			W.list_error = "EACCES"
			Sink.install(W.logger, { log_dir = "/srv/Old Folder/Named",
				redaction_context = { home = World.HOME, user = World.USER } })
			helpers.assert_contains(W.stderr[#W.stderr], "/srv/Old Folder/Named")
			local reports = #W.stderr
			W.fail[World.main_file("/srv/Old Folder/Named")] = "write"
			W.logger.emit(World.line("refused again"), "info")
			helpers.assert_eq(#W.stderr, reports + 1, "a first refusal is reported again")
		end)
	end)

	helpers.it("an install the core refuses names no folder and hands out no redactor", function()
		World.run(function(Sink, W)
			W.logs_dir = "/configured"
			W.logger.set_sink = function() error("core refused") end
			helpers.assert_eq(pcall(World.install, Sink, W), false)
			helpers.assert_eq(Sink.is_installed(), false)
			helpers.assert_eq(Sink.log_dir(), "/configured")
			helpers.assert_eq(Sink.capture_redactor(), nil)
		end)
	end)

	helpers.it("lines of one second format the calendar once", function()
		World.run(function(Sink)
			local micro, formats, date = 0, 0, os.date
			local stamp = Sink.timestamp_provider(function() return 7200, micro end)
			os.date = function(...) formats = formats + 1; return date(...) end
			local ok, err = pcall(function()
				stamp()
				micro = 5000
				stamp()
				helpers.assert_eq(formats, 1)
			end)
			os.date = date
			if not ok then error(err, 0) end
		end)
	end)
end)
