--- tests/unit/ai/engine/remote_api/test_remote_token_leases.lua

--- ==============================================================================
--- MODULE: Remote Keychain Token Leases (macOS)
--- DESCRIPTION:
--- Pins who may end a pending Keychain read: the lease of each waiter, a read
--- that refuses its cancellation, and what an identity change or a stop
--- leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local entry, resolve, assert_refused = Cases.entry, Cases.resolve, Cases.assert_refused




-- =========================================
-- =========================================
-- ======= 1/ Waiter Leases ================
-- =========================================
-- =========================================

helpers.describe("remote token: each lease owns one waiter", function()
	helpers.it("cancels its own waiter and leaves the read to its sibling", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local first, second = resolve(world), resolve(world)
			helpers.assert_eq(first.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, 0, "the sibling still waits")
			helpers.assert_eq(first.lease.cancel(), true, "a second cancellation is settled")
			world.reads[1].done(true, "clear")
			helpers.assert_eq(#first.answers, 0)
			helpers.assert_eq(second.answers[1].token, "clear")
		end)
	end)

	helpers.it("the last waiter cancels the read, and the next request reads again", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local first, second = resolve(world), resolve(world)
			second.lease.cancel()
			helpers.assert_eq(first.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, 1)
			world.reads[1].done(true, "late")
			helpers.assert_eq(#first.answers + #second.answers, 0)
			local third = resolve(world)
			helpers.assert_eq(#world.reads, 2, "the late key was not cached")
			world.reads[2].done(true, "clear")
			helpers.assert_eq(third.answers[1].token, "clear")
		end)
	end)

	helpers.it("a joined waiter left alone owns the read", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local first, second = resolve(world), resolve(world)
			first.lease.cancel()
			helpers.assert_eq(second.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, 1)
		end)
	end)

	helpers.it("a waiter cancelled by its sibling's answer is not answered", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local second
			local cancelled
			world.remote.resolve_active_entry(function() cancelled = second.lease.cancel() end)
			second = resolve(world)
			world.reads[1].done(true, "clear")
			helpers.assert_eq(cancelled, true)
			helpers.assert_eq(#second.answers, 0)
			helpers.assert_eq(world.reads[1].cancels, 0, "the read is already over")
		end)
	end)

	helpers.it("cancelling one read leaves another entry reference's read shared", function()
		World.with(nil, function(world)
			local stored = entry("a", "keychain:a")
			world.select(stored)
			local first = resolve(world)
			stored.token = "keychain:b"
			resolve(world)
			helpers.assert_eq(#world.reads, 2)
			helpers.assert_eq(first.lease.cancel(), true)
			resolve(world)
			helpers.assert_eq(#world.reads, 2, "the second read is still the shared one")
		end)
	end)
end)

helpers.describe("remote token: a read that refuses its cancellation", function()
	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("keeps its waiter when the read's cancellation answers " .. outcome, function()
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				local waiter = resolve(world)
				world.read_cancel = outcome == "throw" and "throw" or false
				helpers.assert_eq(waiter.lease.cancel(), false)
				world.reads[1].done(true, "clear")
				helpers.assert_eq(waiter.answers[1].token, "clear", "a live read still answers its waiter")
			end)
		end)
	end

	helpers.it("is settled when the read completes inside its refused cancellation", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local waiter = resolve(world)
			world.read_cancel = false
			world.reads[1].on_cancel = function() world.reads[1].done(true, "clear") end
			helpers.assert_eq(waiter.lease.cancel(), true)
			helpers.assert_eq(#waiter.answers, 0, "a cancelled waiter is not answered")
			helpers.assert_eq(waiter.lease.cancel(), true)
		end)
	end)

	helpers.it("cannot settle a read whose launch returned no cancellable operation", function()
		for _, operation in ipairs({ false, {} }) do
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				world.read_operation = operation
				local waiter = resolve(world)
				helpers.assert_eq(waiter.lease.cancel(), false)
				world.reads[1].done(true, "clear")
				helpers.assert_eq(waiter.answers[1].token, "clear")
			end)
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Superseded Reads =============
-- =========================================
-- =========================================

helpers.describe("remote token: reads superseded by an identity change", function()
	helpers.it("answers each live waiter once and skips a cancelled one", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local cancelled, live = resolve(world), resolve(world)
			cancelled.lease.cancel()
			world.remote.set_active_entry_id("")
			assert_refused(live, "identity_changed")
			helpers.assert_eq(#cancelled.answers, 0)
			helpers.assert_eq(world.reads[1].cancels, 1)
			world.reads[1].done(true, "late")
			helpers.assert_eq(#live.answers, 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("refuses a resolution started from inside that answer", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local inner
			world.remote.resolve_active_entry(function() inner = resolve(world) end)
			world.remote.set_entries({ entry("a", "keychain:b") })
			assert_refused(inner, "resolver_quiesced")
			helpers.assert_eq(#world.reads, 1, "no read starts during the cleanup")
			resolve(world)
			helpers.assert_eq(#world.reads, 2, "the next one starts")
		end)
	end)

	for _, outcome in ipairs({ "false", "throw" }) do
		helpers.it("holds new reads until one whose cancellation answers " .. outcome .. " is settled", function()
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				resolve(world)
				world.read_cancel = outcome == "throw" and "throw" or false
				world.remote.set_entries({ entry("a", "keychain:b") })
				helpers.assert_eq(world.logged("error", "cancellation retained exact debt"), 1)
				assert_refused(resolve(world), "resolver_quiesced")
				helpers.assert_eq(world.reads[1].cancels, 2, "each new request retries the cancellation")
				helpers.assert_eq(#world.reads, 1)
				world.read_cancel = true
				local waiter = resolve(world)
				helpers.assert_eq(world.reads[1].cancels, 3)
				helpers.assert_eq(#world.reads, 2, "settled: the new key is read")
				world.reads[2].done(true, "clear")
				helpers.assert_eq(waiter.answers[1].token, "clear")
				resolve(world)
				helpers.assert_eq(world.reads[1].cancels, 3, "a settled read is forgotten")
			end)
		end)
	end

	helpers.it("a held read that finally answers releases the new ones", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local old = resolve(world)
			world.read_cancel = false
			world.remote.set_entries({ entry("a", "keychain:b") })
			world.reads[1].done(true, "late")
			assert_refused(old, "identity_changed")
			resolve(world)
			helpers.assert_eq(#world.reads, 2)
			helpers.assert_eq(world.reads[1].cancels, 1)
		end)
	end)
end)

helpers.describe("remote token: reads stopped or completed during their cleanup", function()
	helpers.it("the lease of a superseded waiter is settled, whatever its read does", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local old = resolve(world)
			world.read_cancel = false
			world.remote.set_entries({ entry("a", "keychain:b") })
			helpers.assert_eq(old.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, 1)
		end)
	end)

	helpers.it("a stop from inside a superseded answer waits for the cleanup in progress", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local stopped
			world.remote.resolve_active_entry(function() stopped = world.remote.stop_warmup() end)
			world.remote.set_active_entry_id("")
			helpers.assert_eq(stopped, false)
			helpers.assert_eq(world.remote.stop_warmup(), true)
		end)
	end)

	helpers.it("a read stopped with the warmup caches nothing, late or during its cancellation", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local waiter = resolve(world)
			helpers.assert_eq(world.remote.stop_warmup(), true)
			world.reads[1].done(true, "late")
			helpers.assert_eq(#waiter.answers, 0)
			resolve(world)
			helpers.assert_eq(#world.reads, 2, "the late key was not cached")
			world.reads[2].on_cancel = function() world.reads[2].done(true, "late") end
			helpers.assert_eq(world.remote.stop_warmup(), true)
			resolve(world)
			helpers.assert_eq(#world.reads, 3)
		end)
	end)

	helpers.it("counts a read that completes inside its refused cancellation as settled", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			resolve(world)
			world.read_cancel = false
			world.reads[1].on_cancel = function() world.reads[1].done(false, nil, "terminated") end
			world.remote.set_entries({ entry("a", "keychain:b") })
			helpers.assert_eq(world.logged("error", ""), 0)
			resolve(world)
			helpers.assert_eq(#world.reads, 2)
		end)
	end)

	helpers.it("holds new reads over an operation that cannot be cancelled", function()
		for _, operation in ipairs({ false, {} }) do
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				world.read_operation = operation
				resolve(world)
				world.remote.set_entries({ entry("a", "keychain:b") })
				helpers.assert_eq(world.logged("error", "cancellation retained exact debt: false"), 1)
				assert_refused(resolve(world), "resolver_quiesced")
			end)
		end
	end)

	helpers.it("clears the cached key with the identity", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			resolve(world)
			world.reads[1].done(true, "clear")
			world.remote.set_entries({ entry("a", "keychain:a") })
			resolve(world)
			helpers.assert_eq(#world.reads, 2, "the Keychain is asked again")
		end)
	end)
end)
