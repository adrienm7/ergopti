--- tests/unit/ai/engine/remote_api/test_remote_token_late_waiter.lua

--- ==============================================================================
--- MODULE: Remote Keychain Token — a later waiter leaves
--- DESCRIPTION:
--- A waiter that joined a pending Keychain read and then cancels removes itself,
--- never the waiter that started the read. When the entries change, each waiter
--- hears it, also the one whose read ends while another is being withdrawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote token: a later waiter leaves", function()
	helpers.it("keeps the first waiter waiting for its answer", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local first, second = Cases.resolve(world), Cases.resolve(world)
			helpers.assert_eq(second.lease.cancel(), true)
			world.reads[1].done(true, "clear")
			helpers.assert_eq(#second.answers, 0)
			helpers.assert_eq({ #first.answers, first.answers[1] and first.answers[1].token }, { 1, "clear" })
		end)
	end)

	helpers.it("answers every waiter when one read ends while the other is withdrawn", function()
		World.with(nil, function(world)
			local entry = Cases.entry("a", "keychain:a")
			world.select(entry)
			local first = Cases.resolve(world)
			entry.token = "keychain:b"
			local second = Cases.resolve(world)
			helpers.assert_eq(#world.reads, 2)
			world.reads[1].on_cancel = function() world.reads[2].done(false, nil, "gone") end
			world.reads[2].on_cancel = function() world.reads[1].done(false, nil, "gone") end
			world.remote.set_entries({ Cases.entry("a", "keychain:c") })
			helpers.assert_eq({ #first.answers, #second.answers }, { 1, 1 })
		end)
	end)
end)

return true
