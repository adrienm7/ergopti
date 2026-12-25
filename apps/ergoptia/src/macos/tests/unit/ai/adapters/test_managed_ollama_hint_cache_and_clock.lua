--- tests/unit/ai/adapters/test_managed_ollama_hint_cache_and_clock.lua

--- ==============================================================================
--- MODULE: Runtime Metadata — Cache Identity, Live Child And Lost Clock
--- DESCRIPTION:
--- A cached answer serves only the very files it was read from, a running
--- reader is left alone, and a clock lost before the deadline timer is armed
--- ends the request without raising.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hint = require("tests.support.ai.managed_hint_fixture")
local with_hint, get, finish = Hint.with_hint, Hint.get, Hint.finish

--- Reads the metadata once, then lets `change` alter the world before the next.
--- @return number spawns Readers started in all.
local function spawns_after(change)
	local spawns = 0
	with_hint(function(hint, world)
		get(hint)
		finish(world)
		helpers.assert_true(get(hint) ~= nil)
		change(world, hint)
		get(hint)
		spawns = #world.spawns
	end)
	return spawns
end

helpers.describe("runtime metadata cache", function()
	helpers.it("reads again when two neighbouring attributes trade a digit", function()
		helpers.assert_eq(spawns_after(function(world)
			world.attributes.size, world.attributes.modification = 12, 3
		end), 1 + 1)
		with_hint(function(hint, world)
			world.attributes.size, world.attributes.modification = 1, 23
			get(hint)
			finish(world)
			world.attributes.size, world.attributes.modification = 12, 3
			get(hint)
			helpers.assert_eq(#world.spawns, 2)
		end)
	end)

	helpers.it("forgets the answer once a file is missing, though it comes back unchanged", function()
		helpers.assert_eq(spawns_after(function(world, hint)
			world.missing = world.files[1]
			helpers.assert_nil(get(hint))
			world.missing = nil
		end), 2)
	end)
end)

helpers.describe("runtime metadata reader", function()
	helpers.it("is not terminated while it runs within its deadline", function()
		with_hint(function(hint, world)
			get(hint)
			get(hint)
			helpers.assert_eq({ #world.spawns, #world.terminated }, { 1, 0 })
		end)
	end)

	helpers.it("gives up without raising when the clock is lost before the timer", function()
		with_hint(function(hint, world)
			world.clock_sequence = { 1000, "raise" }
			local ok, value = pcall(get, hint)
			helpers.assert_eq({ ok, value }, { true })
			helpers.assert_eq({ #world.timers, #world.spawns }, { 0, 0 })
		end)
	end)

	helpers.it("reports a refused answer on its own log channel", function()
		with_hint(function(hint, world)
			local channels = {}
			package.loaded["core.logger.engine.logger"].warn = function(channel) channels[#channels + 1] = channel end
			get(hint)
			finish(world, 1, "", "refused")
			helpers.assert_eq(channels, { "managed_ollama_hint" })
		end)
	end)
end)

return true
