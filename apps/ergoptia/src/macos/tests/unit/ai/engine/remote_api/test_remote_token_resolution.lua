--- tests/unit/ai/engine/remote_api/test_remote_token_resolution.lua

--- ==============================================================================
--- MODULE: Remote Keychain Token Resolution (macOS)
--- DESCRIPTION:
--- Pins how the remote backend turns a stored key reference into a cleartext
--- copy of its entry: immediate answers, the shared single read and its cache,
--- a read that cannot start, and the prewarm.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local entry, resolve, assert_refused = Cases.entry, Cases.resolve, Cases.assert_refused




-- =========================================
-- =========================================
-- ======= 1/ Immediate Answers ============
-- =========================================
-- =========================================

helpers.describe("remote token: immediate answers", function()
	helpers.it("answers a stored cleartext key with a copy, never the entry itself", function()
		World.with(nil, function(world)
			local stored = entry("a", "plain", { base_url = "https://x.example" })
			world.select(stored)
			local waiter = resolve(world)
			helpers.assert_eq(#waiter.answers, 1)
			helpers.assert_eq(waiter.answers[1].ok, true)
			helpers.assert_eq(waiter.answers[1].entry, stored)
			helpers.assert_true(not rawequal(waiter.answers[1].entry, stored))
			helpers.assert_eq(waiter.lease.cancel(), true, "nothing is left to cancel")
			helpers.assert_eq(#world.reads, 0)
		end)
	end)

	helpers.it("refuses without an active entry and without a key", function()
		World.with(nil, function(world)
			local waiter = resolve(world)
			assert_refused(waiter, "no_active_entry")
			helpers.assert_eq(waiter.lease.cancel(), true)
			world.select(entry("a", ""))
			waiter = resolve(world)
			assert_refused(waiter, "missing_token")
			helpers.assert_eq(waiter.lease.cancel(), true)
		end)
	end)

	helpers.it("refuses while paused with a settled lease", function()
		World.with(nil, function(world)
			world.select(entry("a", "plain"))
			world.paused = true
			local waiter = resolve(world)
			assert_refused(waiter, "resolver_quiesced")
			helpers.assert_eq(waiter.lease.cancel(), true)
		end)
	end)

	helpers.it("sends a keyless local server the key its settings hold, else none", function()
		World.with(nil, function(world)
			local servers = require("ai.engine.local_servers.local_servers")
			world.select(entry("l", "", { provider = "lmstudio" }))
			helpers.assert_eq(resolve(world).answers[1].token, "")
			servers.set_port_scans({ lmstudio = { running = true, base_url = "http://127.0.0.1:1234/v1", api_key = "held" } })
			helpers.assert_eq(resolve(world).answers[1].token, "held")
			world.select(entry("l", "typed", { provider = "lmstudio" }))
			helpers.assert_eq(resolve(world).answers[1].token, "typed", "a typed key wins")
		end)
	end)

	helpers.it("contains a callback that raises and accepts none", function()
		World.with(nil, function(world)
			world.select(entry("a", "plain"))
			local lease = world.remote.resolve_active_entry(function() error("caller exploded") end)
			helpers.assert_eq(lease.cancel(), true)
			helpers.assert_eq(world.logged("error", "caller exploded"), 1)
			helpers.assert_eq(world.remote.resolve_active_entry(nil).cancel(), true)
			helpers.assert_eq(world.logged("error", ""), 1, "no callback is no error")
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ One Shared Read ==============
-- =========================================
-- =========================================

helpers.describe("remote token: one shared Keychain read", function()
	helpers.it("serves every waiter from one read, then from its cache", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local first, second = resolve(world), resolve(world)
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(world.reads[1].stored, "keychain:a")
			helpers.assert_eq(#first.answers + #second.answers, 0)
			world.reads[1].done(true, "clear")
			helpers.assert_eq(first.answers[1].token, "clear")
			helpers.assert_eq(second.answers[1].token, "clear")
			helpers.assert_true(not rawequal(first.answers[1].entry, second.answers[1].entry), "each caller owns its copy")
			helpers.assert_eq(world.remote.get_active_entry().token, "keychain:a", "the stored entry keeps its reference")
			world.reads[1].done(true, "again")
			helpers.assert_eq(#first.answers + #second.answers, 2, "a read answers once")
			helpers.assert_eq(first.lease.cancel(), true)
			helpers.assert_eq(world.reads[1].cancels, 0, "a finished read is not cancelled")
			helpers.assert_eq(resolve(world).answers[1].token, "clear")
			helpers.assert_eq(#world.reads, 1, "served from the cache")
		end)
	end)

	helpers.it("reads again after a failure, and names a failure without a reason", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			for _, case in ipairs({ { false, nil, "locked", "locked" }, { false, nil, nil, "decrypt_failed" },
				{ true, "", nil, "decrypt_failed" }, { true, 12, nil, "decrypt_failed" }, { false, "leak", "denied", "denied" } }) do
				local waiter = resolve(world)
				world.reads[#world.reads].done(case[1], case[2], case[3])
				assert_refused(waiter, case[4])
			end
			helpers.assert_eq(#world.reads, 5, "no failure is cached")
		end)
	end)

	helpers.it("answers as stale when the entry's key changed in place during the read", function()
		World.with(nil, function(world)
			local stored = entry("a", "keychain:a")
			world.select(stored)
			local waiter = resolve(world)
			stored.token = "keychain:b"
			world.reads[1].done(true, "clear")
			assert_refused(waiter, "stale_identity")
			stored.token = "keychain:a"
			resolve(world)
			helpers.assert_eq(#world.reads, 2, "the stale key was not cached")
		end)
	end)

	helpers.it("answers as stale when the entries were replaced in place during the read", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			local waiter = resolve(world)
			world.remote.get_entries()[1] = entry("a", "keychain:a")
			world.reads[1].done(true, "clear")
			assert_refused(waiter, "stale_identity")
		end)
	end)

	helpers.it("two entries never share a read, even with one reference", function()
		World.with(nil, function(world)
			world.remote.set_entries({ entry("a", "keychain:same"), entry("b", "keychain:same") })
			world.remote.set_active_entry_id("a")
			resolve(world)
			world.reads[1].done(true, "clear-a")
			world.remote.set_active_entry_id("b")
			local waiter = resolve(world)
			helpers.assert_eq(#waiter.answers, 0)
			helpers.assert_eq(#world.reads, 2)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Launch Failures ==============
-- =========================================
-- =========================================

helpers.describe("remote token: a read that cannot start", function()
	helpers.it("answers launch_failed when the launch raises, and can be tried again", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			world.read_launch = "throw"
			local waiter = resolve(world)
			assert_refused(waiter, "launch_failed")
			helpers.assert_eq(world.logged("error", "Keychain resolver launch raised for entry 'a'"), 1)
			helpers.assert_eq(waiter.lease.cancel(), true)
			world.read_launch = nil
			local again = resolve(world)
			world.reads[2].done(true, "clear")
			helpers.assert_eq(again.answers[1].token, "clear")
		end)
	end)

	helpers.it("releases the operation of a read that answered before it returned", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			world.read_immediate = { true, "clear" }
			helpers.assert_eq(resolve(world).answers[1].token, "clear")
			helpers.assert_eq(world.reads[1].cancels, 1)
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)

	helpers.it("reports a release that refuses or raises, and needs no operation to release", function()
		for _, outcome in ipairs({ false, "throw" }) do
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				world.read_immediate, world.read_cancel = { true, "clear" }, outcome
				helpers.assert_eq(resolve(world).answers[1].token, "clear")
				helpers.assert_eq(world.logged("error", "Completed Keychain read cleanup raised"), 1)
			end)
		end
		for _, operation in ipairs({ false, {}, "handle" }) do
			World.with(nil, function(world)
				world.select(entry("a", "keychain:a"))
				world.read_immediate, world.read_operation = { true, "clear" }, operation
				helpers.assert_eq(resolve(world).answers[1].token, "clear")
				helpers.assert_eq(world.logged("error", ""), 0)
			end)
		end
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ Prewarm ======================
-- =========================================
-- =========================================

helpers.describe("remote token: prewarm", function()
	helpers.it("reads the active key ahead of the first request", function()
		World.with(nil, function(world)
			world.select(entry("a", "keychain:a"))
			world.remote.prewarm_active_entry_decrypt()
			world.reads[1].done(true, "clear")
			helpers.assert_eq(world.logged("debug", "Pre-warmed Keychain token for active API entry 'a'"), 1)
			helpers.assert_eq(resolve(world).answers[1].token, "clear")
			helpers.assert_eq(#world.reads, 1)
		end)
	end)

	helpers.it("warns of a real failure only", function()
		World.with(nil, function(world)
			world.remote.prewarm_active_entry_decrypt()
			helpers.assert_eq(world.logged("warn", ""), 0)
			world.select(entry("a", ""))
			world.remote.prewarm_active_entry_decrypt()
			helpers.assert_eq(world.logged("warn", ""), 0, "no entry or no key yet is no failure")
			world.select(entry("a", "keychain:a"))
			world.remote.prewarm_active_entry_decrypt()
			world.reads[1].done(false, nil, "locked")
			helpers.assert_eq(world.logged("warn", "Keychain token prewarm did not complete: locked"), 1)
		end)
	end)
end)
