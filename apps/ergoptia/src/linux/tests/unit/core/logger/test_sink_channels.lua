--- tests/unit/core/logger/test_sink_channels.lua

--- ==============================================================================
--- MODULE: Logger Sink Channels
--- DESCRIPTION:
--- What happens to the lines themselves: which file receives which severity,
--- when a refused file is tried again, what the file says about the lines it
--- missed, and what moves at midnight.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")

local MAIN, ERRORS = World.MAIN, World.ERRORS

--- The notice a reopened file starts with.
--- @param stamp string
--- @param counted string The count and its noun.
--- @return string
local function notice(stamp, counted)
	return stamp .. " [WARNING] [logger_sink] " .. counted .. " not written to the log file while it refused writes.\n"
end

--- Runs a case on an installed sink whose main file refuses its next flush.
--- @param body function Receives (Sink, W, emit).
local function with_refused_main(body)
	World.run(function(Sink, W)
		World.install(Sink, W)
		W.fail[MAIN] = "flush"
		W.logger.emit(World.line("refused"), "info")
		W.files[MAIN] = nil
		body(Sink, W, function(message) W.logger.emit(World.line(message), "info") end)
	end)
end




-- =================================
-- =================================
-- ======= 1/ Routing ==============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-routing", function()
	helpers.it("every line reaches stdout and the daily file; only warn and error reach the mirror", function()
		for _, variant in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
			World.run(function(Sink, W)
				World.install(Sink, W)
				local line = World.line("m-" .. variant)
				W.logger.emit(line, variant)
				helpers.assert_eq(W.console, { line .. "\n" }, variant)
				helpers.assert_eq(W.console_flushes, 1, variant)
				helpers.assert_eq(W.text(MAIN), line .. "\n", variant)
				helpers.assert_eq(W.text(ERRORS), (variant == "warn" or variant == "error") and line .. "\n" or "", variant)
				helpers.assert_eq(W.on(MAIN)[1].flushes, 1, variant)
			end)
		end
	end)

	helpers.it("the message is redacted, the core's own prefix is kept, a foreign shape is redacted whole", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local prefix = "2030-03-15 10:00:00:000 [INFO] [" .. World.USER .. "] "
			W.logger.emit(prefix .. World.USER .. " left", "info")
			W.logger.emit("free " .. World.USER .. " text", "info")
			helpers.assert_eq(W.console, { prefix .. "<user> left\n", "free <user> text\n" })
		end)
	end)

	helpers.it("the followed configuration directory is masked until it is dropped", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			W.logger.emit("first " .. W.config_dir .. "/Secretpack", "info")
			Sink.follow_config_dir("/srv/Moved Folder")
			W.logger.emit("second /srv/Moved Folder/Secretpack", "info")
			Sink.follow_config_dir("")
			W.logger.emit("third /srv/Moved Folder/Secretpack", "info")
			helpers.assert_eq(W.console, { "first <config>/<name>\n", "second <config>/<name>\n",
				"third /srv/Moved Folder/Secretpack\n" })
			helpers.assert_eq(pcall(Sink.follow_config_dir, 4), false)
		end)
	end)
end)




-- =================================
-- =================================
-- ======= 2/ Refused files ========
-- =================================
-- =================================

