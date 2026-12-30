--- tests/support/ai/key_migration_world.lua

--- ==============================================================================
--- MODULE: Key Migration World
--- DESCRIPTION:
--- Fake ports under ai/engine/settings/api_key_migration.lua. Every probe, store,
--- deletion and timer is recorded and answers only when a case says so, so a case
--- decides the order in which a shutdown and a late answer meet.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.ai.engine.runtime.recording_logger")

local M = {}

local MODULE = "ai.engine.settings.api_key_migration"
local LOGGER = "core.logger.engine.shim"

local KEYS = { { id = "a", token = "ka" }, { id = "b", token = "kb" } }
local TIMINGS = { probe_ms = 111, store_ms = 222, retry_ms = 60000, retry_max_ms = 150000 }

--- An operation that counts its cancellations.
--- @param world table
--- @param kind string
--- @return table operation
local function operation(world, kind)
	return { cancel = function()
		world.cancelled[#world.cancelled + 1] = kind
		if world.on_cancel then world.on_cancel() end
	end }
end

--- The secret service port.
--- @param world table
--- @return table store
local function store_port(world)
	return {
		probe_lock_async = function(timeout_ms, callback)
			world.probes[#world.probes + 1] = { timeout_ms = timeout_ms, answer = callback }
			return operation(world, "probe")
		end,
		store_async = function(id, token, timeout_ms, callback)
			world.stores[#world.stores + 1] = { id = id, token = token, timeout_ms = timeout_ms, answer = callback }
			return operation(world, "store:" .. id)
		end,
		clear_async = function(reference, timeout_ms, callback)
			world.cleared[#world.cleared + 1] = reference
			world.clears[#world.clears + 1] = { timeout_ms = timeout_ms, answer = callback }
		end,
	}
end

--- The entries file port.
--- @param world table
--- @return table entries
local function entries_port(world)
	return {
		plaintext_keys = function()
			world.listings = world.listings + 1
			if world.listing_error then error(world.listing_error, 0) end
			return world.keys
		end,
		publish_migrated = function(stored, tokens)
			world.published[#world.published + 1] = { stored = stored, tokens = tokens }
			return unpack(world.publication, 1, 4)
		end,
	}
end

--- The timer port.
--- @param world table
--- @return table scheduler
local function scheduler_port(world)
	return {
		after = function(delay_s, fn)
			local timer = { delay_s = delay_s, fire = fn }
			world.timers[#world.timers + 1] = timer
			return timer
		end,
		cancel = function(timer)
			world.retired[#world.retired + 1] = timer
			return world.cancel_answer
		end,
	}
end

--- A world whose ports answer nothing yet.
--- @return table world
local function new_world()
	local world = { keys = KEYS, publication = { true }, listings = 0, cancel_answer = true, probes = {}, stores = {},
		cleared = {}, clears = {}, published = {}, timers = {}, retired = {}, cancelled = {} }
	world.ports = { entries = entries_port(world), store = store_port(world), scheduler = scheduler_port(world),
		timings = TIMINGS }

	--- Fires the newest timer and leaves the attempt at its probe.
	function world.attempt() world.timers[#world.timers].fire() end
	--- Fires the newest timer and answers its probe.
	function world.attempt_with_lock(lock, reason)
		world.attempt()
		world.probes[#world.probes].answer(lock, reason)
	end
	--- Answers the newest store.
	function world.answer_store(reference, reason) world.stores[#world.stores].answer(reference, reason) end
	--- Runs one attempt that stores both keys.
	function world.store_both()
		world.attempt_with_lock("unlocked")
		world.answer_store("ref-a")
		world.answer_store("ref-b")
	end
	return world
end

--- Declares a case over a fresh module that is not initialized yet.
--- @param name string
--- @param body function Receives (migration, world).
function M.bare_case(name, body)
	helpers.it(name, function()
		local world = new_world()
		local saved = package.loaded[LOGGER]
		package.loaded[LOGGER] = RecordingLogger.attach(world)
		local loaded, migration = pcall(helpers.fresh_module, MODULE)
		package.loaded[LOGGER] = saved
		if not loaded then error(migration, 0) end
		body(migration, world)
	end)
end

--- Declares a case over a started migration: its first timer is armed.
--- @param name string
--- @param body function Receives (migration, world).
function M.case(name, body)
	M.bare_case(name, function(migration, world)
		helpers.assert_eq(migration.init(world.ports), true)
		helpers.assert_eq(migration.start(), true)
		body(migration, world)
	end)
end

return M
