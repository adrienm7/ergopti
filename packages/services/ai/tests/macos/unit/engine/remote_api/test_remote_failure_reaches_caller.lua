--- tests/unit/ai/engine/remote_api/test_remote_failure_reaches_caller.lua

--- ==============================================================================
--- MODULE: Remote Failures, Who Hears Them (macOS)
--- DESCRIPTION:
--- A failed request reaches its caller even when the optional metrics engine is
--- absent, and the notice of a stopped local server is kept for local servers:
--- a cloud provider that bears the id of one never raises it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.remote_api_world")
local Cases = require("tests.support.ai.engine.remote_api_cases")

helpers.describe("remote failure: an answer the parser keeps nothing of", function()
	helpers.it("reaches the caller without the metrics engine", function()
		local preload = package.preload["metrics.engine"]
		local ran, detail = xpcall(function()
			World.with({ prepare = function()
				package.loaded["metrics.engine"] = nil
				package.preload["metrics.engine"] = function() error("metrics unavailable") end
				require("ai.engine.api.parser").process_prediction = function() return nil end
			end }, function(world)
				world.select(Cases.entry("a"))
				local succeeded, successes = Cases.recorder()
				local failed, failures = Cases.recorder()
				world.remote.fetch_batch("typed context", "context", "m", 0.2, 8, 1,
					{ system = "Continue." }, succeeded, failed)
				world.reply(world.last(), 200, { choices = { { message = { content = "text" } } } })
				helpers.assert_eq({ #successes, #failures }, { 0, 1 })
			end)
		end, debug.traceback)
		package.preload["metrics.engine"] = preload
		if not ran then error(detail, 0) end
	end)
end)

helpers.describe("remote failure: a cloud provider bearing a local server's id", function()
	local SHARED_ID = "lmstudio"

	--- Runs a callback over such a provider and the notices its failures raise.
	local function with_shared_id(callback)
		local catalogue = Cases.catalogue({ provider_order = { SHARED_ID }, providers = { [SHARED_ID] = Cases.provider() } })
		World.with({ catalogue = catalogue }, function(world)
			local servers = require("ai.engine.local_servers.local_servers")
			helpers.assert_not_nil(servers.SERVERS[SHARED_ID])
			helpers.assert_nil(world.remote.PROVIDERS[SHARED_ID].local_server)
			local noticed, notices = Cases.recorder()
			servers.set_failure_handler(noticed)
			world.select(Cases.entry("a", "keychain:a", { provider = SHARED_ID }))
			callback(world, notices)
		end)
	end

	for _, case in ipairs({
		{ "a prediction", function(world, failed)
			world.remote.request_raw("m", "Be brief.", "Hi", "", 0, 10, function() end, failed)
		end },
		{ "an agent request", function(world, failed)
			world.remote.request_chat(SHARED_ID, "m", { model = "m" }, function() end, failed)
		end },
	}) do
		helpers.it("shows no stopped-server notice when " .. case[1] .. " fails", function()
			with_shared_id(function(world, notices)
				local failed, failures = Cases.recorder()
				case[2](world, failed)
				world.reads[1].done(true, "clear")
				world.reply(world.last(), 0, "")
				helpers.assert_eq({ #failures, #notices }, { 1, 0 })
				helpers.assert_eq(world.logged("warn", "Local server '" .. SHARED_ID .. "' request failed"), 0)
			end)
		end)
	end
end)

return true
