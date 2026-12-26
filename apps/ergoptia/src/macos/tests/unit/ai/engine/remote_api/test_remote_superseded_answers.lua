--- tests/unit/ai/engine/remote_api/test_remote_superseded_answers.lua

--- ==============================================================================
--- MODULE: Remote Superseded Checks And Listings (macOS)
--- DESCRIPTION:
--- A check or a listing started or answered while another is being cancelled
--- keeps its own terminal: it is cancelled with the right reason, never
--- answers for a retired identity, and the newer one stays cancellable.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

local recorder = Cases.recorder

local CATALOGUE = '{"data":[{"id":"gpt-x"}]}'

--- A check whose cancellation report starts one successor.
--- @param remote table
--- @return table calls Terminals of the successor, by callback name.
local function check_with_successor(remote)
	local calls = {}
	local function named(name)
		return function(detail) calls[#calls + 1] = { name, detail } end
	end
	remote.check_availability(nil, nil, nil, function()
		remote.check_availability(nil, named("available"), named("missing"), named("cancelled"))
	end)
	return calls
end




-- =============================================
-- =============================================
-- ======= 1/ Availability =====================
-- =============================================
-- =============================================

helpers.describe("remote availability: checks started by a cancellation report", function()
	helpers.it("keeps the outer check cancellable when the inner one answers late", function()
		World.with(nil, function(world)
			local remote = world.remote
			world.select(Cases.entry("a"))
			remote.check_availability(nil, nil, nil, function()
				remote.check_availability()
			end)
			local cancelled, calls = recorder()
			remote.check_availability(nil, nil, nil, cancelled)
			world.reply(world.requests[2], 200, CATALOGUE)
			remote.set_active_entry_id("")
			helpers.assert_eq(#calls, 1, "the newest check learns it was cancelled")
			helpers.assert_eq(calls[1][1], "identity_changed")
		end)
	end)

	helpers.it("cancels, and never calls missing, a check an entry change overtook", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local calls = check_with_successor(world.remote)
			world.remote.set_entries({ Cases.entry("a", "keychain:a") })
			helpers.assert_eq(calls, { { "cancelled", "superseded" } })
		end)
	end)

	helpers.it("sends nothing for a check a pause overtook while its key was read", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a", "keychain:a"))
			local calls = check_with_successor(world.remote)
			world.remote.pause_warmup()
			world.reads[#world.reads].done(true, "clear")
			helpers.assert_eq(#world.requests, 0)
			helpers.assert_eq(calls, { { "cancelled", "superseded" } })
		end)
	end)

	helpers.it("sends nothing for a cancelled check whose key arrives in its report", function()
		World.with(nil, function(world)
			local remote = world.remote
			world.select(Cases.entry("a", "keychain:a"))
			remote.check_availability(nil, nil, nil, function() world.reads[1].done(true, "clear") end)
			remote.check_availability()
			helpers.assert_eq(#world.requests, 1, "only the newer check probes")
		end)
	end)

	helpers.it("treats a bare number as no models catalogue", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			local missing, calls = recorder()
			world.remote.check_availability(nil, nil, missing)
			world.reply(world.last(), 200, "5")
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq(world.logged("warn", "models catalogue is missing")
				+ world.logged("warn", "response body is not valid JSON"), 1)
		end)
	end)
end)




-- =============================================
-- =============================================
-- ======= 2/ Listings =========================
-- =============================================
-- =============================================

helpers.describe("remote listing: overtaken or unreadable answers", function()
	helpers.it("answers stale for a listing started while the identity was changing", function()
		World.with(nil, function(world)
			local remote = world.remote
			world.select(Cases.entry("a"))
			local done, calls = recorder()
			remote.check_availability(nil, nil, nil, function() remote.list_active_models(done) end)
			-- A native cancellation that is refused lets the old completion arrive
			world.clients.listing.cancel_result = false
			remote.set_entries({ Cases.entry("a") })
			world.reply(world.last(), 200, CATALOGUE)
			helpers.assert_eq(#calls, 1)
			helpers.assert_eq({ calls[1][1], calls[1][2] }, { false, "stale_identity" })
			helpers.assert_nil(remote.listing_state("a"))
		end)
	end)

	helpers.it("keeps the recorded ids while a listing started by the log waits for its key", function()
		World.with(nil, function(world)
			local remote = world.remote
			world.select(Cases.entry("a", "keychain:a"))
			local logger = package.loaded["core.logger.engine.logger"]
			local info, again = logger.info, false
			logger.info = function(tag, format, ...)
				info(tag, format, ...)
				if not again and format:find("Remote model listing: %d", 1, true) then
					again = true
					remote.get_active_entry().token = "keychain:b"
					remote.list_active_models(function() end)
				end
			end
			remote.list_active_models(function() end)
			world.reads[1].done(true, "clear")
			world.reply(world.last(), 200, CATALOGUE)
			helpers.assert_eq(#world.reads, 2)
			helpers.assert_eq(remote.listed_models("a"), { "gpt-x" })
		end)
	end)

	helpers.it("says there is no model list when the native decoder yields nothing", function()
		World.with(nil, function(world)
			world.select(Cases.entry("a"))
			world.remote.list_active_models(function() end)
			local decode = _G.hs.json.decode
			_G.hs.json.decode = function() return nil end
			world.reply(world.last(), 200, CATALOGUE)
			_G.hs.json.decode = decode
			helpers.assert_eq(world.logged("warn", "Remote model listing could not be read: no model list."), 1)
		end)
	end)
end)
