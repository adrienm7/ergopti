--- tests/unit/core/logger/engine/sink/test_public_contract.lua

--- ==============================================================================
--- MODULE: Logger Public Contract Tests
--- DESCRIPTION:
--- Every module of the driver calls this surface, so its answers are pinned
--- here value by value: what each level lets through, what the error window
--- receives, what the protected-call helpers return, which privacy policies are
--- refused, and that repeat collapsing never stays half armed.
--- ==============================================================================

local helpers = require("tests.helpers")
local without_luasocket = require("tests.support.core.logger.without_luasocket")

local OWNERS = {
	"core.logger.engine.logger", "core.logger.engine", "core.logger.adapters.log_transport", "socket", "hs",
	"tests.stubs.hs", "core.timing.engine.timings",
}
local POLICY = require("tests.support.source_file").read(helpers.shared("diagnostics/data/redaction.json"))

--- Runs the real logger with its files refused and its lines observed.
--- @param callback function Receives the logger and the stamp-free lines.
local function with_logger(callback)
	helpers.with_stub_scope(OWNERS, function()
		local logger, lines = helpers.load_with_stubs("core.logger.engine.logger"), {}
		-- The repeat tick reads its interval from the registry file.
		helpers.provide_timings()
		local original_open, original_print = io.open, _G.print
		io.open = function() return nil, "no file in this fixture" end
		_G.print = function() end
		local ok, err = xpcall(function()
			logger.set_sink(function(line, variant) lines[#lines + 1] = variant .. " " .. line:sub(25) end)
			logger.set_level("DEBUG")
			callback(logger, lines)
		end, debug.traceback)
		io.open, _G.print = original_open, original_print
		if not ok then error(err, 0) end
	end)
end

--- Runs the logger before any privacy admission.
local function with_unadmitted_logger(callback)
	helpers.with_stub_scope(OWNERS, function() callback(require("core.logger.engine.logger")) end)
end

helpers.describe("logger levels", function()
	helpers.it("starts at WARNING and answers for each level", function()
		with_unadmitted_logger(function(logger)
			helpers.assert_eq(logger.current_level, logger.LEVELS.WARNING)
			helpers.assert_eq({ logger.is_enabled(logger.LEVELS.INFO), logger.is_enabled(logger.LEVELS.WARNING),
				logger.is_enabled(logger.LEVELS.ERROR) }, { false, true, true })
		end)
	end)

	helpers.it("writes each variant under its own label and module", function()
		with_logger(function(logger, lines)
			for _, name in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
				logger[name]("menu", "%s %d", name, 7)
			end
			helpers.assert_eq(logger.evidence("menu", "%s %d", "evidence", 7), true)
			helpers.assert_eq(lines, {
				"debug [DEBUG] [menu] debug 7", "trace [TRACE] [menu] trace 7", "done [DONE] [menu] done 7",
				"info [INFO] [menu] info 7", "start [START] [menu] start 7", "success [SUCCESS] [menu] success 7",
				"warn [WARNING] [menu] warn 7", "error [ERROR] [menu] error 7", "info [INFO] [menu] evidence 7",
			})
		end)
	end)

	helpers.it("counts what the level refused, evidence included", function()
		with_logger(function(logger, lines)
			logger.volume_interval()
			logger.set_level("warning")
			logger.info("menu", "hidden")
			helpers.assert_eq(logger.evidence("menu", "hidden"), false)
			helpers.assert_eq(lines, {})
			local volume = logger.volume_interval()
			helpers.assert_eq(volume.dropped, 2)
			helpers.assert_eq(logger.volume_text(volume),
				"debug=0 info=0 warn=0 error=0 dropped=2 suppressed=0 collapsed=0")
			logger.set_level("INFO")
			helpers.assert_eq(logger.evidence("menu", "shown"), true, "INFO is enough for an evidence record")
		end)
	end)

	helpers.it("refuses an unknown level at the caller's line", function()
		with_logger(function(logger)
			for _, level in ipairs({ "LOUD", true, {} }) do
				local ok, err = pcall(function() logger.set_level(level) end)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:match("([%w_]+%.lua):%d+: logger: unknown log level"),
					"test_public_contract.lua", err)
			end
			helpers.assert_eq(logger.current_level, logger.LEVELS.DEBUG)
		end)
	end)
end)

helpers.describe("logger stored level", function()
	helpers.it("applies a stored level, and the default with one warning when it is unknown", function()
		local entry = { default = "INFO", enum_values = { "DEBUG", "INFO", "WARNING", "ERROR" } }
		with_logger(function(logger, lines)
			helpers.assert_eq(logger.apply_level_setting("warning", entry),
				{ level = "WARNING", threshold = logger.LEVELS.WARNING, refused = false })
			helpers.assert_eq(logger.current_level, logger.LEVELS.WARNING)
			helpers.assert_eq(logger.apply_level_setting(nil, entry).level, "INFO")
			helpers.assert_eq(lines, {})
			helpers.assert_eq(logger.apply_level_setting("LOUD", entry).refused, true)
			helpers.assert_eq(lines, {
				"warn [WARNING] [logger] Stored log level 'LOUD' is not a declared level; using the default INFO.",
			})
		end)
	end)

	helpers.it("refuses a change while a settings transaction holds the level", function()
		local entry = { default = "INFO", enum_values = { "INFO", "ERROR" } }
		with_logger(function(logger, lines)
			local owner = { pending = function() return false end }
			helpers.assert_eq(logger.scope_acquire(owner), true)
			local before = logger.scope_capture(owner)
			helpers.assert_eq(logger.set_level("ERROR"), false)
			helpers.assert_eq(logger.apply_level_setting("LOUD", entry), false)
			helpers.assert_eq(logger.current_level, logger.LEVELS.DEBUG)
			helpers.assert_eq(lines, {})
			helpers.assert_eq(type(before), "table")
			for _, refused in ipairs({ "LOUD", 5, "warn" }) do
				helpers.assert_eq(logger.scope_apply(owner, before, refused) and true or false, false, tostring(refused))
				helpers.assert_eq(logger.current_level, logger.LEVELS.DEBUG, tostring(refused))
			end
			helpers.assert_eq(logger.scope_apply(owner, before, "ERROR"), true)
			helpers.assert_eq(logger.current_level, logger.LEVELS.ERROR)
			helpers.assert_eq(logger.scope_restore(owner, before), true)
			helpers.assert_eq(logger.current_level, logger.LEVELS.DEBUG)
			helpers.assert_eq(logger.scope_release(owner), true)
			logger.set_level("ERROR")
			helpers.assert_eq(logger.current_level, logger.LEVELS.ERROR)
		end)
	end)
end)

helpers.describe("logger error window", function()
	helpers.it("receives the module, the message and the template of an ERROR only", function()
		with_logger(function(logger)
			local shown = {}
			logger.set_error_notification_handler(function(...) shown[#shown + 1] = { ... } return true end)
			logger.error("menu", "Cannot open %s", "x.toml")
			logger.error("menu", "100% broken")
			logger.error("menu", "Bad format %d", "text")
			logger.error(5, 7)
			logger.warn("menu", "careful")
			helpers.assert_eq(shown, {
				{ "menu", "Cannot open x.toml", "Cannot open %s" }, { "menu", "100% broken", "100% broken" },
				{ "menu", "Bad format %d", "Bad format %d" }, { "5", "7", "7" },
			})
			helpers.assert_nil(logger.async_sink_status().last_error)
			logger.set_error_notification_handler("not callable")
			logger.error("menu", "unseen")
			helpers.assert_eq(#shown, 4)
		end)
	end)

	helpers.it("records a window that was not shown", function()
		for _, case in ipairs({
			{ function() return false, "no window" end, "no window" }, { function() return nil end, "nil" },
			{ function() return 1 end, "1" }, { function() error("raised", 0) end, "raised" },
		}) do
			with_logger(function(logger)
				logger.set_error_notification_handler(case[1])
				logger.error("menu", "broken")
				helpers.assert_eq(logger.async_sink_status().last_error:match("^[^\n]*"),
					"error notification delivery failed: " .. case[2])
			end)
		end
	end)

	helpers.it("still logs an object that cannot be turned into text", function()
		with_logger(function(logger)
			local shown = nil
			logger.set_error_notification_handler(function(_, message) shown = message return true end)
			local broken = setmetatable({}, { __tostring = function() error("no text") end })
			pcall(logger.error, "menu", broken)
			helpers.assert_nil(shown, "nothing was written, so no window opens")
			logger.error("menu", "next")
			helpers.assert_eq(shown, "next")
		end)
	end)
end)

helpers.describe("logger protected calls", function()
	helpers.it("pcall forwards arguments and every result, and logs a raise", function()
		with_logger(function(logger, lines)
			local result = table.pack(logger.pcall("menu", function(a, b) return a, nil, b, nil end, 1, 2))
			helpers.assert_eq({ result.n, result[1], result[2], result[4] }, { 5, true, 1, 2 })
			helpers.assert_eq(lines, {})
			helpers.assert_eq({ logger.pcall("menu", function() error("boom", 0) end) }, { false, "boom" })
			helpers.assert_eq(lines, { "error [ERROR] [menu] Exception: boom" })
		end)
	end)

	helpers.it("callback forwards every result, logs a raise and refuses a missing function", function()
		with_logger(function(logger, lines)
			local result = table.pack(logger.callback("menu", "refresh", function(a) return a, nil end, 1))
			helpers.assert_eq({ result.n, result[1], result[2] }, { 3, true, 1 })
			helpers.assert_eq(lines, {})
			helpers.assert_eq({ logger.callback("menu", "refresh", nil) }, { false, "Callback 'refresh' is not callable" })
			helpers.assert_eq(lines, { "error [ERROR] [menu] Callback 'refresh' is not callable." })
			local ok, detail = logger.callback("menu", "refresh", function() error("boom", 0) end)
			helpers.assert_eq({ ok, detail:match("^[^\n]*") }, { false, "boom" })
			-- The logged traceback may name the runner's own folder, which is redacted.
			helpers.assert_eq({ lines[2]:match("^[^\n]*"), lines[2]:sub(-1) },
				{ "error [ERROR] [menu] Callback 'refresh' raised: boom", "." })
			helpers.assert_contains(lines[2], "stack traceback:")
		end)
	end)

	helpers.it("build passes the context, returns the component, and nil after a raise", function()
		with_logger(function(logger, lines)
			helpers.assert_eq(logger.build("menu", "tray", function(ctx) return ctx.value end, { value = 9 }), 9)
			helpers.assert_eq(lines, {})
			helpers.assert_nil(logger.build("menu", "tray", function() error("boom", 0) end, {}))
			helpers.assert_eq(lines, { "error [ERROR] [menu] Build error for \"tray\": boom" })
		end)
	end)
end)

helpers.describe("logger instances", function()
	-- The shared core has one sink: a second instance takes it when it loads.
	helpers.it("gives the core back to the instance whose sink is set", function()
		with_logger(function(logger, lines)
			package.loaded["core.logger.engine.logger"] = nil
			helpers.admit_logger_privacy(require("core.logger.engine.logger"))
			logger.set_sink(function(line) lines[#lines + 1] = line:sub(25) end)
			logger.info("menu", "back")
			helpers.assert_eq(lines, { "[INFO] [menu] back" })
		end)
	end)
end)

helpers.describe("logger memory", function()
	helpers.it("keeps, counts and clears the recent lines and the open streak", function()
		with_logger(function(logger)
			logger.ring_buffer_clear()
			for _ = 1, 3 do logger.info("menu", "same") end
			helpers.assert_eq({ logger.ring_buffer_size(), #logger.ring_buffer_snapshot() }, { 1, 1 })
			helpers.assert_eq(logger.dedup_suppressed_count(), 2)
			logger.reset_dedup()
			helpers.assert_eq(logger.dedup_suppressed_count(), 0)
			logger.error("menu", "last")
			local issues = logger.session_issues()
			helpers.assert_eq({ issues.err_count, issues.warn_count, issues.last_error:sub(25) },
				{ 1, 0, "[ERROR] [menu] last" })
			logger.ring_buffer_clear()
			helpers.assert_eq({ logger.ring_buffer_size(), #logger.ring_buffer_snapshot() }, { 0, 0 })
		end)
	end)

	helpers.it("stamps lines with milliseconds and measures the streak on the replaceable clock", function()
		helpers.with_stub_scope(OWNERS, function()
			local now = 1700000000.0625
			package.loaded["socket"] = { gettime = function() return now end }
			local logger = helpers.load_with_stubs("core.logger.engine.logger")
			helpers.assert_eq(logger.timestamp_fn(), os.date("%Y-%m-%d %H:%M:%S", 1700000000) .. ":062")
			now = 1700000000.9995
			helpers.assert_eq(logger.timestamp_fn():sub(-4), ":999")
			helpers.assert_eq(logger.clock_fn(), now)
		end)
		helpers.with_stub_scope(OWNERS, function()
			without_luasocket(function()
				for _, socket in ipairs({ {}, false }) do
					package.loaded["socket"] = socket
					package.loaded["core.logger.engine.logger"] = nil
					local logger = helpers.load_with_stubs("core.logger.engine.logger")
					helpers.assert_eq(logger.clock_fn == os.time, true, "whole seconds without LuaSocket")
				end
			end)
		end)
	end)
end)

helpers.describe("logger privacy admission", function()
	local Json = require("tests.stubs.hs").json
	local ACCOUNT = { home = "/Users/zoe", user = "zoe" }

	--- Tries one admission; returns the refusal, or nil once text is redacted.
	local function refusal_of(raw, account)
		local refusal
		with_unadmitted_logger(function(logger)
			local ok, err = pcall(logger.initialize_privacy, raw, account)
			local _, redacted = pcall(logger.redact_message, "x")
			helpers.assert_eq(redacted == "x", ok, "a refused policy admits no text")
			refusal = not ok and err:match("logger: [^\n]*") or nil
		end)
		return refusal
	end

	helpers.it("refuses an incomplete account", function()
		helpers.assert_nil(refusal_of(POLICY, ACCOUNT))
		for _, account in ipairs({ "zoe", {}, { home = "/Users/zoe" }, { user = "zoe" }, { home = "", user = "zoe" },
			{ home = "/Users/zoe", user = "" }, { home = 5, user = "zoe" }, { home = "/Users/zoe", user = 5 } }) do
			helpers.assert_eq(refusal_of(POLICY, account), "logger: privacy identity unavailable")
		end
	end)

	helpers.it("refuses a policy with a missing or malformed rule", function()
		helpers.assert_eq(refusal_of(nil, ACCOUNT), "logger: canonical privacy policy unavailable")
		for _, raw in ipairs({ "{", "5" }) do
			helpers.assert_eq(refusal_of(raw, ACCOUNT), "logger: canonical privacy policy invalid")
		end
		local function changed(key, value)
			local rules = Json.decode(POLICY)
			rules[key] = value
			return refusal_of(Json.encode(rules), ACCOUNT)
		end
		for _, key in ipairs({ "home_placeholder", "account_placeholder", "secret_placeholder" }) do
			for _, value in ipairs({ "", 5, false }) do
				helpers.assert_eq(changed(key, value), "logger: canonical privacy placeholder invalid", key)
			end
		end
		for _, key in ipairs({ "min_account_name_length", "bearer_min_length" }) do
			for _, value in ipairs({ 0, -1, 1.5, "3", false }) do
				helpers.assert_eq(changed(key, value), "logger: canonical privacy bound invalid", key .. tostring(value))
			end
			helpers.assert_nil(changed(key, 1))
		end
		for _, key in ipairs({ "token_prefixes", "secret_keys" }) do
			helpers.assert_eq(changed(key, "x"), "logger: canonical privacy inventory invalid", key)
		end
		helpers.assert_eq(changed("token_prefixes", { 5 }), "logger: canonical privacy rules invalid")
	end)

	helpers.it("takes the account of the environment, USER before LOGNAME", function()
		for _, case in ipairs({
			{ { HOME = "/Users/zoe", USER = "zoezoe", LOGNAME = "ignored" }, "<user> ignored ~/x" },
			{ { HOME = "/Users/zoe", LOGNAME = "ignored" }, "zoezoe <user> ~/x" },
			{ { USER = "zoezoe" }, nil },
		}) do
			with_unadmitted_logger(function(logger)
				local original = os.getenv
				os.getenv = function(name) return case[1][name] end
				local ok = pcall(logger.initialize_privacy, POLICY)
				os.getenv = original
				helpers.assert_eq(ok, case[2] ~= nil)
				if ok then helpers.assert_eq(logger.redact_message("zoezoe ignored /USERS/ZOE/x"), case[2]) end
			end)
		end
	end)

	helpers.it("redacts text only", function()
		with_logger(function(logger)
			local ok, err = pcall(logger.redact_message, 5)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "logger: privacy requires message text")
		end)
	end)
end)

helpers.describe("logger repeat collapsing ownership", function()
	helpers.it("refuses an incomplete scheduler, and undoes a tick that was not committed", function()
		with_logger(function(logger)
			for _, scheduler in ipairs({ false, {}, { every = print }, { cancel = print } }) do
				helpers.assert_eq({ logger.enable_repeat_collapsing(scheduler or nil) },
					{ false, "repeat collapsing needs a scheduler with every() and cancel()" })
			end
			for _, case in ipairs({
				{ function() error("no run loop", 0) end, "no run loop", 0 },
				{ function() return nil, true end, "nil", 0 }, { function() return "handle", true end, "handle", 0 },
				{ function() return setmetatable({}, { __tostring = function() return "H" end }), false end, "H", 1 },
				{ function() return setmetatable({}, { __tostring = function() return "H" end }) end, "H", 1 },
			}) do
				local cancelled = 0
				helpers.assert_eq({ logger.enable_repeat_collapsing({ every = case[1], cancel = function(handle)
					helpers.assert_eq(tostring(handle), "H")
					cancelled = cancelled + 1
					error("contained")
				end }) }, { false, "repeat flush tick could not be committed: " .. case[2] })
				helpers.assert_eq(cancelled, case[3])
				helpers.assert_eq(logger.repeat_collapsing_enabled(), false)
			end
		end)
	end)

	helpers.it("stays armed while its tick refuses cancellation, then disarms once", function()
		with_logger(function(logger)
			local answer, cancelled = nil, 0
			local handle = {}
			helpers.assert_eq({ logger.enable_repeat_collapsing({
				every = function() return handle, true end,
				cancel = function(given)
					helpers.assert_eq(given == handle, true)
					cancelled = cancelled + 1
					return answer()
				end,
			}) }, { true })
			for _, case in ipairs({ { function() return false end, "false" }, { function() return 1 end, "1" },
				{ function() error("raised", 0) end, "raised" } }) do
				answer = case[1]
				helpers.assert_eq({ logger.disable_repeat_collapsing() },
					{ false, "repeat flush tick refused cancellation: " .. case[2] })
				helpers.assert_eq(logger.repeat_collapsing_enabled(), true)
			end
			answer = function() return true end
			helpers.assert_eq({ logger.disable_repeat_collapsing() }, { true })
			helpers.assert_eq({ logger.disable_repeat_collapsing() }, { true })
			helpers.assert_eq(cancelled, 4, "a released tick is not cancelled again")
			helpers.assert_eq(logger.repeat_collapsing_enabled(), false)
		end)
	end)

	helpers.it("flushes a withheld line on demand", function()
		with_logger(function(logger, lines)
			logger.enable_repeat_collapsing({ every = function() return {}, true end, cancel = function() return true end })
			for index = 1, 3 do logger.debug("menu", "tick %d", index) end
			helpers.assert_eq(#lines, 1)
			logger.flush_repeats(false)
			helpers.assert_eq(#lines, 1, "the window is still open")
			logger.flush_repeats(true)
			helpers.assert_eq(#lines, 2)
			helpers.assert_contains(lines[2], "\"tick %d\" repeated 2 more times")
			logger.disable_repeat_collapsing()
		end)
	end)
end)

return true
