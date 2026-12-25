--- _shared/tests/lua/settings_documents/cleanup_session_mutation_contract.lua

--- ==============================================================================
--- MODULE: Cleanup Session Requests Contract
--- DESCRIPTION:
--- Records what one cleanup page session asks of the cleanup engine and of the
--- log for every request, and the exact page state each outcome answers. The
--- session over the real engine is covered by cleanup_session_contract.lua.
--- ==============================================================================

local helpers

local SESSION = "settings.engine.migration.cleanup_session"
local ENGINE = "settings.engine.migration.unused_keys"
local LOGGER = "core.logger.engine.logger"
local SHIM = "core.logger.engine.shim"
local REASON = "dialog.unused_keys.reason."

--- An assertion's text, without the position some Lua builds put before it.
local function unplaced(message) return (tostring(message):gsub("^[^\n]-%.lua:%d+: ", "")) end

--- A logger recording the text of each error.
local function recorder()
	local lines = {}
	return { error = function(tag, format, ...) lines[#lines + 1] = tag .. ": " .. string.format(format, ...) end }, lines
end

--- Loads the session module over recording collaborators.
--- @param answers table `find` and `remove` functions of the engine.
--- @param without_logger boolean|nil Whether the driver has no logger of its own.
--- @return table session_module
--- @return table lines Logged errors.
local function load(answers, without_logger)
	local logger, lines = recorder()
	local names = { SESSION, ENGINE, LOGGER, SHIM }
	local saved, preload = {}, package.preload[LOGGER]
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[SESSION], package.loaded[ENGINE] = nil, answers
	if without_logger then
		package.loaded[LOGGER], package.loaded[SHIM] = nil, logger
		package.preload[LOGGER] = function() error("this driver has no logger of its own") end
	else
		package.loaded[LOGGER] = logger
		package.loaded[SHIM] = { error = function() error("the driver's own logger is preferred") end }
	end
	local ok, module = pcall(require, SESSION)
	package.preload[LOGGER] = preload
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	assert(ok, module)
	return module, lines
end

--- A session whose engine offers one key and answers a scripted removal.
--- @param outcome table|function Result of the removal.
--- @param extra table|nil More session options.
local function session_with(outcome, extra)
	local keys = { { section = "old", key = "x", value = "1" } }
	local calls = { find = {}, remove = {} }
	local options = { path = "/cfg/config.toml", collect = function() end }
	for key, value in pairs(extra or {}) do options[key] = value end
	local module, lines = load({
		find = function(opts)
			calls.find[#calls.find + 1] = opts
			return { status = "ok", keys = keys, source = "bytes" }
		end,
		remove = function(opts)
			calls.remove[#calls.remove + 1] = opts
			if type(outcome) == "function" then return outcome(opts) end
			return outcome
		end,
	})
	return module.new(options), calls, lines, options, keys
end
local CLEAN = { action = "clean", session = "1" }

--- Opening a session.
local function opening_cases()
	helpers.describe("cleanup session requests: opening", function()
		helpers.it("needs a path", function()
			local module = load({})
			for _, options in ipairs({ false, "path", {}, { path = 5 } }) do
				local message = helpers.assert_throws(function() module.new(options or nil) end)
				helpers.assert_eq(unplaced(message), "cleanup session needs a path")
			end
		end)

		helpers.it("numbers each session and answers its exact preview", function()
			local calls = 0
			local keys = { { section = "old", key = "x", value = "1" } }
			local module, lines = load({ find = function()
				calls = calls + 1
				return { status = "ok", keys = keys, source = "bytes" }
			end })
			local options = { path = "/cfg/config.toml" }
			local first, second = module.new(options), module.new(options)
			helpers.assert_eq(calls, 0)
			helpers.assert_eq(first:handle("ready"), { session = "1", path = "/cfg/config.toml", keys = keys,
				status = "ready", reason_key = REASON .. "unreadable" })
			helpers.assert_eq(second:handle("ready").session, "2")
			helpers.assert_eq(calls, 2)
			first:handle("ready")
			helpers.assert_eq(calls, 2, "a page asking again is answered from its preview")
			helpers.assert_eq(first:handle({ action = "refresh", session = "1" }).status, "ready")
			helpers.assert_eq(calls, 3)
			helpers.assert_eq(lines, {})
		end)

		helpers.it("tells an empty configuration from an unreadable one", function()
			local scan = { status = "ok", keys = {} }
			local module, lines = load({ find = function()
				if type(scan) == "string" then error(scan, 0) end
				return scan
			end })
			local session = module.new({ path = "/cfg/config.toml" })
			helpers.assert_eq(session:handle("ready").status, "empty")
			scan = { status = "malformed", keys = {} }
			local state = session:handle({ action = "refresh", session = "1" })
			helpers.assert_eq({ state.status, state.reason_key }, { "failed", REASON .. "unreadable" })
			helpers.assert_eq(lines, {})
			scan = "reader unavailable"
			state = session:handle({ action = "refresh", session = "1" })
			helpers.assert_eq({ state.status, state.reason_key, state.keys }, { "failed", REASON .. "unreadable", {} })
			helpers.assert_eq(lines, { "ConfigCleanup: The configuration preview failed: reader unavailable." })
		end)

		helpers.it("logs through the shim where the driver has no logger of its own", function()
			local module, lines = load({ find = function() error("reader unavailable", 0) end }, true)
			module.new({ path = "/cfg/config.toml" }):handle("ready")
			helpers.assert_eq(lines, { "ConfigCleanup: The configuration preview failed: reader unavailable." })
		end)
	end)
end

--- The messages of the page.
local function message_cases()
	helpers.describe("cleanup session requests: page messages", function()
		helpers.it("answers nothing to a message it does not know", function()
			local session, calls = session_with({ status = "removed" })
			session:handle("ready")
			for _, payload in ipairs({ false, "clean", 5, {}, { action = "refresh" }, { action = "other", session = "1" },
				{ session = "1" }, { action = "refresh", session = "2" }, { action = "refresh", session = "" } }) do
				helpers.assert_nil(session:handle(payload or nil))
			end
			helpers.assert_eq({ #calls.find, #calls.remove }, { 1, 0 })
		end)

		helpers.it("closes for its own page or one that never got its session", function()
			for token, closed in pairs({ ["1"] = true, [""] = true, ["2"] = false }) do
				local session = session_with({ status = "removed" })
				session:handle("ready")
				helpers.assert_nil(session:handle({ action = "close", session = token }))
				helpers.assert_eq(session:handle("ready") == nil, closed, "token " .. token)
			end
			local session, calls = session_with({ status = "removed" })
			session:close()
			helpers.assert_nil(session:handle("ready"))
			helpers.assert_eq(#calls.find, 0)
		end)

		helpers.it("cleans only a preview that offers keys", function()
			local session, calls = session_with({ status = "removed" })
			helpers.assert_nil(session:handle(CLEAN), "nothing was previewed yet")
			helpers.assert_eq(#calls.remove, 0)
		end)
	end)
end

--- The removal request and its adoption.
local function adoption_cases()
	helpers.it("hands the engine the previewed keys and source beside the host's options", function()
		local adopted = {}
		local result = { status = "removed", backup = "/cfg/copy.toml", removed = 7 }
		local session, calls, lines, options, keys = session_with(result,
			{ stamp = "s", on_removed = function(...) adopted[#adopted + 1] = { ... } end })
		session:handle("ready")
		helpers.assert_eq(session:handle(CLEAN), { session = "1", path = "/cfg/config.toml", keys = {},
			status = "removed", backup = "/cfg/copy.toml", removed = 7, reason_key = REASON .. "unreadable" })
		helpers.assert_eq(#calls.remove, 1)
		helpers.assert_eq(calls.remove[1], { path = "/cfg/config.toml", stamp = "s", collect = options.collect,
			on_removed = options.on_removed, keys = keys, expected_source = "bytes" })
		helpers.assert_true(rawequal(calls.remove[1].keys, keys), "the engine checks the previewed rows themselves")
		helpers.assert_nil(options.keys, "the host's options are not edited")
		helpers.assert_true(rawequal(calls.find[1], options))
		helpers.assert_eq(adopted, { { result } })
		helpers.assert_eq(lines, {})
	end)

	helpers.it("cleans without an adoption callback", function()
		local session, _, lines = session_with({ status = "removed", backup = "b", removed = 1 })
		session:handle("ready")
		helpers.assert_eq(session:handle(CLEAN).status, "removed")
		helpers.assert_eq(lines, {})
	end)

	helpers.it("logs an adoption that raises and keeps the removal", function()
		local session, _, lines = session_with({ status = "removed", backup = "b", removed = 1 },
			{ on_removed = function() error("no baseline", 0) end })
		session:handle("ready")
		helpers.assert_eq(session:handle(CLEAN).status, "removed")
		helpers.assert_eq(lines, { "ConfigCleanup: Configuration was cleaned but adoption failed: no baseline." })
	end)
end

--- Refused, raised and concurrent removals.
local function outcome_cases()
	helpers.it("answers nothing once the adoption closed the window", function()
		local session
		session = session_with({ status = "removed", removed = 1, backup = "/cfg/b" },
			{ on_removed = function() session:close() end })
		local token = session:handle("ready").session
		helpers.assert_nil(session:handle({ action = "clean", session = token }))
	end)

	helpers.it("keeps the preview when the file changed under it", function()
		local session, _, lines, _, keys = session_with({ status = "changed" },
			{ on_removed = function() error("nothing was removed") end })
		session:handle("ready")
		helpers.assert_eq(session:handle(CLEAN), { session = "1", path = "/cfg/config.toml", keys = keys,
			status = "changed", reason_key = REASON .. "unreadable" })
		helpers.assert_eq(lines, {})
	end)

	helpers.it("names why each refused removal changed nothing", function()
		for status, reason in pairs({ backup_failed = "backup", unreadable = "unreadable", write_failed = "write" }) do
			local session, _, _, _, keys = session_with({ status = status })
			session:handle("ready")
			helpers.assert_eq(session:handle(CLEAN), { session = "1", path = "/cfg/config.toml", keys = keys,
				status = "failed", reason_key = REASON .. reason }, status)
		end
		local session = session_with({ status = "vanished" })
		session:handle("ready")
		local message = helpers.assert_throws(function() session:handle(CLEAN) end)
		helpers.assert_eq(unplaced(message), "unknown cleanup outcome")
	end)

	helpers.it("logs a removal that raises and accepts a later request", function()
		local session, calls, lines = session_with(function() error("engine down", 0) end)
		session:handle("ready")
		local state = session:handle(CLEAN)
		helpers.assert_eq({ state.status, state.reason_key }, { "failed", REASON .. "write" })
		helpers.assert_eq(lines, { "ConfigCleanup: The cleanup transaction failed: engine down." })
		helpers.assert_eq(session:handle({ action = "refresh", session = "1" }).status, "ready")
		session:handle(CLEAN)
		helpers.assert_eq(#calls.remove, 2)
	end)

	helpers.it("answers nothing while a removal runs", function()
		local session, calls
		local during = {}
		session, calls = session_with(function()
			during = { session:handle("ready") == nil, session:handle({ action = "refresh", session = "1" }) == nil }
			return { status = "removed", backup = "b", removed = 1 }
		end)
		session:handle("ready")
		session:handle(CLEAN)
		helpers.assert_eq(during, { true, true })
		helpers.assert_eq(#calls.find, 1)
	end)
end

--- Every removal outcome.
local function removal_cases()
	helpers.describe("cleanup session requests: removal outcomes", function()
		adoption_cases()
		outcome_cases()
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	opening_cases()
	message_cases()
	removal_cases()
end