helpers.describe("linux-logger-sink-retry", function()
	helpers.it("a refused file is left alone for one interval, then reopened for appending", function()
		for _, case in ipairs({ { 499, false }, { 500, true }, { 501, true } }) do
			with_refused_main(function(_, W, emit)
				W.fail[MAIN] = nil
				local opens = #W.opens
				W.clock = W.clock + case[1]
				emit("again")
				helpers.assert_eq(#W.opens - opens, case[2] and 1 or 0, "after " .. case[1] .. " ms")
				if case[2] then helpers.assert_eq(W.opens[#W.opens], { path = MAIN, mode = "a" }) end
			end)
		end
	end)

	helpers.it("the reopened file first counts every missed line, in the singular for one", function()
		with_refused_main(function(_, W, emit)
			W.fail[MAIN] = nil
			W.clock = W.clock + 500
			emit("back")
			helpers.assert_eq(W.text(MAIN), notice("2030-03-15 10:00:00:000", "1 line was") .. World.line("back") .. "\n")
			W.files[MAIN] = nil
			emit("healthy")
			helpers.assert_eq(W.text(MAIN), World.line("healthy") .. "\n", "the count is not repeated")
		end)
		with_refused_main(function(_, W, emit)
			emit("skipped one")
			emit("skipped two")
			W.fail[MAIN] = nil
			W.clock = W.clock + 500
			W.logger.emit("no stamp here", "info")
			helpers.assert_eq(W.text(MAIN), notice("2030-03-15 12:34:56:000", "3 lines were") .. "no stamp here\n")
		end)
	end)

	helpers.it("a reopening that is refused counts the line and waits a full interval again", function()
		for _, refusal in ipairs({ true, "raise" }) do
			with_refused_main(function(_, W, emit)
				W.fail[MAIN] = nil
				W.refuse[MAIN] = refusal
				W.clock = W.clock + 500
				emit("still refused")
				local opens = #W.opens
				W.refuse[MAIN] = nil
				W.clock = W.clock + 499
				emit("too early")
				helpers.assert_eq(#W.opens, opens)
				W.clock = W.clock + 1
				emit("back")
				helpers.assert_eq(W.text(MAIN), notice("2030-03-15 10:00:00:000", "3 lines were") .. World.line("back") .. "\n")
			end)
		end
	end)

end)

helpers.describe("linux-logger-sink-retry-notice", function()
	helpers.it("a reopened file that refuses the count is closed, silent, and retried later", function()
		with_refused_main(function(Sink, W, emit)
			W.fail[MAIN] = "write"
			W.clock = W.clock + 500
			emit("lost")
			helpers.assert_eq(W.on(MAIN)[2].writes, 1, "the line is not written after a refused notice")
			helpers.assert_eq(W.on(MAIN)[2].closes, 1)
			helpers.assert_eq(#W.stderr, 1, "only the first refusal is reported")
			helpers.assert_eq(Sink.is_file_sink_active(), false)
			local opens = #W.opens
			W.clock = W.clock + 499
			emit("too early")
			helpers.assert_eq(#W.opens, opens)
			W.fail[MAIN] = nil
			W.clock = W.clock + 1
			emit("back")
			helpers.assert_eq(W.text(MAIN), notice("2030-03-15 10:00:00:000", "3 lines were") .. World.line("back") .. "\n")
		end)
	end)

	helpers.it("a line refused right after the count is not reported twice and stays counted", function()
		with_refused_main(function(_, W, emit)
			W.fail[MAIN] = function(stage, handle) return stage == "write" and handle.writes > 1 and stage end
			W.clock = W.clock + 500
			emit("lost")
			helpers.assert_eq(#W.stderr, 1)
			W.fail[MAIN] = nil
			W.files[MAIN] = nil
			W.clock = W.clock + 500
			emit("back")
			helpers.assert_eq(W.text(MAIN), notice("2030-03-15 10:00:00:000", "2 lines were") .. World.line("back") .. "\n")
		end)
	end)

end)

helpers.describe("linux-logger-sink-retry-episodes", function()
	helpers.it("a new episode after a recovery is reported again", function()
		with_refused_main(function(_, W, emit)
			W.fail[MAIN] = nil
			W.clock = W.clock + 500
			emit("back")
			W.fail[MAIN] = "write"
			emit("refused again")
			helpers.assert_eq(#W.stderr, 2)
			helpers.assert_contains(W.stderr[2], "[logger_sink] main")
			helpers.assert_contains(W.stderr[2], "write refused")
		end)
	end)

	helpers.it("without a readable retry interval a refused file stays retired", function()
		for _, interval in ipairs({ 0, -1, "500", false }) do
			World.run(function(Sink, W)
				W.interval = interval or nil
				World.install(Sink, W)
				W.fail[MAIN] = "write"
				W.logger.emit(World.line("refused"), "info")
				W.fail[MAIN] = nil
				local opens = #W.opens
				W.clock = W.clock + 1000000
				W.logger.emit(World.line("later"), "info")
				helpers.assert_eq(#W.opens, opens, "interval " .. tostring(interval))
			end)
		end
	end)

	helpers.it("a mirror refused at install waits one interval, then catches up in its own file", function()
		World.run(function(Sink, W)
			W.refuse[ERRORS] = true
			World.install(Sink, W)
			W.refuse[ERRORS] = nil
			W.clock = W.clock + 499
			W.logger.emit(World.line("one", "ERROR"), "error")
			helpers.assert_eq(#W.on(ERRORS), 0)
			W.clock = W.clock + 1
			W.logger.emit(World.line("two", "ERROR"), "error")
			helpers.assert_eq(W.text(ERRORS), notice("2030-03-15 10:00:00:000", "1 line was")
				.. World.line("two", "ERROR") .. "\n")
			helpers.assert_eq(W.text(MAIN), World.line("one", "ERROR") .. "\n" .. World.line("two", "ERROR") .. "\n")
		end)
	end)
end)




-- =================================
-- =================================
-- ======= 3/ Midnight =============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-rollover", function()
	helpers.it("a line of a new day closes both files, opens both of that day and sweeps again", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local old_main, old_errors = W.on(MAIN)[1], W.on(ERRORS)[1]
			W.day, W.listed = "2030-03-16", nil
			W.logger.emit(World.line("next day", "ERROR"), "error")
			helpers.assert_eq(old_main.closes, 1)
			helpers.assert_eq(old_errors.closes, 1)
			helpers.assert_eq(W.text(World.main_file(World.DIR, "2030-03-16")), World.line("next day", "ERROR") .. "\n")
			helpers.assert_eq(W.text(World.errors_file(World.DIR, "2030-03-16")), World.line("next day", "ERROR") .. "\n")
			helpers.assert_eq(W.listed, World.DIR)
			helpers.assert_eq(Sink.main_log_path(), World.main_file(World.DIR, "2030-03-16"))
			helpers.assert_eq(Sink.errors_log_path(), World.errors_file(World.DIR, "2030-03-16"))
		end)
	end)

	helpers.it("a line of the same day opens nothing more", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			W.listed = nil
			W.logger.emit(World.line("same"), "info")
			helpers.assert_eq(#W.opens, 2)
			helpers.assert_eq(W.listed, nil)
		end)
	end)

	helpers.it("uninstall closes both files and returns the core to its defaults", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			local main, errors = W.on(MAIN)[1], W.on(ERRORS)[1]
			Sink.uninstall(W.logger)
			helpers.assert_eq(main.closes, 1)
			helpers.assert_eq(errors.closes, 1)
			helpers.assert_eq(W.logger.sinks[#W.logger.sinks], false)
			helpers.assert_eq(W.logger.disarmed, 1)
			helpers.assert_true(W.logger.timestamp_fn == W.logger.default_timestamp)
			helpers.assert_eq(Sink.is_installed(), false)
			helpers.assert_eq(Sink.is_file_sink_active(), false)
			Sink.uninstall(W.logger)
			helpers.assert_eq(main.closes, 1, "a released handle is not closed twice")
			helpers.assert_eq(errors.closes, 1, "a released mirror is not closed twice")
			Sink.uninstall(nil)
			Sink.uninstall({})
		end)
	end)

	helpers.it("a second install after uninstall starts from nothing", function()
		World.run(function(Sink, W)
			W.refuse[MAIN] = true
			World.install(Sink, W)
			Sink.uninstall(W.logger)
			W.refuse[MAIN] = nil
			helpers.assert_eq(World.install(Sink, W), true, "the stdout-only state does not survive")
			W.fail[MAIN] = "write"
			W.logger.emit(World.line("refused"), "info")
			Sink.uninstall(W.logger)
			W.fail[MAIN], W.files[MAIN] = nil, nil
			World.install(Sink, W)
			W.logger.emit(World.line("fresh"), "info")
			helpers.assert_eq(W.text(MAIN), World.line("fresh") .. "\n", "no count is carried over")
		end)
	end)
end)
