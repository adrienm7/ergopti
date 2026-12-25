--- tests/unit/ai/engine/settings/entries/test_api_token_store_log_outcomes.lua

--- ==============================================================================
--- MODULE: API Token Store Log Outcomes
--- DESCRIPTION:
--- What the store tells the log about each key it moved or could not move, and
--- the answers it gives when a port is missing or says nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.token_store_world")

local MODULE = "ai.engine.settings.api_token_store"
local LOGGER = "core.logger.engine.shim"
local HEX = World.HEX

--- Runs a body over the store with its log lines kept, module name included.
--- @param world table
--- @param body function Receives (store, lines).
local function with_logged_store(world, body)
	local lines = {}
	local saved = package.loaded[LOGGER]
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(module, message, ...)
			lines[#lines + 1] = { level = level, module = module, text = message:format(...) }
		end
	end })
	local ran, failure = pcall(World.with_store, world, function(store) body(store, lines) end)
	package.loaded[LOGGER] = saved
	if not ran then error(failure, 0) end
end

--- One line of the store's own log.
local function line(level, text)
	return { level = level, module = MODULE, text = text }
end

--- A test keyring that answers what the case says.
--- @param answers table { unavailable?, store?, lookup?, clear? } each a list of returns.
local function backend(answers)
	return {
		unavailable = function() return answers.unavailable end,
		store = function() return unpack(answers.store or { true }) end,
		lookup = function() return unpack(answers.lookup or {}, 1, 2) end,
		clear = function() return unpack(answers.clear or { true }) end,
	}
end

--- Runs one call over that keyring and returns its results and log lines.
--- @param answers table
--- @param call function Receives the store.
--- @return table results, table lines
local function against(answers, call)
	local results, seen
	with_logged_store(World.new_world(), function(store, lines)
		store._set_backend_for_test(backend(answers))
		results, seen = { call(store) }, lines
	end)
	return results, seen
end

helpers.describe("api_token_store: what a stored or refused key leaves in the log", function()
	helpers.it("names the item it stored", function()
		local results, lines = against({}, function(store) return store.store("entry", "csk-CANARY") end)
		helpers.assert_eq(results, { World.REFERENCE })
		helpers.assert_eq(lines, { line("info", "API key stored in the secret service as 'entry#" .. HEX .. "'.") })
	end)

	helpers.it("says why a key was not stored", function()
		local _, missing = against({ unavailable = "no keyring" }, function(store)
			return store.store("entry", "csk-CANARY")
		end)
		helpers.assert_eq(missing, { line("error", "API key of 'entry' not stored: no keyring.") })
		local _, refused = against({ store = { false, "denied" } }, function(store)
			return store.store("entry", "csk-CANARY")
		end)
		helpers.assert_eq(refused,
			{ line("error", "API key of 'entry' not stored in the secret service: denied.") })
	end)

	helpers.it("says why keys were not read", function()
		local _, missing = against({ unavailable = "no keyring" }, function(store)
			return store.lookup_many({ World.REFERENCE, World.REFERENCE })
		end)
		helpers.assert_eq(missing, { line("error", "2 API key(s) not read: no keyring.") })
		local results, silent = against({}, function(store) return store.lookup_many({ World.REFERENCE }) end)
		helpers.assert_eq(results, { {}, { [World.REFERENCE] = "no key" } })
		helpers.assert_eq(silent,
			{ line("error", "API key 'entry#" .. HEX .. "' not read from the secret service: no key.") })
	end)

	helpers.it("does not take an empty answer for a key", function()
		local results = against({ lookup = { "" } }, function(store) return store.lookup_many({ World.REFERENCE }) end)
		helpers.assert_eq(results, { {}, { [World.REFERENCE] = "no key" } })
	end)

	helpers.it("says whether a key was deleted", function()
		local name = "entry#" .. HEX
		local _, deleted = against({}, function(store) return store.clear(World.REFERENCE) end)
		helpers.assert_eq(deleted, { line("info", "API key '" .. name .. "' deleted from the secret service.") })
		local _, missing = against({ unavailable = "no keyring" }, function(store)
			return store.clear(World.REFERENCE)
		end)
		helpers.assert_eq(missing, { line("error", "API key '" .. name .. "' not deleted: no keyring.") })
		local _, refused = against({ clear = { false, "denied" } }, function(store)
			return store.clear(World.REFERENCE)
		end)
		helpers.assert_eq(refused,
			{ line("error", "API key '" .. name .. "' not deleted from the secret service: denied.") })
	end)

	helpers.it("answers a background deletion of a test keyring as it did", function()
		local answers = {}
		local function answer(ok, reason) answers[#answers + 1] = { ok = ok, reason = not ok and reason or nil } end
		against({}, function(store) store.clear_async(World.REFERENCE, 5, answer) end)
		against({ clear = { false, "denied" } }, function(store) store.clear_async(World.REFERENCE, 5, answer) end)
		helpers.assert_eq(answers, { { ok = true }, { ok = false, reason = "denied" } })
	end)
end)

helpers.describe("api_token_store: missing or silent ports", function()
	helpers.it("refuses a key when the random source is no library", function()
		local world = World.new_world()
		world.uv = true
		local results
		with_logged_store(world, function(store)
			store._set_backend_for_test(backend({}))
			results = { store.store("entry", "csk-CANARY") }
		end)
		helpers.assert_eq(results, { nil, "secure random revision unavailable" })
	end)

	helpers.it("labels the item with the application's name", function()
		local Identifiers = require("core.text.engine.identifiers")
		local world = World.new_world()
		local calls = {}
		with_logged_store(world, function(store)
			store.store("entry", "csk-CANARY")
			store._set_async_start_for_test(World.starter(calls, { exit_code = 0 }))
			store.store_async("entry", "csk-CANARY", 5, function() end)
		end)
		local label = "--label=" .. Identifiers.app.name .. " API key entry#" .. HEX
		helpers.assert_true(world.commands[1].command:find("<" .. label .. ">", 1, true) ~= nil,
			"the item stored while the daemon waits carries its label")
		helpers.assert_eq(calls[1].args[5], label)
	end)

	helpers.it("reports a background store and deletion that the tool acknowledged", function()
		local lines
		with_logged_store(World.new_world(), function(store, seen)
			lines = seen
			store._set_async_start_for_test(World.starter({}, { exit_code = 0 }))
			store.store_async("entry", "csk-CANARY", 5, function() end)
			store.clear_async(World.REFERENCE, 5, function() end)
		end)
		helpers.assert_eq(lines, {
			line("info", "API key stored in the secret service as 'entry#" .. HEX .. "'."),
			line("info", "API key 'entry#" .. HEX .. "' deleted from the secret service."),
		})
	end)

	helpers.it("gives the exit status of a child that wrote nothing", function()
		local reason
		with_logged_store(World.new_world(), function(store)
			store._set_async_start_for_test(World.starter({}, { exit_code = 1 }))
			store.clear_async(World.REFERENCE, 5, function(_, why) reason = why end)
		end)
		helpers.assert_eq(reason, "exit status 1")
	end)

	helpers.it("reads a lock answer that starts the output", function()
		for output, expected in pairs({ ["<true>"] = "locked", ["<false>"] = "unlocked" }) do
			local state
			with_logged_store(World.new_world(), function(store)
				store._set_async_start_for_test(World.starter({}, { exit_code = 0, stdout = output }))
				store.probe_lock_async(5, function(lock) state = lock end)
			end)
			helpers.assert_eq(state, expected)
		end
	end)
end)
