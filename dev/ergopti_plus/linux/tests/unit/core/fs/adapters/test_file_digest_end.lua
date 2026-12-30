--- tests/unit/core/fs/adapters/test_file_digest_end.lua

--- ==============================================================================
--- MODULE: File Digest End of Request Tests (Linux)
--- DESCRIPTION:
--- How a request of core/fs/adapters/file_digest.lua ends: by its result, its
--- deadline, a read error, a cancellation or a replacement. One result is
--- published, every handle is released once, and an event that arrives later
--- signals no process group whose number may already belong to something else.
---
--- FEATURES & RATIONALE:
--- 1. The late events are delivered by the case, in the order libuv could
---    deliver them (tests/support/core/fs/digest_double.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Digest = require("tests.support.core.fs.digest_double")

local PATH, HASH, OUTPUT_BYTES = Digest.PATH, Digest.HASH, Digest.OUTPUT_BYTES
local native, load_digest, recorder = Digest.native, Digest.load, Digest.recorder
local end_streams, assert_released = Digest.end_streams, Digest.assert_released

helpers.describe("file digest: end of a request", function()
	helpers.it("keeps its first result whatever arrives later, and signals nothing", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		local request = state.requests[1]
		request.stdout.read(nil, HASH .. " *" .. PATH .. "\0")
		end_streams(request)
		request.exit(0, 0)
		state.timer.fire()
		request.stdout.read("EIO", nil)
		request.stderr.read(nil, string.rep("x", OUTPUT_BYTES + 1))
		request.exit(1, 0)
		helpers.assert_eq(results, { { HASH, false } })
		helpers.assert_eq(state.kills, {})
		assert_released(state, "late events")
	end)

	helpers.it("ends a request on its deadline or on a read error, once", function()
		for _, case in ipairs({
			{ "timeout", function(state) state.timer.fire() end },
			{ "EIO", function(state) state.requests[1].stdout.read("EIO", nil) end },
			{ "EPIPE", function(state) state.requests[1].stderr.read("EPIPE", nil) end },
		}) do
			local luv, state = native()
			local digest = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			case[2](state)
			helpers.assert_eq(results, { { false, case[1] } })
			helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } })
			helpers.assert_eq(digest.isActive(), false)
			helpers.assert_eq(state.requests[1].process.closes, 0, "the process stays owned until it exits")
			state.requests[1].exit(0, 15)
			helpers.assert_eq(#results, 1)
			assert_released(state, case[1])
		end
	end)

	helpers.it("keeps the first cause while a refused signal leaves the child alive", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		state.refuse_kills = true
		local request = state.requests[1]
		request.stdout.read("EIO", nil)
		request.stderr.read("EPIPE", nil)
		request.stdout.read(nil, HASH .. " *" .. PATH .. "\0")
		helpers.assert_eq({ #results, #state.kills, digest.isActive() }, { 0, 1, true })
		end_streams(request)
		request.exit(0, 0)
		helpers.assert_eq(results, { { false, "EIO" } })
		helpers.assert_eq(digest.isActive(), false)
		assert_released(state, "refused signal")
	end)
end)

helpers.describe("file digest: release and callback", function()
	helpers.it("releases a handle once when libuv cannot say whether it closes", function()
		for _, is_closing in ipairs({ false, function() error("no answer") end, function() return nil end }) do
			local luv, state = native({ is_closing = is_closing })
			local digest = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			end_streams(state.requests[1])
			state.requests[1].exit(1, 0)
			helpers.assert_eq(#results, 1)
			assert_released(state, "is_closing " .. tostring(is_closing))
		end
		-- A handle the loop's own shutdown already closed is left alone.
		local luv, state = native()
		local digest = load_digest(luv)
		digest.sha256(PATH, {}, function() end)
		luv.close(state.timer.handle)
		digest.cancel()
		helpers.assert_eq(state.timer.handle.closes, 1)
	end)

	helpers.it("works on a binding that has no read_stop", function()
		local luv, state = native({ read_stop = false })
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		end_streams(state.requests[1])
		state.requests[1].exit(1, 0)
		helpers.assert_eq(#results, 1)
		assert_released(state, "no read_stop")
	end)

	helpers.it("lets the callback start the next digest of the same owner, and contains its error", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local active, dispatched
		digest.sha256(PATH, { owner = "updater" }, function()
			active = digest.isActive("updater")
			dispatched = digest.sha256("/tmp/next.part", { owner = "updater" }, function() end)
			error("callback failure")
		end)
		end_streams(state.requests[1])
		state.requests[1].exit(1, 0)
		helpers.assert_eq({ active, dispatched, digest.isActive("updater") }, { false, true, true })
		helpers.assert_eq(state.requests[2].options.args[4], "/tmp/next.part")
		helpers.assert_eq(records, { "debug", "error", "debug", "error" })
		-- A digest nobody waits for still ends cleanly.
		digest.sha256(PATH, { owner = "silent" }, nil)
		end_streams(state.requests[3])
		state.requests[3].exit(1, 0)
		helpers.assert_eq(digest.isActive("silent"), false)
		helpers.assert_eq(#records, 6, "a missing callback is no error of its own")
	end)
end)

helpers.describe("file digest: owners", function()
	helpers.it("replaces and cancels only the request of the same owner, silently", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local first, first_results = recorder()
		local second, second_results = recorder()
		local other, other_results = recorder()
		digest.sha256(PATH, { owner = "" }, first)
		digest.sha256(PATH, { owner = "other" }, other)
		helpers.assert_eq(digest.sha256(PATH, { owner = 7 }, second), true)
		helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } })
		for _, unnamed in ipairs({ "", "default", 7, false }) do
			helpers.assert_eq(digest.isActive(unnamed), true, "unnamed owner " .. tostring(unnamed))
		end
		helpers.assert_eq({ digest.isActive("other"), digest.isActive("absent") }, { true, false })
		helpers.assert_eq(digest.cancel(), true)
		helpers.assert_eq(digest.cancel(), true, "nothing left to cancel")
		helpers.assert_eq(#state.kills, 4)
		helpers.assert_eq({ digest.isActive(), digest.isActive("other") }, { false, true })
		for _, request in ipairs(state.requests) do end_streams(request); request.exit(0, 15) end
		helpers.assert_eq({ first_results, second_results, #other_results }, { {}, {}, 1 })
		helpers.assert_eq(records, { "debug", "debug", "debug", "error" }, "only the other owner's failure is an error")
		assert_released(state, "cancelled requests")
	end)

	helpers.it("keeps a request whose process group refuses the signal", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		state.refuse_kills = true
		helpers.assert_eq(digest.cancel(), false)
		local refused, refusals = recorder()
		helpers.assert_eq(digest.sha256(PATH, {}, refused), false)
		helpers.assert_eq(refusals, { { false, "previous digest cancellation failed" } })
		helpers.assert_eq({ digest.isActive(), #state.requests, #results }, { true, 1, 0 })
		helpers.assert_eq(records, { "debug", "error", "error" })
		state.refuse_kills = false
		helpers.assert_eq(digest.cancel(), true)
		helpers.assert_eq({ digest.isActive(), #results }, { false, 0 })
	end)
end)
